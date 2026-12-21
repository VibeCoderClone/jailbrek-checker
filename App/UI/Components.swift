//
//  Components.swift
//  JailbreakChecker
//
//  Reusable SwiftUI pieces ported from the reference page: top bar,
//  status pill, scan card (hint / step list / log box), progress bar,
//  the big scan button, and the full-screen verbose-log panel with its
//  Apple-style expand/collapse presentation.
//

import SwiftUI

// MARK: - Top bar

struct TopBarView: View {
    let onGear: () -> Void

    var body: some View {
        HStack {
            // The magnifying-glass icon badge that used to sit left of
            // the title was removed by request, and the "device security
            // scan" subtitle was removed by request (2025-12) — the top
            // bar is now the title only.
            VStack(alignment: .leading, spacing: 2) {
                Text("Jailbreak Checker")
                    .font(.system(size: 17, weight: .semibold))
                    .tracking(-0.2)
                    .foregroundColor(AppTheme.textPrimary)
            }

            Spacer(minLength: 8)

            Button(action: onGear) {
                Image(systemName: "gearshape")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(Color(hex: 0xC6CCDA))
                    .frame(width: 40, height: 40)
                    .background(
                        Circle()
                            .fill(Color.white.opacity(0.07))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
                    )
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("Options")
        }
    }
}

// MARK: - Status row

struct StatusRowView: View {
    let text: String
    let kind: AppTheme.StatusColorKind
    let isRunning: Bool
    let reduceMotion: Bool
    let onTap: (() -> Void)?

    var body: some View {
        Group {
            if let onTap {
                Button(action: onTap) { content }
                    .buttonStyle(PressableButtonStyle())
            } else {
                content
            }
        }
    }

    /// Liquid Glass capsule (iOS 26) / translucent pill (earlier OS).
    private var content: some View {
        HStack(spacing: 10) {
            DotView(kind: kind,
                    isRunning: isRunning && !reduceMotion)
            Text(text)
                .font(.system(size: 17, weight: .semibold))
                .tracking(-0.1)
                .foregroundColor(AppTheme.textPrimary)
            if onTap != nil {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(AppTheme.textMuted)
            }
        }
        .padding(.init(top: 10, leading: 16, bottom: 10, trailing: 14))
        .liquidGlass(in: Capsule(),
                     fallbackFill: AppTheme.cardSurface,
                     fallbackBorder: AppTheme.cardBorder)
        .contentShape(Capsule())
    }
}

/// Status dot: idle gray, pulsing orange while scanning, glowing state
/// color on completion (reference `.dot` styles).
struct DotView: View {
    let kind: AppTheme.StatusColorKind
    let isRunning: Bool

    @State private var pulsing = false

    var body: some View {
        ZStack {
            if isRunning {
                // Expanding ring pulse (reference `@keyframes pulse`).
                Circle()
                    .stroke(AppTheme.stateRunning.opacity(0.45), lineWidth: 2)
                    .scaleEffect(pulsing ? 2.0 : 1.0)
                    .opacity(pulsing ? 0 : 1)
            }
            Circle()
                .fill(kind.color)
                .frame(width: 10, height: 10)
                .shadow(color: glowColor, radius: glowColor == .clear ? 0 : 5)
        }
        .frame(width: 12, height: 12)
        .onAppear { pulsing = false }
        .onChange(of: isRunning) { running in
            if running {
                pulsing = false
                withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) {
                    pulsing = true
                }
            } else {
                withAnimation(.linear(duration: 0.1)) { pulsing = false }
            }
        }
    }

    private var glowColor: Color {
        switch kind {
        case .neutral, .running: return .clear
        case .ok: return AppTheme.stateOk.opacity(0.55)
        case .warn: return AppTheme.stateWarn.opacity(0.55)
        case .elevated: return AppTheme.stateElevated.opacity(0.55)
        case .bad: return AppTheme.stateBad.opacity(0.55)
        }
    }
}

// MARK: - Scan card

