//
//  FilesystemOverlayProbe.swift
//  JailbreakChecker
//
//  PF-1 Filesystem Overlay Probe (`file_api` correlation group).
//  Faithful port of §6.3 of the research document, split into three
//  scan steps:
//
//    1. OverlayAnchorsModule   — rootless anchor set with content
//       validation (defeats the empty-decoy pattern).
//    2. LegacyArtifactsModule  — legacy rootful artifact paths
//       (secondary set, low weight, aging population §5.4).
//    3. ExtendedOverlayModule  — deep-scan extension (rare artifacts +
//       dangling-symlink checks).
//
//  All filesystem surfaces are stat/readdir-class public API
//  (FileManager). On stock hardware every probe simply returns
//  "absent"; nothing is written, mounted, or executed.
//

import Foundation

// MARK: - PF-1 probe logic (pure, testable)

/// Shared PF-1 classification. Mirrors §6.3 exactly.
public enum FilesystemOverlayLogic {

    /// Classify one anchor path.
    /// - `.strong`: anchor directory with ≥2 content markers, or the
    ///   TweakInject anchor (which is itself the marker).
    /// - `.low/.anomaly`: directory exists but lacks expected content —
    ///   the documented decoy-suspect case.
    /// - `.unknown`: path exists but its listing is unreadable — mapped
    ///   to "unknown", not evidence (§6.6 error mapping).
    public enum AnchorFinding: Equatable {
        case strong(markers: Int, path: String)
        case decoySuspect(markers: Int, path: String)
        case unknown(path: String)
        case absent
    }

    public static func classifyAnchor(_ path: String,
                                      env: any DeviceEnvironment) -> AnchorFinding {
        var isDir = false
        let exists = env.fileExists(path)
        if exists { isDir = env.isDirectory(path) }
        guard exists, isDir else { return .absent }

        // §6.6: an unreadable directory is an "unknown", not evidence.
        guard let children = env.directoryContents(path) else {
            return .unknown(path: path)
        }

        let markers = children.filter { child in
            SignalCatalog.rootContentMarkers.contains {
                child.lowercased().hasPrefix($0.lowercased())
            }
        }.count

        // §6.3: ≥2 content markers validate the root. The TweakInject
        // anchor is its own marker — but only when it actually holds
        // something: a hiding tool can plant the bare directory name
        // exactly like the empty-decoy pattern this check exists to
        // defeat, so an empty TweakInject stays a decoy suspect.
        if markers >= 2 {
            return .strong(markers: markers, path: path)
        }
        if path.hasSuffix("TweakInject"), !children.isEmpty {
            return .strong(markers: markers, path: path)
        }
        return .decoySuspect(markers: markers, path: path)
    }
}

// MARK: - Module 1: rootless anchors

public struct OverlayAnchorsModule: DetectionModule {
    public static let moduleID = "overlay"
    public let title = "Scanning /var/jb anchors"
    public let progressWeight = 1.1
    public let isDeepOnly = false

    public init() {}

    public func run(env: any DeviceEnvironment,
                           options: ScanOptions,
                                                  session: ScanSession) async -> ModuleOutcome {
        // §5.8: the Simulator never contributes evidence (its host
        // filesystem maps these paths differently).
        guard !env.isSimulator else {
            return ModuleOutcome(
                moduleID: Self.moduleID,
                result: .unavailable,
                note: "Skipped on Simulator — hardware-only probe (§5.8).")
        }

        var evidence: [Evidence] = []
        var logs: [String] = []
        var verbose: [String] = []
        var unknowns = 0

        for path in SignalCatalog.filesystemAnchors {
            let finding = FilesystemOverlayLogic.classifyAnchor(path, env: env)
            switch finding {
            case .absent:
                logs.append("anchor: \(path) — absent")
                verbose.append("  → stat: ENOENT")
            case .unknown:
                unknowns += 1
                logs.append("anchor: \(path) — unreadable (mapped to unknown)")
            case .strong(let markers, let hit):
                logs.append("anchor: \(hit) — present, \(markers) content marker(s)")
                evidence.append(Evidence(
                    signalID: "fs.overlay.root",
                    correlationGroup: "file_api",
                    tier: .strong,
                    detail: "Overlay anchor with \(markers) content marker(s): \(hit)"))
            case .decoySuspect(let markers, let hit):
                logs.append("anchor: \(hit) — present but lacks expected content")
                evidence.append(Evidence(
                    signalID: "fs.overlay.decoy_suspect",
                    correlationGroup: "file_api",
                    tier: .low,
                    observation: .anomaly,
                    detail: "Directory exists but lacks expected content (\(markers) marker(s)): \(hit)"))
            }
        }

        let result: ModuleResultKind =
            evidence.isEmpty ? (unknowns > 0 ? .inconclusive : .clean) : .indicators
        return ModuleOutcome(moduleID: Self.moduleID,
                             result: result,
                             evidence: evidence,
                             logLines: logs,
                             verboseLines: verbose,
                             note: unknowns > 0 && evidence.isEmpty
                                   ? "Some anchors could not be read; treated as unknown (zero update)."
                                   : nil)
    }
}

