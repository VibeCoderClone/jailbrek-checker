# Jailbreak Checker

A native iOS jailbreak-detection scanner built with **Swift**, implementing the **Project Credence** architecture from the companion research document (`ios-jailbreak-detection-research.md` in this delivery). It ships **two application targets** that share the exact same detection core:

- **JailbreakChecker** (SwiftUI, iOS 16+) — the primary interface: a faithful native recreation of the supplied HTML reference design — animated fog canvas, glass scan card, step list, verbose log box, progress bar, and options sheet — with **no WebView and no simulated results**.
- **JailbreakCheckerUIKit** (UIKit, iOS 13+) — the same design rendered with plain UIKit for older devices that cannot run the SwiftUI interface (which uses iOS 16 presentation APIs). No SwiftUI code is compiled into this target; the fog canvas, sheets, and step list are rebuilt with `CADisplayLink`, custom presentation controllers, and programmatic layout.

---

## 1. Features

- **Evidence-based scoring, not a boolean.** Every probe produces tiered evidence (Hard / Strong / Weak); a log-odds scorer combines it into a probability with an independence gate and four verdict bands (Clean / Suspect / Elevated / Hostile) — a port of the research document's reference scorer (§6.2) with one documented fix: independent Weak signals combine into a union probability capped at the Suspect boundary instead of collapsing to the strongest single signal (see ARCHITECTURE §3).
- **Seven scan steps by default** (up to 11 with Deep Scan and the Experimental toggles) covering the probe families PF-1, PF-2, PF-3, PF-6 and the informational PF-5/PF-7 surfaces. The two heuristic families whose reliability is not hardware-validated — PF-4 and PF-8 — are **Experimental toggles in the Options sheet, off by default**:
  | Step | Probe family | What it really does |
  |---|---|---|
  | Reading device state | PF-6 | Device facts + `JB_ROOT_PATH` launch-environment marker |
  | Package manager artifacts | PF-1 | `stat` probes for Cydia/Sileo/Zebra, dpkg/apt, Substrate-era paths |
  | Scanning /var/jb anchors | PF-1 | Rootless anchor set with **content validation** (defeats empty decoys) |
  | Root filesystem integrity | PF-6 | `getfsstat` mount flags (stock profile: read-only root) |
  | Scheme handlers | PF-3 | `canOpenURL` for 5 declared schemes with the two-hit rule |
  | Loaded-image audit | PF-2 | dyld image inventory vs. origin allowlist — foreign image = Hard evidence |
  | Hook tripwires *(experimental)* | PF-4 | dlsym + prologue byte inspection of libc/ObjC targets for B/BL/BR/BLR/BRK patch classes |
  | Exception-port audit *(experimental)* | PF-8 | Task-level Mach exception-handler audit; a registered handler is Strong evidence (app-original probe) |
  | App integrity & attestation | PF-7 (info) | Build/profile facts + App Attest capability; **never scored** (see COMPLIANCE) |
  | *Deep:* Extended overlay sweep | PF-1 | Rare-artifact table + dangling-symlink checks |
  | *Deep:* Tripwire re-verification | PF-4 | Diff of prologue snapshots → catches post-launch patching |
- **Transparency everywhere.** The evidence sheet shows every finding with its tier, its observation kind (Confirmed vs. Suspicious), the correlation group, and the exact scoring rules that were applied.
- **Honest failure semantics.** Unreadable paths, missing mount tables, and simulator gating map to *unknown* — zero update to the score, never negative evidence, never a fake result. Gated steps appear in the UI as `unavailable` with their reason.
- **Accessible.** Reduce Motion replaces the fog loop and entrance/pulse animations with static/short states; Low Power Mode halves the fog frame rate.

## 2. Project layout

