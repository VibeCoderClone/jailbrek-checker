//
//  RiskScorer.swift
//  JailbreakChecker
//
//  Confidence scoring for Project Credence — port of the reference
//  implementation in ios-jailbreak-detection-research.md §6.2
//  ("RiskScorer.swift"):
//
//    1. Group aggregation: strongest item per correlation group
//       (max-per-group — redundant hits inside one mechanism family do
//       not buy independent risk).
//    2. Log-odds combination over positive-calibrated groups; Weak
//       groups enter through a union probability (see b).
//    3. Independence gate: with fewer than two corroborating groups the
//       score is capped at `suspectCap` (0.50), lifted to `hardCap`
//       (0.80) when a Hard-calibrated item (prior ≥ 0.90) is present.
//    4. Verdict bands: Clean <0.20 / Suspect 0.20-0.50 /
//       Elevated 0.50-0.80 / Hostile >0.80.
//
//  Two documented resolutions of edge cases that the report's snippet
//  leaves implicit (both are covered by unit tests):
//
//    a. Empty evidence → score 0.0, Clean. The report's formula starts
//       from zero log-odds, which would map "no observations" to 0.5.
//       A scanner with zero evidence must report Clean.
//    b. Weak evidence combines as a union, not a subtraction.
//       §5.4 PF-6 says presence-only checks have "zero negative power":
//       raw logits of Weak priors (< 0.5) are negative and would
//       *subtract* from a positive sum. The rules as shipped:
//       - When Strong/Hard-calibrated groups exist, the Weak union
//         contributes max(logit(W), 0) — zero unless ≥ 5 independent
//         Weak groups push the union past 0.50. Weak corroboration
//         never lowers a positive score.
//       - When ONLY Weak groups exist, the score is the union
//         probability W = 1 − Π_g(1 − w_g), capped at `suspectCap`:
//         one Weak group stays Clean (0.15 — a lone corroborator is
//         never verdict-bearing alone, §5.2), two or three accumulate
//         into Suspect (≈0.28 / ≈0.39), five or more cap at 0.50.
//         The independence gate keeps every Weak-only verdict inside
//         the Suspect band.
//       This fixes the false-negative bias of collapsing all Weak
//       signals to max() while preserving every worked example in
//       §6.2's sanity check and the gate-boundary mapping
//       (capped 0.50 → Suspect, capped 0.80 → Elevated).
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
        //    Positive-calibrated groups (prior ≥ 0.5) sum their logits.
        //    Weak groups (prior < 0.5) combine into a union probability
        //    W = 1 − Π(1 − w_g):
        //    - Weak-only evidence scores W directly, clamped to the
        //      suspect boundary (0.15 / 0.28 / 0.39 for one/two/three
        //      independent Weak groups — capped 0.50).
        //    - Mixed evidence takes max(logit(W), 0) over the UNCLAMPED
        //      union: zero negative power (§5.4 PF-6) — Weak
        //      corroboration never subtracts, and per the documented
        //      resolution b it genuinely lifts once ≥ 5 independent Weak
        //      groups push W past 0.50. (Clamping W to suspectCap here
        //      too flattened the contribution to a constant zero and
        //      turned the "union lifts" rule below into dead code — the
        //      false-negative bug this branch fixes.) The independence
        //      gate still caps the final score, so the lift can never
        //      push a single-group verdict out of Suspect.
        let positivePriors = strongestPrior.values.filter { $0 >= 0.5 }
        let weakPriors = strongestPrior.values.filter { $0 < 0.5 }
        let positiveLogits = positivePriors.map { logit($0) }

        var combined: Double
        if positiveLogits.isEmpty {
            // Weak-only: union probability of the independent Weak groups.
            let union = weakPriors.reduce(1.0) { $0 * (1 - $1) }
            let weakUnionScore = min(1 - union, suspectCap)
            combined = logit(weakUnionScore)
            if weakPriors.count > 1 {
                appliedRules.append("Only Weak-tier groups present: \(weakPriors.count) independent Weak groups combine into a union probability capped at 0.50 (§5.2 single-corroborator rule still holds — see RiskScorer header).")
            }
        } else {
            // Zero negative power: the Weak union may lift, never lower.
            var weakContribution = 0.0
            if !weakPriors.isEmpty {
                let union = weakPriors.reduce(1.0) { $0 * (1 - $1) }
                // Unclamped union: logit(W) is negative while W < 0.50
                // (floored to 0 below) and positive once enough Weak
                // groups push W past 0.50. The suspectCap clamp that
                // caps the Weak-ONLY branch has no place here: applied
                // to the mixed case it made logit(min(W, 0.50)) ≤ 0
                // always, so weak corroboration could never lift a
                // positive score — contradicting the header comment and
                // ARCHITECTURE §3.
                weakContribution = max(logit(1 - union), 0)
            }
            combined = positiveLogits.reduce(0.0, +) + weakContribution
            if weakContribution > 0 {
                appliedRules.append("Weak-tier union lifts the score (PF-6 zero negative power floors its contribution at zero otherwise, §5.4).")
            }
        }
        combined = min(max(combined, logitSumFloor), logitSumCeiling)
        let preGateScore = sigmoid(combined)
        var score = preGateScore

        // 3. Independence gate (P2). Gate inputs are prior-based so a
        //    catalog override is authoritative over the tier label: a
        //    group corroborates when its effective prior is ≥ Strong's
        //    0.60, and lifts the cap when it is ≥ Hard's 0.90.
        let strongGroups = strongestPrior.values.filter {
            $0 >= EvidenceTier.strong.defaultPrior
        }.count
        let hasHard = strongestPrior.values.contains {
            $0 >= EvidenceTier.hard.defaultPrior
        }
        var gateCap: Double?
        var gateBand: CredenceBand?
        if strongGroups < 2 {
            if hasHard {
                gateCap = hardCap
                gateBand = .elevated
            } else {
                gateCap = suspectCap
                gateBand = .suspect
            }
            if preGateScore > gateCap! {
                appliedRules.append("Independence gate: \(strongGroups) corroborating group(s) < 2\(hasHard ? " with a Hard-calibrated item present — score capped at 0.80" : ", no Hard item — score capped at 0.50") (§5.3 step 3).")
            }
            score = min(score, gateCap!)
        }

        // 4. Band mapping.
        //    - When the gate binds (pre-gate score ≥ its cap), the value
        //      sits ON a band boundary and §6.2's sanity check names the
        //      band directly (capped 0.50 → Suspect, capped 0.80 →
        //      Elevated), so the gate band wins. Binding at equality
        //      matters for the Weak union, which caps at exactly 0.50.
        //    - Uncapped scores map by thresholds; Hostile additionally
        //      requires ≥2 independent groups (§5.2).
        let band: CredenceBand
        if let gateCap, let gateBand, preGateScore >= gateCap {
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
