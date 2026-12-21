//
//  FogBackgroundView.swift
//  JailbreakChecker
//
//  The animated fog backdrop. ONE persistent background task drives
//  FogRenderer at ~15 Hz (the fog evolves over minutes, so this is
//  visually identical to the reference page's 30 Hz at half the CPU)
//  and publishes finished frames; the SwiftUI layer displays that
//  CGImage with the renderer's two STATIC overlays (highlight+vignette,
//  then grain) stacked on top, exactly the old composite order.
//
//  Accessibility and power behavior:
//    - Reduce Motion renders a single static frame (no loop).
//    - Low Power Mode halves the frame rate (15 Hz → 8 Hz), picking up
//      the change live instead of at the next resize.
//    - The loop only runs while the view is on-screen AND the app is
//      active — it pauses for background AND the app switcher /
//      notification shade, resuming without a time jump. This view is
//      the app's full-screen backdrop, so "on-screen" tracks the root
//      content; the frozen last frame stays visible while paused.
//    - The render task runs at .utility priority: the fog is cosmetic
//      and must never compete with interaction or scanning.
//

import SwiftUI
import UIKit

@MainActor
final class FogModel: ObservableObject {
    @Published private(set) var frame: CGImage?
    /// Static overlays baked once per resize by FogRenderer and stacked
    /// above every frame by the view (highlight+vignette, then grain).
    @Published private(set) var atmosphere: CGImage?
    @Published private(set) var grain: CGImage?

    private let renderer = FogRenderer()
    private var renderTask: Task<Void, Never>?
    private var currentSize: CGSize = .zero
    private var currentScale: CGFloat = 1
    private var reduceMotion: Bool = false
    /// Renderer buffers exist for the current size.
    private var configured = false
    /// The view is on-screen and expects frames.
    private var wantsRender = false
    /// The app is foreground-active (not backgrounded / app-switched).
    private var appActive = true
    /// Start time of the current loop; survives pause/resume so the fog
    /// continues from where it froze instead of snapping back to t=0.
    private var loopStart: Date?

    func configure(size: CGSize, scale: CGFloat, reduceMotion: Bool) {
        let sizeChanged = currentSize != size
        let paramsChanged = currentScale != scale || self.reduceMotion != reduceMotion
        currentSize = size
        currentScale = scale
        self.reduceMotion = reduceMotion

        if sizeChanged || paramsChanged || !configured {
            renderer.configure(pointSize: size, scale: scale)
            let overlays = renderer.staticOverlayImages()
            atmosphere = overlays.atmosphere
            grain = overlays.grain
            loopStart = nil
            configured = true
            sync()
        }
    }

    /// View visibility changed (onAppear / onDisappear).
    func setWantsRender(_ wants: Bool) {
        guard wantsRender != wants else { return }
        wantsRender = wants
        if !wants { loopStart = nil }
        sync()
    }

    /// App activation changed (background / app switcher / foreground).
    /// The last frame stays published while paused so the backdrop never
    /// flashes blank behind the app-switcher snapshot.
    func setAppActive(_ active: Bool) {
        guard appActive != active else { return }
        appActive = active
        sync()
    }

    /// Low Power Mode toggled — re-cadence the live loop without a
    /// visual jump.
    func refreshPowerCadence() {
        sync()
    }

    /// Called on view disappear; kept as the historical entry point.
    func stop() {
        setWantsRender(false)
    }

    /// (Re)start exactly the work the current state requires: a static
    /// frame for Reduce Motion, the animation loop otherwise, nothing
    /// while unconfigured / off-screen / inactive.
    private func sync() {
        renderTask?.cancel()
        renderTask = nil
        guard configured, wantsRender, appActive else { return }
        let renderer = self.renderer

        if reduceMotion {
            // Single static frame — no animation loop.
            renderTask = Task.detached(priority: .utility) { [weak self] in
                let image = renderer.renderFrame(time: 12.3)
                await MainActor.run { self?.frame = image }
            }
            return
        }

        let start = loopStart ?? Date()
        loopStart = start
        let interval: UInt64 = ProcessInfo.processInfo.isLowPowerModeEnabled ? 125 : 66

        renderTask = Task.detached(priority: .utility) { [weak self] in
            var t = 0.0
            while !Task.isCancelled {
                // Re-bind per iteration: between the sleep ticks the model
                // may deallocate, and a self-less loop must not keep
                // rendering into the void.
                guard let self else { break }
                let image = renderer.renderFrame(time: t)
                if Task.isCancelled { break }
                if let image {
                    await MainActor.run { self.frame = image }
                }
                // Advance by real elapsed time so throttling does not
                // change the look, only the cadence.
                t = Date().timeIntervalSince(start)
                try? await Task.sleep(nanoseconds: interval * 1_000_000)
            }
        }
    }

    deinit {
        // Safety net: the loop also exits on its own via the per-iteration
        // weak-self check, but cancel here so no render outlives the model.
        renderTask?.cancel()
    }
}

struct FogBackgroundView: View {
    @StateObject private var model = FogModel()
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let frame = model.frame {
                    layer(frame, size: geo.size)
                    if let atmosphere = model.atmosphere {
                        layer(atmosphere, size: geo.size)
                    }
                    if let grain = model.grain {
                        layer(grain, size: geo.size)
                    }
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
                model.setWantsRender(true)
            }
            .onDisappear {
                model.stop()
            }
            // Pause while the app is not foreground-active: the fog must
            // not burn CPU behind the app switcher or the lock screen.
            .onReceive(NotificationCenter.default.publisher(
                for: UIApplication.willResignActiveNotification)) { _ in
                model.setAppActive(false)
            }
            .onReceive(NotificationCenter.default.publisher(
                for: UIApplication.didBecomeActiveNotification)) { _ in
                model.setAppActive(true)
            }
            // Live Low Power cadence switch.
            .onReceive(NotificationCenter.default.publisher(
                for: .NSProcessInfoPowerStateDidChange)) { _ in
                model.refreshPowerCadence()
            }
        }
        .ignoresSafeArea()
    }

    /// One full-bleed, aspect-filled layer — the animated frame and the
    /// two static overlays all render with identical geometry, matching
    /// the composite's scaledToFill presentation.
    private func layer(_ image: CGImage, size: CGSize) -> some View {
        Image(decorative: image, scale: displayScale, orientation: .up)
            .resizable()
            .interpolation(.medium)
            .scaledToFill()
            .frame(width: size.width, height: size.height)
            .clipped()
            .allowsHitTesting(false)
    }
}