```
JailbreakChecker/
├── JailbreakChecker.xcodeproj/        # generated (tools/gen_pbxproj.py)
├── App/                               # iOS app target sources
│   ├── JailbreakCheckerApp.swift      # entry point
│   ├── ContentView.swift              # main screen (reference design)
│   ├── AppTheme.swift                 # design tokens ported from the HTML
│   ├── Engine/ScanEngine.swift        # orchestration + app state
│   ├── Engine/AppModel.swift          # UI-framework-free shared display types
│   ├── Detection/LiveDeviceEnvironment.swift  # the ONLY platform-API file
│   ├── UI/FogRenderer.swift           # native port of the fog canvas
│   ├── UI/FogBackgroundView.swift     # 30 Hz backdrop, Reduce-Motion aware
│   ├── UI/Components.swift            # top bar, steps, log box, progress, button
│   ├── UI/OptionsSheet.swift          # scan-mode + Experimental toggles (icon rows)
│   ├── UI/EvidenceSheet.swift         # verdict + per-signal findings
│   ├── UIKit/                         # legacy UIKit target (iOS 13+, no SwiftUI)
│   │   ├── UIKitAppMain.swift         # UIApplicationDelegate entry point
│   │   ├── UIKitTheme.swift           # UIColor mirror of AppTheme tokens
│   │   ├── UIKitFogView.swift         # CADisplayLink-driven fog backdrop
│   │   ├── UIKitControls.swift        # top bar (no icon), status row, button
│   │   ├── UIKitScanCard.swift        # hint / steps / log box card
│   │   ├── UIKitProgressView.swift    # progress bar + captions
│   │   ├── UIKitSheets.swift          # medium-height sheet presentation
│   │   ├── UIKitOptionsSheet.swift    # scan-mode + Experimental toggles (icon rows)
│   │   ├── UIKitEvidenceSheet.swift   # verdict + per-signal findings
│   │   └── UIKitRootViewController.swift  # main screen + engine binding
│   └── Assets.xcassets/               # AppIcon + AccentColor
├── Core/                              # detection core (Foundation-only)
│   ├── Evidence.swift                 # tiers, evidence, bands (report §6.2)
│   ├── RiskScorer.swift               # log-odds scorer + independence gate
│   ├── SignalCatalog.swift            # paths, schemes, tripwire targets, priors
│   ├── DeviceEnvironment.swift        # probe-facing OS abstraction
│   ├── DetectionModule.swift          # module contract + outcome types
│   └── Probes/                        # the eleven probe modules (pure logic)
├── Support/Info.plist                 # custom keys (LSApplicationQueriesSchemes)
├── Tests/                             # unit tests (run in Xcode and on Linux)
├── docs/
│   ├── ARCHITECTURE.md                # layers, scoring math, threading
│   └── COMPLIANCE.md                  # per-technique App Store assessment
└── README.md
```

**Key design rule:** everything under `Core/` imports only `Foundation`. All UIKit/MachO/DeviceCheck/dlsym/getfsstat usage is confined to `App/Detection/LiveDeviceEnvironment.swift` behind the `DeviceEnvironment` protocol. That is what makes the detection logic unit-testable and the platform surface auditable in one file.

## 3. Build & run

Requirements: **macOS 13+**, **Xcode 15+** (targets iOS 16.0 for the SwiftUI target, iOS 13.0 for the UIKit target), a free Apple ID for device deployment. The iOS 26 Liquid Glass surfaces (`glassEffect` / `.glassProminent`) additionally require the iOS 26 SDK (Xcode 26+); the calls are gated behind `#if compiler(>=6.2)` + `#available(iOS 26.0, *)`, so older Xcode versions build the translucent fallback automatically instead of failing to compile.

1. Open `JailbreakChecker.xcodeproj` in Xcode.
2. Select a scheme:
   - **JailbreakChecker** — the SwiftUI interface (iOS 16+ devices).
   - **JailbreakCheckerUIKit** — the UIKit interface for devices stuck on iOS 13–15 (e.g. iPhone 7/8 on iOS 15, iPhone 6s on iOS 13/14/15). Same engine, same probes, same verdicts.
3. Set your signing team: *Signing & Capabilities → Team*, and change `PRODUCT_BUNDLE_IDENTIFIER` (`com.vibecoderclone.jailbrek-detector`, or `…-detector.uikit` for the legacy target) to an identifier under a bundle-ID you control (required for App Store/TestFlight distribution).
4. Run on a **physical device** for meaningful results (⌘R). The Simulator runs the UI but hardware-only probes report `unavailable` by design (research §5.8) — the hint card in the app says so.

Unit tests: select the **JailbreakCheckerTests** scheme (or Product ▸ Test, ⌘U). 48 tests cover the scorer's worked examples from the research document, every probe module against a mock environment (including the PF-8 exception-port probe), and the stock-device guarantee.

## 4. Verification status — what was tested where

Be precise about the three states: *implemented*, *compiled*, *verified*.

