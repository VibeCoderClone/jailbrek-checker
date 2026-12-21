//
//  TripwireProbe.swift
//  JailbreakChecker
//
//  PF-4 API Tripwire Probe (`tripwire` correlation group).
//  Faithful port of §6.4 ("TripwireProbe.swift") plus the report's
//  production notes: the checked function set ships in the signal
//  catalog, both the initial snapshot and the later re-read stay in the
//  same correlation group, and on x86_64 (Simulator) the probe returns
//  nothing.
//
//  Mechanics: inline-hooking frameworks must rewrite function
//  prologues (branch patches) or install exception handlers; we read
//  the first words of each catalog target through dlsym and classify
//  them against AArch64 prologue-replacement encodings (B / BL / BR /
//  BLR / BRK). Reading these pages requires no entitlement — they are
//  the process's own mapped image (§6.4).
//
//  The snapshot the base module takes is stored in the per-scan
//  `ScanSession`; the deep-scan re-verification module diffs against it
//  to catch hooks installed *after* the scan started.
//

import Foundation

// MARK: - Per-scan session state (shared between scan steps)

/// State shared across one scan. The engine creates one instance per
/// scan and passes it to every module.
public final class ScanSession {
    private let lock = NSLock()
    private var tripwireSnapshots: [String: [UInt32]] = [:]

    public init() {}

    public func storeTripwireSnapshot(_ words: [UInt32], for symbol: String) {
        lock.lock()
        defer { lock.unlock() }
        tripwireSnapshots[symbol] = words
    }

    public func tripwireSnapshot(for symbol: String) -> [UInt32]? {
        lock.lock()
        defer { lock.unlock() }
        return tripwireSnapshots[symbol]
    }
}

// MARK: - PF-4 probe logic (pure, testable, architecture-independent)

public enum TripwireLogic {

    /// Compile-time architecture gate (§6.4: on x86_64/Simulator the
    /// probe returns nothing — encodings differ entirely).
    public static var isArm64Build: Bool {
        #if arch(arm64)
        return true
        #else
        return false
        #endif
    }

    /// Classify a function's prologue against the catalog's
    /// prologue-replacement patterns (§6.4). Only the ENTRY word (offset
    /// 0) is classified: an inline hook must redirect control flow at
    /// the function's first instruction, while later words are ordinary
    /// code — stock bodies legitimately contain B/BL/BR/BLR/BRK
    /// encodings (internal calls, error tails like `b _cerror`, trap
    /// paths). Classifying beyond the entry word produced false
    /// positives on clean devices (field report 2025-12: stock `unlink`
    /// carries a real `bl` at word[3], logged as "BL-class encoding").
    /// A later-word patch is still caught dynamically by the
    /// re-verification module, which diffs all four words against the
    /// scan-start snapshot. Pure so it can be unit tested on any
    /// architecture; the module gates arch/Simulator at runtime.
    public static func anomalyLabel(forWords words: [UInt32]) -> (offset: Int, label: String)? {
        guard let entry = words.first else { return nil }
        for (enc, mask, label) in SignalCatalog.tripwirePatterns
        where (entry & mask) == enc {
            return (0, label)
        }
        return nil
    }

    /// Diff a re-read against the stored snapshot. Returns the symbols
    /// whose prologue changed between reads.
    public static func changedSymbols(snapshot: [UInt32]?, current: [UInt32]?) -> Bool {
        guard let snapshot, let current else { return false }
        return snapshot != current
    }
}

// MARK: - Module: initial tripwire sweep

public struct TripwireModule: DetectionModule {
    public static let moduleID = "tripwire"
    public let title = "Hook tripwires"
    public let progressWeight = 1.0
    public let isDeepOnly = false

    /// Test hook: lets unit tests exercise the module flow on hosts the
    /// production gate would exclude (x86_64 Linux verification). Nil
    /// keeps the production compile-time gate.
    private let forceArchSupported: Bool?

    public init(forceArchSupported: Bool? = nil) {
        self.forceArchSupported = forceArchSupported
    }

    private var archGate: Bool { forceArchSupported ?? TripwireLogic.isArm64Build }

    /// Words read per target: the entry instruction decides the patch
    /// class; three more exist only for the deep-scan re-verification
    /// diff (they are never statically classified — see anomalyLabel).
    static let wordsPerTarget = 4

