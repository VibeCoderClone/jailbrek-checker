# Architecture

This document maps the implementation to the Project Credence design in the research document (`ios-jailbreak-detection-research.md`), explains the scoring math as shipped, and lists the threading model plus the residual risk areas that need an Xcode/device build to exercise.

## 1. Layers

```
┌──────────────────────────────────────────────────────────────────────┐
│ Layer 4 — Presentation                                               │
│   SwiftUI target (iOS 16+): App/UI, App/ContentView                  │
│   UIKit target (iOS 13+): App/UIKit — same design, no SwiftUI        │
│   Both read ScanEngine's published state; neither owns detection     │
│   logic; both render identical reference-design tokens.              │
├──────────────────────────────────────────────────────────────────────┤
│ Layer 3 — Scoring (Core/RiskScorer.swift)                            │
│   Pure, synchronous, deterministic. Group aggregation (max per       │
│   correlation group) → log-odds combination → independence gate →    │
│   verdict bands.                                                     │
├──────────────────────────────────────────────────────────────────────┤
│ Layer 2 — Orchestration (App/Engine/ScanEngine.swift)                │
│   Builds the step plan from ScanOptions, runs modules sequentially   │
│   off the main actor, stamps logs, cancels cooperatively, feeds      │
│   evidence to Layer 3, publishes ScanReport.                         │
├──────────────────────────────────────────────────────────────────────┤
│ Layer 1 — Signal collection (Core/Probes/* + Core/SignalCatalog)     │
│   Ten modules wrapping PF-1..PF-7. Pure logic against the            │
│   DeviceEnvironment protocol; catalog holds every path table,        │
│   scheme list, tripwire target, and per-signal prior override.       │
├──────────────────────────────────────────────────────────────────────┤
│ Layer 0 — OS bindings (App/Detection/LiveDeviceEnvironment.swift)    │
│   The ONLY file touching UIKit / MachO / Darwin / DeviceCheck.       │
│   FileManager · ProcessInfo · sysctlbyname · canOpenURL ·            │
│   _dyld_image_count · dlsym+prologue reads · getfsstat ·             │
│   DCAppAttestService.isSupported                                     │
└──────────────────────────────────────────────────────────────────────┘
```

