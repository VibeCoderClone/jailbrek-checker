//
//  ProbeTests.swift
//  JailbreakCheckerTests
//
//  Probe-logic tests against MockDeviceEnvironment. The centerpiece is
//  the stock-device guarantee: a fully "stock" mock environment must
//  produce zero evidence from every module, which is what keeps stock
//  devices out of the Suspect/Elevated/Hostile bands.
//

import XCTest
#if canImport(CredenceCore)
@testable import CredenceCore
#else
@testable import JailbreakChecker
#endif

final class ProbeTests: XCTestCase {

    // MARK: PF-1 filesystem overlay

    func testOverlayAnchorsAbsentOnStockDevice() async {
        let env = Fixtures.stockDevice()
        let outcome = await OverlayAnchorsModule().run(env: env,
                                                       options: ScanOptions(),
                                                       session: ScanSession())
        XCTAssertEqual(outcome.result, .clean)
        XCTAssertTrue(outcome.evidence.isEmpty)
    }

    func testValidatedRootlessAnchorIsStrongEvidence() async {
        let env = Fixtures.rootlessJailbroken()
        let outcome = await OverlayAnchorsModule().run(env: env,
                                                       options: ScanOptions(),
                                                       session: ScanSession())
        XCTAssertEqual(outcome.result, .indicators)
        XCTAssertTrue(outcome.evidence.contains {
            $0.signalID == "fs.overlay.root" && $0.tier == .strong
        })
    }

    func testEmptyDecoyAnchorIsDowngraded() async {
        let env = Fixtures.stockDevice()
        // The documented decoy pattern: an empty /var/jb (§6.3).
        env.directories = ["/var/jb"]
        env.contents["/var/jb"] = []
        let outcome = await OverlayAnchorsModule().run(env: env,
                                                       options: ScanOptions(),
                                                       session: ScanSession())
        XCTAssertEqual(outcome.result, .indicators)
        XCTAssertTrue(outcome.evidence.contains {
            $0.signalID == "fs.overlay.decoy_suspect"
            && $0.tier == .low
            && $0.observation == .anomaly
        })
    }

    func testEmptyTweakInjectAnchorIsDowngraded() async {
        // A hiding tool can plant the bare TweakInject directory name;
        // an empty anchor must NOT be promoted to Strong (§6.3 decoy).
        let env = Fixtures.stockDevice()
        env.directories = ["/var/jb/Library/TweakInject"]
        env.contents["/var/jb/Library/TweakInject"] = []
        let outcome = await OverlayAnchorsModule().run(env: env,
                                                       options: ScanOptions(),
                                                       session: ScanSession())
        XCTAssertTrue(outcome.evidence.contains {
            $0.signalID == "fs.overlay.decoy_suspect" && $0.tier == .low
        })
        XCTAssertFalse(outcome.evidence.contains { $0.tier == .strong })
    }

    func testNonEmptyTweakInjectAnchorIsStrongEvidence() async {
        let env = Fixtures.stockDevice()
        env.directories = ["/var/jb/Library/TweakInject"]
        env.contents["/var/jb/Library/TweakInject"] = ["libellekit.dylib"]
        let outcome = await OverlayAnchorsModule().run(env: env,
                                                       options: ScanOptions(),
                                                       session: ScanSession())
        XCTAssertEqual(outcome.result, .indicators)
        XCTAssertTrue(outcome.evidence.contains {
            $0.signalID == "fs.overlay.root" && $0.tier == .strong
        })
    }

    func testUnreadableAnchorMapsToUnknown() async {
        let env = Fixtures.stockDevice()
        env.directories = ["/var/jb"]
        env.unreadableDirectories = ["/var/jb"]  // §6.6: unknown, not evidence
        let outcome = await OverlayAnchorsModule().run(env: env,
                                                       options: ScanOptions(),
                                                       session: ScanSession())
        XCTAssertTrue(outcome.evidence.isEmpty)
        XCTAssertEqual(outcome.result, .inconclusive)
    }

    func testLegacyArtifactFiresWeakEvidence() async {
        let env = Fixtures.stockDevice()
        env.files = ["/Applications/Cydia.app"]
        let outcome = await LegacyArtifactsModule().run(env: env,
                                                        options: ScanOptions(),
                                                        session: ScanSession())
        XCTAssertEqual(outcome.result, .indicators)
        XCTAssertTrue(outcome.evidence.contains {
            $0.signalID == "fs.overlay.legacy" && $0.tier == .low
        })
    }

