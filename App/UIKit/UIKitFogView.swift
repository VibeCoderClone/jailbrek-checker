//
//  UIKitFogView.swift
//  JailbreakCheckerUIKit
//
//  The animated fog backdrop for the UIKit target — the direct
//  counterpart of FogBackgroundView (SwiftUI target). A CADisplayLink
//  drives the shared FogRenderer (App/UI/FogRenderer.swift, plain
//  Foundation + CoreGraphics) at ~15 Hz and publishes finished frames
//  into a plain CALayer; two STATIC overlay layers (highlight+vignette,
//  then grain) baked once per resize by the renderer complete the
//  reference look without re-rasterizing them into every frame.
//
//  Accessibility and power behavior (mirrors FogBackgroundView):
//    - Reduce Motion renders a single static frame (no loop).
//    - Low Power Mode halves the frame rate (15 Hz → 8 Hz).
//    - The loop stops when the view leaves the window and only runs
//      while the app is ACTIVE — it pauses for background AND the app
//      switcher / notification shade (resign active), and rebuilds on
//      didBecomeActive. The fog is decorative; nothing behind it needs
//      a fresh backdrop while the user cannot see the app.
//    - CADisplayLink retains its target, so the tick is routed through
//      a weak proxy — the view (not the proxy) can deallocate, and the
//      deinit's invalidate() is actually reachable.
//
//  CPU note: the fog is a cosmetic backdrop, so the render queue runs
//  at .utility QoS — the scheduler always favors user interaction over
//  the next fog frame.
//

import UIKit

final class FogBackgroundView: UIView {

    // MARK: State

    private let renderer = FogRenderer()
    /// Serializes frame rendering; FogRenderer locks internally, this
    /// queue only keeps CADisplayLink ticks from piling up. Utility QoS:
    /// the fog is decorative and must never compete with interaction.
    private let renderQueue = DispatchQueue(label: "jailbreakchecker.fog.render",
                                            qos: .utility)
    private var displayLink: CADisplayLink?
    /// Strongly-held proxy target: CADisplayLink retains the proxy, the
    /// proxy only weakly references this view, so the view's deinit can
    /// run and invalidate the link.
    private var displayLinkProxy: DisplayLinkProxy?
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

        // Static overlays above the animated frame: atmosphere
        // (highlight + vignette) first, grain on top — the same stacking
        // order the renderer's composite used to draw per frame. All
        // three images share the composite's pixel dimensions, so
        // .resize maps them 1:1 onto the fog frame.
        for overlay in [atmosphereLayer, grainLayer] {
            overlay.contentsGravity = CALayerContentsGravity.resize
            overlay.magnificationFilter = .linear
            overlay.isHidden = true
            layer.addSublayer(overlay)
        }

        configureDisplayLink()

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(powerStateChanged),
                           name: .NSProcessInfoPowerStateDidChange, object: nil)
        center.addObserver(self, selector: #selector(reduceMotionChanged),
                           name: UIAccessibility.reduceMotionStatusDidChangeNotification,
                           object: nil)
        center.addObserver(self, selector: #selector(appActivationChanged),
                           name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(appActivationChanged),
                           name: UIApplication.willEnterForegroundNotification, object: nil)
        center.addObserver(self, selector: #selector(appActivationChanged),
                           name: UIApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(appActivationChanged),
                           name: UIApplication.willResignActiveNotification, object: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("Storyboard init is not supported; this app builds its UI in code.")
    }

    deinit {
        displayLink?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: Overlays

    private let atmosphereLayer = CALayer()
    private let grainLayer = CALayer()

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
            let overlays = renderer.staticOverlayImages()
            // Static content: no implicit animations, they never change
            // between frames.
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (overlay, image) in [(atmosphereLayer, overlays.atmosphere),
                                     (grainLayer, overlays.grain)] {
                overlay.contents = image
                overlay.frame = bounds
                overlay.isHidden = image == nil
            }
            CATransaction.commit()
            if reduceMotion {
                renderStaticFrame()
            }
        }
    }

    // MARK: Display link

    /// Weak forwarding target for CADisplayLink (which retains its
    /// target strongly).
    final class DisplayLinkProxy: NSObject {
        weak var owner: FogBackgroundView?

        init(owner: FogBackgroundView) {
            self.owner = owner
            super.init()
        }

        @objc func tick(_ link: CADisplayLink) {
            owner?.displayLinkTicked(link)
        }
    }

    private func configureDisplayLink() {
        if let existing = displayLink {
            existing.invalidate()
            displayLink = nil
            displayLinkProxy = nil
        }
        // Active-only: pause for background AND the app switcher /
        // notification shade (willResignActive). willEnterForeground
        // still fires while .inactive, so didBecomeActive is the resume
        // boundary.
        guard window != nil,
              UIApplication.shared.applicationState == .active else {
            return
        }

        if reduceMotion {
            // Single static frame — no animation loop.
            renderStaticFrame()
            return
        }

        let proxy = DisplayLinkProxy(owner: self)
        displayLinkProxy = proxy
        let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.tick))
        // The fog evolves over minutes, so 15 Hz is visually identical
        // to the reference page's 30 Hz at a fraction of the CPU; Low
        // Power Mode halves it again (66 ms → 125 ms cadence).
        link.preferredFramesPerSecond =
            ProcessInfo.processInfo.isLowPowerModeEnabled ? 8 : 15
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
        // Background/resign-active: stop the link; active again: rebuild
        // it. The applicationState gate in configureDisplayLink decides
        // which of the two happens.
        configureDisplayLink()
    }

    // MARK: Window attachment

    override func didMoveToWindow() {
        super.didMoveToWindow()
        configureDisplayLink()
    }
}