struct ScanCardView: View {
    let steps: [StepDisplay]
    let logs: [LogEntry]
    let showSteps: Bool
    let showLogs: Bool
    let isSimulatorHint: Bool
    /// Planned step count for the idle hero card's probe chip.
    let probeCount: Int
    let maxHeight: CGFloat
    /// Opens the verbose logs full screen (expand button on the log box).
    var onExpandLogs: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 0) {
            if showSteps {
                StepListView(steps: steps, maxHeight: maxHeight)
                if showLogs {
                    // Layout priority 1: the log box keeps up to its
                    // content height (≤ 132pt) and the step list absorbs
                    // any vertical squeeze, so verbose lines are never
                    // compressed out of view.
                    LogBoxView(entries: logs, onExpand: onExpandLogs)
                        .padding(.init(top: 4, leading: 12, bottom: 12, trailing: 12))
                        .layoutPriority(1)
                }
            } else {
                HeroIdleView(probeCount: probeCount,
                             isSimulatorHint: isSimulatorHint)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: AppTheme.cardRadius)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: AppTheme.cardRadius)
                        .fill(AppTheme.cardSurface)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppTheme.cardRadius)
                .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.65), radius: 25, y: 18)
    }
}

/// The old one-line hint, kept for reference in git history.
struct HintRowView: View {
    let isSimulatorHint: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: "shield.lefthalf.filled")
                .font(.system(size: 17))
                .foregroundColor(Color(hex: 0x6E7A8C))
                .padding(.top, 1)
            Text(isSimulatorHint
                 ? "This is the iOS Simulator: hardware-only probes are gated off here (§5.8), so most steps will report unavailable. Run on a physical device for a meaningful scan."
                 : "Run a scan to check this device for jailbreak signatures. Every probe is read-only — nothing on this device is installed, modified, or sent anywhere.")
                .font(.system(size: 13))
                .lineSpacing(3)
                .foregroundColor(AppTheme.textBody)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.init(top: 16, leading: 18, bottom: 16, trailing: 18))
    }
}

// MARK: - Idle hero card

struct HeroIdleView: View {
    let probeCount: Int
    let isSimulatorHint: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var ringRotating = false

    var body: some View {
        VStack(spacing: 20) {
            emblem

            VStack(spacing: 6) {
                Text(isSimulatorHint ? "Simulator detected" : "Ready when you are")
                    .font(.system(size: 16, weight: .semibold))
                    .tracking(-0.1)
                    .foregroundColor(AppTheme.textPrimary)
                Text(brief)
                    .font(.system(size: 13))
                    .lineSpacing(3)
                    .foregroundColor(AppTheme.textBody)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6)
            }

            HStack(spacing: 8) {
                chip(icon: "scope", label: "\(probeCount) probes")
                chip(icon: "lock.shield", label: "read-only")
                chip(icon: "bolt", label: "sub-second")
            }
        }
        .padding(.init(top: 26, leading: 18, bottom: 24, trailing: 18))
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var brief: String {
        isSimulatorHint
        ? "Hardware-only probes are gated off here (§5.8), so most steps will report unavailable. Run on a physical device for a meaningful scan."
        : "Sweeps the filesystem, dyld inventory, scheme handlers and environment for jailbreak signatures. Nothing is installed, modified, or sent anywhere."
    }

    // Emblem: slow-rotating dashed ring around a glass shield disc.
    private var emblem: some View {
        ZStack {
            Circle()
                .stroke(AppTheme.cardBorder, style: StrokeStyle(lineWidth: 1.5, dash: [2, 5]))
                .frame(width: 106, height: 106)
                .rotationEffect(.degrees(ringRotating ? 360 : 0))
            emblemDisc
        }
        .frame(width: 118, height: 118)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 26).repeatForever(autoreverses: false)) {
                ringRotating = true
            }
        }
    }

    @ViewBuilder
    private var emblemDisc: some View {
        // Liquid Glass is iOS 26-only AND requires the iOS 26 SDK at
        // build time: `#available` is a runtime check, so toolchains
        // without the symbol (Xcode 16 / iOS 18.5 — the CI runner) fail
        // to compile even inside the availability branch. Gate the API
        // with `#if compiler(>=6.2)` (Xcode 26 ships Swift 6.2) and let
        // older toolchains take the translucent fallback below.
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            shieldIcon
                .frame(width: 84, height: 84)
                .glassEffect(.regular, in: Circle())
        } else {
            fallbackDisc
        }
        #else
        fallbackDisc
        #endif
    }

    /// Pre-iOS-26 (and pre-Xcode-26) emblem: material disc + stroke.
    private var fallbackDisc: some View {
        Circle()
            .fill(.ultraThinMaterial)
            .frame(width: 84, height: 84)
            .overlay(Circle().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
            .overlay(shieldIcon)
            .shadow(color: AppTheme.stateRunningIcon.opacity(0.22), radius: 16)
    }

    private var shieldIcon: some View {
        Image(systemName: "shield.lefthalf.filled")
            .font(.system(size: 32, weight: .medium))
            .foregroundStyle(LinearGradient(colors: [Color(hex: 0x5AC8FA), Color(hex: 0x0A84FF)],
                                            startPoint: .top, endPoint: .bottom))
    }

    private func chip(icon: String, label: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(Color(hex: 0x6FB6F0))
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(AppTheme.textMuted)
        }
        .padding(.init(top: 6, leading: 10, bottom: 6, trailing: 10))
        .background(Capsule().fill(Color.white.opacity(0.06)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
    }
}

struct StepListView: View {
    let steps: [StepDisplay]
    let maxHeight: CGFloat

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                    StepRowView(step: step)
                        .overlay(alignment: .bottom) {
                            if index < steps.count - 1 {
                                Rectangle()
                                    .fill(AppTheme.divider)
                                    .frame(height: 1)
                                    .padding(.leading, 60)
                            }
                        }
                }
            }
        }
        .frame(maxHeight: maxHeight)
        .scrollIndicators(.hidden)
    }
}

