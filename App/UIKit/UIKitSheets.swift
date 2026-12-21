//
//  UIKitSheets.swift
//  JailbreakCheckerUIKit
//
//  Sheet plumbing for the UIKit target. SwiftUI's presentationDetents
//  (.medium) require iOS 15/16; this custom presentation controller
//  reproduces the medium bottom sheet on iOS 13+, plus the slide
//  transition and the drag indicator.
//
//  Also hosts the full-screen verbose-logs presentation: a modal that
//  zooms out of the scan card's log box (frame + corner-radius morph on
//  a damped spring, dim scrim fading alongside, staged content) and
//  collapses back into the box — the UIKit twin of the SwiftUI target's
//  panel. Reduce Motion swaps the morph for a quick crossfade.
//

import UIKit

// MARK: - Medium-height presentation controller

final class MediumSheetPresentationController: UIPresentationController {

    private let dimmingView = UIView()

    override func presentationTransitionWillBegin() {
        guard let containerView else { return }
        dimmingView.backgroundColor = UIColor.black.withAlphaComponent(0.4)
        dimmingView.frame = containerView.bounds
        dimmingView.alpha = 0
        dimmingView.addGestureRecognizer(UITapGestureRecognizer(
            target: self, action: #selector(dimmedTapped)))
        containerView.insertSubview(dimmingView, at: 0)

        // Fade the dimming in alongside the presentation animation.
        let coordinator = presentedViewController.transitionCoordinator
        coordinator?.animate(alongsideTransition: { _ in
            self.dimmingView.alpha = 1
        }, completion: nil)
        if coordinator == nil {
            UIView.animate(withDuration: 0.35) { self.dimmingView.alpha = 1 }
        }
    }

    override func dismissalTransitionWillBegin() {
        let coordinator = presentedViewController.transitionCoordinator
        coordinator?.animate(alongsideTransition: { _ in
            self.dimmingView.alpha = 0
        }, completion: { _ in
            self.dimmingView.removeFromSuperview()
        })
        if coordinator == nil {
            UIView.animate(withDuration: 0.35, animations: {
                self.dimmingView.alpha = 0
            }, completion: { _ in
                self.dimmingView.removeFromSuperview()
            })
        }
    }

    override func containerViewWillLayoutSubviews() {
        super.containerViewWillLayoutSubviews()
        dimmingView.frame = containerView?.bounds ?? .zero
    }

    override var frameOfPresentedViewInContainerView: CGRect {
        guard let container = containerView else { return .zero }
        let bottomInset = container.safeAreaInsets.bottom
        let height = (container.bounds.height - bottomInset) * 0.5 + bottomInset
        return CGRect(x: 0,
                      y: container.bounds.height - height,
                      width: container.bounds.width,
                      height: height)
    }

    @objc private func dimmedTapped() {
        presentedViewController.dismiss(animated: true)
    }
}

// MARK: - Slide transition

final class SheetSlideAnimator: NSObject, UIViewControllerAnimatedTransitioning {

    let presenting: Bool

    init(presenting: Bool) { self.presenting = presenting }

    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
        0.35
    }

    func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
        let container = transitionContext.containerView
        let key: UITransitionContextViewControllerKey = presenting ? .to : .from
        guard let presentedController = transitionContext.viewController(forKey: key),
              let presentedView = transitionContext.view(forKey: presenting ? .to : .from)
                ?? presentedController.view else {
            transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
            return
        }
        // UIKit may report .zero as the final frame of a dismissed
        // controller, so slide out from the view's current frame.
        let finalFrame = presenting
            ? transitionContext.finalFrame(for: presentedController)
            : presentedView.frame

        if presenting {
            presentedView.frame = finalFrame.offsetBy(dx: 0, dy: finalFrame.height)
            container.addSubview(presentedView)
        }

        UIView.animate(withDuration: transitionDuration(using: transitionContext),
                       delay: 0,
                       options: presenting
                            ? [.curveEaseOut, .beginFromCurrentState]
                            : [.curveEaseIn, .beginFromCurrentState],
                       animations: {
            if self.presenting {
                presentedView.frame = finalFrame
            } else {
                presentedView.frame = finalFrame.offsetBy(dx: 0, dy: finalFrame.height)
            }
        }, completion: { finished in
            if !self.presenting, !transitionContext.transitionWasCancelled {
                presentedView.removeFromSuperview()
            }
            transitionContext.completeTransition(finished && !transitionContext.transitionWasCancelled)
        })
    }
}

