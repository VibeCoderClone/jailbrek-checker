//
//  RiskScorer.swift
//  JailbreakChecker
//
//  Confidence scoring for Project Credence — faithful port of the
//  reference implementation in ios-jailbreak-detection-research.md §6.2
//  ("RiskScorer.swift"):
//
//    1. Group aggregation: strongest item per correlation group
//       (max-per-group — redundant hits inside one mechanism family do
//       not buy independent risk).
//    2. Log-odds combination: S = Σ_g logit(w(m_g)); each group's
//       contribution is the tier prior (catalog-overridable per signal).
//    3. Independence gate: with fewer than two corroborating groups the
//       score is capped at `suspectCap` (0.50), lifted to `hardCap`
//       (0.80) when a Hard-tier item is present.
//    4. Verdict bands: Clean <0.20 / Suspect 0.20-0.50 /
//       Elevated 0.50-0.80 / Hostile >0.80.
//
//  Two documented resolutions of edge cases that the report's snippet
//  leaves implicit (both are covered by unit tests):
//
//    a. Empty evidence → score 0.0, Clean. The report's formula starts
//       from zero log-odds, which would map "no observations" to 0.5.
//       A scanner with zero evidence must report Clean.
//    b. §5.4 PF-6 says environment markers have "zero negative power",
//       but summing raw logits lets Weak priors (< 0.5 → negative
//       logits) *subtract* from a positive sum. Weak corroboration
//       therefore contributes zero to the sum; when only Weak groups
//       exist the score reflects the strongest single Weak
//       observation. This preserves every worked example in §6.2's
//       sanity check and keeps the band boundary mapping
//       (gate-capped 0.50 → Suspect, gate-capped 0.80 → Elevated)
//       consistent with the report's own worked examples.
//

import Foundation

public enum RiskScorer {

    /// Independence-gate caps (P2). With fewer than two corroborating
    /// groups the score cannot exceed `suspectCap`; a single Hard-tier
    /// observation (near-zero FP class) may lift the cap to `hardCap`.
    public static let suspectCap = 0.50
    public static let hardCap = 0.80

    /// Band thresholds (§5.3 step 4).
    public static let cleanThreshold = 0.20
    public static let suspectThreshold = 0.50
    public static let hostileThreshold = 0.80

    /// Numerical stability clamp on the summed log-odds (§5.3:
    /// "floored/capped to keep the scale stable").
    private static let logitSumFloor = -14.0
    private static let logitSumCeiling = 14.0

    /// Score an evidence set. Deterministic and synchronous
    /// (microseconds over ≤ dozens of items, §6.6).
    public static func score(_ evidence: [Evidence]) -> CredenceVerdict {
        var appliedRules: [String] = []

        // Empty evidence → no observations → Clean. (Zero update, not
        // negative evidence — §5.3 "missing evidence ≈ zero update".)
        guard !evidence.isEmpty else {
            appliedRules.append("No evidence collected: zero log-odds update, verdict Clean.")
            return CredenceVerdict(score: 0.0,
                                   band: .clean,
                                   independentGroups: 0,
                                   appliedRules: appliedRules,
                                   evidence: evidence)
        }

        // 1. Group aggregation: strongest item per correlation group,
        //    compared by effective (catalog-resolved) prior. Ties keep
        //    the earliest record, matching §6.2's `>=` skip logic.
        var strongest: [String: Evidence] = [:]
        var strongestPrior: [String: Double] = [:]
        for item in evidence {
            let prior = SignalCatalog.prior(for: item.signalID, tier: item.tier)
            if let existingPrior = strongestPrior[item.correlationGroup],
               existingPrior >= prior {
                continue
            }
            strongest[item.correlationGroup] = item
            strongestPrior[item.correlationGroup] = prior
        }

        // 2. Log-odds combination of group-level observations.
        //
        //    Zero negative power (§5.4 PF-6: "Presence-only checks with
        //    zero negative power"): Weak-tier priors are < 0.5, so their
        //    raw logits are negative and would *subtract* from a
        //    positive sum. Weak corroboration therefore contributes
        //    zero to the sum instead; when no group is Strong-or-better
        //    the score reflects the strongest single Weak observation
        //    ("corroborators never verdict-bearing alone", §5.2). This
        //    realizes §5.3's "floored/capped to keep the scale stable"
        //    while preserving every worked example in §6.2.
        let logits = strongestPrior.values.map { logit($0) }
        let positives = logits.filter { $0 > 0 }
        var combined: Double
        if positives.isEmpty {
            combined = logits.max() ?? 0.0
            if logits.count > 1 {
                appliedRules.append("Only Weak-tier groups present: corroborators cannot raise the verdict (§5.2), so the score reflects the strongest single observation.")
            }
        } else {
            combined = positives.reduce(0.0, +)
            if positives.count < logits.count {
                appliedRules.append("Weak-tier corroboration contributes zero to the sum (PF-6 zero negative power, §5.4).")
            }
        }
        combined = min(max(combined, logitSumFloor), logitSumCeiling)
        let preGateScore = sigmoid(combined)
        var score = preGateScore

        // 3. Independence gate (P2).
        let strongGroups = strongestPrior.values.filter {
            $0 >= EvidenceTier.strong.defaultPrior
        }.count
        let hasHard = strongest.values.contains { $0.tier == .hard }
        var gateBand: CredenceBand?
        if strongGroups < 2 {
            if hasHard {
                if preGateScore > hardCap {
                    appliedRules.append("Independence gate: \(strongGroups) corroborating group(s) < 2 with a Hard item present — score capped at 0.80 (§5.3 step 3).")
                }
                score = min(score, hardCap)
                gateBand = .elevated
            } else {
                if preGateScore > suspectCap {
                    appliedRules.append("Independence gate: \(strongGroups) corroborating group(s) < 2, no Hard item — score capped at 0.50 (§5.3 step 3).")
                }
                score = min(score, suspectCap)
                gateBand = .suspect
            }
        }

        // 4. Band mapping.
        //    - When the gate capped the score, the capped value sits
        //      exactly ON a band boundary, and §6.2's sanity check names
        //      the band directly (capped 0.50 → Suspect, capped 0.80 →
        //      Elevated), so the gate band wins.
        //    - Uncapped scores map by thresholds; Hostile additionally
        //      requires ≥2 independent groups (§5.2).
        let band: CredenceBand
        if let gateBand, preGateScore > score {
            band = gateBand
        } else {
            switch score {
            case ..<cleanThreshold:
                band = .clean
            case ..<suspectThreshold:
                band = .suspect
            case ..<hostileThreshold:
                band = .elevated
            default:
                band = strongGroups >= 2 ? .hostile : .elevated
            }
        }
        if strongGroups < 2, score >= hostileThreshold {
            appliedRules.append("Hostile requires ≥2 independent groups (§5.2); verdict reported as Elevated.")
        }

        return CredenceVerdict(score: score,
                               band: band,
                               independentGroups: strongGroups,
                               appliedRules: appliedRules,
                               evidence: evidence)
    }

    /// logit(p) with a stability clamp, per §6.2. Bare `log`/`exp` are
    /// re-exported by Foundation on both Apple platforms and Linux.
    static func logit(_ p: Double) -> Double {
        let c = min(max(p, 1e-6), 1 - 1e-6)
        return log(c / (1 - c))
    }

    static func sigmoid(_ x: Double) -> Double {
        1 / (1 + exp(-x))
    }
}
