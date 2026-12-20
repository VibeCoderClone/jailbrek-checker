//
//  Evidence.swift
//  JailbreakChecker
//
//  Evidence model and verdict types for Project Credence.
//  Faithful port of the reference implementation in
//  ios-jailbreak-detection-research.md §6.2 ("Evidence.swift"),
//  extended with:
//    - `observation` (observed artifact vs. anomaly) so the UI can
//      distinguish confirmed indicators from suspicious indicators.
//    - per-signal prior overrides (the report's "catalog-overridable"
//      weights, P6) resolved through SignalCatalog.
//
//  This file is Foundation-only so the whole scoring core can be
//  unit-tested off-platform (see Tests/ and tools note in README).
//

import Foundation

/// Prior reliability of an observation on stock devices.
/// Tiers map to prior probabilities per §5.3 / §6.2 (illustrative defaults,
/// recalibrated via the signal catalog; see `SignalCatalog.prior`).
public enum EvidenceTier: Int, Codable, Comparable {
    case low = 0
    case strong = 1
    case hard = 2

    /// Prior probability that this observation indicates a jailbroken
    /// device, given that it fired on real hardware.
    /// - Hard 0.90: near-zero false-positive class (§5.2).
    /// - Strong 0.60: high precision, narrow known FP classes.
    /// - Low 0.15: corroborator. A single Weak group is never
    ///   verdict-bearing alone (§5.2), but independent Weak groups
    ///   combine into a union probability capped at the Suspect
    ///   boundary (see RiskScorer's documented resolution b).
    public var defaultPrior: Double {
        switch self {
        case .low: return 0.15
        case .strong: return 0.60
        case .hard: return 0.90
        }
    }

    public static func < (lhs: EvidenceTier, rhs: EvidenceTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// How the observation was produced.
/// - `.observed`: a jailbreak artifact or hooking construct was positively
///   found (a confirmed indicator).
/// - `.anomaly`: something deviates from the stock profile but is not
///   itself an artifact (e.g. an anchor directory without expected
///   content — the decoy-suspect case in §6.3). Anomalies always carry
///   a `low` tier in the shipped catalog.
public enum ObservationKind: String, Codable {
    case observed
    case anomaly
}

/// One normalized evidence record.
/// `correlationGroup` is the root observation mechanism (P2). Redundant
/// hits inside one group add confidence in that observation, not
/// independent risk — the scorer aggregates max-per-group (§5.3).
public struct Evidence: Codable {
    public let signalID: String
    public let correlationGroup: String
    public let tier: EvidenceTier
    public let observation: ObservationKind
    public let detail: String            // forensic text; never user data
    public let timestamp: Date

    public init(signalID: String,
                correlationGroup: String,
                tier: EvidenceTier,
                observation: ObservationKind = .observed,
                detail: String,
                timestamp: Date = Date()) {
        self.signalID = signalID
        self.correlationGroup = correlationGroup
        self.tier = tier
        self.observation = observation
        self.detail = detail
        self.timestamp = timestamp
    }
}

/// Verdict bands (§5.3 step 4). Thresholds live here and in
/// `RiskScorer`, mirroring the report's fixed bands.
public enum CredenceBand: String, Codable, CaseIterable {
    case clean = "clean"        // score <  0.20
    case suspect = "suspect"    // 0.20 - 0.50
    case elevated = "elevated"  // 0.50 - 0.80
    case hostile = "hostile"    // >  0.80
}

/// Scoring outcome, extended with the rules the engine applied so the
/// UI can explain *why* a verdict was reached (transparency, §5.7).
public struct CredenceVerdict: Codable {
    public let score: Double
    public let band: CredenceBand
    public let independentGroups: Int
    public let appliedRules: [String]
    public let evidence: [Evidence]

    public init(score: Double,
                band: CredenceBand,
                independentGroups: Int,
                appliedRules: [String],
                evidence: [Evidence]) {
        self.score = score
        self.band = band
        self.independentGroups = independentGroups
        self.appliedRules = appliedRules
        self.evidence = evidence
    }
}
