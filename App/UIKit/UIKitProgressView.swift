//
//  UIKitProgressView.swift
//  JailbreakCheckerUIKit
//
//  Progress section for the UIKit target — 4pt capsule bar with a
//  gradient fill and the step / percent caption row (port of the
//  SwiftUI ProgressSectionView).
//

import UIKit

final class ProgressSectionView: UIView {

    private let fillView = UIView()
    private let fillGradient = CAGradientLayer()
    private let stepLabel = UILabel()
    private let percentLabel = UILabel()
    private var fillWidth: NSLayoutConstraint!

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear

        let track = UIView()
        track.backgroundColor = UIKitTheme.progressTrack
        track.layer.cornerRadius = 2
        track.translatesAutoresizingMaskIntoConstraints = false
        addSubview(track)

        fillView.layer.cornerRadius = 2
        // Reference: fill glow (progressFillTop 60%, radius 6).
        fillView.layer.shadowColor = UIKitTheme.progressFillTop.cgColor
        fillView.layer.shadowOpacity = 0.6
        fillView.layer.shadowRadius = 3
        fillView.layer.shadowOffset = .zero
        fillView.translatesAutoresizingMaskIntoConstraints = false
        track.addSubview(fillView)

        fillGradient.startPoint = CGPoint(x: 0, y: 0.5)
        fillGradient.endPoint = CGPoint(x: 1, y: 0.5)
        fillGradient.cornerRadius = 2
        fillGradient.colors = [UIKitTheme.progressFillTop.cgColor,
                               UIKitTheme.progressFillBottom.cgColor]
        fillView.layer.insertSublayer(fillGradient, at: 0)

        for label in [stepLabel, percentLabel] {
            label.font = UIFont.systemFont(ofSize: 11.5)
            label.textColor = UIKitTheme.progressCaption
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
        }
        stepLabel.lineBreakMode = .byTruncatingTail

        NSLayoutConstraint.activate([
            track.topAnchor.constraint(equalTo: topAnchor),
            track.leadingAnchor.constraint(equalTo: leadingAnchor),
            track.trailingAnchor.constraint(equalTo: trailingAnchor),
            track.heightAnchor.constraint(equalToConstant: 4),

            fillView.topAnchor.constraint(equalTo: track.topAnchor),
            fillView.bottomAnchor.constraint(equalTo: track.bottomAnchor),
            fillView.leadingAnchor.constraint(equalTo: track.leadingAnchor),
            fillView.widthAnchor.constraint(equalToConstant: 4),

            stepLabel.topAnchor.constraint(equalTo: track.bottomAnchor, constant: 7),
            stepLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
            stepLabel.bottomAnchor.constraint(equalTo: bottomAnchor),

            percentLabel.topAnchor.constraint(equalTo: stepLabel.topAnchor),
            percentLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
            percentLabel.leadingAnchor.constraint(
                greaterThanOrEqualTo: stepLabel.trailingAnchor, constant: 12),
            percentLabel.bottomAnchor.constraint(equalTo: stepLabel.bottomAnchor),
        ])
        fillWidth = fillView.constraints.first { $0.firstAttribute == .width }
    }

    required init?(coder: NSCoder) {
        fatalError("Storyboard init is not supported; this app builds its UI in code.")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fillGradient.frame = fillView.bounds
        fillView.layer.shadowPath = UIBezierPath(roundedRect: fillView.bounds,
                                                 cornerRadius: 2).cgPath
        CATransaction.commit()
    }

    func update(progress: Double, currentStep: String) {
        stepLabel.text = currentStep
        percentLabel.text = "\(Int((progress * 100).rounded()))%"
        let width = max(4, bounds.width * progress)
        // Reference animation: linear 0.18s.
        UIView.animate(withDuration: 0.18, delay: 0, options: [.curveLinear, .beginFromCurrentState]) {
            self.fillWidth.constant = width
            self.layoutIfNeeded()
        }
    }
}
