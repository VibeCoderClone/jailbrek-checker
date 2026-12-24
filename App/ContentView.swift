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
            main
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
            }
            Text(engine.statusText).font(.title2.bold()).foregroundColor(titleColor)
            Text(subtitle).font(.subheadline).foregroundColor(AppTheme.textBody)
            HStack {
                Text(summary)
                Spacer()
                if engine.options.verboseLogs && !engine.logs.isEmpty {
                    Button("Log") { showLogs = true }.padding(.trailing, 8)
                }
                if engine.evidenceAvailable {
                    Button { showEvidence = true } label: {
                        HStack(spacing: 4) { Text("View findings"); Image(systemName: "chevron.right") }
                    }
                }
            }
            .font(.subheadline.weight(.semibold))

            GeometryReader { geo in
                let rows = engine.rows
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(rows) { step in
                            CheckRow(step: step)
                                .frame(minHeight: max(40, geo.size.height / CGFloat(max(rows.count, 1))))
                        }
                    }
                }
            }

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
