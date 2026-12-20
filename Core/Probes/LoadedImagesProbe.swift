//
//  LoadedImagesProbe.swift
//  JailbreakChecker
//
//  PF-2 Loaded-Image Probe (`dyld_inventory` correlation group).
//  Faithful port of §6.3 ("LoadedImageProbe.swift"): enumerate the
//  process's loaded images via the public MachO dyld API and classify
//  every path against an allowlist. Any image outside the allowlist is
//  Hard evidence — allowlist-driven, so renamed hooking frameworks are
//  still caught; well-known names only enrich the detail string.
//
//  Public API: `_dyld_image_count` / `_dyld_get_image_name` come from
//  <mach-o/dyld.h> (imported as `MachO`) — a documented, App-Store-safe
//  surface. Classification logic here is pure and unit-testable; the
//  MachO calls live in LiveDeviceEnvironment.
//

import Foundation

// MARK: - PF-2 probe logic (pure, testable)

public enum LoadedImageLogic {

    /// Classification result for one image path.
    public enum ImageFinding: Equatable {
        case legitimate
        case foreign(matchedHooker: String?)
    }

    /// Build the effective allowlist for this device: curated system
    /// prefixes plus the app bundle and its embedded frameworks (§6.3).
    public static func allowlistPrefixes(appBundlePath: String) -> [String] {
        var prefixes = SignalCatalog.loadedImageLegitimatePrefixes
        let appPrefix = appBundlePath.hasSuffix("/") ? appBundlePath : appBundlePath + "/"
        prefixes.append(appPrefix)
        prefixes.append(appPrefix + "Frameworks/")
        return prefixes
    }

    public static func classify(path: String, prefixes: [String]) -> ImageFinding {
        let legitimate = prefixes.contains { path.hasPrefix($0) }
        guard !legitimate else { return .legitimate }
        let name = (path as NSString).lastPathComponent.lowercased()
        let tag = SignalCatalog.knownHookingFrameworks.first {
            name.contains($0.lowercased())
        }
        return .foreign(matchedHooker: tag)
    }
}

// MARK: - Module

public struct LoadedImageModule: DetectionModule {
    public static let moduleID = "images"
    public let title = "Loaded-image audit"
    public let progressWeight = 1.2
    public let isDeepOnly = false

    public init() {}

    public func run(env: any DeviceEnvironment,
                           options: ScanOptions,
                                                  session: ScanSession) async -> ModuleOutcome {
        // §6.3 FP control: Simulator gating (the host loads hundreds of
        // Xcode/launchd images that would all be "foreign").
        guard !env.isSimulator else {
            return ModuleOutcome(moduleID: Self.moduleID,
                                 result: .unavailable,
                                 note: "Skipped on Simulator — host dylibs would skew the allowlist (§6.3).")
        }

        let paths = env.loadedImagePaths()
        let prefixes = LoadedImageLogic.allowlistPrefixes(appBundlePath: env.appBundlePath)

        var evidence: [Evidence] = []
        var logs: [String] = []
        var verbose: [String] = []

        logs.append("dyld inventory: \(paths.count) image(s) mapped")
        verbose.append("  → allowlist: \(prefixes.count) origin prefix(es)")

        for path in paths {
            switch LoadedImageLogic.classify(path: path, prefixes: prefixes) {
            case .legitimate:
                verbose.append("  → allowlisted: \(path)")
            case .foreign(let hooker):
                logs.append("foreign image: \(path)" + (hooker.map { " (matches \($0))" } ?? ""))
                evidence.append(Evidence(
                    signalID: "dyld.foreign_image",
                    correlationGroup: "dyld_inventory",
                    tier: .hard,
                    detail: "Image outside legitimate origins"
                            + (hooker.map { " (matches \($0))" } ?? "") + ": \(path)"))
            }
        }

        if evidence.isEmpty {
            logs.append("allowlist: all mapped images accounted for")
        }
        return ModuleOutcome(moduleID: Self.moduleID,
                             result: evidence.isEmpty ? .clean : .indicators,
                             evidence: evidence,
                             logLines: logs,
                             verboseLines: verbose)
    }
}
