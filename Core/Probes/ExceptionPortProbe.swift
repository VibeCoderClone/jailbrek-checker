//
//  ExceptionPortProbe.swift
//  JailbreakChecker
//
//  PF-8 Mach Exception-Port Probe (`exception_ports` correlation
//  group) — app-original probe family (beyond the report's PF-1..PF-7).
//
//  Mechanism: userspace instrumentation frameworks that rewrite code or
//  guard their own memory writes frequently install a handler on the
//  process's OWN task-level Mach exception ports. The report itself
//  documents the technique: ElleKit patches near targets with a branch
//  and reaches far targets through a breakpoint-class instruction plus
//  an exception port [ref 13]. A task-level handler for memory
//  breakpoints / guarded-access exceptions is also how interactive
//  debuggers (debugserver) and crash-reporting SDKs (KSCrash-class)
//  take control of a process.
//
//  What it detects that the other probes miss: instrumentation that
//  (a) patches instructions OUTSIDE the PF-4 tripwire target list, or
//  (b) patches prologue words that keep a stock-looking first
//  instruction, or (c) relies purely on exception-driven dispatch —
//  none of which produce a filesystem, dyld, scheme, or env signal.
//
//  Semantics:
//    - Presence-only, zero negative power: a process with NO
//      task-level handler simply produces no evidence. A failed Mach
//      call maps to unknown (inconclusive), never to negative evidence
//      (§6.6).
//    - Tier: Strong (0.60). FP classes are narrow and enumerable
//      (attached debugger, in-process crash SDKs — neither exists in
//      this app's App Store configuration; see COMPLIANCE.md §2/§6).
//      The single-group independence gate keeps a lone hit at Suspect,
//      and the prior is recalibratable via SignalCatalog.priorOverrides
//      once hardware validation data exists.
//    - Simulator: gated. The host toolchain/debugger installs handlers
//      the profile cannot interpret (§5.8).
//
//  Public API surface: task_get_exception_ports on mach_task_self_ —
//  documented Mach API (<mach/task.h>, published in the SDK), read
//  only, self-referential, no entitlement. This file is
//  Foundation-only: the kernel ABI constants below mirror
//  mach/exception_types.h so the classification logic stays testable
//  off-platform; the live Mach call lives in LiveDeviceEnvironment.
//

import Foundation

// MARK: - PF-8 probe logic (pure, testable, architecture-independent)

public enum ExceptionPortLogic {

    /// EXC_TYPES_COUNT (mach/exception_types.h, arm64 + x86_64): 14
    /// slots including the illegal type 0.
    public static let excTypesCount = 14

    /// Exception-type mask bits, mirrored from mach/exception_types.h
    /// (mask for type N is 1 << N). Only the instrument-relevant
    /// subset gets human-readable names.
    public static let badAccessMask: UInt32 = 1 << 1      // EXC_BAD_ACCESS
    public static let badInstructionMask: UInt32 = 1 << 2 // EXC_BAD_INSTRUCTION
    public static let softwareMask: UInt32 = 1 << 5       // EXC_SOFTWARE
    public static let breakpointMask: UInt32 = 1 << 6     // EXC_BREAKPOINT
    public static let crashMask: UInt32 = 1 << 10         // EXC_CRASH
    public static let guardMask: UInt32 = 1 << 12         // EXC_GUARD

    /// The mask the live probe queries: EXC_MASK_ALL ∪ EXC_MASK_CRASH ∪
    /// EXC_MASK_CORPSE_NOTIFY — every type 1..13. Type 0 is illegal and
    /// EXC_MASK_MACHINE is 0 on arm64/x86_64 (mach/*/exception.h).
    public static let queriedMask: UInt32 = 0x3FFE

    /// Classification of one snapshot of the task's exception ports.
    public enum Finding: Equatable {
        /// Stock profile: no task-level handler registered.
        case absent
        /// At least one registered handler; carries the OR of the
        /// registered slot masks.
        case handler(mask: UInt32)
        /// The Mach call failed — unknown, zero update (§6.6).
        case unknown
    }

    /// Pure classification. `registeredMasks` is the per-slot mask list
    /// for slots whose handler port is non-null (nil = call failed).
    public static func classify(registeredMasks: [UInt32]?) -> Finding {
        guard let masks = registeredMasks else { return .unknown }
        let combined = masks.reduce(UInt32(0)) { $0 | $1 }
        if combined == 0 { return .absent }
        return .handler(mask: combined)
    }

    /// Human-readable names for the instrument-relevant bits; unknown
    /// combinations fall back to hex so the evidence sheet never hides
    /// information.
    public static func maskDescription(_ mask: UInt32) -> String {
        let namedBits: [(mask: UInt32, name: String)] = [
            (badAccessMask, "EXC_BAD_ACCESS"),
            (badInstructionMask, "EXC_BAD_INSTRUCTION"),
            (softwareMask, "EXC_SOFTWARE"),
            (breakpointMask, "EXC_BREAKPOINT"),
            (crashMask, "EXC_CRASH"),
            (guardMask, "EXC_GUARD"),
        ]
        var parts: [String] = []
        var named: UInt32 = 0
        for bit in namedBits where mask & bit.mask != 0 {
            parts.append(bit.name)
            named |= bit.mask
        }
        if named == mask, !parts.isEmpty { return parts.joined(separator: ", ") }
        let unnamed = mask & ~named
        if unnamed != 0 { parts.append(String(format: "mask 0x%08X", unnamed)) }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Module

public struct ExceptionPortModule: DetectionModule {
    public static let moduleID = "exceptions"
    public let title = "Exception-port audit"
    public let progressWeight = 0.8
    public let isDeepOnly = false

    public init() {}

    public func run(env: any DeviceEnvironment,
                    options: ScanOptions,
                    session: ScanSession) async -> ModuleOutcome {
        // §5.8: the Simulator is excluded — the host toolchain and any
        // attached debugger install task-level handlers that the stock
        // profile cannot interpret.
        guard !env.isSimulator else {
            return ModuleOutcome(moduleID: Self.moduleID,
                                 result: .unavailable,
                                 note: "Skipped on Simulator — host debugger/toolchain handlers would skew the profile (§5.8).")
        }

        let registered = env.taskExceptionPortMasks()
        switch ExceptionPortLogic.classify(registeredMasks: registered) {
        case .unknown:
            // §6.6: an unreadable surface is an "unknown", not evidence.
            return ModuleOutcome(moduleID: Self.moduleID,
                                 result: .inconclusive,
                                 logLines: ["exception ports: unavailable (mapped to unknown)"],
                                 note: "task_get_exception_ports failed; zero update.")

        case .absent:
            return ModuleOutcome(moduleID: Self.moduleID,
                                 result: .clean,
                                 logLines: ["exception ports: none registered at task level · stock profile"])

        case .handler(let mask):
            let described = ExceptionPortLogic.maskDescription(mask)
            return ModuleOutcome(moduleID: Self.moduleID,
                                 result: .indicators,
                                 evidence: [Evidence(
                                    signalID: "mach.exception_handler",
                                    correlationGroup: "exception_ports",
                                    tier: .strong,
                                    detail: "Task-level Mach exception handler registered (\(described)) — consistent with instrumentation or a debugger")],
                                 logLines: ["exception ports: task-level handler registered (\(described))"])
        }
    }
}