    func testDanglingSymlinkIsAnomaly() async {
        let env = Fixtures.stockDevice()
        env.symlinks = ["/var/jb"]   // target gone, link remains
        let outcome = await ExtendedOverlayModule().run(env: env,
                                                        options: ScanOptions(),
                                                        session: ScanSession())
        XCTAssertEqual(outcome.result, .indicators)
        XCTAssertTrue(outcome.evidence.contains {
            $0.signalID == "fs.overlay.dangling_symlink" && $0.observation == .anomaly
        })
    }

    // MARK: PF-2 loaded images

    func testForeignImageIsHardEvidence() async {
        let env = Fixtures.rootlessJailbroken()
        let outcome = await LoadedImageModule().run(env: env,
                                                    options: ScanOptions(),
                                                    session: ScanSession())
        XCTAssertEqual(outcome.result, .indicators)
        XCTAssertTrue(outcome.evidence.contains {
            $0.signalID == "dyld.foreign_image" && $0.tier == .hard
        })
    }

    func testAllowlistedImagesAreClean() async {
        let env = Fixtures.stockDevice()
        let app = env.appBundlePath
        env.images = [
            app + "/App",
            app + "/Frameworks/Something.framework/Something",
            "/System/Library/Frameworks/UIKit.framework/UIKit",
            "/usr/lib/system/libsystem_c.dylib",
        ]
        let outcome = await LoadedImageModule().run(env: env,
                                                    options: ScanOptions(),
                                                    session: ScanSession())
        XCTAssertEqual(outcome.result, .clean)
        XCTAssertTrue(outcome.evidence.isEmpty)
    }

    func testLoadedImageProbeGatedOnSimulator() async {
        let env = Fixtures.rootlessJailbroken()
        env.isSimulator = true
        let outcome = await LoadedImageModule().run(env: env,
                                                    options: ScanOptions(),
                                                    session: ScanSession())
        XCTAssertEqual(outcome.result, .unavailable)
        XCTAssertTrue(outcome.evidence.isEmpty)
    }

    // MARK: PF-3 schemes (two-hit rule)

    func testTwoSchemeHitsIsStrong() async {
        let env = Fixtures.rootlessJailbroken()
        let outcome = await SchemeHandlerModule().run(env: env,
                                                      options: ScanOptions(),
                                                      session: ScanSession())
        XCTAssertEqual(outcome.result, .indicators)
        XCTAssertEqual(outcome.evidence.first?.tier, .strong)
    }

    func testSingleSchemeHitIsWeak() async {
        let env = Fixtures.stockDevice()
        env.openableSchemes = ["cydia"]  // one hit → collision caveat
        let outcome = await SchemeHandlerModule().run(env: env,
                                                      options: ScanOptions(),
                                                      session: ScanSession())
        XCTAssertEqual(outcome.evidence.first?.tier, .low)
        XCTAssertTrue(outcome.evidence.first?.detail.contains("collision caveat") ?? false)
    }

    func testSchemeCatalogMatchesInfoPlistDeclarations() {
        // Every queried scheme must be declared in LSApplicationQueriesSchemes.
        let declared = ["cydia", "sileo", "zbra", "filza", "undecimus"]
        XCTAssertEqual(SignalCatalog.urlSchemes, declared)
        XCTAssertLessThanOrEqual(SignalCatalog.urlSchemes.count, 50)
    }

    // MARK: PF-4 tripwires

    func testPatchClassPrologueIsHardEvidence() async {
        let env = Fixtures.stockDevice()
        env.symbols = ["stat", "objc_msgSend"]
        // B-class first word = branch patch (§6.4 pattern table).
        env.prologues["stat"] = [0x1400_0011, 0xD503237F, 0, 0]
        env.prologues["objc_msgSend"] = [0xD503237F, 0, 0, 0]
        let session = ScanSession()
        let outcome = await TripwireModule(forceArchSupported: true).run(env: env,
                                                 options: ScanOptions(),
                                                 session: session)
        XCTAssertEqual(outcome.result, .indicators)
        XCTAssertTrue(outcome.evidence.contains {
            $0.signalID == "tripwire.inline_hook" && $0.tier == .hard
        })
    }

