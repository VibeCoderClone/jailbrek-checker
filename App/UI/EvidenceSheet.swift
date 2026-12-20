//
//  EvidenceSheet.swift
//  JailbreakChecker
//
//  Post-scan evidence sheet: the verdict with its score, the scoring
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
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let report = engine.report {
                content(report)
            } else {
                Text("No scan report available yet.")
                    .foregroundColor(AppTheme.textMuted)
            }
        }
        .background(AppTheme.pageBackground.ignoresSafeArea())
    }

    private func content(_ report: ScanReport) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {

                // Verdict banner.
                verdictBanner(report)
                    .padding(.top, 8)

                // Rules the scorer applied (transparency, §5.7).
                if !report.verdict.appliedRules.isEmpty {
                    ruleList(report.verdict.appliedRules)
                }

                factsCard(report.deviceFacts)

                Text("Findings by scan step")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(AppTheme.textPrimary)
                    .padding(.top, 4)

                ForEach(report.outcomes, id: \.moduleID) { outcome in
                    OutcomeCardView(outcome: outcome)
                }

                disclaimer
                    .padding(.bottom, 24)
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: Sections

    private func verdictBanner(_ report: ScanReport) -> some View {
        let verdict = report.verdict
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Circle()
                    .fill(bandColor(verdict.band))
                    .frame(width: 10, height: 10)
                    .shadow(color: bandColor(verdict.band).opacity(0.6), radius: 5)
                Text(bandTitle(verdict.band))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(AppTheme.textPrimary)
                Spacer()
                Text(String(format: "%.0f%%", verdict.score * 100))
                    .font(.system(size: 17, weight: .semibold, design: .monospaced))
                    .foregroundColor(bandColor(verdict.band))
            }

            Text("Risk score = P(jailbreak | evidence), combined across \(verdict.independentGroups) independent Strong-or-better evidence group(s) (Weak corroboration is documented in the rules below).")
                .font(.system(size: 12))
                .foregroundColor(AppTheme.textBody)
                .fixedSize(horizontal: false, vertical: true)

            Text("Scan duration \(String(format: "%.1f", report.duration)) s · \(modeSummary(report))")
                .font(.system(size: 11))
                .foregroundColor(AppTheme.textFine)
        }
        .padding(16)
        .background(cardBackground)
    }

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

    private func ruleList(_ rules: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Scoring rules applied")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(AppTheme.textPrimary)
            ForEach(Array(rules.enumerated()), id: \.offset) { _, rule in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "func")
                        .font(.system(size: 11))
                        .foregroundColor(Color(hex: 0x6E7A8C))
                        .padding(.top, 2)
                    Text(rule)
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.textBody)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
    }

    private func factsCard(_ facts: [String: String]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(facts.sorted(by: { $0.key < $1.key }).enumerated()),
                    id: \.offset) { index, pair in
                HStack {
                    Text(pair.key)
                        .font(.system(size: 13))
                        .foregroundColor(AppTheme.textMuted)
                    Spacer()
                    Text(pair.value)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(AppTheme.textPrimary)
                        .multilineTextAlignment(.trailing)
                }
                .padding(.init(top: 9, leading: 14, bottom: 9, trailing: 14))
                if index < facts.count - 1 {
                    Rectangle().fill(AppTheme.divider).frame(height: 1)
                        .padding(.leading, 14)
                }
            }
        }
        .background(cardBackground)
    }

    private var disclaimer: some View {
        Text("This score is a calibrated estimate from public, read-only signals — not a guarantee. Evasion tools can hide from any client-side probe; use the result as one input in a larger trust decision. See the compliance notes shipped with this app's source for the full assessment.")
            .font(.system(size: 11))
            .foregroundColor(AppTheme.textFine)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 6)
    }

    // MARK: Styling helpers

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: AppTheme.cardRadius)
            .fill(AppTheme.cardSurface)
            .overlay(
                RoundedRectangle(cornerRadius: AppTheme.cardRadius)
                    .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
            )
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
}

// MARK: - One module's outcome card

struct OutcomeCardView: View {
    let outcome: ModuleOutcome

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                resultBadge
                Text(title(for: outcome.moduleID))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(AppTheme.textPrimary)
                Spacer()
            }

            if outcome.evidence.isEmpty {
                Text(emptyStateText)
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.textBody)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ForEach(Array(outcome.evidence.enumerated()), id: \.offset) { _, item in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        tierChip(item.tier)
                        observationChip(item.observation)
                    }
                    Text(item.detail)
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("group: \(item.correlationGroup)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundColor(AppTheme.textFine)
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.white.opacity(0.04))
                )
            }

            if let note = outcome.note, !outcome.evidence.isEmpty {
                Text(note)
                    .font(.system(size: 11))
                    .foregroundColor(AppTheme.textMuted)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: AppTheme.cardRadius)
                .fill(AppTheme.cardSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: AppTheme.cardRadius)
                        .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                )
        )
    }

    private var resultBadge: some View {
        HStack(spacing: 6) {
            switch outcome.result {
            case .clean:
                Image(systemName: "checkmark.circle.fill").foregroundColor(AppTheme.stateOk)
            case .indicators:
                Image(systemName: "xmark.circle.fill").foregroundColor(AppTheme.stateBad)
            case .inconclusive:
                Image(systemName: "exclamationmark.circle.fill").foregroundColor(AppTheme.stateElevated)
            case .unavailable:
                Image(systemName: "minus.circle").foregroundColor(Color(hex: 0x7A8394))
            case .error:
                Image(systemName: "exclamationmark.triangle.fill").foregroundColor(AppTheme.stateBad)
            }
        }
        .font(.system(size: 15))
    }

    private var emptyStateText: String {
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

    private func tierChip(_ tier: EvidenceTier) -> some View {
        let (text, color): (String, Color) = {
            switch tier {
            case .hard: return ("HARD", AppTheme.stateBad)
            case .strong: return ("STRONG", AppTheme.stateElevated)
            case .low: return ("WEAK", AppTheme.textMuted)
            }
        }()
        return Text(text)
            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
            .foregroundColor(color)
            .padding(.init(top: 3, leading: 7, bottom: 3, trailing: 7))
            .background(Capsule().fill(color.opacity(0.14)))
            .overlay(Capsule().strokeBorder(color.opacity(0.35), lineWidth: 1))
    }

    private func observationChip(_ kind: ObservationKind) -> some View {
        let (text, color): (String, Color) = kind == .observed
            ? ("CONFIRMED", AppTheme.stateOk)
            : ("SUSPICIOUS", AppTheme.stateWarn)
        return Text(text)
            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
            .foregroundColor(color)
            .padding(.init(top: 3, leading: 7, bottom: 3, trailing: 7))
            .background(Capsule().fill(color.opacity(0.14)))
            .overlay(Capsule().strokeBorder(color.opacity(0.35), lineWidth: 1))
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
