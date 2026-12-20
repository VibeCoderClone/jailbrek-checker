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
//    - The loop stops when the view leaves the window and pauses while
//      the app is backgrounded (CADisplayLink also pauses on its own
//      while backgrounded; the link is rebuilt on foreground entry).
//    - CADisplayLink retains its target, so the tick is routed through
//      a weak proxy — the view (not the proxy) can deallocate, and the
//      deinit's invalidate() is actually reachable.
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
        guard window != nil, UIApplication.shared.applicationState != .background else {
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
        // Background: stop the link; foreground: rebuild it. (During
        // willResignActive applicationState is still .active, so the
        // backgrounding notifications are the reliable boundary.)
        configureDisplayLink()
    }

    // MARK: Window attachment

    override func didMoveToWindow() {
        super.didMoveToWindow()
        configureDisplayLink()
    }
}
