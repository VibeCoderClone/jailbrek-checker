//
//  RiskScorerTests.swift
//  JailbreakCheckerTests
//
//  Scoring tests. The first four mirror the worked examples in the
//  research document §6.2 ("Sanity check of the arithmetic"); the rest
//  cover the documented resolutions for the cases the reference
//  snippet leaves implicit (empty evidence, correlation floor, the
//  Elevated/Hostile boundary, and determinism).
//

import XCTest
#if canImport(CredenceCore)
@testable import CredenceCore
#else
@testable import JailbreakChecker
#endif

final class RiskScorerTests: XCTestCase {

    private func evidence(group: String, tier: EvidenceTier,
                          signal: String = "test.signal") -> Evidence {
        Evidence(signalID: signal,
                 correlationGroup: group,
                 tier: tier,
                 detail: "unit test")
    }

    // §6.2 worked example: one Strong alone → capped at 0.50 (Suspect).
    func testOneStrongAloneIsCappedToSuspect() {
        let v = RiskScorer.score([evidence(group: "file_api", tier: .strong)])
        XCTAssertEqual(v.score, 0.50, accuracy: 1e-9)
        XCTAssertEqual(v.band, .suspect)
        XCTAssertEqual(v.independentGroups, 1)
    }

    // §6.2 worked example: one Hard alone → capped at 0.80 (Elevated).
    func testOneHardAloneIsCappedToElevated() {
        let v = RiskScorer.score([evidence(group: "dyld_inventory", tier: .hard)])
        XCTAssertEqual(v.score, 0.80, accuracy: 1e-9)
        XCTAssertEqual(v.band, .elevated)
        XCTAssertTrue(v.appliedRules.contains { $0.contains("capped at 0.80") })
    }

    // §6.2 worked example: two Strong groups → Elevated (no cap).
    // True arithmetic: sigmoid(2 × logit(0.60)) ≈ 0.693 — the report's
    // prose says "≈ 0.60", which is a rounding slip; the band (Elevated)
    // is what matters and is reproduced exactly.
    func testTwoStrongGroupsElevated() {
        let v = RiskScorer.score([
            evidence(group: "file_api", tier: .strong),
            evidence(group: "url_scheme", tier: .strong),
        ])
        XCTAssertEqual(v.score, RiskScorer.sigmoid(2 * RiskScorer.logit(0.60)),
                       accuracy: 1e-9)
        XCTAssertGreaterThan(v.score, 0.50)
        XCTAssertLessThan(v.score, 0.80)
        XCTAssertEqual(v.band, .elevated)
        XCTAssertEqual(v.independentGroups, 2)
    }

    // §6.2 worked example: Hard + Strong → 0.93 (Hostile).
    func testHardPlusStrongIsHostile() {
        let v = RiskScorer.score([
            evidence(group: "dyld_inventory", tier: .hard),
            evidence(group: "url_scheme", tier: .strong),
        ])
        XCTAssertEqual(v.score, RiskScorer.sigmoid(RiskScorer.logit(0.90) + RiskScorer.logit(0.60)),
                       accuracy: 1e-9)
        XCTAssertEqual(v.band, .hostile)
        XCTAssertGreaterThanOrEqual(v.independentGroups, 2)
    }

    // Documented resolution (a): zero evidence → Clean.
    func testEmptyEvidenceIsClean() {
        let v = RiskScorer.score([])
        XCTAssertEqual(v.score, 0.0, accuracy: 1e-12)
        XCTAssertEqual(v.band, .clean)
    }

    // Weak evidence: a single Weak group is never verdict-bearing alone
    // (§5.2) — Clean at 0.15 — but independent Weak groups accumulate
    // as a union probability capped at the Suspect boundary (RiskScorer
    // documented resolution b). A Weak-only scan can never exceed Suspect.
    func testSingleWeakStaysClean() {
        let single = RiskScorer.score([evidence(group: "env_context", tier: .low)])
        XCTAssertEqual(single.band, .clean)
        XCTAssertEqual(single.score, 0.15, accuracy: 1e-9)
    }

    func testWeakUnionAccumulatesWithinSuspect() {
        let several = RiskScorer.score([
            evidence(group: "env_context", tier: .low),
            evidence(group: "file_api", tier: .low, signal: "fs.overlay.legacy"),
            evidence(group: "tripwire", tier: .low, signal: "tripwire.noise"),
        ])
        let expected = 1.0 - (1 - 0.15) * (1 - 0.15) * (1 - 0.15)
        XCTAssertEqual(several.score, expected, accuracy: 1e-9)
        XCTAssertEqual(several.band, .suspect)
    }