/// Transitioning delegate for the medium options sheet.
final class MediumSheetTransition: NSObject, UIViewControllerTransitioningDelegate {

    func presentationController(forPresented presented: UIViewController,
                                presenting: UIViewController?,
                                source: UIViewController) -> UIPresentationController? {
        MediumSheetPresentationController(presentedViewController: presented,
                                          presenting: presenting)
    }

    func animationController(forPresented presented: UIViewController,
                             presenting: UIViewController,
                             source: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        SheetSlideAnimator(presenting: true)
    }

    func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        SheetSlideAnimator(presenting: false)
    }
}

// MARK: - Drag indicator

/// Small grabber bar mimicking SwiftUI's .presentationDragIndicator.
final class DragIndicatorView: UIView {

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        translatesAutoresizingMaskIntoConstraints = false
        let bar = UIView()
        bar.backgroundColor = UIColor.white.withAlphaComponent(0.3)
        bar.layer.cornerRadius = 2.5
        bar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bar)
        NSLayoutConstraint.activate([
            bar.centerXAnchor.constraint(equalTo: centerXAnchor),
            bar.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            bar.widthAnchor.constraint(equalToConstant: 36),
            bar.heightAnchor.constraint(equalToConstant: 5),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("Storyboard init is not supported; this app builds its UI in code.")
    }
}

// MARK: - Full-screen verbose logs
//
// The zoom choreography (mirrors the SwiftUI target in ContentView):
//   open    — the panel mounts at the log box's exact frame with 10pt
//             corners, springs to full screen while the corners square
//             off and the scrim fades in, content settles right after;
//   dismiss — content yields first, then the panel springs back into
//             the box's current frame and re-rounds its corners.

/// Full-screen reader for the verbose logs. Content updates live while
/// a scan streams new lines (the root view controller forwards them).
final class VerboseLogsViewController: UIViewController {

    private let titleLabel = UILabel()
    private let countLabel = UILabel()
    private let textView = UITextView()
    private let emptyLabel = UILabel()
    private let closeButton = UIButton(type: .system)

    var onClose: (() -> Void)?

    private var entries: [LogEntry]

    init(entries: [LogEntry]) {
        self.entries = entries
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .custom
        modalPresentationCapturesStatusBarAppearance = true
    }

    required init?(coder: NSCoder) {
        fatalError("Storyboard init is not supported; this app builds its UI in code.")
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        .lightContent
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIKitTheme.pageBackground

        // Header: title + line count, close button trailing (an obvious
        // way out, per HIG modality).
        let titleStack = UIStackView(arrangedSubviews: [titleLabel, countLabel])
        titleStack.axis = .vertical
        titleStack.alignment = .leading
        titleStack.spacing = 2
        titleStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(titleStack)

        titleLabel.attributedText = NSAttributedString(string: "Verbose Logs", attributes: [
            .font: UIFont.systemFont(ofSize: 17, weight: .semibold),
            .foregroundColor: UIKitTheme.textPrimary,
            .kern: -0.2,
        ])
        countLabel.attributedText = NSAttributedString(string: "", attributes: [
            .font: UIFont.systemFont(ofSize: 12),
            .foregroundColor: UIKitTheme.textMuted,
        ])

        let closeImage = UIKitTheme.symbolImage(["xmark"],
                                                pointSize: 14,
                                                weight: .semibold,
                                                tint: UIColor(hex: 0xC6CCDA))
        closeButton.setImage(closeImage, for: .normal)
        closeButton.backgroundColor = UIColor.white.withAlphaComponent(0.07)
        closeButton.layer.borderColor = UIColor.white.withAlphaComponent(0.10).cgColor
        closeButton.layer.borderWidth = 1
        closeButton.layer.cornerRadius = 18
        closeButton.accessibilityLabel = "Close verbose logs"
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(closeButton)
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)

        // The full log, fully readable: no fade, no truncation, the whole
        // history scrollable in both directions. One point larger than
        // the in-card box for full-screen reading.
        textView.isEditable = false
        textView.isScrollEnabled = true
        textView.showsHorizontalScrollIndicator = false
        textView.showsVerticalScrollIndicator = true
        textView.alwaysBounceVertical = true
        textView.backgroundColor = .clear
        textView.textContainerInset = UIEdgeInsets(top: 8, left: 20, bottom: 16, right: 20)
        textView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(textView)