// MARK: - Module 2: legacy rootful artifacts

public struct LegacyArtifactsModule: DetectionModule {
    public static let moduleID = "legacy"
    public let title = "Package manager artifacts"
    public let progressWeight = 1.0
    public let isDeepOnly = false

    public init() {}

    public func run(env: any DeviceEnvironment,
                           options: ScanOptions,
                                                  session: ScanSession) async -> ModuleOutcome {
        guard !env.isSimulator else {
            return ModuleOutcome(moduleID: Self.moduleID,
                                 result: .unavailable,
                                 note: "Skipped on Simulator — hardware-only probe (§5.8).")
        }

        var evidence: [Evidence] = []
        var logs: [String] = []
        var verbose: [String] = []

        for (path, label) in SignalCatalog.legacyArtifactPaths {
            if env.fileExists(path) {
                logs.append("lookup: \(path) — present (\(label))")
                // Secondary set: low tier per §5.4 PF-1 ("low weight,
                // aging population"). Corroboration only.
                evidence.append(Evidence(
                    signalID: "fs.overlay.legacy",
                    correlationGroup: "file_api",
                    tier: .low,
                    detail: "Legacy rootful artifact present: \(label) at \(path)"))
            } else {
                logs.append("lookup: \(path) — absent")
                verbose.append("  → \(label): not found")
            }
        }

        return ModuleOutcome(moduleID: Self.moduleID,
                             result: evidence.isEmpty ? .clean : .indicators,
                             evidence: evidence,
                             logLines: logs,
                             verboseLines: verbose)
    }
}

// MARK: - Module 3 (deep): extended sweep + dangling symlinks

public struct ExtendedOverlayModule: DetectionModule {
    public static let moduleID = "overlay-deep"
    public let title = "Extended overlay sweep"
    public let progressWeight = 0.9
    public let isDeepOnly = true

    public init() {}

    public func run(env: any DeviceEnvironment,
                           options: ScanOptions,
                                                  session: ScanSession) async -> ModuleOutcome {
        guard !env.isSimulator else {
            return ModuleOutcome(moduleID: Self.moduleID,
                                 result: .unavailable,
                                 note: "Skipped on Simulator — hardware-only probe (§5.8).")
        }

        var evidence: [Evidence] = []
        var logs: [String] = []
        var verbose: [String] = []

        for (path, label) in SignalCatalog.extendedArtifactPaths {
            if env.fileExists(path) {
                logs.append("probe: \(path) — present (\(label))")
                evidence.append(Evidence(
                    signalID: "fs.overlay.legacy",
                    correlationGroup: "file_api",
                    tier: .low,
                    detail: "Extended artifact present: \(label) at \(path)"))
            } else {
                verbose.append("  → \(path): absent")
            }
        }

        // Dangling-symlink checks: hiding tools sometimes strip the
        // target but leave the anchor link behind (§6.3 decoy note).
        for path in SignalCatalog.symlinkCheckPaths {
            if !env.fileExists(path), env.isSymlink(path) {
                logs.append("symlink: \(path) — dangling link present")
                evidence.append(Evidence(
                    signalID: "fs.overlay.dangling_symlink",
                    correlationGroup: "file_api",
                    tier: .low,
                    observation: .anomaly,
                    detail: "Dangling symlink at \(path): target removed, link remains"))
            }
        }

        if evidence.isEmpty {
            logs.append("extended sweep: no additional artifacts")
        }
        return ModuleOutcome(moduleID: Self.moduleID,
                             result: evidence.isEmpty ? .clean : .indicators,
                             evidence: evidence,
                             logLines: logs,
                             verboseLines: verbose)
    }
}
