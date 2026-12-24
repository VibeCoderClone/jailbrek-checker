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
        .inspectable(step.title, ["type": "CheckRow", "id": step.id, "state": label,
                                  "symbol": Self.icon(for: step.id), "color": color.hexString])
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

private struct ChecksFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}

/// The checks on the main screen, in a panel only as tall as it needs to
/// be, up to `maxHeight`. When rows are hidden below, the bottom fades
/// out and an arrow scrolls down.
struct ChecksList: View {
    let rows: [StepDisplay]

    private static let rowHeight: CGFloat = 52
    /// Five and a half rows, so a cut-off row hints at more.
    private static let maxHeight: CGFloat = rowHeight * 5.5

    /// The rows' frame as seen from the scroll view.
    @State private var content: CGRect = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Explicit: the private state would make the synthesized init private.
    init(rows: [StepDisplay]) {
        self.rows = rows
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(rows) { step in
                        CheckRow(step: step)
                            .frame(minHeight: Self.rowHeight)
                            .id(step.id)
                    }
                }
                .padding(.horizontal, 8)
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(key: ChecksFrameKey.self,
                                               value: geo.frame(in: .named("checks")))
                    }
                )
            }
            .coordinateSpace(name: "checks")
            .onPreferenceChange(ChecksFrameKey.self) { content = $0 }
            .frame(maxHeight: content.height > 0 ? min(content.height, Self.maxHeight)
                                                 : Self.maxHeight)
            .overlay {
                GeometryReader { viewport in
                    if content.maxY > viewport.size.height + 1 {
                        moreBelow {
                            scrollDown(proxy, viewportHeight: viewport.size.height)
                        }
                        .frame(width: viewport.size.width, height: viewport.size.height,
                               alignment: .bottom)
                    }
                }
            }
            // Follow the scan, so the running check is never hidden.
            .onChange(of: rows.first(where: { $0.state == .running })?.id) { running in
                if let running { scroll(proxy, to: running, anchor: nil) }
            }
        }
        .background(AppTheme.pageBackground.opacity(0.9))
        .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardRadius))
        .inspectable("Checks list", ["type": "ScrollView", "rows": "\(rows.count)",
                                     "max height": "\(Int(Self.maxHeight)) pt",
                                     "fill": AppTheme.pageBackground.hexString])
    }

    private func moreBelow(action: @escaping () -> Void) -> some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [AppTheme.pageBackground.opacity(0), AppTheme.pageBackground],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 72)
                .allowsHitTesting(false)
            Button(action: action) {
                Image(systemName: "chevron.down")
                    .font(.headline)
                    .frame(width: 64, height: 40)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Show more checks")
            .inspectable("Scroll arrow", ["type": "Button", "symbol": "chevron.down"])
        }
    }

    /// Moves down by up to three rows.
    private func scrollDown(_ proxy: ScrollViewProxy, viewportHeight: CGFloat) {
        guard !rows.isEmpty, content.height > 0 else { return }
        let height = content.height / CGFloat(rows.count)
        let firstHidden = Int((viewportHeight - content.minY) / height)
        let target = max(0, min(rows.count - 1, firstHidden + 2))
        scroll(proxy, to: rows[target].id, anchor: .bottom)
    }

    private func scroll(_ proxy: ScrollViewProxy, to id: String, anchor: UnitPoint?) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
            proxy.scrollTo(id, anchor: anchor)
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
                .inspectable("Verbose Logs header", ["type": "Label", "symbol": headerIcon,
                                                     "font": "title2 bold"])
            logList
                .inspectable("Log list", ["type": "ScrollView", "lines": "\(entries.count)",
                                          "font": "12 pt monospaced"])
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