struct StepRowView: View {
    let step: StepDisplay

    var body: some View {
        HStack(spacing: 13) {
            StepIconView(state: step.state)
            VStack(alignment: .leading, spacing: 1) {
                Text(step.title)
                    .font(labelFont)
                    .foregroundColor(labelColor)
                if let note = step.note, step.state == .unavailable || step.state == .inconclusive || step.state == .error {
                    Text(note)
                        .font(.system(size: 11))
                        .foregroundColor(AppTheme.textMuted)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.init(top: 12, leading: 16, bottom: 12, trailing: 16))
        .transition(.opacity.combined(with: .offset(y: 5)))
    }
}

extension StepRowView {
    /// Running and detected rows get medium weight, matching the
    /// reference `.step.run` / `.step.fail` label classes.
    var labelFont: Font {
        switch step.state {
        case .running, .indicators:
            return .system(size: 14, weight: .medium)
        default:
            return .system(size: 14)
        }
    }

    var labelColor: Color {
        switch step.state {
        case .pending: return AppTheme.textStepIdle
        case .running: return AppTheme.textPrimary
        case .done: return AppTheme.textStepDone
        case .indicators: return Color(hex: 0xFF8A80)
        case .inconclusive: return AppTheme.textStepIdle
        case .unavailable, .error: return Color(hex: 0x7A8394)
        }
    }
}

/// Step icons: pending ring, running spinner, done check, fail cross,
/// amber warning, gray minus — matching the reference icon states.
struct StepIconView: View {
    let state: StepState

    @State private var spinning = false

    var body: some View {
        ZStack {
            switch state {
            case .pending:
                Circle()
                    .stroke(Color(hex: 0x7A8394).opacity(0.5), lineWidth: 1.7)
                    .frame(width: 22, height: 22)
            case .running:
                Circle()
                    .trim(from: 0, to: 0.7)
                    .stroke(AppTheme.stateRunningIcon,
                            style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                    .frame(width: 20, height: 20)
                    .rotationEffect(.degrees(spinning ? 360 : 0))
                    .onAppear {
                        withAnimation(.linear(duration: 1).repeatForever(autoreverses: false)) {
                            spinning = true
                        }
                    }
            case .done:
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 21))
                    .foregroundColor(AppTheme.stateOk)
            case .indicators:
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 21))
                    .foregroundColor(AppTheme.stateBad)
            case .inconclusive:
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: 21))
                    .foregroundColor(AppTheme.stateElevated)
            case .unavailable, .error:
                Image(systemName: "minus.circle")
                    .font(.system(size: 21))
                    .foregroundColor(Color(hex: 0x7A8394))
            }
        }
        .frame(width: 22, height: 22)
        .animation(.easeOut(duration: 0.3), value: state)
    }
}

// MARK: - Log box

