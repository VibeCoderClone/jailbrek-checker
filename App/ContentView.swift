import SwiftUI

struct ContentView: View {
    @StateObject private var engine = ScanEngine()
    @State private var showOptions = false
    @State private var showEvidence = false
    @State private var showLogs = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let environment = LiveDeviceEnvironment()

    var body: some View {
        ZStack {
            FogBackgroundView().ignoresSafeArea()
                .environment(\.inspectionHidden, overlayShown || showLogs)
            main
                .environment(\.inspectionHidden, overlayShown || showLogs)
                .opacity(overlayShown ? 0 : 1)
                .scaleEffect(overlayShown && !reduceMotion ? 0.92 : 1)
                .accessibilityHidden(overlayShown)
            if showOptions {
                OptionsSheet(engine: engine) { showOptions = false }
                    .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 1.08)))
                    .zIndex(1)
            }
            if showEvidence {
                EvidenceSheet(engine: engine) { showEvidence = false }
                    .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 1.08)))
                    .zIndex(1)
            }
        }
        .animation(reduceMotion ? nil : .timingCurve(0.2, 0.8, 0.3, 1, duration: 0.45), value: overlayShown)
        .foregroundColor(AppTheme.textPrimary)
        .sheet(isPresented: $showLogs) { LogSheet(entries: engine.logs) }
    }

    /// True while a full-screen page covers the main screen.
    private var overlayShown: Bool { showOptions || showEvidence }

    private var main: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Spacer()
                Button { showOptions = true } label: {
                    Image(systemName: "slider.horizontal.3").font(.title3).frame(width: 48, height: 48)
                }
                .accessibilityLabel("Options")
                .inspectable("Options button", ["type": "Button", "symbol": "slider.horizontal.3",
                                                "opens": "Preferences"])
            }
            Text(engine.statusText).font(.title2.bold()).foregroundColor(titleColor)
                .inspectable("Status title", ["type": "Text", "text": engine.statusText,
                                              "font": "title2 bold", "color": titleColor.hexString])
            Text(subtitle).font(.subheadline).foregroundColor(AppTheme.textBody)
                .inspectable("Status detail", ["type": "Text", "text": subtitle, "font": "subheadline",
                                               "color": AppTheme.textBody.hexString])
            HStack {
                Text(summary)
                    .inspectable("Check count", ["type": "Text", "text": summary])
                Spacer()
                if engine.options.verboseLogs && !engine.logs.isEmpty {
                    Button("Log") { showLogs = true }
                        .inspectable("Log button", ["type": "Button", "opens": "Verbose Logs"])
                        .padding(.trailing, 8)
                }
                if engine.evidenceAvailable {
                    Button { showEvidence = true } label: {
                        HStack(spacing: 4) { Text("View findings"); Image(systemName: "chevron.right") }
                    }
                    .inspectable("View findings", ["type": "Button", "opens": "Findings"])
                }
            }
            .font(.subheadline.weight(.semibold))

            ChecksList(rows: engine.rows)
                .layoutPriority(1)
            Spacer(minLength: 0)

            Button {
                if engine.phase == .running { engine.cancelScan() }
                else { engine.startScan(env: environment) }
            } label: {
                Label(buttonTitle, systemImage: engine.phase == .running ? "stop.fill" : "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(Capsule().fill(engine.phase == .running ? AppTheme.quiet : AppTheme.textPrimary))
                    .foregroundColor(engine.phase == .running ? AppTheme.textPrimary : AppTheme.pageBackground)
            }
            .buttonStyle(PressableButtonStyle())
            .inspectable("Scan button", [
                "type": "Button", "title": buttonTitle, "shape": "Capsule",
                "fill": (engine.phase == .running ? AppTheme.quiet : AppTheme.textPrimary).hexString,
            ])
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
        .frame(maxWidth: AppTheme.contentMaxWidth)
    }

    private var titleColor: Color {
        switch engine.statusColorKind {
        case .neutral, .running: return AppTheme.textPrimary
        default: return engine.statusColorKind.color
        }
    }
    private var subtitle: String {
        switch engine.phase {
        case .running: return engine.currentStepLabel
        case .completed: return "Open the findings to see each signal and how it was scored."
        default:
            return environment.isSimulator ? "Simulator: hardware-only checks are unavailable."
                : "Checks are read-only and stay on this device."
        }
    }
    private var summary: String {
        let total = engine.rows.count
        if engine.phase == .idle || engine.phase == .cancelled { return "\(total) checks ready" }
        let done = engine.steps.filter { $0.state != .pending && $0.state != .running }.count
        return "\(done)/\(total) checks finished"
    }
    private var buttonTitle: String {
        switch engine.buttonMode {
        case .start: return "Start scan"
        case .cancel: return "Cancel scan"
        case .again: return "Scan again"
        }
    }
}
