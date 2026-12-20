# Contributing to Jailbreak Checker

Thanks for your interest in improving Jailbreak Checker! Contributions are welcome — bug reports, false-positive reports from real devices, new probe ideas, UI fixes, and documentation improvements all help.

## Getting started

1. **Fork** the repository and clone your fork:
   ```
   git clone https://github.com/<your-username>/jailbrek-checker.git
   cd jailbrek-checker
   ```
2. Create a topic branch from `main`:
   ```
   git checkout -b feature/short-description
   ```
3. Make your changes, then build and test (see [Build & run](README.md#3-build--run)).
4. Push your branch and open a **Pull Request** against `main`.

## Ground rules

- **Keep `Core/` Foundation-only.** Detection logic must import nothing but `Foundation`. All platform APIs (UIKit, MachO, DeviceCheck, `dlsym`, `getfsstat`, …) belong in `App/Detection/LiveDeviceEnvironment.swift` behind the `DeviceEnvironment` protocol.
- **No fabricated results.** Never add code paths that fake, simulate, or pace findings. Unreadable or unavailable probes must map to *unknown* (zero score update), never to negative or invented evidence.
- **Keep both UI targets in sync.** User-facing changes should land in the SwiftUI target (`JailbreakChecker`) and the UIKit target (`JailbreakCheckerUIKit`) where applicable. Do not compile SwiftUI code into the UIKit target.
- **Check compliance.** New probes must be assessed against `docs/COMPLIANCE.md` (App Store rules) and documented there.
- **Update docs.** Changes to architecture, scoring, or probe behavior should update `docs/ARCHITECTURE.md` and the relevant tables in the README.

## Adding or changing a detection probe

1. Add the signal (paths, schemes, targets, priors) to `Core/SignalCatalog.swift`.
2. Implement the module under `Core/Probes/` against the `DetectionModule` contract, assign it an evidence tier (Hard / Strong / Weak) and a correlation group.
3. Add any new platform access as a method on `DeviceEnvironment`, implement it in `LiveDeviceEnvironment.swift`, and extend `Tests/MockDeviceEnvironment.swift`.
4. Add tests in `Tests/ProbeTests.swift` (and `RiskScorerTests.swift` if scoring is affected). A stock-device environment must still produce **Clean / 0%**.

## Testing

- **In Xcode:** select the `JailbreakCheckerTests` scheme and press ⌘U.
- **On Linux (Core logic only):** run `tools/verify-linux/sync-and-test.sh` with a Swift toolchain on your `PATH` (or set `SWIFT_TOOLCHAIN`).
- **On a physical device:** run through the checklist in [§4](README.md#4-verification-status--what-was-tested-where) when your change affects probes or UI. Say in your PR which devices and iOS versions you tested on — Simulator results are not enough for probe changes.

If you add or remove source files, regenerate the project with `python3 tools/gen_pbxproj.py` (see [§6](README.md#6-regenerating-the-xcode-project)) and commit the result.

## Pull request checklist

- [ ] Builds for the affected scheme(s) (`JailbreakChecker` and/or `JailbreakCheckerUIKit`)
- [ ] Unit tests added or updated, and all passing
- [ ] No new false positives on a stock device
- [ ] Docs updated (`README.md`, `docs/ARCHITECTURE.md`, `docs/COMPLIANCE.md` as relevant)
- [ ] PR description explains *what* changed and *why*, with device/iOS details for probe changes

CI (`.github/workflows/main.yml`) runs the unit tests and produces an unsigned IPA artifact for every pull request.

## Reporting issues

Open a GitHub issue with the iOS version, device model, which scheme you ran (SwiftUI or UIKit), and whether the device is stock or jailbroken (and which jailbreak/tweaks, if so). For a false positive or false negative, include the signal ID shown in the evidence sheet.

## License

By contributing, you agree that your contributions will be licensed under the project's [MIT License](LICENSE).