struct LogBoxView: View {
    let entries: [LogEntry]
    /// Opens the full-screen verbose-log panel. `nil` hides the button.
    var onExpand: (() -> Void)?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(entries) { entry in
                        HStack(alignment: .firstTextBaseline, spacing: 9) {
                            Text(String(format: "[%5.1fs]", entry.time))
                                .foregroundColor(AppTheme.textLogTimestamp)
                            Text(entry.text)
                                .foregroundColor(entry.level.logColor)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.system(size: 11, weight: .regular, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id(entry.id)
                    }
                }
                .padding(.init(top: 10, leading: 12, bottom: 10, trailing: 12))
            }
            .onChange(of: entries.count) { _ in
                if let last = entries.last {
                    withAnimation(.easeOut(duration: 0.15)) {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(AppTheme.logSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(AppTheme.logBorder, lineWidth: 1)
        )
        // The reference page faded the log box's top edge; the fade made
        // the newest-then-scrolled lines unreadable, so it was removed —
        // every line is now fully visible and the box scrolls freely.
        .frame(maxHeight: 132)
        // Report the box's screen-space frame so the full-screen panel
        // can expand out of exactly this rect (see ContentView).
        .background {
            GeometryReader { geo in
                Color.clear.preference(key: LogBoxFrameKey.self,
                                       value: geo.frame(in: .global))
            }
        }
        .overlay(alignment: .topTrailing) {
            if let onExpand {
                Button(action: onExpand) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Color(hex: 0xC6CCDA))
                        .frame(width: 26, height: 26)
                        .background(
                            Circle()
                                .fill(Color.black.opacity(0.55))
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
                        )
                }
                .buttonStyle(PressableButtonStyle())
                .padding(6)
                .accessibilityLabel("Open verbose logs full screen")
            }
        }
    }
}

// MARK: - Log level color (shared by the log box and the full-screen panel)

extension LogLevel {
    /// SwiftUI color for a log line (LogBoxView + FullScreenLogPanel).
    var logColor: Color {
        switch self {
        case .info: return AppTheme.textLogMessage
        case .verbose: return AppTheme.textLogVerbose
        case .ok: return AppTheme.textLogOk
        case .bad: return AppTheme.textLogBad
        }
    }
}

// MARK: - Log box frame preference

/// The small log box's screen-space frame, read by ContentView to launch
/// the full-screen panel from exactly the box's rect (Apple-style hero
/// expansion) and to collapse it back into the box on dismissal.
struct LogBoxFrameKey: PreferenceKey {
    static var defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        value = nextValue()
    }
}

// MARK: - Full-screen verbose log panel

/// The verbose logs rendered full screen. The panel is positioned with
/// an explicit animated rect (`.frame` + `.position`) so the container
/// itself morphs from the log box's frame to the full screen and back —
/// the matched-frame hero transition — while its corner radius eases
/// from the box's 10pt to square. Content fades in a beat after the
/// morph starts and fades out before the collapse, the way Apple stages
/// its full-screen zoom presentations (Photos, Mail full-screen).
struct FullScreenLogPanel: View {
    let entries: [LogEntry]
    /// Current animated panel rect, in global (window) coordinates.
    let rect: CGRect
    /// Current animated corner radius (10 → 0 while opening).
    let cornerRadius: CGFloat
    let contentVisible: Bool
    /// Safe-area insets of the full-bleed overlay, so the header and the
    /// log list clear the notch and the home indicator.
    let safeInsets: EdgeInsets
    /// Called from `onAppear` once the mounted panel has committed at
    /// its initial frame — the parent then springs it to full screen.
    let onPresented: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header

            if entries.isEmpty {
                emptyState
            } else {
                logList
            }
        }
        .opacity(contentVisible ? 1 : 0)
        .padding(.init(top: max(safeInsets.top, 12) + 6,
                       leading: max(safeInsets.leading + 16, 20),
                       bottom: max(safeInsets.bottom, 12),
                       trailing: max(safeInsets.trailing + 16, 20)))
        .frame(width: rect.width, height: rect.height, alignment: .top)
        .background(AppTheme.pageBackground)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .position(x: rect.midX, y: rect.midY)
        .onAppear {
            onPresented()
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Verbose Logs")
                    .font(.system(size: 17, weight: .semibold))
                    .tracking(-0.2)
                    .foregroundColor(AppTheme.textPrimary)
                Text("\(entries.count) lines · read-only")
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.textMuted)
            }

            Spacer(minLength: 8)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color(hex: 0xC6CCDA))
                    .frame(width: 36, height: 36)
                    .background(
                        Circle()
                            .fill(Color.white.opacity(0.07))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
                    )
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("Close verbose logs")
        }
        .padding(.bottom, 10)
    }

    /// Same row styling as the in-card log box, one point larger for
    /// full-screen reading; the whole list is scrollable with no fade,
    /// truncation, or height cap.
    private var logList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(entries) { entry in
                        HStack(alignment: .firstTextBaseline, spacing: 9) {
                            Text(String(format: "[%5.1fs]", entry.time))
                                .foregroundColor(AppTheme.textLogTimestamp)
                            Text(entry.text)
                                .foregroundColor(entry.level.logColor)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.system(size: 12, weight: .regular, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id(entry.id)
                    }
                }
                .padding(.init(top: 8, leading: 12, bottom: 14, trailing: 12))
            }
            .onAppear {
                if let last = entries.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
            .onChange(of: entries.count) { _ in
                if let last = entries.last {
                    withAnimation(.easeOut(duration: 0.15)) {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "doc.plaintext")
                .font(.system(size: 22))
                .foregroundColor(AppTheme.textMuted)
            Text("No log output yet — enable Verbose Logs in Options and run a scan.")
                .font(.system(size: 13))
                .foregroundColor(AppTheme.textBody)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}

// MARK: - Progress

struct ProgressSectionView: View {
    let progress: Double
    let currentStep: String

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(AppTheme.progressTrack)
                        .frame(height: 4)
                    Capsule()
                        .fill(LinearGradient(colors: [AppTheme.progressFillTop,
                                                      AppTheme.progressFillBottom],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(4, geo.size.width * progress), height: 4)
                        .shadow(color: AppTheme.progressFillTop.opacity(0.6), radius: 6)
                }
            }
            .frame(height: 4)
            .animation(.linear(duration: 0.18), value: progress)

            HStack {
                Text(currentStep)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 12)
                Text("\(Int((progress * 100).rounded()))%")
            }
            .font(.system(size: 11.5))
            .foregroundColor(Color(hex: 0x8E96A6))
            .padding(.top, 7)
        }
    }
}

