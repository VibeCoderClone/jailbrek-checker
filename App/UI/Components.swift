import SwiftUI
import UIKit

extension ScanEngine {
    /// Every planned check, merged with live results.
    var rows: [StepDisplay] {
        if phase == .completed { return steps }
        return plannedSteps.map { p in steps.first { $0.id == p.id } ?? p }
    }
}

private struct Wave: Shape {
    var ok, run, bad: Double
    let phase: Double
    var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
        get { .init(ok, .init(run, bad)) }
        set { ok = newValue.first; run = newValue.second.first; bad = newValue.second.second }
    }
    func path(in r: CGRect) -> Path {
        var p = Path()
        for i in 1...63 {
            let x = Double(i)
            let env = exp(-pow((x - 32) / 19, 2))
            let y = 16 + ok * 3 * sin(x / 6 + phase * 0.35) + run * 7 * sin(x * 0.4 + phase)
                + bad * 13 * env * sin(x * 0.62 + phase * 0.7)
            let pt = CGPoint(x: x, y: y)
            if i == 1 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        return p
    }
}

struct CheckRow: View {
    let step: StepDisplay
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 8) {
            TimelineView(.animation(paused: reduceMotion)) { t in
                Wave(ok: step.state == .done ? 1 : 0, run: step.state == .running ? 1 : 0,
                     bad: step.state == .indicators ? 1 : 0,
                     phase: reduceMotion ? 0 : t.date.timeIntervalSinceReferenceDate * 9.09)
                    .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            .frame(width: 64, height: 32)
            .opacity(step.state == .pending ? 0.4 : 1)
            Image(systemName: Self.icon(for: step.id)).foregroundColor(color).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(step.title).font(.footnote)
                Text(label).font(.caption2).foregroundColor(color)
            }
            Spacer(minLength: 0)
        }
        .animation(.easeOut(duration: 0.5), value: step.state)
        .accessibilityElement(children: .combine)
    }

    private var label: String {
        switch step.state {
        case .pending: return "Waiting"
        case .running: return "Checking"
        case .done: return "Clear"
        case .indicators: return "Found"
        case .inconclusive: return "Inconclusive"
        case .unavailable: return "Unavailable"
        case .error: return "Error"
        }
    }

    private var color: Color {
        switch step.state {
        case .pending, .unavailable: return Color(hex: 0x6F8C8E)
        case .running: return Color(hex: 0x7CC7E8)
        case .done: return AppTheme.stateOk
        case .indicators: return AppTheme.stateBad
        case .inconclusive, .error: return AppTheme.stateWarn
        }
    }

    static func icon(for moduleID: String) -> String {
        switch moduleID {
        case EnvironmentProbeModule.moduleID: return "iphone"
        case LegacyArtifactsModule.moduleID: return "shippingbox"
        case OverlayAnchorsModule.moduleID, ExtendedOverlayModule.moduleID: return "folder"
        case MountIntegrityModule.moduleID: return "lock"
        case SchemeHandlerModule.moduleID: return "link"
        case LoadedImageModule.moduleID: return "square.stack.3d.up"
        case AppIntegrityModule.moduleID: return "checkmark.shield"
        default: return "waveform.path.ecg"
        }
    }
}

/// Verbose log, opened from the main screen when enabled.
struct LogSheet: View {
    let entries: [LogEntry]

    /// "scroll" is the script icon; fall back if this OS lacks the symbol.
    private var headerIcon: String {
        UIImage(systemName: "scroll") == nil ? "doc.plaintext" : "scroll"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label("Verbose Logs", systemImage: headerIcon)
                .font(.title2.bold())
                .foregroundColor(AppTheme.textPrimary)
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .padding(.bottom, 12)
                .accessibilityAddTraits(.isHeader)
            logList
        }
        .background(AppTheme.pageBackground.ignoresSafeArea())
    }

    private var logList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(entries) { e in
                    Text(String(format: "[%5.1fs] ", e.time) + e.text)
                        .foregroundColor(e.level == .bad ? AppTheme.stateBad
                                         : e.level == .ok ? AppTheme.stateOk : AppTheme.textBody)
                }
            }
            .font(.system(size: 12, design: .monospaced))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
    }
}
