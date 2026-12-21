//
//  ContentView.swift
//  JailbreakChecker
//
//  Main screen — a native recreation of the reference page:
//    fog background · top bar · status row · scan card (hint / steps /
//    log box) · progress · big scan button · options sheet.
//    Plus the full-screen verbose-log panel that hero-expands out of the
//    scan card's log box and collapses back into it.
//
//  Deviations from the reference page (all deliberate, see
//  COMPLIANCE.md):
//    - no "Simulate Detection" toggle: this app never fabricates results;
//    - the scan runs real probes and finishes as fast as they complete
//      (no fake pacing);
//    - the status row opens an evidence sheet after a completed scan so
//      every finding can be inspected with its tier and rule trail.
//

import SwiftUI

/// Geometry of the full-bleed overlay layer: its window-space frame and
/// the safe-area insets it covers. The full-screen panel uses both for
/// the morph target rect and for keeping its content clear of the notch
/// and the home indicator.
struct OverlayGeometry: Equatable {
    let frame: CGRect
    let safeInsets: EdgeInsets
}

struct OverlayGeometryKey: PreferenceKey {
    static var defaultValue: OverlayGeometry? = nil
    static func reduce(value: inout OverlayGeometry?,
                       nextValue: () -> OverlayGeometry?) {
        value = nextValue()
    }
}

struct ContentView: View {
    @StateObject private var engine = ScanEngine()
    @State private var showOptions = false
    @State private var showEvidence = false
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // MARK: Full-screen verbose logs state

    /// Mounts the full-screen log panel.
    @State private var showFullLogs = false
    /// The small log box's live window-space frame (reported by
    /// LogBoxView through LogBoxFrameKey). The panel launches from and
    /// collapses back into this rect.
    @State private var logBoxFrame: CGRect?
    /// The overlay layer's window-space frame + safe-area insets.
    @State private var overlayGeometry: OverlayGeometry?
    /// The panel's animated rect (box frame at rest, full screen while
    /// presented).
    @State private var panelRect: CGRect?
    /// The panel's animated corner radius: eases from the box's 10pt to
    /// square during the zoom, back to 10pt during the collapse.
    @State private var panelCornerRadius: CGFloat = 10
    /// Staged content alpha — fades in after the morph starts and out
    /// before the collapse (Apple's full-screen zoom staging).
    @State private var panelContentVisible = false
    @State private var scrimVisible = false
    /// Panel opacity — 1 on the morph path; driven directly by the
    /// Reduce Motion crossfade and the no-source fallback.
    @State private var panelOpacity: Double = 1
    /// Whether the pending presentation should morph (set before mount).
    @State private var pendingExpandMorph = true
    /// Bumped on every open/close so delayed completion tasks can detect
    /// that a newer transition superseded them.
    @State private var transitionGeneration = 0

    /// The single live environment instance for the app's lifetime.
    private let environment = LiveDeviceEnvironment()

