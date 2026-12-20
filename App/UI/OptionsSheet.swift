//
//  OptionsSheet.swift
//  JailbreakChecker
//
//  Options sheet — native recreation of the reference page's bottom
//  sheet. Two toggles apply to the next scan.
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
            .padding(.bottom, 10)

            VStack(spacing: 0) {
                ToggleRowView(title: "Deep Scan",
                              subtitle: "adds extended filesystem and tripwire re-verification steps",
                              isOn: $engine.options.deepScan)
                Rectangle()
                    .fill(AppTheme.divider)
                    .frame(height: 1)
                    .padding(.leading, 14)
                ToggleRowView(title: "Verbose Logs",
                              subtitle: "show detailed probe output in the log box",
                              isOn: $engine.options.verboseLogs)
            }
            .background(
                RoundedRectangle(cornerRadius: AppTheme.groupRadius)
                    .fill(Color.white.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: AppTheme.groupRadius)
                    .strokeBorder(Color.white.opacity(0.07), lineWidth: 1)
            )

            Text("Changes apply to the next scan. No option changes what the probes read — only how much is checked and how much detail is shown.")
                .font(.system(size: 11))
                .foregroundColor(Color(hex: 0x767E8F))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, 12)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 18)
        .background(AppTheme.sheetSurface.ignoresSafeArea())
    }
}

private struct ToggleRowView: View {
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 12) {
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
