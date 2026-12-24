//
//  EvidenceSheet.swift
//  JailbreakChecker
//
//  Post-scan findings page, laid out like Preferences: the verdict with its score, the scoring
//  rules that were applied (independence gate, correlation floor), the
//  device facts, and every module outcome with per-signal findings.
//
//  Every finding is labeled with its tier (Hard / Strong / Weak) and
//  its observation kind (Confirmed = artifact observed, Anomaly =
//  suspicious deviation), satisfying the requirement to distinguish
//  confirmed indicators, suspicious indicators, and inconclusive
//  results. Unavailable/inconclusive modules are listed with their
//  reason — they never silently disappear.
//

import SwiftUI

struct EvidenceSheet: View {
    @ObservedObject var engine: ScanEngine
    let close: () -> Void

    var body: some View {
        ZStack {
            FogBackgroundView().ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Spacer()
                    Button(action: close) {
                        Image(systemName: "xmark").font(.title3).frame(width: 48, height: 48)
                    }
                    .accessibilityLabel("Close findings")
                    .inspectable("Close button", ["type": "Button", "symbol": "xmark"])
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Findings").font(.title2.bold()).padding(.vertical, 12)
                            .inspectable("Findings title", ["type": "Text", "font": "title2 bold"])
                        if let report = engine.report {
                            content(report)
                        } else {
                            Text("No scan report available yet.")
                                .foregroundColor(AppTheme.textBody)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Gutter so the scrollbar never sits on the text.
                    .padding(.trailing, 12)
                }
                // Moves the scrollbar in from the edge of the page.
                .padding(.horizontal, 8)
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: AppTheme.contentMaxWidth)
        }
        .accessibilityAction(.escape, close)
    }

    @ViewBuilder
    private func content(_ report: ScanReport) -> some View {
        let verdict = report.verdict

        row("checkmark.shield", tint: bandColor(verdict.band)) {
            HStack {
                Text(bandTitle(verdict.band))
                Spacer()
                Text(String(format: "%.0f%%", verdict.score * 100))
                    .foregroundColor(bandColor(verdict.band))
            }
            caption("Risk score = P(jailbreak | evidence), combined across \(verdict.independentGroups) independent Strong-or-better evidence group(s) (Weak corroboration is documented in the rules below).")
            caption("Scan duration \(String(format: "%.1f", report.duration)) s · \(modeSummary(report))")
        }
        .inspectable("Verdict", ["type": "Row", "band": bandTitle(verdict.band),
                                 "score": String(format: "%.0f%%", verdict.score * 100),
                                 "color": bandColor(verdict.band).hexString])

        if !verdict.appliedRules.isEmpty {
            row("function") {
                Text("Scoring rules applied")
                ForEach(Array(verdict.appliedRules.enumerated()), id: \.offset) { _, rule in
                    caption(rule)
                }
            }
            .inspectable("Scoring rules", ["type": "Row", "rules": "\(verdict.appliedRules.count)"])
        }

        row("iphone") {
            Text("Device and scan")
            ForEach(report.deviceFacts.sorted(by: { $0.key < $1.key }), id: \.key) { fact in
                HStack(alignment: .top) {
                    caption(fact.key)
                    Spacer()
                    Text(fact.value).font(.caption).multilineTextAlignment(.trailing)
                }
            }
        }
        .inspectable("Device and scan", ["type": "Row", "facts": "\(report.deviceFacts.count)"])

        Label("Findings by scan step", systemImage: "list.bullet")
            .font(.footnote.bold())
            .foregroundColor(AppTheme.textMuted)
            .padding(.top, 20)

        ForEach(report.outcomes, id: \.moduleID) { outcome in
            outcomeRow(outcome)
                .inspectable(title(for: outcome.moduleID), [
                    "type": "Result row", "id": outcome.moduleID,
                    "result": status(for: outcome.result).label,
                    "findings": "\(outcome.evidence.count)",
                ])
        }

        caption("This score is a calibrated estimate from public, read-only signals — not a guarantee. Evasion tools can hide from any client-side probe; use the result as one input in a larger trust decision. See the compliance notes shipped with this app's source for the full assessment.")
            .padding(.vertical, 20)
    }

    private func outcomeRow(_ outcome: ModuleOutcome) -> some View {
        let state = status(for: outcome.result)
        return row(CheckRow.icon(for: outcome.moduleID), tint: state.color) {
            HStack {
                Text(title(for: outcome.moduleID))
                Spacer()
                Text(state.label).font(.caption).foregroundColor(state.color)
            }

            if outcome.evidence.isEmpty {
                caption(emptyStateText(outcome))
            }

            ForEach(Array(outcome.evidence.enumerated()), id: \.offset) { _, item in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        tierLabel(item.tier)
                        observationLabel(item.observation)
                    }
                    .font(.caption2.weight(.bold))
                    Text(item.detail)
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("group: \(item.correlationGroup)")
                        .font(.caption2.monospaced())
                        .foregroundColor(AppTheme.textMuted)
                }
                .padding(.top, 8)
            }

            if let note = outcome.note, !outcome.evidence.isEmpty {
                caption(note)
            }
        }
    }

    // MARK: Row building blocks

    private func row<Content: View>(_ icon: String,
                                    tint: Color = AppTheme.textPrimary,
                                    @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Image(systemName: icon)
                .foregroundColor(tint)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 14)
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundColor(AppTheme.textBody)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func status(for result: ModuleResultKind) -> (label: String, color: Color) {
        switch result {
        case .clean: return ("Clear", AppTheme.stateOk)
        case .indicators: return ("Found", AppTheme.stateBad)
        case .inconclusive: return ("Inconclusive", AppTheme.stateWarn)
        case .unavailable: return ("Unavailable", AppTheme.textMuted)
        case .error: return ("Error", AppTheme.stateWarn)
        }
    }

    private func emptyStateText(_ outcome: ModuleOutcome) -> String {
        switch outcome.result {
        case .clean:
            return "No indicators found. All probes for this step completed with clean results."
        case .inconclusive:
            return "No evidence collected. Some probes returned unknown (unreadable or unavailable) — treated as zero update, never as negative evidence."
        case .unavailable:
            return outcome.note ?? "Step did not run on this device class (hardware-only probe gating)."
        case .error:
            return outcome.note ?? "This step failed unexpectedly; the rest of the scan was unaffected."
        case .indicators:
            return "Indicators found."
        }
    }

    private func tierLabel(_ tier: EvidenceTier) -> some View {
        switch tier {
        case .hard: return Text("HARD").foregroundColor(AppTheme.stateBad)
        case .strong: return Text("STRONG").foregroundColor(AppTheme.stateElevated)
        case .low: return Text("WEAK").foregroundColor(AppTheme.textMuted)
        }
    }

    private func observationLabel(_ kind: ObservationKind) -> some View {
        kind == .observed
            ? Text("CONFIRMED").foregroundColor(AppTheme.stateOk)
            : Text("SUSPICIOUS").foregroundColor(AppTheme.stateWarn)
    }

    // MARK: Text helpers

    /// Scan-mode summary line: base mode plus any experimental checks
    /// that joined the plan, e.g. "deep mode + tripwires". Takes the
    /// report explicitly: as a computed property it referenced `report`
    /// outside its scope (the identifier only exists inside
    /// `content(_:)` and its parameterized helpers), which failed to
    /// compile with "cannot find 'report' in scope".
    private func modeSummary(_ report: ScanReport) -> String {
        var parts = [report.options.deepScan ? "deep mode" : "standard mode"]
        if report.options.tripwireChecks { parts.append("tripwires") }
        if report.options.exceptionPortChecks { parts.append("exception ports") }
        return parts.joined(separator: " + ")
    }

    private func bandColor(_ band: CredenceBand) -> Color {
        switch band {
        case .clean: return AppTheme.stateOk
        case .suspect: return AppTheme.stateWarn
        case .elevated: return AppTheme.stateElevated
        case .hostile: return AppTheme.stateBad
        }
    }

    private func bandTitle(_ band: CredenceBand) -> String {
        switch band {
        case .clean: return "No Jailbreak Detected"
        case .suspect: return "Suspicious Indicators"
        case .elevated: return "Jailbreak Indicators Found"
        case .hostile: return "High-Confidence Jailbreak"
        }
    }

    private func title(for moduleID: String) -> String {
        switch moduleID {
        case EnvironmentProbeModule.moduleID: return EnvironmentProbeModule().title
        case LegacyArtifactsModule.moduleID: return LegacyArtifactsModule().title
        case OverlayAnchorsModule.moduleID: return OverlayAnchorsModule().title
        case ExtendedOverlayModule.moduleID: return ExtendedOverlayModule().title
        case MountIntegrityModule.moduleID: return MountIntegrityModule().title
        case SchemeHandlerModule.moduleID: return SchemeHandlerModule().title
        case LoadedImageModule.moduleID: return LoadedImageModule().title
        case TripwireModule.moduleID: return TripwireModule().title
        case TripwireRecheckModule.moduleID: return TripwireRecheckModule().title
        case ExceptionPortModule.moduleID: return ExceptionPortModule().title
        case AppIntegrityModule.moduleID: return AppIntegrityModule().title
        default: return moduleID
        }
    }
}