    public func run(env: any DeviceEnvironment,
                    options: ScanOptions,
                    session: ScanSession) async -> ModuleOutcome {
        // x86_64 (Simulator): encodings differ entirely — §6.4 says the
        // probe returns nothing there.
        guard archGate else {
            return ModuleOutcome(moduleID: Self.moduleID,
                                 result: .unavailable,
                                 note: "Tripwire probe is AArch64-only (§6.4).")
        }
        guard !env.isSimulator else {
            return ModuleOutcome(moduleID: Self.moduleID,
                                 result: .unavailable,
                                 note: "Skipped on Simulator — AArch64-only probe (§6.4).")
        }

        var evidence: [Evidence] = []
        var logs: [String] = []
        var verbose: [String] = []
        var unresolved = 0

        for target in SignalCatalog.tripwireTargets {
            guard env.resolveSymbol(target) else {
                unresolved += 1
                verbose.append("  → \(target): not resolved (mapped to unknown)")
                continue
            }
            guard let words = env.symbolPrologueWords(target,
                                                      wordCount: Self.wordsPerTarget) else {
                unresolved += 1
                verbose.append("  → \(target): prologue unreadable (mapped to unknown)")
                continue
            }
            session.storeTripwireSnapshot(words, for: target)

            if let hit = TripwireLogic.anomalyLabel(forWords: words) {
                logs.append("tripwire: \(target) word[\(hit.offset)] = \(hit.label)-class encoding")
                evidence.append(Evidence(
                    signalID: "tripwire.inline_hook",
                    correlationGroup: "tripwire",
                    tier: .hard,
                    detail: "\(target) word[\(hit.offset)] = \(hit.label)-class encoding"))
            } else {
                verbose.append("  → \(target): prologue consistent with stock encoding")
            }
        }

        if evidence.isEmpty {
            logs.append("tripwires: \(SignalCatalog.tripwireTargets.count) targets checked, no patched prologues")
        }
        let result: ModuleResultKind = evidence.isEmpty
            ? (unresolved > 0 ? .inconclusive : .clean)
            : .indicators
        return ModuleOutcome(moduleID: Self.moduleID,
                             result: result,
                             evidence: evidence,
                             logLines: logs,
                             verboseLines: verbose,
                             note: unresolved > 0 && evidence.isEmpty
                                   ? "\(unresolved) target(s) unreadable; treated as unknown (zero update)."
                                   : nil)
    }
}

// MARK: - Module (deep): re-verification diff

public struct TripwireRecheckModule: DetectionModule {
    public static let moduleID = "tripwire-recheck"
    public let title = "Tripwire re-verification"
    public let progressWeight = 0.8
    public let isDeepOnly = true

    private let forceArchSupported: Bool?

    public init(forceArchSupported: Bool? = nil) {
        self.forceArchSupported = forceArchSupported
    }

    private var archGate: Bool { forceArchSupported ?? TripwireLogic.isArm64Build }

    public func run(env: any DeviceEnvironment,
                    options: ScanOptions,
                    session: ScanSession) async -> ModuleOutcome {
        guard archGate else {
            return ModuleOutcome(moduleID: Self.moduleID,
                                 result: .unavailable,
                                 note: "Tripwire re-verification is AArch64-only (§6.4).")
        }
        guard !env.isSimulator else {
            return ModuleOutcome(moduleID: Self.moduleID,
                                 result: .unavailable,
                                 note: "Skipped on Simulator — AArch64-only probe (§6.4).")
        }

        var evidence: [Evidence] = []
        var logs: [String] = []
        var verbose: [String] = []

        for target in SignalCatalog.tripwireTargets {
            let snapshot = session.tripwireSnapshot(for: target)
            guard let current = env.symbolPrologueWords(target,
                                                        wordCount: TripwireModule.wordsPerTarget) else {
                verbose.append("  → \(target): re-read unavailable (mapped to unknown)")
                continue
            }

            if snapshot == nil {
                // No baseline from the base sweep (symbol unresolved or
                // prologue unreadable at scan start). Diffing is
                // impossible, so fall back to classifying the current
                // prologue directly — a patched prologue is still
                // evidence even without a baseline.
                if let hit = TripwireLogic.anomalyLabel(forWords: current) {
                    logs.append("tripwire: \(target) re-read = \(hit.label)-class encoding at word[\(hit.offset)] (no baseline)")
                    evidence.append(Evidence(
                        signalID: "tripwire.inline_hook",
                        correlationGroup: "tripwire",
                        tier: .hard,
                        detail: "\(target) prologue patched at re-read (no baseline snapshot; word[\(hit.offset)] = \(hit.label)-class)"))
                } else {
                    verbose.append("  → \(target): no baseline; current prologue consistent with stock encoding")
                }
                continue
            }

            if TripwireLogic.changedSymbols(snapshot: snapshot, current: current) {
                let hit = TripwireLogic.anomalyLabel(forWords: current)
                logs.append("tripwire: \(target) prologue changed since scan start" + (hit.map { " — now \($0.label)-class at word[\($0.offset)]" } ?? ""))
                evidence.append(Evidence(
                    signalID: "tripwire.post_launch_patch",
                    correlationGroup: "tripwire",
                    tier: .hard,
                    detail: "\(target) prologue changed between reads (post-launch patch)"))
            } else {
                verbose.append("  → \(target): unchanged since scan start")
            }
        }

        if evidence.isEmpty {
            logs.append("re-verification: no prologue drift since scan start")
        }
        return ModuleOutcome(moduleID: Self.moduleID,
                             result: evidence.isEmpty ? .clean : .indicators,
                             evidence: evidence,
                             logLines: logs,
                             verboseLines: verbose)
    }
}