    var body: some View {
        ZStack {
            FogBackgroundView()
                .ignoresSafeArea()

            mainColumn

            logsOverlay
        }
        .sheet(isPresented: $showOptions) {
            OptionsSheet(engine: engine)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showEvidence) {
            EvidenceSheet(engine: engine)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .onPreferenceChange(LogBoxFrameKey.self) { frame in
            logBoxFrame = frame
        }
        .onPreferenceChange(OverlayGeometryKey.self) { geometry in
            overlayGeometry = geometry
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.7)) {
                appeared = true
            }
        }
    }

    private var mainColumn: some View {
        VStack(spacing: 0) {
            // Entrance animation, staggered like the reference page
            // (.05s / .14s / .22s / .32s).
            TopBarView(onGear: { showOptions = true })
                .animation(entranceAnimation(delay: 0.05), value: appeared)
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 16)

            Spacer(minLength: 6)

            VStack(spacing: 18) {
                StatusRowView(text: engine.statusText,
                              kind: engine.statusColorKind,
                              isRunning: engine.phase == .running,
                              reduceMotion: reduceMotion,
                              onTap: engine.evidenceAvailable ? { showEvidence = true } : nil)
                    .animation(entranceAnimation(delay: 0.14), value: appeared)
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 16)

                GeometryReader { geo in
                    ScanCardView(steps: engine.steps,
                                 logs: engine.logs,
                                 showSteps: engine.phase == .running
                                            || engine.phase == .completed,
                                 showLogs: engine.options.verboseLogs,
                                 isSimulatorHint: environment.isSimulator,
                                 probeCount: engine.plannedStepCount,
                                 maxHeight: min(260, geo.size.height * 0.42),
                                 onExpandLogs: { openFullLogs() })
                }
                .animation(entranceAnimation(delay: 0.22), value: appeared)
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 16)
            }

            Spacer(minLength: 6)

            footer
                .animation(entranceAnimation(delay: 0.32), value: appeared)
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 16)
        }
        .padding(.init(top: 16, leading: 20, bottom: 18, trailing: 20))
        .frame(maxWidth: AppTheme.contentMaxWidth)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footer: some View {
        VStack(spacing: 0) {
            if engine.progressVisible {
                ProgressSectionView(progress: engine.progress,
                                    currentStep: engine.currentStepLabel)
                    .padding(.bottom, 14)
                    .transition(.opacity)
            }
            ScanButtonView(mode: engine.buttonMode) {
                handleMainButton()
            }
        }
    }

    // MARK: Full-screen verbose logs overlay

    /// Full-bleed overlay layer — it ignores the safe area, so its local
    /// space matches the window space the frame preferences report.
    /// Holds the dim scrim and the morphing panel. Hit-testing is
    /// disabled while closed so the main column stays interactive.
    private var logsOverlay: some View {
        GeometryReader { geo in
            ZStack {
                if scrimVisible {
                    Color.black.opacity(0.4)
                }
                if showFullLogs, let rect = panelRect {
                    FullScreenLogPanel(entries: engine.logs,
                                       rect: rect,
                                       cornerRadius: panelCornerRadius,
                                       contentVisible: panelContentVisible,
                                       safeInsets: geo.safeAreaInsets,
                                       onPresented: { panelPresented() },
                                       onClose: { closeFullLogs() })
                        .opacity(panelOpacity)
                }
            }
            .background {
                Color.clear.preference(key: OverlayGeometryKey.self,
                                       value: OverlayGeometry(
                                           frame: geo.frame(in: .global),
                                           safeInsets: geo.safeAreaInsets))
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(showFullLogs)
    }

    // MARK: Presentation / dismissal (Apple-style full-screen zoom)

    /// Apple-style full-screen zoom, staged the way Photos / Mail present
    /// full-screen detail: the panel mounts at the log box's exact frame,
    /// springs to full screen while its corners square off, and its
    /// content fades in a beat later. Reduce Motion swaps the morph for a
    /// quick crossfade (motion is optional).
    private func openFullLogs() {
        guard !showFullLogs else { return }
        transitionGeneration += 1

        // Best available full-screen target: if the overlay geometry
        // has not been delivered, fall back to whatever rect we do have
        // so the panel can never morph into a zero rect and vanish.
        let target = fullScreenRect.isEmpty ? (logBoxFrame ?? fullScreenRect)
                                            : fullScreenRect

        if reduceMotion {
            // HIG: motion is optional — crossfade in place, no morph.
            pendingExpandMorph = false
            panelRect = target
            panelCornerRadius = 0
            panelContentVisible = true
            panelOpacity = 0
            showFullLogs = true
            withAnimation(.linear(duration: 0.16)) {
                panelOpacity = 1
                scrimVisible = true
            }
        } else if let boxFrame = logBoxFrame, !target.isEmpty {
            pendingExpandMorph = true
            panelRect = boxFrame
            panelCornerRadius = 10
            panelContentVisible = false
            panelOpacity = 1
            scrimVisible = false
            showFullLogs = true
            // The panel's onAppear -> panelPresented() runs the spring
            // once the mounted panel has committed at the box's frame.
        } else {
            // The log box or overlay geometry isn't measurable — fade
            // in at the best-known rect. (An earlier revision silently
            // returned here, which made the expand button feel dead.)
            pendingExpandMorph = false
            panelRect = target
            panelCornerRadius = 0
            panelContentVisible = true
            panelOpacity = 0
            showFullLogs = true
            withAnimation(.easeOut(duration: 0.22)) {
                panelOpacity = 1
                scrimVisible = true
            }
        }
    }

    /// Runs once the freshly-mounted panel has committed at its initial
    /// frame (FullScreenLogPanel.onAppear). Performs the second stage of
    /// the zoom.
    private func panelPresented() {
        guard pendingExpandMorph else { return } // other paths self-fade
        let generation = transitionGeneration

        let target = fullScreenRect
        guard !target.isEmpty else {
            // No valid full-screen geometry (overlay frame not yet
            // delivered): reveal the content where the panel already is
            // instead of springing into a zero rect, which would make
            // the panel collapse to a point and vanish.
            withAnimation(.easeOut(duration: 0.2)) {
                panelContentVisible = true
                scrimVisible = true
            }
            return
        }

        withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) {
            panelRect = target
            panelCornerRadius = 0
            scrimVisible = true
        }
        // Content fades in a beat after the morph starts.
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 160_000_000)
            guard generation == transitionGeneration, showFullLogs else { return }
            withAnimation(.easeOut(duration: 0.24)) {
                panelContentVisible = true
            }
        }
    }

    private func closeFullLogs() {
        guard showFullLogs else { return }
        transitionGeneration += 1
        let generation = transitionGeneration

        if reduceMotion {
            withAnimation(.linear(duration: 0.16)) {
                panelOpacity = 0
                scrimVisible = false
            }
            scheduleUnmount(after: 0.18, generation: generation)
        } else if let boxFrame = logBoxFrame {
            // Stage 1: content fades out quickly. Stage 2: the panel
            // springs back into the log box's frame and re-rounds its
            // corners (the reverse zoom) while the scrim fades with it.
            withAnimation(.easeOut(duration: 0.12)) {
                panelContentVisible = false
            }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.86).delay(0.10)) {
                panelRect = boxFrame
                panelCornerRadius = 10
                scrimVisible = false
            }
            scheduleUnmount(after: 0.70, generation: generation)
        } else {
            withAnimation(.easeOut(duration: 0.20)) {
                panelOpacity = 0
                scrimVisible = false
            }
            scheduleUnmount(after: 0.22, generation: generation)
        }
    }

    /// Removes the panel once its collapse has rendered. A newer open or
    /// close (generation bump) supersedes the scheduled unmount.
    private func scheduleUnmount(after seconds: Double, generation: Int) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard generation == transitionGeneration else { return }
            showFullLogs = false
            panelRect = nil
            panelCornerRadius = 10
            panelContentVisible = false
            scrimVisible = false
            panelOpacity = 1
        }
    }

    private var fullScreenRect: CGRect {
        overlayGeometry?.frame ?? .zero
    }

    private func entranceAnimation(delay: Double) -> Animation {
        let base = Animation.timingCurve(0.22, 0.7, 0.3, 1, duration: 0.7)
        return reduceMotion ? Animation.linear(duration: 0.01) : base.delay(delay)
    }

    private func handleMainButton() {
        switch engine.phase {
        case .running:
            engine.cancelScan()
        default:
            engine.startScan(env: environment)
        }
    }
}