        emptyLabel.numberOfLines = 0
        emptyLabel.attributedText = NSAttributedString(
            string: "No log output yet — enable Verbose Logs in Options and run a scan.",
            attributes: [
                .font: UIFont.systemFont(ofSize: 13),
                .foregroundColor: UIKitTheme.textBody,
            ])
        emptyLabel.textAlignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            titleStack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor,
                                            constant: 10),
            titleStack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor,
                                                constant: 20),

            closeButton.centerYAnchor.constraint(equalTo: titleStack.centerYAnchor),
            closeButton.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor,
                                                  constant: -20),
            closeButton.widthAnchor.constraint(equalToConstant: 36),
            closeButton.heightAnchor.constraint(equalToConstant: 36),

            textView.topAnchor.constraint(equalTo: titleStack.bottomAnchor, constant: 8),
            textView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            textView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
            emptyLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.leadingAnchor,
                                                constant: 32),
            emptyLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.trailingAnchor,
                                                 constant: -32),
        ])

        setEntries(entries)
    }

    @objc private func closeTapped() {
        onClose?()
    }

    /// Push the engine's current log into the reader (live updates).
    func setEntries(_ entries: [LogEntry]) {
        self.entries = entries

        let font = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 2
        let result = NSMutableAttributedString()
        for entry in entries {
            let stamp = NSAttributedString(string: String(format: "[%5.1fs] ", entry.time), attributes: [
                .font: font,
                .foregroundColor: UIKitTheme.textLogTimestamp,
            ])
            let line = NSAttributedString(string: entry.text + "\n", attributes: [
                .font: font,
                .foregroundColor: entry.level.uiColor,
                .paragraphStyle: paragraph,
            ])
            result.append(stamp)
            result.append(line)
        }
        textView.attributedText = result

        countLabel.attributedText = NSAttributedString(
            string: "\(entries.count) lines · read-only",
            attributes: [
                .font: UIFont.systemFont(ofSize: 12),
                .foregroundColor: UIKitTheme.textMuted,
            ])
        emptyLabel.isHidden = !entries.isEmpty
        textView.isHidden = entries.isEmpty

        // Keep the newest line visible.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let bottom = CGPoint(x: 0,
                                 y: max(0, self.textView.contentSize.height
                                        - self.textView.bounds.height
                                        + self.textView.contentInset.bottom))
            self.textView.setContentOffset(bottom, animated: false)
        }
    }
}

// MARK: - Full-screen zoom presentation controller

/// Full-container presentation with the dim scrim fading alongside the
/// zoom transition (the panel's frame is driven by the animator).
final class LogsExpandPresentationController: UIPresentationController {

    private let dimmingView = UIView()

    override func presentationTransitionWillBegin() {
        guard let containerView else { return }
        dimmingView.backgroundColor = UIColor.black.withAlphaComponent(0.4)
        dimmingView.frame = containerView.bounds
        dimmingView.alpha = 0
        containerView.insertSubview(dimmingView, at: 0)

        let coordinator = presentedViewController.transitionCoordinator
        coordinator?.animate(alongsideTransition: { _ in
            self.dimmingView.alpha = 1
        }, completion: nil)
        if coordinator == nil {
            UIView.animate(withDuration: 0.35) { self.dimmingView.alpha = 1 }
        }
    }

    override func dismissalTransitionWillBegin() {
        let coordinator = presentedViewController.transitionCoordinator
        coordinator?.animate(alongsideTransition: { _ in
            self.dimmingView.alpha = 0
        }, completion: { _ in
            self.dimmingView.removeFromSuperview()
        })
        if coordinator == nil {
            UIView.animate(withDuration: 0.35, animations: {
                self.dimmingView.alpha = 0
            }, completion: { _ in
                self.dimmingView.removeFromSuperview()
            })
        }
    }

    override func containerViewWillLayoutSubviews() {
        // While a transition is running the animator owns the presented
        // view's frame (the zoom morphs it from the log box to full
        // screen); the standard layout pass would snap it straight to
        // frameOfPresentedViewInContainerView and kill the animation
        // mid-flight. Normal layout resumes once the coordinator is gone.
        if presentedViewController.transitionCoordinator == nil {
            super.containerViewWillLayoutSubviews()
        }
        dimmingView.frame = containerView?.bounds ?? .zero
    }

    override var frameOfPresentedViewInContainerView: CGRect {
        containerView?.bounds ?? .zero
    }
}

// MARK: - Full-screen zoom animator

