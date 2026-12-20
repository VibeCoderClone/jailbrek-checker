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
        let strongLogit: Double = RiskScorer.logit(0.60)
        let expected: Double = RiskScorer.sigmoid(2 * strongLogit)
        XCTAssertEqual(v.score, expected,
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
        let hardLogit: Double = RiskScorer.logit(0.90)
        let strongLogit: Double = RiskScorer.logit(0.60)
        let expected: Double = RiskScorer.sigmoid(hardLogit + strongLogit)
        XCTAssertEqual(v.score, expected,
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
        let weakPrior: Double = 0.15
        let missProbability: Double = 1 - weakPrior
        let expected: Double = 1.0 - missProbability * missProbability * missProbability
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

    // Documented resolution (b), positive side: in mixed evidence the
    // Weak union drives max(logit(W), 0) UNCLAMPED, so enough independent
    // Weak groups genuinely lift a positive score ("zero unless ≥ 5
    // independent Weak groups push the union past 0.50" — RiskScorer
    // header / ARCHITECTURE §3). Regression guard: clamping the union to
    // suspectCap here flattened the contribution to a constant zero and
    // left the "Weak-tier union lifts" rule unreachable.
    func testLargeWeakUnionLiftsPositiveScore() {
        let twoStrong = RiskScorer.score([
            evidence(group: "file_api", tier: .strong),
            evidence(group: "url_scheme", tier: .strong),
        ])
        let lifted = RiskScorer.score([
            evidence(group: "file_api", tier: .strong),
            evidence(group: "url_scheme", tier: .strong),
            evidence(group: "env_context", tier: .low, signal: "weak.1"),
            evidence(group: "tripwire", tier: .low, signal: "weak.2"),
            evidence(group: "dyld_inventory", tier: .low, signal: "weak.3"),
            evidence(group: "exception_ports", tier: .low, signal: "weak.4"),
            evidence(group: "mount_state", tier: .low, signal: "weak.5"),
            evidence(group: "extra_context", tier: .low, signal: "weak.6"),
        ])
        // Split into explicitly typed sub-expressions: the original
        // one-liner nested `pow(0.85, 6)` (an overloaded function whose
        // bare literals multiply candidate types: Double/Float/Decimal)
        // inside chained static calls, and Xcode's type checker exceeded
        // its budget on it ("unable to type-check this expression in
        // reasonable time"). The arithmetic is unchanged.
        let strongLogit: Double = RiskScorer.logit(0.60)
        let weakMissProbability: Double = 0.85  // 1 - 0.15 Weak prior
        let weakUnion: Double = 1.0 - pow(weakMissProbability, 6)
        let weakLift: Double = RiskScorer.logit(weakUnion)
        let expected: Double = RiskScorer.sigmoid(2 * strongLogit + weakLift)
        XCTAssertGreaterThan(lifted.score, twoStrong.score,
                             "six independent Weak groups must lift a positive score")
        XCTAssertEqual(lifted.score, expected, accuracy: 1e-9)
        XCTAssertEqual(lifted.band, .elevated)
        XCTAssertTrue(lifted.appliedRules.contains {
            $0.contains("Weak-tier union lifts")
        }, "the documented lift rule must be reported once the union is positive")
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
        let decoyPrior: Double = SignalCatalog.prior(for: "fs.overlay.decoy_suspect", tier: .low)
        XCTAssertEqual(decoyPrior, 0.10, accuracy: 1e-12)
        let rootPrior: Double = SignalCatalog.prior(for: "fs.overlay.root", tier: .strong)
        XCTAssertEqual(rootPrior, EvidenceTier.strong.defaultPrior, accuracy: 1e-12)
    }

    // Determinism: identical inputs → identical outputs.
    func testScoringIsDeterministic() {
        let items = [
            evidence(group: "file_api", tier: .strong, signal: "fs.overlay.root"),
            evidence(group: "env_context", tier: .low, signal: "env.jb_root_path"),
            evidence(group: "dyld_inventory", tier: .hard, signal: "dyld.foreign_image"),
        ]
        let a = RiskScorer.score(items)
        let reversed: [Evidence] = items.reversed()
        let b = RiskScorer.score(reversed)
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
