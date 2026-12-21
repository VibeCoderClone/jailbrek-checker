//
//  UIKitSheets.swift
//  JailbreakCheckerUIKit
//
//  Sheet plumbing for the UIKit target. SwiftUI's presentationDetents
//  (.medium) require iOS 15/16; this custom presentation controller
//  reproduces the medium bottom sheet on iOS 13+, plus the slide
//  transition and the drag indicator.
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