/// Animates the panel between the log box's frame and the full screen:
/// damped spring on frame + corner radius (the hero morph), quick
/// crossfade when Reduce Motion is on or no source box is measurable.
final class LogsExpandAnimator: NSObject, UIViewControllerAnimatedTransitioning {

    let presenting: Bool
    /// The log box's frame in window coordinates; re-queried at
    /// dismissal so the panel collapses into wherever the box is now.
    var sourceFrameProvider: (() -> CGRect?)?

    init(presenting: Bool) {
        self.presenting = presenting
    }

    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
        UIAccessibility.isReduceMotionEnabled ? 0.16 : 0.5
    }

    func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
        let container = transitionContext.containerView
        let controllerKey: UITransitionContextViewControllerKey = presenting ? .to : .from
        let viewKey: UITransitionContextViewKey = presenting ? .to : .from
        guard let controller = transitionContext.viewController(forKey: controllerKey),
              let view = transitionContext.view(forKey: viewKey) ?? controller.view else {
            transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
            return
        }

        let fullFrame = container.bounds
        // A degenerate source rect (box not measurable yet) must fall
        // back to the crossfade like a nil one — animating to or from a
        // zero frame would visibly collapse the panel into a point.
        let rawSource = sourceFrameProvider?().flatMap { $0.isEmpty ? nil : $0 }
        let sourceFrame = rawSource.map { container.convert($0, from: nil) }
            .flatMap { $0.isEmpty ? nil : $0 }
        let reducedMotion = UIAccessibility.isReduceMotionEnabled

        if presenting {
            if reducedMotion || sourceFrame == nil {
                // Crossfade (Reduce Motion) / fade fallback.
                view.frame = fullFrame
                view.alpha = 0
                container.addSubview(view)
                UIView.animate(withDuration: transitionDuration(using: transitionContext),
                               animations: { view.alpha = 1 },
                               completion: { finished in
                    transitionContext.completeTransition(finished && !transitionContext.transitionWasCancelled)
                })
            } else {
                // Zoom: mount at the box's frame, spring to full screen
                // while the corners square off (damped spring — smooth
                // arrival, no bounce, like Apple's zoom transitions).
                view.frame = sourceFrame!
                view.layer.cornerRadius = 10
                view.layer.masksToBounds = true
                container.addSubview(view)

                let spring = UISpringTimingParameters(dampingRatio: 0.85)
                let animator = UIViewPropertyAnimator(duration: 0.5,
                                                      timingParameters: spring)
                animator.addAnimations {
                    view.frame = fullFrame
                    view.layer.cornerRadius = 0
                }
                animator.addCompletion { _ in
                    transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
                }
                animator.startAnimation()
            }
        } else {
            if reducedMotion || sourceFrame == nil {
                UIView.animate(withDuration: transitionDuration(using: transitionContext),
                               animations: { view.alpha = 0 },
                               completion: { _ in
                    view.removeFromSuperview()
                    transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
                })
            } else {
                let spring = UISpringTimingParameters(dampingRatio: 0.85)
                let animator = UIViewPropertyAnimator(duration: 0.5,
                                                      timingParameters: spring)
                animator.addAnimations {
                    view.frame = sourceFrame!
                    view.layer.cornerRadius = 10
                }
                animator.addCompletion { _ in
                    view.removeFromSuperview()
                    transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
                }
                animator.startAnimation()
            }
        }
    }
}

/// Transitioning delegate for the full-screen verbose-logs zoom. The
/// presenter retains this object for the whole presentation (UIKit holds
/// it weakly).
final class LogsExpandTransition: NSObject, UIViewControllerTransitioningDelegate {

    var sourceFrameProvider: (() -> CGRect?)?

    func presentationController(forPresented presented: UIViewController,
                                presenting: UIViewController?,
                                source: UIViewController) -> UIPresentationController? {
        LogsExpandPresentationController(presentedViewController: presented,
                                         presenting: presenting)
    }

    func animationController(forPresented presented: UIViewController,
                             presenting: UIViewController,
                             source: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        // The presentation animator needs the log box's frame too —
        // without it the open zoom always degraded to the crossfade
        // fallback and only the dismissal ever morphed.
        let animator = LogsExpandAnimator(presenting: true)
        animator.sourceFrameProvider = sourceFrameProvider
        return animator
    }

    func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        let animator = LogsExpandAnimator(presenting: false)
        animator.sourceFrameProvider = sourceFrameProvider
        return animator
    }
}
