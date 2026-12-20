//
//  UIKitFogView.swift
//  JailbreakCheckerUIKit
//
//  The animated fog backdrop for the UIKit target — the direct
//  counterpart of FogBackgroundView (SwiftUI target). A CADisplayLink
//  drives the shared FogRenderer (App/UI/FogRenderer.swift, plain
//  Foundation + CoreGraphics) at ~30 Hz and publishes finished frames
//  into a plain CALayer; two static gradient overlays complete the
//  reference look.
//
//  Accessibility and power behavior (mirrors FogBackgroundView):
//    - Reduce Motion renders a single static frame (no loop).
//    - Low Power Mode halves the frame rate (30 Hz → 15 Hz).
//    - The loop pauses when the view leaves the window or the app
//      resigns active.
//

import UIKit

final class FogBackgroundView: UIView {

    // MARK: State

    private let renderer = FogRenderer()
    /// Serializes frame rendering; FogRenderer locks internally, this
    /// queue only keeps CADisplayLink ticks from piling up.
    private let renderQueue = DispatchQueue(label: "jailbreakchecker.fog.render",
                                            qos: .userInitiated)
    private var displayLink: CADisplayLink?
    private var renderInFlight = false
    private var renderStart = CACurrentMediaTime()
    private var configuredSize: CGSize = .zero
    private var configuredScale: CGFloat = 0
    private var reduceMotion = UIAccessibility.isReduceMotionEnabled

    // MARK: Init

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = UIKitTheme.pageBackground
        // scaledToFill + clipped, like the SwiftUI port.
        layer.contentsGravity = CALayerContentsGravity.resizeAspectFill
        layer.magnificationFilter = .linear

        configureDisplayLink()

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(powerStateChanged),
                           name: .NSProcessInfoPowerStateDidChange, object: nil)
        center.addObserver(self, selector: #selector(reduceMotionChanged),
                           name: UIAccessibility.reduceMotionStatusDidChangeNotification,
                           object: nil)
        center.addObserver(self, selector: #selector(appActivationChanged),
                           name: UIApplication.willResignActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(appActivationChanged),
                           name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("Storyboard init is not supported; this app builds its UI in code.")
    }

    deinit {
        displayLink?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: Layout

    override var intrinsicContentSize: CGSize { CGSize.zero }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = traitCollection.displayScale
        if bounds.size != configuredSize || scale != configuredScale {
            configuredSize = bounds.size
            configuredScale = scale
            // FogRenderer clamps the scale to 1.75 like the reference
            // page's devicePixelRatio cap. Safe on the main thread: the
            // renderer serializes configuration against in-flight renders.
            renderer.configure(pointSize: bounds.size, scale: scale)
            if reduceMotion {
                renderStaticFrame()
            }
        }
    }

    // MARK: Display link

    private func configureDisplayLink() {
        if let existing = displayLink {
            existing.invalidate()
            displayLink = nil
        }
        guard window != nil, UIApplication.shared.applicationState != .background else {
            return
        }

        if reduceMotion {
            // Single static frame — no animation loop.
            renderStaticFrame()
            return
        }

        let link = CADisplayLink(target: self, selector: #selector(displayLinkTicked))
        // Low Power Mode halves the frame rate (33 ms → 66 ms cadence).
        link.preferredFramesPerSecond =
            ProcessInfo.processInfo.isLowPowerModeEnabled ? 15 : 30
        link.add(to: .main, forMode: .common)
        displayLink = link
        renderStart = CACurrentMediaTime()
    }

    @objc private func displayLinkTicked(_ link: CADisplayLink) {
        guard !renderInFlight else { return }
        let t = CACurrentMediaTime() - renderStart
        renderInFlight = true
        renderQueue.async { [renderer] in
            let image = renderer.renderFrame(time: t)
            DispatchQueue.main.async {
                self.applyFrame(image)
                self.renderInFlight = false
            }
        }
    }

    private func renderStaticFrame() {
        // Same anchor time as FogModel's Reduce Motion frame.
        renderQueue.async { [renderer] in
            let image = renderer.renderFrame(time: 12.3)
            DispatchQueue.main.async {
                self.applyFrame(image)
            }
        }
    }

    private func applyFrame(_ image: CGImage?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = image
        CATransaction.commit()
    }

    // MARK: Notifications

    @objc private func powerStateChanged() {
        // Rebuild the link so the cadence picks up the new power state.
        configureDisplayLink()
    }

    @objc private func reduceMotionChanged() {
        reduceMotion = UIAccessibility.isReduceMotionEnabled
        configureDisplayLink()
    }

    @objc private func appActivationChanged() {
        configureDisplayLink()
    }

    // MARK: Window attachment

    override func didMoveToWindow() {
        super.didMoveToWindow()
        configureDisplayLink()
    }
}