    func testPatchBeyondFirstWordIsNotStaticallyFlagged() async {
        // A stock-looking entry word with a patched later word must NOT
        // produce static evidence: legit function bodies contain branch
        // encodings (field report 2025-12 — stock `unlink` carries a
        // real `bl` at word[3], which used to fire a hard hit on clean
        // devices). Later-word patches are covered dynamically by the
        // re-verification diff (see testPrologueDriftDetectedByRecheck).
        // Every catalog target must resolve AND read, otherwise the
        // module maps the sweep to .inconclusive instead of .clean.
        let env = Fixtures.stockDevice()
        env.symbols = Set(SignalCatalog.tripwireTargets)
        for target in SignalCatalog.tripwireTargets {
            env.prologues[target] = [0xD503_237F, 0, 0, 0]
        }
        // A hook preserves the stock pacibsp entry on `stat` and patches
        // word[1]: entry-only classification must keep this clean.
        env.prologues["stat"] = [0xD503_237F, 0x9400_0042, 0, 0]
        // Regression at module level (2025-12 field report): stock
        // `unlink` reads [pacibsp, …, …, bl] — the real `bl` inside the
        // body must not fire static evidence either.
        env.prologues["unlink"] = [0xD503_237F, 0xA942_5FFD, 0xB940_0C1F, 0x9400_0042]
        let outcome = await TripwireModule(forceArchSupported: true).run(env: env,
                                                 options: ScanOptions(),
                                                 session: ScanSession())
        XCTAssertEqual(outcome.result, .clean)
        XCTAssertTrue(outcome.evidence.isEmpty)
    }

    func testStockPrologueIsClean() async {
        let env = Fixtures.stockDevice()
        env.symbols = Set(SignalCatalog.tripwireTargets)
        // pacibsp-style prologues: not in any patch class.
        for target in SignalCatalog.tripwireTargets {
            env.prologues[target] = [0xD503_237F, 0xA9425FFD, 0, 0]
        }
        let outcome = await TripwireModule(forceArchSupported: true).run(env: env,
                                                 options: ScanOptions(),
                                                 session: ScanSession())
        XCTAssertEqual(outcome.result, .clean)
        XCTAssertTrue(outcome.evidence.isEmpty)
    }

    func testPrologueDriftDetectedByRecheck() async {
        let env = Fixtures.stockDevice()
        env.symbols = Set(SignalCatalog.tripwireTargets)
        for target in SignalCatalog.tripwireTargets {
            env.prologues[target] = [0xD503_237F, 0, 0, 0]
        }
        let session = ScanSession()
        _ = await TripwireModule(forceArchSupported: true).run(env: env,
                                       options: ScanOptions(),
                                       session: session)
        // A hook lands mid-scan on one target — patching a LATER word
        // while keeping the stock entry instruction. The recheck diff
        // covers all four words, so this must still be flagged.
        env.prologues["stat"] = [0xD503_237F, 0, 0x9400_0042, 0]
        let outcome = await TripwireRecheckModule(forceArchSupported: true).run(env: env,
                                                        options: ScanOptions(),
                                                        session: session)
        XCTAssertEqual(outcome.result, .indicators)
        XCTAssertTrue(outcome.evidence.contains {
            $0.signalID == "tripwire.post_launch_patch"
        })
    }

    func testRecheckWithoutBaselineClassifiesCurrentPrologue() async {
        // The base sweep never ran into this session (no snapshots), but
        // the recheck CAN read the prologue and it is patched: the
        // re-read must produce inline_hook evidence instead of silently
        // passing because "there is nothing to diff against".
        let env = Fixtures.stockDevice()
        env.symbols = ["stat"]
        env.prologues["stat"] = [0x1400_0011, 0, 0, 0]
        let session = ScanSession()  // empty: no snapshots stored
        let outcome = await TripwireRecheckModule(forceArchSupported: true).run(env: env,
                                                        options: ScanOptions(),
                                                        session: session)
        XCTAssertEqual(outcome.result, .indicators)
        XCTAssertTrue(outcome.evidence.contains {
            $0.signalID == "tripwire.inline_hook" && $0.detail.contains("no baseline")
        })
    }

    func testTripwireClassificationTable() {
        // Direct table coverage, architecture-independent.
        XCTAssertNil(TripwireLogic.anomalyLabel(forWords: [0xD503_237F]))
        XCTAssertEqual(TripwireLogic.anomalyLabel(forWords: [0x1400_0000])?.label, "B")
        XCTAssertEqual(TripwireLogic.anomalyLabel(forWords: [0x9400_0000])?.label, "BL")
        XCTAssertEqual(TripwireLogic.anomalyLabel(forWords: [0xD61F_0020])?.label, "BR")
        XCTAssertEqual(TripwireLogic.anomalyLabel(forWords: [0xD63F_0020])?.label, "BLR")
        XCTAssertEqual(TripwireLogic.anomalyLabel(forWords: [0xD420_0000])?.label, "BRK")
        // Beyond the entry word: a stock entry word with a patched
        // later word is NOT flagged — stock bodies legitimately contain
        // branch encodings (internal calls, error tails, traps).
        XCTAssertNil(TripwireLogic.anomalyLabel(forWords: [0xD503_237F, 0x9400_0042]))
        // Regression (2025-12 field report): clean-device `unlink` reads
        // [pacibsp, …, …, bl] — a real `bl` inside the body at word[3]
        // used to be logged as "BL-class encoding" on non-jailbroken
        // hardware. Entry-only classification keeps it clean.
        XCTAssertNil(TripwireLogic.anomalyLabel(forWords: [0xD503_237F, 0xA942_5FFD, 0xB940_0C1F, 0x9400_0042]))
    }

