//
//  DetectionModule.swift
//  JailbreakChecker
//
//  Probe-module contract used by the scan engine. Each module wraps one
//  or more Credence probe families (PF-1..PF-7) and returns a
//  `ModuleOutcome`: real evidence plus human-readable log lines that the
//  UI renders verbatim. Modules contain no UI and no app state, so they
//  are independently testable (Tests/).
//
//  This file is Foundation-only.
//

import Foundation

/// User-controlled scan configuration (mirrors the reference UI's
/// Options sheet). The reference page's "Simulate Detection" toggle is
/// deliberately NOT carried over: this app must never fabricate results
/// (App Store compliance + user requirement).
///
/// The two `*Checks` flags gate the heuristic probe families (PF-4 and
/// PF-8). They default to OFF because neither technique is hardware-
/// validated yet: both can in principle fire on a clean device (false
/// positive) and neither has a calibrated prior. Users opt in from the
/// Options sheet's Experimental section.
public struct ScanOptions {
    /// Adds the two deep-scan steps (extended overlay sweep and
    /// tripwire re-verification).
    public var deepScan: Bool = false
    /// Shows the verbose per-probe log lines in the log box.
    public var verboseLogs: Bool = false
    /// EXPERIMENTAL (PF-4): prologue-patch tripwires over libc entry
    /// points. Branch-shaped prologues also occur in legitimate code,
    /// so hits need corroboration.
    public var tripwireChecks: Bool = false
    /// EXPERIMENTAL (PF-8): task-level Mach exception-port self-
    /// inspection. Presence-only and unvalidated on hardware.
    public var exceptionPortChecks: Bool = false

    public init() {}
}

/// Terminal status of one module's run.
public enum ModuleResultKind: String, Codable {
    /// Ran to completion; no evidence collected.
    case clean
    /// Ran to completion; ≥1 evidence item collected.
    case indicators
    /// Some probes returned "unknown" (unreadable path, missing mount
    /// table, …) and the module produced no evidence. Zero update.
    case inconclusive
    /// Module did not run at all (Simulator gating, disabled step).
    case unavailable
    /// The module failed unexpectedly; evidence from other modules is
    /// unaffected. Never crashes the scan.
    case error
}

/// What the engine receives from one module run.
public struct ModuleOutcome {
    public let moduleID: String
    public let result: ModuleResultKind
    public let evidence: [Evidence]
    /// Short per-step summary lines — always shown in the log box.
    public let logLines: [String]
    /// Extra detail lines — shown only in verbose mode.
    public let verboseLines: [String]
    /// Optional human note (e.g. why a step was unavailable).
    public let note: String?

    public init(moduleID: String,
                result: ModuleResultKind,
                evidence: [Evidence] = [],
                logLines: [String] = [],
                verboseLines: [String] = [],
                note: String? = nil) {
        self.moduleID = moduleID
        self.result = result
        self.evidence = evidence
        self.logLines = logLines
        self.verboseLines = verboseLines
        self.note = note
    }
}

/// One scan step. Conforming types must be stateless value types — the
/// engine instantiates them per scan.
public protocol DetectionModule: Identifiable {
    /// Stable identifier, also used as the step row key.
    static var moduleID: String { get }
    var id: String { get }
    /// Title shown in the step list.
    var title: String { get }
    /// Relative cost weight used to size the progress bar (order of
    /// magnitude budget, §6.6).
    var progressWeight: Double { get }
    /// Deep-scan-only step.
    var isDeepOnly: Bool { get }

    /// Runs the module. Nonisolated async: executes off the main actor
    /// (the live environment hops to the main actor internally for the
    /// one call that requires it — `canOpenURLScheme`).
    /// `session` carries per-scan cross-step state (e.g. tripwire
    /// snapshots); the engine creates one per scan.
    func run(env: any DeviceEnvironment,
             options: ScanOptions,
             session: ScanSession) async -> ModuleOutcome
}

public extension DetectionModule {
    var id: String { Self.moduleID }
}
