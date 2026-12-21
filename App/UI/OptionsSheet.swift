//
//  OptionsSheet.swift
//  JailbreakChecker
//
//  Options sheet — native recreation of the reference page's bottom
//  sheet, extended with an Experimental section.
//
//  Layout (icon badges mirror the top-bar settings button):
//    - Scan mode: Deep Scan, Verbose Logs.
//    - Experimental: the heuristic probe families whose reliability is
//      not hardware-validated yet (PF-4 tripwires, PF-8 exception
//      ports). Off by default; each toggle explains what can go wrong.
//
//  The reference page's third toggle ("Simulate Detection — force a
//  positive result for demo purposes") is intentionally absent: a
//  shipped scanner must never be able to fabricate results (App Store
//  compliance and the app's own trust model). See COMPLIANCE.md.
//

import SwiftUI

struct OptionsSheet: View {
    @ObservedObject var engine: ScanEngine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Options")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(AppTheme.textPrimary)
                Spacer()
                Button("Done") { dismiss() }
                    .font(.system(size: 15, weight: .semibold))
                    .tint(Color(hex: 0x0A84FF))
            }
            .padding(.horizontal, 4)
            .padding(.top, 4)
            .padding(.bottom, 6)

            SectionHeaderView(icon: "slider.horizontal.3", title: "Scan mode")
                .padding(.top, 12)
                .padding(.bottom, 8)

            optionGroup {
                ToggleRowView(icon: "scope",
                              title: "Deep Scan",
                              subtitle: "adds an extended filesystem sweep — and a tripwire re-check when tripwires are enabled",
                              isOn: $engine.options.deepScan)
                Rectangle()
                    .fill(AppTheme.divider)
                    .frame(height: 1)
                    .padding(.leading, 58)
                ToggleRowView(icon: "doc.plaintext",
                              title: "Verbose Logs",
                              subtitle: "show detailed probe output in the log box",
                              isOn: $engine.options.verboseLogs)
            }

            SectionHeaderView(icon: "testtube.2", title: "Experimental", tint: Color(hex: 0xFFD60A))
                .padding(.top, 20)
                .padding(.bottom, 8)

            NoteRowView(icon: "exclamationmark.triangle.fill",
                        text: "Unvalidated heuristics — they can miss real jailbreaks or flag a clean device. Hits are scored like any other probe.")
                .padding(.bottom, 8)

            optionGroup {
                ToggleRowView(icon: "link",
                              title: "Hook Tripwires",
                              subtitle: "reads libc prologues for hook patches (PF-4) — legit branch-shaped code can fire it",
                              isOn: $engine.options.tripwireChecks)
                Rectangle()
                    .fill(AppTheme.divider)
                    .frame(height: 1)
                    .padding(.leading, 58)
                ToggleRowView(icon: "waveform.path.ecg",
                              title: "Exception-port Audit",
                              subtitle: "self-inspects Mach exception ports for instrumentation (PF-8) — needs hardware validation",
                              isOn: $engine.options.exceptionPortChecks)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 18)
        .background(AppTheme.sheetSurface.ignoresSafeArea())
    }

    // MARK: Building blocks

    /// One rounded option card. Real Liquid Glass on iOS 26+, the
    /// flat translucent card look on earlier OS versions.
    ///
    /// The content MUST be collected into a single VStack first: applied
    /// straight to the @ViewBuilder closure's Group, SwiftUI modifiers
    /// attach to each child individually, so every row (and the divider)
    /// got its own identical rounded shape instead of one combined card
    /// with shared outer corners.
    @ViewBuilder
    private func optionGroup(@ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0) {
            content()
        }
        .liquidGlass(in: RoundedRectangle(cornerRadius: AppTheme.groupRadius),
                     fallbackFill: Color.white.opacity(0.05),
                     fallbackBorder: Color.white.opacity(0.07))
    }
}

// MARK: - Section header (icon + title)

private struct SectionHeaderView: View {
    let icon: String
    let title: String
    var tint: Color = AppTheme.textMuted

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(tint)
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .tracking(0.6)
                .textCase(.uppercase)
                .foregroundColor(AppTheme.textMuted)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Fine print with leading icon

private struct NoteRowView: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundColor(Color(hex: 0xFFD60A).opacity(0.8))
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 11.5))
                .foregroundColor(Color(hex: 0x8A92A2))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Toggle row (icon badge + labels + switch)

private struct ToggleRowView: View {
    let icon: String
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(Color(hex: 0xC6CCDA))
                .frame(width: 32, height: 32)
                .background(
                    Circle()
                        .fill(Color.white.opacity(0.07))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
                )
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundColor(AppTheme.textPrimary)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundColor(Color(hex: 0x8A92A2))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(SwitchToggleStyle(tint: AppTheme.stateOk))
                .accessibilityLabel(title)
        }
        .padding(.init(top: 12, leading: 14, bottom: 12, trailing: 14))
    }
}