    // MARK: PF-6 environment & mount

    func testJBRootPathMarkerIsWeakEvidence() async {
        let env = Fixtures.rootlessJailbroken()
        let outcome = await EnvironmentProbeModule().run(env: env,
                                                         options: ScanOptions(),
                                                         session: ScanSession())
        XCTAssertEqual(outcome.result, .indicators)
        XCTAssertTrue(outcome.evidence.contains {
            $0.signalID == "env.jb_root_path" && $0.tier == .low
        })
    }

    func testMountIntegrityWritableRootIsAnomaly() async {
        let env = Fixtures.stockDevice()
        env.rootWritable = true
        let outcome = await MountIntegrityModule().run(env: env,
                                                       options: ScanOptions(),
                                                       session: ScanSession())
        XCTAssertEqual(outcome.result, .indicators)
        XCTAssertTrue(outcome.evidence.contains {
            $0.signalID == "env.rootfs_writable" && $0.observation == .anomaly
        })
    }

    func testMountIntegrityReadOnlyRootIsClean() async {
        let env = Fixtures.stockDevice()
        env.rootWritable = false
        let outcome = await MountIntegrityModule().run(env: env,
                                                       options: ScanOptions(),
                                                       session: ScanSession())
        XCTAssertEqual(outcome.result, .clean)
    }

    func testMountIntegrityNilMapsToInconclusive() async {
        let env = Fixtures.stockDevice()
        env.rootWritable = nil  // §6.6: unknown, never negative evidence
        let outcome = await MountIntegrityModule().run(env: env,
                                                       options: ScanOptions(),
                                                       session: ScanSession())
        XCTAssertEqual(outcome.result, .inconclusive)
        XCTAssertTrue(outcome.evidence.isEmpty)
    }

    // MARK: PF-7 informational step

    func testAppIntegrityNeverProducesEvidence() async {
        let env = Fixtures.rootlessJailbroken()
        env.embeddedProfile = true
        env.attestSupported = true
        let outcome = await AppIntegrityModule().run(env: env,
                                                     options: ScanOptions(),
                                                     session: ScanSession())
        XCTAssertEqual(outcome.result, .clean)
        XCTAssertTrue(outcome.evidence.isEmpty,
                      "informational step must never produce scored evidence")
    }

    func testAppIntegrityUnreadableBundleMapsToInconclusive() async {
        // §6.6: a bundle path that fails to stat is "unknown", never
        // evidence — the step reports inconclusive, not clean.
        let env = Fixtures.stockDevice()
        env.directories = []            // bundle path no longer stats
        let outcome = await AppIntegrityModule().run(env: env,
                                                     options: ScanOptions(),
                                                     session: ScanSession())
        XCTAssertEqual(outcome.result, .inconclusive)
        XCTAssertTrue(outcome.evidence.isEmpty)
    }

    // MARK: PF-8 exception ports (app-original)

    func testExceptionPortsAbsentOnStockDevice() async {
        // Required stock-device guarantee: no task-level handler → no
        // evidence, clean step.
        let env = Fixtures.stockDevice()
        let outcome = await ExceptionPortModule().run(env: env,
                                                      options: ScanOptions(),
                                                      session: ScanSession())
        XCTAssertEqual(outcome.result, .clean)
        XCTAssertTrue(outcome.evidence.isEmpty)
    }

    func testExceptionHandlerRegisteredIsStrongEvidence() async {
        // ElleKit-class profile: BAD_ACCESS + BREAKPOINT handlers.
        let env = Fixtures.stockDevice()
        env.exceptionPortMasks = [ExceptionPortLogic.badAccessMask | ExceptionPortLogic.breakpointMask]
        let outcome = await ExceptionPortModule().run(env: env,
                                                      options: ScanOptions(),
                                                      session: ScanSession())
        XCTAssertEqual(outcome.result, .indicators)
        XCTAssertEqual(outcome.evidence.count, 1)
        let item = outcome.evidence.first
        XCTAssertEqual(item?.signalID, "mach.exception_handler")
        XCTAssertEqual(item?.correlationGroup, "exception_ports")
        XCTAssertEqual(item?.tier, .strong)
        XCTAssertTrue(item?.detail.contains("EXC_BAD_ACCESS") ?? false)
        XCTAssertTrue(item?.detail.contains("EXC_BREAKPOINT") ?? false)
    }