// MARK: - Big button

struct ScanButtonView: View {
    let mode: AppTheme.ButtonMode
    let action: () -> Void

    var body: some View {
        Group {
            // Same build-time gate as emblemDisc above: `.glassProminent`
            // only resolves with the iOS 26 SDK, so older Xcode builds
            // compile the gradient fallback instead of failing CI.
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                // Liquid Glass prominent button — the system blurs the
                // fog background through the tinted glass.
                glassButton
            } else {
                gradientButton
            }
            #else
            gradientButton
            #endif
        }
        .frame(maxWidth: .infinity)
        .frame(height: AppTheme.buttonHeight)
        .animation(.easeOut(duration: 0.15), value: mode)
        .accessibilityLabel(accessibilityText)
    }

    #if compiler(>=6.2)
    /// iOS 26 Liquid Glass prominent style. The whole property — not
    /// just its call site in `body` — must sit behind the build-time
    /// gate: `#available` is only a runtime check, and the
    /// `.glassProminent` symbol does not exist in older SDKs (Xcode 16 /
    /// iOS 18.5), so an ungated declaration would still be type-checked
    /// and fail there even though `body` never references it.
    private var glassButton: some View {
        Button(action: action) { buttonLabel }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.roundedRectangle(radius: AppTheme.buttonRadius))
            .tint(glassTint)
            .controlSize(.large)
    }
    #endif

    /// Gradient fallback used below iOS 26 and by toolchains without
    /// the iOS 26 SDK.
    private var gradientButton: some View {
        Button(action: action) {
            buttonLabel
                .frame(maxWidth: .infinity)
                .frame(height: AppTheme.buttonHeight)
                .background(
                    RoundedRectangle(cornerRadius: AppTheme.buttonRadius)
                        .fill(isCancel
                              ? LinearGradient(colors: [AppTheme.cancelButtonTop,
                                                        AppTheme.cancelButtonBottom],
                                               startPoint: .top, endPoint: .bottom)
                              : LinearGradient(colors: [AppTheme.buttonGradientTop,
                                                        AppTheme.buttonGradientBottom],
                                               startPoint: .top, endPoint: .bottom))
                )
                .shadow(color: isCancel ? .clear : AppTheme.buttonGradientBottom.opacity(0.55),
                        radius: 14, y: 12)
        }
        .buttonStyle(PressableButtonStyle())
    }

    private var isCancel: Bool { mode == .cancel }

    /// Glass tint: deep blue for scan actions, subdued gray for cancel.
    private var glassTint: Color {
        isCancel ? Color(hex: 0x3A4150) : Color(hex: 0x0A6BE0)
    }

    private var buttonLabel: some View {
        HStack(spacing: 9) {
            switch mode {
            case .start:
                Image(systemName: "magnifyingglass")
                Text("Start Scan")
            case .cancel:
                Image(systemName: "stop.fill")
                Text("Cancel")
            case .again:
                Image(systemName: "arrow.clockwise")
                Text("Check Again")
            }
        }
        .font(.system(size: 17, weight: .semibold))
        .tracking(-0.1)
        .foregroundColor(.white)
        .imageScale(.medium)
    }

    private var accessibilityText: String {
        switch mode {
        case .start: return "Start scan"
        case .cancel: return "Cancel scan"
        case .again: return "Scan again"
        }
    }
}
