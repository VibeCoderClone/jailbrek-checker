# App Store Compliance Assessment

**Priority order used throughout this project:** correctness → reliability → maintainability → App Store compatibility → detection coverage. When a technique from the research document posed any review risk, it was replaced or omitted rather than shipped. This document records every decision.

> **No guarantee is claimed.** Apple does not pre-approve techniques, and review outcomes depend on reviewer context, app framing, and policy changes. What follows is an engineering assessment of public API usage against the published guidelines as of December 2026, not a promise.

## 1. Verdict

The app uses only documented public APIs; there are no private frameworks, no undocumented selectors, no entitlements, no dynamic code loading, no network calls, and no access to other apps' data. The residual review risks are behavioral, not technical — see §6.

## 2. Per-technique assessment (what shipped)

| Technique | Public API | Guideline fit | Notes |
|---|---|---|---|
| PF-1 filesystem stat probes | `FileManager.fileExists/isDirectory/contentsOfDirectory` | OK | Read-only existence checks on system paths. Does not read other apps' containers or user data. Standard practice in shipping detectors (IOSSecuritySuite-class). |
| PF-1 content validation | `contentsOfDirectory` on `/var/jb`-class paths | OK | On stock devices the paths do not exist; on jailbroken devices a failed listing maps to *unknown*, never evidence. |
| PF-2 loaded-image audit | `import MachO` → `_dyld_image_count` / `_dyld_get_image_name` | OK | Symbols in the public SDK header `<mach-o/dyld.h>`. Inspecting the process's own image list is self-inspection, not sandbox escape. |
| PF-3 scheme probe | `UIApplication.canOpenURL` + `LSApplicationQueriesSchemes` (5 entries, cap 50) | OK | Declared in `Support/Info.plist`; list matches `SignalCatalog.urlSchemes` exactly (asserted by a unit test). `canOpenURL` never launches anything. |
| PF-4 tripwires | `dlsym` + reading own mapped text pages | OK, see note | `dlfcn` is a public surface; reading the process's own code pages needs no entitlement (report §6.4). **Behavioral note:** "scanning memory" language can attract reviewer scrutiny; the app description should say what it does plainly (see §6). |
| PF-6 mount flags | `getfsstat` | OK | BSD public API; read-only enumeration of mount flags. |
| PF-6 env marker | `ProcessInfo.environment` | OK | Own process environment. |
| PF-8 exception-port audit | `task_get_exception_ports(mach_task_self_, …)` | OK, see note | Documented Mach API (`<mach/task.h>`, shipped in the SDK). Read-only inspection of the process's **own** task-level exception ports — no entitlement, no other process touched, nothing is installed or modified. Same self-inspection framing as PF-2/PF-4. **FP classes:** an attached debugger (Xcode/debugserver) and in-process crash-reporting SDKs register task-level handlers; this app ships neither. Simulator is gated. |
| PF-7 App Attest | `DCAppAttestService.isSupported` only | OK | `DeviceCheck` framework, iOS 14+. This build performs **no** key generation or attestation calls (they are pointless without the server component and would burn DeviceCheck quota). |
| Device facts | `sysctlbyname("hw.machine" / "kern.osversion" / "kern.osrelease")` | OK | Classic read-only sysctls. |

**Privacy nutrition:** no user data is collected, no tracking, no network. The report's server-side layers (evidence fusion, DeviceCheck history, signed catalog refresh) are out of scope for an offline scanner and are documented as such.

## 3. Techniques deliberately omitted (and why)

| Technique (report ref) | Why omitted | Compliant alternative shipped |
|---|---|---|
| **PF-5 `csops` code-signing flags** (§6.5) | `<sys/codesign.h>` is not shipped in the iOS SDK; probing requires a hand-declared prototype for an undocumented symbol — a 2.5.1 (private/undocumented API) risk under the project's strict constraint. The report's claim that the header "ships in the iOS SDK" is not something we could verify. | Bundle-integrity *informational* checks (embedded.mobileprovision presence distinguishes dev/TestFlight from App Store distribution) + the PF-2 allowlist, which catches injected code — the main consequence of signature tampering at the app level. |
| **Write probe** ("can we write to `/private`?", report tags it Folklore) | Attempts a write outside the sandbox; near-total false-negative rate on modern jailbreaks; writes-even-if-blocked optics are poor for review. | Rootfs mount-flag check (PF-6), which observes the same rootful/remount state without attempting anything. |
| **`fork()` corroborator** (§2, PF-6) | Spawning a process from an App Store app invites 2.5.2 scrutiny; divergent Simulator semantics made it a FP liability even in the report ("weak corroborator only"). | Omitted entirely; Weak tier means it could never move a verdict alone anyway. |
| **Simulate Detection toggle (HTML reference)** | The app must never fabricate results. | Removed; options sheet ships Deep Scan + Verbose Logs only. |
| **Signed remote catalog refresh (P6)** | Requires a backend + code signature verification of payloads; a scanner that downloads "detection config" from a server is a dynamic-behavior review risk. | Catalog is compiled in (`Core/SignalCatalog.swift`); retuning happens per release. |
| **csops CDHash server check, TrollStore validation-category reads** (§5.4 PF-5) | SPI + theoretical; report itself marks them Theoretical/optional. | Out of scope; documented in the research doc. |