| Item | Status |
|---|---|
| Core detection logic (`Core/` + probes) | **Implemented, compiled, and verified**: type-checked and unit-tested with Swift 6.0.3 on Linux (`tools/verify-linux/sync-and-test.sh`) — **48/48 tests pass**, including the report's four worked scoring examples, the PF-8 exception-port probe, and the review fixes |
| All 35 Swift files | **Implemented, syntax-verified**: `swiftc -parse` clean on all 32 `App/`+`Core/` files with Swift 6.0.3 on Linux (re-verified after the PF-8 probe and the review fixes); Info.plist XML-validated. Note: Swift Concurrency is only back-deployable to iOS 13+ — devices on iOS 12 or older cannot run any build of this app |
| Fog renderer noise math | **Implemented and verified**: the pure noise core (perm table, hash chain, fbm, fillLayer alpha pipeline) runs on Linux via `tools/fog_math_verify.swift` — all 8 statistical checks pass (re-run after the UIKit port; the fog renderer is shared by both targets) |
| Generated `.xcodeproj` | **Implemented and cross-reference-validated** (129 objects, all IDs resolve, all fileRefs exist, per-target source lists checked); **not built by Xcode in this environment** — no macOS available here |
| SwiftUI UI layer, fog renderer, `LiveDeviceEnvironment` | **Implemented, parse-checked**; needs a real Xcode build. Risk areas are called out in `docs/ARCHITECTURE.md` §7 |
| UIKit UI layer (`App/UIKit/`, legacy target) | **Implemented, parse-checked** (`swiftc -parse` clean); type-checking needs Xcode — build the `JailbreakCheckerUIKit` scheme. API choices are documented in `docs/ARCHITECTURE.md` §7 item 2 |
| On-device behavior (jailbroken + stock devices), App Attest support matrix, scheme-declaration behavior, **PF-8 stock-device exception-port profile** | **Not verified** — requires physical hardware. Follow the checklist below. For PF-8 specifically: Xcode debug sessions register task-level exception handlers and will fire the probe — disconnect the debugger for validation runs |

### Physical-device test checklist (recommended before release)

**Stock device (expect Clean, score 0%):**
- Standard scan → all steps green/gray, verdict "No Jailbreak Detected".
- Deep scan → no new indicators; `tripwire` steps report clean prologues.
- Verify no step shows "indicators" — any hit on a stock device is a false positive to be investigated (check the signal ID in the evidence sheet).

**Jailbroken device (Dopamine / palera1n rootless):**
- Loaded-image audit should fire (Hard) if a tweak injects into the app; `/var/jb` anchor should validate (Strong); scheme hits for Sileo/Zebra count toward the two-hit rule.
- With a hiding tweak active, expect the *remaining* surfaces (tripwires, mount state, environment marker) to corroborate rather than a single boolean flip.

**Simulator:** hardware-only steps report `unavailable` with their reason; the status row still works. This is intentional, not a bug.

## 5. Deviations from the reference design (deliberate)

1. **No "Simulate Detection" toggle.** The reference page's demo toggle fabricates a positive result; a shipped scanner must never be able to fake findings.
2. **No artificial scan pacing.** The HTML animates a fictional 8-step timeline; the app's scan completes as fast as the real probes do (millisecond-scale, research §6.6), with cooperative UI updates between steps.
3. **Fine print inverted, then retired.** "All results are simulated locally" became "All checks run locally on this device — no data leaves it" because the app runs real probes; the footer line was later removed by request and the same facts now live in the idle hero brief and the evidence sheet's device facts.
4. **Evidence sheet added.** Tapping the status row after a scan opens a detail sheet; the reference page had no equivalent, but the app needs somewhere to show tiered findings and applied scoring rules.
5. **Top-bar icon removed.** The reference design (and the original SwiftUI port) placed a magnifying-glass badge left of the "Jailbreak Checker" title; the icon block was removed by request in both interface targets — the top bar is now title + subtitle + options button only.
6. PF-5 (`csops`) and the write-probe/`fork()` checks from the research document are **omitted** (see `docs/COMPLIANCE.md` for the exact reasoning).

## 6. Regenerating the Xcode project

`project.pbxproj` is generated by `tools/gen_pbxproj.py` (auto-discovers sources, deterministic IDs, cross-reference-validated). If you add/remove files and prefer regenerating over editing in Xcode, run: `python3 tools/gen_pbxproj.py`. Editing the project inside Xcode also works — the generated file is a standard format.

## 7. Regenerating the app icon

`tools/gen_icon.py` renders the 1024×1024 icon (dark gradient + magnifier glyph matching the reference page's icon block) into `App/Assets.xcassets/AppIcon.appiconset/`.

## 8. Contributing

Contributions are welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md) for the ground rules, how to add a probe, testing expectations, and the pull request checklist.

## 9. License

Released under the [MIT License](LICENSE).
