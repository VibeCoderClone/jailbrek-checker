//
//  ContentView.swift
//  JailbreakChecker
//
//  Main screen — a native recreation of the reference page:
//    fog background · top bar · status row · scan card (hint / steps /
//    log box) · progress · big scan button · options sheet.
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

struct ContentView: View {
    @StateObject private var engine = ScanEngine()
    @State private var showOptions = false
    @State private var showEvidence = false
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The single live environment instance for the app's lifetime.
    private let environment = LiveDeviceEnvironment()

    var body: some View {
        ZStack {
            FogBackgroundView()
                .ignoresSafeArea()

            mainColumn
        }
        .sheet(isPresented: $showOptions) {
            OptionsSheet(engine: engine)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showEvidence) {
            EvidenceSheet(engine: engine)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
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
                                 phase: engine.phase,
                                 isSimulatorHint: environment.isSimulator,
                                 maxHeight: min(260, geo.size.height * 0.42))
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
            Text("All checks run locally on this device — no data leaves it.")
                .font(.system(size: 11))
                .foregroundColor(AppTheme.textFine)
                .padding(.top, 13)
        }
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