Research-document mapping: Layer 1 = §5.4 probe families, Layer 2 = §6.5 `CredenceEngine` (sequential variant, see §5 below), Layer 3 = §6.2 `RiskScorer` (verbatim semantics + documented edge-case resolutions), Layer 4 = the interactive scanner UI (not part of the report's server-oriented pipeline).

### 1.1 Two interface targets, one engine

The project ships two application targets that share Layers 0–2 verbatim:

| Target | Deployment | Interface | Sources |
|---|---|---|---|
| `JailbreakChecker` | iOS 16.0 | SwiftUI | `App/` except `App/UIKit/` |
| `JailbreakCheckerUIKit` | iOS 13.0 | UIKit (programmatic, no storyboards) | `Core/` + `App/Engine/` + `App/Detection/` + `App/UIKit/` |

The legacy target exists for devices that cannot run the SwiftUI interface (the SwiftUI layer uses iOS 16 presentation APIs). It compiles **zero** SwiftUI: `ScanEngine` was made UI-framework-free by moving `ButtonMode`/`StatusColorKind` into `App/Engine/AppModel.swift` (Foundation-only), and the UIKit side mirrors the design tokens in `UIKitTheme.swift`. The iOS 13.0 floor is the Swift Concurrency back-deployment limit (`_Concurrency` supports iOS 13+), which the async probe pipeline in Layer 2 requires — devices on iOS 12 or older cannot run any Swift-Concurrency build and are out of scope. UIKit binding is the same Combine-driven pattern as SwiftUI: the root view controller subscribes to `ScanEngine.objectWillChange` and re-reads all state on the next main-actor turn.

## 2. Evidence model (Core/Evidence.swift)

Ported from §6.2 with two additions:

- **Tier → prior** (§5.3 defaults): `Hard 0.90`, `Strong 0.60`, `Weak 0.15`. The catalog can override per signal (`SignalCatalog.priorOverrides`, P6).
- **Observation kind** (this app's UI requirement): `.observed` = confirmed artifact; `.anomaly` = suspicious deviation (e.g. decoy anchor, writable rootfs). Anomalies always ship at Weak tier in the catalog. This distinction is presentational — the scorer treats both as evidence with the tier's prior.
- **Correlation groups** are the report's root observation mechanisms: `file_api`, `dyld_inventory`, `url_scheme`, `tripwire`, `env_context`. PF-7's `attestation` group exists in the report but is informational in this build.

## 3. Scoring as shipped (Core/RiskScorer.swift)

1. **Group aggregation** — strongest item per correlation group (compared by effective prior; ties keep the earliest record).
2. **Log-odds combination** — `S = Σ_g logit(w_g)` with one documented change: **Weak-tier groups contribute zero** rather than subtracting. Rationale: Weak priors (< 0.5) have negative logits, so raw summation would let weak corroboration *reduce* a positive score — contradicting PF-6's "presence-only checks with zero negative power" (§5.4). When only Weak groups exist, the score reflects the strongest single Weak observation (0.15 → Clean), preserving "corroborators never verdict-bearing alone" (§5.2).
3. **Independence gate** — fewer than two groups contributing Strong-or-better caps the score at 0.50, lifted to 0.80 when a Hard item is present (§5.3 step 3).
4. **Band mapping** — Clean < 0.20 / Suspect 0.20–0.50 / Elevated 0.50–0.80 / Hostile > 0.80, with two boundary resolutions the reference snippet gets wrong or leaves implicit:
   - A gate-capped score sits exactly on a band boundary; §6.2's own sanity check names the band (capped 0.50 → Suspect, capped 0.80 → Elevated), so the gate band wins. The snippet's `default: hostile` arm would otherwise report a single-Hard scan as Hostile, violating §5.2.
   - Hostile additionally requires ≥ 2 independent groups (§5.2), enforced explicitly.
5. **Empty evidence** → score 0.0, Clean (the formula's implicit 0.5 for "no observations" would make a stock device read Suspect).

Every applied rule is returned in `CredenceVerdict.appliedRules` and rendered in the evidence sheet — the score is never a black box.

Unit tests (`Tests/RiskScorerTests.swift`) reproduce the report's four worked examples plus these resolutions; 35/35 pass on Swift 6.0.3 (Linux) and run identically under Xcode's test target.

**Known discrepancy with the report:** §6.2's prose computes "two Strong groups → sigmoid(2 × logit(0.60)) ≈ 0.60"; the true value is ≈ 0.693 (still Elevated). The tests assert the correct arithmetic.

## 4. Probe modules (Core/Probes/)

| Module (step row) | Signals | Tier | FP controls |
|---|---|---|---|
| `EnvironmentProbeModule` | `env.jb_root_path` | Weak | Presence-only; marker is Dopamine-specific [ref 10] |
| `LegacyArtifactsModule` | `fs.overlay.legacy` | Weak (secondary set) | Aging rootful population; stat-only |
| `OverlayAnchorsModule` | `fs.overlay.root` / `fs.overlay.decoy_suspect` | Strong / Weak | Content validation (≥2 markers or TweakInject anchor) defeats empty decoys [ref 9]; unreadable dir → unknown |
| `ExtendedOverlayModule` (deep) | `fs.overlay.legacy`, `fs.overlay.dangling_symlink` | Weak | Rare artifacts only |
| `MountIntegrityModule` | `env.rootfs_writable` | Weak (anomaly) | Real-device gated; stock profile = read-only root |
| `SchemeHandlerModule` | `scheme.handlers` | Strong if ≥2 hits, else Weak | Two-hit rule kills single-scheme collisions [refs 9,16] |
| `LoadedImageModule` | `dyld.foreign_image` | **Hard** | Origin allowlist (app bundle + system prefixes); known-hooker names enrich detail only; Simulator gated |
| `TripwireModule` | `tripwire.inline_hook` | **Hard** | AArch64-only; patch-class patterns (B/BL/BR/BLR/BRK) at entry; unresolved target → unknown |
| `TripwireRecheckModule` (deep) | `tripwire.post_launch_patch` | **Hard** | Diff vs. scan-start snapshot (same correlation group) |
| `AppIntegrityModule` | none (informational) | — | Absence of attestation must never lower the score (§5.4 PF-7) |

All filesystem probes are `stat`/`readdir`-class (read-only). The tripwire reads the process's own mapped text pages — no entitlement needed (§6.4 production notes).

## 5. Orchestration & threading

- `ScanEngine` is a `@MainActor` `ObservableObject`. `startScan` guards `phase != .running`, builds the plan, and spawns one `Task`.
- Modules are nonisolated `async` — they execute off the main actor; the single main-actor-bound call (`canOpenURL` → `UIApplication.shared`) hops inside `LiveDeviceEnvironment.canOpenURLScheme`.
- **Sequential execution** is deliberate (deviation from §6.5's concurrent engine): the step list, progress bar, and log box render between steps via `Task.yield()`. Probes are millisecond-scale (§6.6), so no artificial pacing exists.
- Cancellation: the Cancel button cancels the task and resets state; every loop iteration checks `phase == .running` before touching UI, so late completions cannot write stale rows.
- Duplicate scans are impossible by the phase guard; the button itself flips to Cancel while running.
- The fog renderer runs on a detached task at ~30 Hz, publishing only finished `CGImage`s; `FogRenderer` serializes buffer reconfiguration against in-flight frames with a lock (rotation safety). Reduce Motion renders a single static frame; Low Power Mode halves the cadence.

## 6. Error semantics (§6.6)

| Situation | Mapped to |
|---|---|
| Unreadable directory listing | `unknown` (no evidence) + inconclusive step note |
| `getfsstat` unusable | `unknown` → step `inconclusive` |
| Tripwire symbol unresolved / unreadable | `unknown` → step `inconclusive` if no other evidence |
| Simulator | step `unavailable` with reason (hardware-only gating, §5.8) |
| Unexpected module throw | step `error`, logged, scan continues |
| No evidence at all | verdict Clean, score 0 — never Suspect |

## 7. Residual risk areas (need a real build/device to exercise)

These are implemented and parse-checked, but only a macOS/Xcode build (and ideally devices) can exercise them:

1. **SwiftUI API surface** — all UI targets iOS 16.0; the riskiest APIs used are `presentationDetents`, `.tracking`, `scrollIndicators(.hidden)`, `persistentSystemOverlays`, `LinearGradient(colors:...)`, `Toggle.labelsHidden` — all documented iOS 16.0 APIs, but compile-time confirmation requires Xcode.
2. **UIKit API surface (legacy target)** — targets iOS 13.0; the riskiest pieces are `CALayerContentsGravity`, `UICubicTimingParameters`, `UIImage.applyingSymbolConfiguration` (iOS 13.0 APIs), plus SF Symbol fallback chains (`gearshape`→`gear`, `shield.lefthalf.filled`→`shield.fill`) for symbols that did not exist in SF Symbols 1. Custom medium-height sheet presentation (`MediumSheetPresentationController`) reproduces `.presentationDetents([.medium])`, which is iOS 15/16-only. Compile-time confirmation requires Xcode; build the `JailbreakCheckerUIKit` scheme.
3. **`stat()` struct initializer and tuple-pointer dance in `rootFilesystemIsWritable()`** — standard Darwin/Swift interop patterns; verify on first build.
4. **Fog renderer throughput** — ported buffer sizes keep per-frame work comparable to the reference page (low-res layers + capped 1.75× composite). If a slow device shows dropped frames, lower the composite scale cap in `FogRenderer.configure`.
5. **Tripwire FP surface** — the patch-class check runs on `stat`, `lstat`, `access`, `open`, `unlink`, `statfs`, `objc_msgSend`. Stock iOS prologues (BTI/PAC/STP) match no pattern class, but validate on a spread of devices/iOS versions before shipping; the tripwire target list lives in `SignalCatalog` and can be trimmed without code changes.
6. **App Attest** — `DCAppAttestService.current.isSupported` is read once at environment init. On simulator it returns false; the module is informational and cannot affect the verdict.