## 4. Info.plist and entitlements

- **Entitlements:** none. The app needs no special entitlement file; App Attest's App-ID capability is *not enabled* for this build (see §6.3 in the research doc for what a production deployment would require).
- **Usage descriptions:** none needed — no camera, microphone, location, contacts, photos, or other protected resources are touched.
- **`ITSAppUsesNonExemptEncryption` = false** — the app uses only Apple-standard encryption (it performs no networking at all in this build).
- **`LSApplicationQueriesSchemes`** — exactly the five schemes queried (`cydia`, `sileo`, `zbra`, `filza`, `undecimus`). Declaring only what is queried is Apple's stated requirement for the key.

## 5. Simulator / deployment envelope

- **SwiftUI target:** deployment target iOS 16.0; SwiftUI APIs used are all iOS 16.0-vintage or earlier, plus the iOS 26 Liquid Glass modifiers (`glassEffect` / `.glassProminent`) behind a double gate — `#if compiler(>=6.2)` (build-time: the symbol only exists in the iOS 26 SDK) and `#available(iOS 26.0, *)` (run-time) — with a translucent iOS 16 fallback, so older Xcode builds stay compilable and the shipped behavior is unchanged below iOS 26 (see ARCHITECTURE §7 for the risk list).
- **UIKit target:** deployment target iOS 13.0 — the Swift Concurrency back-deployment floor — with the same detection core. The one iOS-14-only surface it touches (`DCAppAttestService`) is read behind an `@available(iOS 14.0, *)` gate and reports "unknown" below iOS 14.
- Hardware-only probes (filesystem anchors, loaded images, tripwires, exception ports, mount flags) are gated off on the Simulator at the report's instruction (§5.8); the app says so in its hint card rather than pretending to scan.

## 6. Remaining risks and limitations (be honest in your listing)

1. **Behavioral scrutiny of "jailbreak detection" itself.** Guideline 2.1/2.3 concerns are about *app completeness and metadata*, not detection logic; a utility whose only function is a device-state check has shipped many times (category precedents exist), but the listing should describe it accurately ("security self-check") and avoid promising security outcomes.
2. **Tripwire pattern FP on unusual iOS builds.** The prologue patch-class check is calibrated for stock arm64 prologues; a future OS with unusual entry encodings could false-positive a Hard signal. Mitigations shipped: the check is Hard-tier but the independence gate caps a single group at 0.80 (Elevated), and the target list is catalog-trimmable. Validate on current hardware/iOS versions before release (README checklist).
3. **canOpenURL single-hit weakness.** One declared scheme can collide with a legitimate app; the two-hit rule downgrades that evidence to Weak — a deliberate FP control, not an omission.
4. **No server-side backstop.** Without PF-7 attestation and evidence fusion, a fully instrumented client (Frida-class) can fake every client-side signal — the research doc is explicit that no client-only defense exists for that adversary (§5.6). This app is a *diagnostic utility*, not an anti-tamper product.
5. **The generated Xcode project has not been built.** This environment has no macOS. The project file is cross-reference-validated and uses a conservative, long-stable format (objectVersion 56), and the Core compiles with Swift 6.0.3 — but the first Xcode build may surface small API drift in the UI layer. Budget an afternoon for first-build fixes before TestFlight.
6. **App Attest capability not enabled.** Enabling DeviceCheck/App Attest in the developer portal is a distribution step, not a code change; the informational check degrades gracefully either way.
7. **PF-8 exception-port profile is hardware-unvalidated.** The probe assumes a stock App Store process registers no task-level Mach exception handlers. An attached debugger and in-process crash-reporting SDKs (KSCrash-class) DO register handlers and will fire the probe — this app ships neither, but until a hardware validation pass runs, the signal ships at Strong tier (0.60, single-group gate caps it at Suspect) rather than Hard. Recalibrate via `SignalCatalog.priorOverrides` after the README's stock-device checklist pass.

## 7. What the review checklist looks like for this app

- [ ] Bundle ID + team set; capability list empty (no push, no DeviceCheck unless §6.3 flow is enabled).
- [ ] Privacy manifest (`PrivacyInfo.xcprivacy`): with no data collection and no required-reason APIs beyond Apple-default usage, a minimal manifest declaring "no tracking, no linked SDK data use" is appropriate for 2026 policy.
- [ ] App Review notes: state plainly that the app performs read-only local checks of the device's own state, names the frameworks used (UIKit, MachO, DeviceCheck for a capability read), and performs no networking.
- [ ] Test on a stock device: zero indicators expected (unit-tested against the mock stock profile; confirm on hardware).
- [ ] Stock device, PF-8: "Exception-port audit" step reports *none registered at task level*. If it fires, check for an attached debugger or a crash-reporting SDK before treating it as a real finding.
