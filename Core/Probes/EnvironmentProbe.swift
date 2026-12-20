//
//  EnvironmentProbe.swift
//  JailbreakChecker
//
//  PF-6 Environment Marker Probe (`env_context` correlation group) —
//  §6.4 ("EnvironmentMarkerProbe.swift") plus the PF-6 mount-flag
//  check (§5.4: "rootful mount-flag check (real-device gated). All
//  Weak; they corroborate, never decide.").
//
//  Zero negative power: presence-only checks. A missing marker is
//  "unknown", never evidence of cleanliness. The device-facts
//  collection in this step is informational (log lines + report
//  metadata) and never produces evidence.
//

import Foundation

// MARK: - Module: device state + environment markers

public struct EnvironmentProbeModule: DetectionModule {
    public static let moduleID = "env"
    public let title = "Reading device state"
    public let progressWeight = 0.9
    public let isDeepOnly = false

    public init() {}

    public func run(env: any DeviceEnvironment,
                    options: ScanOptions,
                    session: ScanSession) async -> ModuleOutcome {
        var evidence: [Evidence] = []
        var logs: [String] = []
        var verbose: [String] = []

        // Informational device facts — rendered in logs and the report,
        // never scored (§6.4: presence-only, zero negative power).
        let machine = env.sysctlString("hw.machine")
        let osVersion = env.sysctlString("kern.osversion")
        let osRelease = env.sysctlString("kern.osrelease")
        logs.append("device: \(machine ?? "unknown") · iOS \(osVersion ?? "?") (\(osRelease ?? "?"))")
        verbose.append("  → hw.machine=\(machine ?? "?") kern.osrelease=\(osRelease ?? "?")")
        if env.isSimulator {
            logs.append("device class: iOS Simulator — hardware-only probes are gated off (§5.8)")
        }

        // PF-6 marker: Dopamine's injection marker (§6.4, ref 10).
        for key in SignalCatalog.environmentMarkers {
            if env.environmentValue(forKey: key) != nil {
                logs.append("env: \(key) present in launch environment")
                evidence.append(Evidence(
                    signalID: "env.jb_root_path",
                    correlationGroup: "env_context",
                    tier: .low,
                    detail: "\(key) present in launch environment"))
            } else {
                verbose.append("  → \(key): not set")
            }
        }

        return ModuleOutcome(moduleID: Self.moduleID,
                             result: evidence.isEmpty ? .clean : .indicators,
                             evidence: evidence,
                             logLines: logs,
                             verboseLines: verbose)
    }
}

// MARK: - Module: root filesystem integrity (mount flags)

public struct MountIntegrityModule: DetectionModule {
    public static let moduleID = "mount"
    public let title = "Root filesystem integrity"
    public let progressWeight = 0.7
    public let isDeepOnly = false

    public init() {}

    public func run(env: any DeviceEnvironment,
                    options: ScanOptions,
                    session: ScanSession) async -> ModuleOutcome {
        // Real-device gated (§5.4 PF-6): the Simulator's mount table is
        // the host's and would be meaningless.
        guard !env.isSimulator else {
            return ModuleOutcome(moduleID: Self.moduleID,
                                 result: .unavailable,
                                 note: "Skipped on Simulator — mount table is the host's (§5.8).")
        }

        guard let writable = env.rootFilesystemIsWritable() else {
            // §6.6 error mapping: unavailable mount table → unknown.
            return ModuleOutcome(moduleID: Self.moduleID,
                                 result: .inconclusive,
                                 logLines: ["mount table: unavailable (mapped to unknown)"],
                                 note: "getfsstat returned no usable mount table; zero update.")
        }

        if writable {
            let evidence = Evidence(
                signalID: "env.rootfs_writable",
                correlationGroup: "env_context",
                tier: .low,
                observation: .anomaly,
                detail: "Root filesystem mount is writable (stock profile is read-only)")
            return ModuleOutcome(moduleID: Self.moduleID,
                                 result: .indicators,
                                 evidence: [evidence],
                                 logLines: ["rootfs: mounted WRITABLE — deviates from stock profile"])
        } else {
            return ModuleOutcome(moduleID: Self.moduleID,
                                 result: .clean,
                                 logLines: ["rootfs: mounted read-only · stock profile"])
        }
    }
}

// MARK: - Module: app integrity & attestation (informational)

/// Informational step covering the surfaces this build deliberately
/// does NOT score:
///
/// - PF-5 `csops` code-signing flags: omitted because `<sys/codesign.h>`
///   is not shipped in the iOS SDK — probing would require a
///   hand-declared prototype for an undocumented symbol, which the
///   strict App Store compliance constraint forbids (COMPLIANCE.md).
/// - PF-7 App Attest: the hardware-anchored backstop needs the
///   server-side verification component (§6.5); without it, an
///   attestation result cannot be trusted either way, and the report is
///   explicit that absence of attestation infrastructure must never
///   lower the score. So this step reports capability only.
public struct AppIntegrityModule: DetectionModule {
    public static let moduleID = "integrity"
    public let title = "App integrity & attestation"
    public let progressWeight = 0.6
    public let isDeepOnly = false

    public init() {}

    public func run(env: any DeviceEnvironment,
                    options: ScanOptions,
                    session: ScanSession) async -> ModuleOutcome {
        var logs: [String] = []
        var verbose: [String] = []

        if env.embeddedMobileProvisionPresent {
            logs.append("build: embedded provisioning profile present (non-App-Store build)")
            verbose.append("  → embedded.mobileprovision found in bundle root")
        } else {
            logs.append("build: no embedded provisioning profile (consistent with App Store distribution)")
        }

        switch env.appAttestSupported {
        case .some(true):
            logs.append("App Attest: supported by this device")
            verbose.append("  → DCAppAttestService.isSupported = true; server verification component not part of this build")
        case .some(false):
            logs.append("App Attest: not supported on this device class")
            verbose.append("  → DCAppAttestService.isSupported = false")
        case .none:
            logs.append("App Attest: unavailable (DeviceCheck service unreachable)")
        }

        logs.append("csops code-signing flags: not probed (public-API constraint — see COMPLIANCE.md)")

        // Sanity: the running bundle must exist. A missing bundle path
        // would indicate a deeply unusual environment — mapped to
        // unknown (inconclusive), never scored (§6.6).
        let bundleOK = env.fileExists(env.appBundlePath)
        verbose.append("  → bundle path: \(env.appBundlePath) (\(bundleOK ? "stat OK" : "stat failed"))")

        return ModuleOutcome(moduleID: Self.moduleID,
                             result: bundleOK ? .clean : .inconclusive,
                             logLines: logs,
                             verboseLines: verbose,
                             note: bundleOK
                                   ? "Informational step — produces no scored evidence (see COMPLIANCE.md)."
                                   : "Bundle path unreadable — mapped to unknown (zero update).")
    }
}
