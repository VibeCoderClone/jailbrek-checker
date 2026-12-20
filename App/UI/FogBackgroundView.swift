//
//  FogBackgroundView.swift
//  JailbreakChecker
//
//  The animated fog backdrop. A background task drives FogRenderer at
//  ~30 Hz (matching the reference page) and publishes finished frames;
//  the SwiftUI layer only displays a CGImage and two static gradient
//  overlays.
//
//  Accessibility and power behavior:
//    - Reduce Motion renders a single static frame (no loop).
//    - Low Power Mode halves the frame rate.
//    - The loop is a `.task`-owned Task, so it cancels automatically
//      when the view disappears.
//

import SwiftUI

@MainActor
final class FogModel: ObservableObject {
    @Published private(set) var frame: CGImage?

    private let renderer = FogRenderer()
    private var renderTask: Task<Void, Never>?
    private var currentSize: CGSize = .zero
    private var currentScale: CGFloat = 1
    private var reduceMotion: Bool = false

    func configure(size: CGSize, scale: CGFloat, reduceMotion: Bool) {
        let sizeChanged = currentSize != size
        let paramsChanged = currentScale != scale || self.reduceMotion != reduceMotion
        currentSize = size
        currentScale = scale
        self.reduceMotion = reduceMotion

        if sizeChanged || paramsChanged || (frame == nil && renderTask == nil) {
            renderer.configure(pointSize: size, scale: scale)
            restart()
        }
    }

    private func restart() {
        renderTask?.cancel()
        let targetInterval: UInt64 = ProcessInfo.processInfo.isLowPowerModeEnabled ? 66 : 33

        if reduceMotion {
            // Single static frame — no animation loop.
            let renderer = self.renderer
            renderTask = Task { [weak self] in
                if let image = renderer.renderFrame(time: 12.3) {
                    self?.frame = image
                }
            }
            return
        }

        renderTask = Task { [weak self] in
            guard let self, let renderer = self.rendererRef else { return }
            var t = 0.0
            let start = Date()
            while !Task.isCancelled {
                // Render off the main actor; publish only the finished
                // image.
                let rendered = await Task.detached(priority: .userInitiated) {
                    renderer.renderFrame(time: t)
                }.value
                if Task.isCancelled { break }
                if let rendered {
                    self.frame = rendered
                }
                // Advance by real elapsed time so throttling does not
                // change the look, only the cadence.
                t = Date().timeIntervalSince(start)
                try? await Task.sleep(nanoseconds: targetInterval * 1_000_000)
            }
        }
    }

    func stop() {
        renderTask?.cancel()
        renderTask = nil
    }

    /// Nonisolated escape hatch so the detached render closure can own
    /// the renderer without touching published state.
    private var rendererRef: FogRenderer? { renderer }
}

struct FogBackgroundView: View {
    @StateObject private var model = FogModel()
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let frame = model.frame {
                    Image(decorative: frame, scale: displayScale, orientation: .up)
                        .resizable()
                        .interpolation(.medium)
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                } else {
                    AppTheme.pageBackground
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .onChange(of: geo.size) { newSize in
                model.configure(size: newSize,
                                scale: displayScale,
                                reduceMotion: reduceMotion)
            }
            .onChange(of: reduceMotion) { newValue in
                model.configure(size: geo.size,
                                scale: displayScale,
                                reduceMotion: newValue)
            }
            .onAppear {
                model.configure(size: geo.size,
                                scale: displayScale,
                                reduceMotion: reduceMotion)
            }
            .onDisappear {
                model.stop()
            }
        }
        .ignoresSafeArea()
    }
}
