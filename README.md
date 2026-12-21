# Jailbreak Checker

An iOS app, written in Swift, that looks for signs of a jailbreak on the device it runs on. It runs read-only checks locally, with no network calls, and combines the findings into a risk score.

A clean result does **not** prove a device is not jailbroken. Hiding tools can defeat checks that run inside an app.

## Targets

| Target | UI | Minimum iOS | In the released IPA |
|---|---|---|---|
| `JailbreakChecker` | SwiftUI | 16.0 | Yes |
| `JailbreakCheckerUIKit` | UIKit | 13.0 | Yes — embedded at `Payload/JailbreakChecker.app/EmbeddedUIKit/`; extract and re-sign separately |

Both use the same scan engine and detection code.

## Scan steps

Seven steps run by default:

| Step | What it checks |
|---|---|
| Reading device state | Device details and the `JB_ROOT_PATH` environment marker |
| Package manager artifacts | Known jailbreak file paths (Cydia, Sileo, Zebra, dpkg/apt and others) |
| Scanning /var/jb anchors | Rootless jailbreak directories and their contents |
| Root filesystem integrity | Whether the root filesystem is mounted read-only |
| Scheme handlers | `cydia`, `sileo`, `zbra`, `filza` and `undecimus` URL schemes. One hit is weak evidence, two or more are strong |
| Loaded-image audit | Libraries loaded into the app from unexpected locations |
| App integrity & attestation | Provisioning profile and App Attest support. Informational only, never scored |

Options can add up to four more:

| Option | Adds |
|---|---|
| Deep Scan | Extended filesystem sweep, plus a tripwire re-check if Hook Tripwires is also on |
| Hook Tripwires (experimental) | Looks for patched function prologues |
| Exception-port Audit (experimental) | Looks for registered Mach exception handlers. An attached debugger or a crash reporter can trigger it |

The two experimental options are off by default.

## Results

Evidence is rated Hard, Strong or Weak and combined into a score. A score from fewer than two independent strong groups is capped.

| Band | Score |
|---|---|
| Clean | below 20% |
| Suspect | 20–50% |
| Elevated | 50–80% |
| Hostile | above 80% |

A score exactly on a cap or boundary is resolved by the rules in [RiskScorer.swift](Core/RiskScorer.swift). Tap the status row after a scan to see the findings and the scoring rules applied.

On the Simulator, hardware-only checks are reported as unavailable.

## Install

Download `JailbreakChecker-unsigned.ipa` from [Releases](https://github.com/VibeCoderClone/jailbrek-checker/releases). It is unsigned, so re-sign it with AltStore, Sideloadly or your own certificate before installing.

## Build from source

You need macOS and a recent Xcode.

1. Open `JailbreakChecker.xcodeproj`.
2. Choose the `JailbreakChecker` scheme, or the `JailbreakCheckerUIKit` target for iOS 13–15.
3. Set your signing team and change the bundle identifier to one you control.
4. Run on a physical device for a meaningful scan.

Liquid Glass styling in the SwiftUI app needs the iOS 26 SDK and iOS 26. Otherwise a translucent fallback is used.

## Tests

Run the `JailbreakCheckerTests` scheme (⌘U). The tests cover scoring and probe logic against a mock device. They do not show how accurate detection is on real hardware.

`tools/verify-linux/sync-and-test.sh` runs them with a Swift toolchain on Linux.

## Releases

The [build workflow](.github/workflows/main.yml) runs the tests, builds the SwiftUI app, builds the UIKit target for device (Release) and embeds it into the IPA. A successful push to `main` or `master` publishes a release as `v0.1.<run number>`. Pushing a tag such as `v1.2.3` releases that version. The app version matches the release.

## Project layout

| Path | Contents |
|---|---|
| `App/` | App code: `Engine/` (scan engine), `UI/` (SwiftUI), `UIKit/`, `Detection/` (live device access) |
| `Core/` | Detection probes and scoring, Foundation only |
| `Tests/` | Unit tests |
| `tools/` | Project and icon generators, Linux test script |
| `docs/` | [Architecture](docs/ARCHITECTURE.md) and [App Store compliance notes](docs/COMPLIANCE.md) |

`tools/gen_pbxproj.py` regenerates the Xcode project. `tools/gen_icon_svg.py` renders the app icon from `tools/icon.svg`.

## Contributing and license

See [CONTRIBUTING.md](CONTRIBUTING.md). Released under the [MIT License](LICENSE).