    func testWeakUnionCappedAtSuspectBoundary() {
        var items: [Evidence] = []
        let groups = ["env_context", "file_api", "tripwire",
                      "url_scheme", "exception_ports", "dyld_inventory"]
        for (index, group) in groups.enumerated() {
            items.append(evidence(group: group, tier: .low,
                                  signal: "weak.signal.\(index)"))
        }
        let v = RiskScorer.score(items)
        XCTAssertEqual(v.score, RiskScorer.suspectCap, accuracy: 1e-9)
        XCTAssertEqual(v.band, .suspect)
    }

    // Documented resolution (b): adding Weak corroboration must not
    // reduce the score (PF-6 "zero negative power"), enforced by the
    // correlation floor.
    func testWeakCorroborationNeverReducesScore() {
        let twoStrong = RiskScorer.score([
            evidence(group: "file_api", tier: .strong),
            evidence(group: "url_scheme", tier: .strong),
        ]).score
        let twoStrongPlusWeak = RiskScorer.score([
            evidence(group: "file_api", tier: .strong),
            evidence(group: "url_scheme", tier: .strong),
            evidence(group: "env_context", tier: .low, signal: "env.jb_root_path"),
        ]).score
        XCTAssertGreaterThanOrEqual(twoStrongPlusWeak, twoStrong,
                                    "correlation floor failed: weak evidence reduced the score")
    }

    // Group aggregation: redundant hits inside one group count once
    // (max-per-group) and do not satisfy the independence gate.
    func testSameGroupHitsDoNotCreateIndependence() {
        let v = RiskScorer.score([
            evidence(group: "file_api", tier: .hard, signal: "fs.overlay.root"),
            evidence(group: "file_api", tier: .hard, signal: "fs.overlay.root2"),
        ])
        XCTAssertEqual(v.independentGroups, 1)
        XCTAssertEqual(v.score, 0.80, accuracy: 1e-9) // single-group cap
        XCTAssertEqual(v.band, .elevated)             // Hostile requires ≥2 groups
    }

    // The Elevated/Hostile boundary: exactly 0.80 with one group is
    // Elevated (report band table says Hostile > 0.80 AND §5.2 requires
    // two independent groups).
    func testExactlyHardCapIsElevated() {
        let v = RiskScorer.score([evidence(group: "tripwire", tier: .hard)])
        XCTAssertEqual(v.band, .elevated)
        XCTAssertEqual(v.score, RiskScorer.hardCap, accuracy: 1e-12)
    }

    // Catalog prior override: the decoy-suspect signal uses its
    // catalog prior, not the tier default.
    func testCatalogPriorOverrideApplied() {
        XCTAssertEqual(SignalCatalog.prior(for: "fs.overlay.decoy_suspect", tier: .low),
                       0.10, accuracy: 1e-12)
        XCTAssertEqual(SignalCatalog.prior(for: "fs.overlay.root", tier: .strong),
                       EvidenceTier.strong.defaultPrior, accuracy: 1e-12)
    }

    // Determinism: identical inputs → identical outputs.
    func testScoringIsDeterministic() {
        let items = [
            evidence(group: "file_api", tier: .strong, signal: "fs.overlay.root"),
            evidence(group: "env_context", tier: .low, signal: "env.jb_root_path"),
            evidence(group: "dyld_inventory", tier: .hard, signal: "dyld.foreign_image"),
        ]
        let a = RiskScorer.score(items)
        let b = RiskScorer.score(items.reversed())
        XCTAssertEqual(a.score, b.score, accuracy: 1e-12)
        XCTAssertEqual(a.band, b.band)
        XCTAssertEqual(a.independentGroups, b.independentGroups)
    }

    // Band thresholds sanity.
    func testBandThresholds() {
        XCTAssertEqual(RiskScorer.cleanThreshold, 0.20, accuracy: 1e-12)
        XCTAssertEqual(RiskScorer.suspectThreshold, 0.50, accuracy: 1e-12)
        XCTAssertEqual(RiskScorer.hostileThreshold, 0.80, accuracy: 1e-12)
    }
}
