//
//  SchemeHandlerProbe.swift
//  JailbreakChecker
//
//  PF-3 Scheme Handler Probe (`url_scheme` correlation group).
//  Faithful port of §6.4 ("SchemeHandlerProbe.swift"): query the
//  declared package-manager schemes via canOpenURL and apply the
//  two-hit rule — two or more hits → Strong; a single hit → Weak
//  (kills single-scheme collisions).
//
//  App Store compliance: the schemes queried here are exactly the ones
//  declared in LSApplicationQueriesSchemes (Support/Info.plist); the
//  declaration limit is 50 and this app uses 5. canOpenURL never
//  launches anything — it only asks LaunchServices whether a handler
//  exists.
//

import Foundation

// MARK: - PF-3 probe logic (pure, testable)

public enum SchemeHandlerLogic {

    /// Evidence tier for a set of scheme hits (two-hit rule, §6.4).
    public static func tierForHits(_ hits: [String]) -> EvidenceTier? {
        guard !hits.isEmpty else { return nil }
        return hits.count >= 2 ? .strong : .low
    }
}

// MARK: - Module

public struct SchemeHandlerModule: DetectionModule {
    public static let moduleID = "schemes"
    public let title = "Scheme handlers"
    public let progressWeight = 0.8
    public let isDeepOnly = false

    public init() {}

    public func run(env: any DeviceEnvironment,
                           options: ScanOptions,
                                                  session: ScanSession) async -> ModuleOutcome {
        var hits: [String] = []
        var verbose: [String] = []

        for scheme in SignalCatalog.urlSchemes {
            // canOpenURL semantics unchanged since iOS 9 (§5.8); the
            // live implementation hops to the main actor for this call.
            let openable = await env.canOpenURLScheme(scheme)
            if openable {
                hits.append(scheme)
                verbose.append("  → \(scheme):// handler present")
            } else {
                verbose.append("  → \(scheme):// no handler")
            }
        }

        let logs: [String]
        if hits.isEmpty {
            logs = ["schemes: no package-manager handlers registered"]
        } else {
            logs = ["schemes: handlers for " + hits.joined(separator: ", ")]
        }

        guard let tier = SchemeHandlerLogic.tierForHits(hits) else {
            return ModuleOutcome(moduleID: Self.moduleID,
                                 result: .clean,
                                 logLines: logs,
                                 verboseLines: verbose)
        }

        let evidence = Evidence(
            signalID: "scheme.handlers",
            correlationGroup: "url_scheme",
            tier: tier,
            detail: "Handlers for: " + hits.joined(separator: ", ")
                    + (hits.count < 2 ? " (single hit — collision caveat)" : ""))

        return ModuleOutcome(moduleID: Self.moduleID,
                             result: .indicators,
                             evidence: [evidence],
                             logLines: logs,
                             verboseLines: verbose)
    }
}