    func testExceptionPortsUnreadableMapsToUnknown() async {
        // §6.6: a failed Mach call maps to unknown (inconclusive),
        // never to negative evidence.
        let env = Fixtures.stockDevice()
        env.exceptionPortMasks = nil
        let outcome = await ExceptionPortModule().run(env: env,
                                                      options: ScanOptions(),
                                                      session: ScanSession())
        XCTAssertEqual(outcome.result, .inconclusive)
        XCTAssertTrue(outcome.evidence.isEmpty)
    }

    func testExceptionPortsGatedOnSimulator() async {
        let env = Fixtures.stockDevice()
        env.isSimulator = true
        env.exceptionPortMasks = [ExceptionPortLogic.breakpointMask]
        let outcome = await ExceptionPortModule().run(env: env,
                                                      options: ScanOptions(),
                                                      session: ScanSession())
        XCTAssertEqual(outcome.result, .unavailable)
        XCTAssertTrue(outcome.evidence.isEmpty)
    }

    func testExceptionPortClassificationTable() {
        XCTAssertEqual(ExceptionPortLogic.classify(registeredMasks: nil), .unknown)
        XCTAssertEqual(ExceptionPortLogic.classify(registeredMasks: []), .absent)
        XCTAssertEqual(ExceptionPortLogic.classify(registeredMasks: [0x42]),
                       .handler(mask: 0x42))
        // Named bits + hex fallback for unnamed ones.
        XCTAssertTrue(ExceptionPortLogic.maskDescription(ExceptionPortLogic.badAccessMask)
                      .contains("EXC_BAD_ACCESS"))
        XCTAssertTrue(ExceptionPortLogic.maskDescription(0x8000_0000).contains("0x"))
        // Query mask covers every defined type 1..13.
        XCTAssertEqual(ExceptionPortLogic.queriedMask, 0x3FFE)
        XCTAssertEqual(ExceptionPortLogic.excTypesCount, 14)
    }

    // MARK: Integration — the stock-device guarantee

    /// A fully stock mock device must yield zero evidence across every
    /// module, which makes the final verdict Clean with score 0.
    func testStockDeviceProducesZeroEvidence() async {
        let env = Fixtures.stockDevice()
        let session = ScanSession()
        let modules: [any DetectionModule] = [
            EnvironmentProbeModule(),
            LegacyArtifactsModule(),
            OverlayAnchorsModule(),
            MountIntegrityModule(),
            SchemeHandlerModule(),
            LoadedImageModule(),
            ExceptionPortModule(),
            AppIntegrityModule(),
        ]
        var allEvidence: [Evidence] = []
        for module in modules {
            let outcome = await module.run(env: env,
                                           options: ScanOptions(),
                                           session: session)
            allEvidence.append(contentsOf: outcome.evidence)
        }
        XCTAssertTrue(allEvidence.isEmpty,
                      "stock device must not produce evidence; got \(allEvidence.map { $0.signalID })")
        let verdict = RiskScorer.score(allEvidence)
        XCTAssertEqual(verdict.band, .clean)
        XCTAssertEqual(verdict.score, 0.0, accuracy: 1e-12)
    }

    /// End-to-end: a rootless jailbreak fixture produces evidence from
    /// ≥2 independent groups → Hostile, with Hard-tier loaded-image
    /// evidence present.
    func testRootlessFixtureReachesHostile() async {
        let env = Fixtures.rootlessJailbroken()
        let session = ScanSession()
        let modules: [any DetectionModule] = [
            EnvironmentProbeModule(),
            OverlayAnchorsModule(),
            SchemeHandlerModule(),
            LoadedImageModule(),
        ]
        var allEvidence: [Evidence] = []
        for module in modules {
            let outcome = await module.run(env: env,
                                           options: ScanOptions(),
                                           session: session)
            allEvidence.append(contentsOf: outcome.evidence)
        }
        XCTAssertTrue(allEvidence.contains { $0.tier == .hard })
        let verdict = RiskScorer.score(allEvidence)
        XCTAssertGreaterThanOrEqual(verdict.score, 0.80, "fixture score: \(verdict.score)")
        XCTAssertEqual(verdict.band, .hostile)
    }
}
