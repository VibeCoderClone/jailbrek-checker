//
//  UIKitControls.swift
//  JailbreakCheckerUIKit
//
//  Reusable UIKit pieces ported from the SwiftUI Components.swift:
//  top bar, status pill with its pulsing dot, and the big scan button.
//  Every color/geometry token comes from UIKitTheme (same reference
//  page values as AppTheme.swift).
//
//  Deliberate difference requested by the product owner: the top bar
//  shows title + subtitle only — the magnifying-glass icon badge that
//  the reference design (and the original SwiftUI port) had left of
//  the title was removed.
//

import UIKit

// MARK: - Top bar

final class TopBarView: UIView {

    var onGear: (() -> Void)?

    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let gearButton = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear

        // Title block. NOTE: the app-icon badge that used to sit left
        // of this block was removed by request.
        let titleStack = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        titleStack.axis = .vertical
        titleStack.alignment = .leading
        titleStack.spacing = 2
        titleStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleStack)

        titleLabel.attributedText = Self.styled("Jailbreak Checker",
                                                size: 17,
                                                weight: .semibold,
                                                color: UIKitTheme.textPrimary,
                                                kern: -0.2)
        subtitleLabel.attributedText = Self.styled("device security scan",
                                                   size: 12,
                                                   weight: .regular,
                                                   color: UIKitTheme.textMuted)

        // Gear button: 40×40 translucent circle, as in the reference.
        let gearImage = UIKitTheme.symbolImage(["gearshape", "gear"],
                                               pointSize: 16,
                                               weight: .medium,
                                               tint: UIKitTheme.gearIcon)
        gearButton.setImage(gearImage, for: .normal)
        gearButton.backgroundColor = UIColor.white.withAlphaComponent(0.07)
        gearButton.layer.borderColor = UIColor.white.withAlphaComponent(0.10).cgColor
        gearButton.layer.borderWidth = 1
        gearButton.layer.cornerRadius = 20
        gearButton.translatesAutoresizingMaskIntoConstraints = false
        gearButton.accessibilityLabel = "Options"
        addSubview(gearButton)

        NSLayoutConstraint.activate([
            titleStack.leadingAnchor.constraint(equalTo: leadingAnchor),
            titleStack.centerYAnchor.constraint(equalTo: centerYAnchor),

            gearButton.trailingAnchor.constraint(equalTo: trailingAnchor),
            gearButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            gearButton.widthAnchor.constraint(equalToConstant: 40),
            gearButton.heightAnchor.constraint(equalToConstant: 40),
        ])

        // Height: the gear circle drives the row height.
        heightAnchor.constraint(equalToConstant: 40).withPriority(UILayoutPriority(999)).isActive = true

        gearButton.addTarget(self, action: #selector(gearTapped), for: .touchUpInside)
        gearButton.addTarget(self, action: #selector(gearPressed), for: .touchDown)
        gearButton.addTarget(self, action: #selector(gearReleased),
                             for: [.touchUpInside, .touchUpOutside, .touchCancel])
    }

    required init?(coder: NSCoder) {
        fatalError("Storyboard init is not supported; this app builds its UI in code.")
    }

    @objc private func gearTapped() { onGear?() }

    /// Press feedback matching the reference page's `:active` scale.
    @objc private func gearPressed() {
        UIView.animate(withDuration: 0.15) { self.gearButton.transform = .init(scaleX: 0.975, y: 0.975) }
    }

    @objc private func gearReleased() {
        UIView.animate(withDuration: 0.15) { self.gearButton.transform = .identity }
    }

    // MARK: Helpers

    private static func styled(_ text: String, size: CGFloat, weight: UIFont.Weight,
                               color: UIColor, kern: CGFloat = 0) -> NSAttributedString {
        let base: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color,
        ]
        guard kern != 0 else { return NSAttributedString(string: text, attributes: base) }
        var attributed = base
        attributed[.kern] = kern
        return NSAttributedString(string: text, attributes: attributed)
    }
}

private extension NSLayoutConstraint {
    /// The top bar's intrinsic height is a soft preference — the stack
    /// may compress on narrow widths.
    func withPriority(_ priority: UILayoutPriority) -> NSLayoutConstraint {
        self.priority = priority
        return self
    }
}

// MARK: - Status row

final class StatusRowView: UIControl {

    private let dotView = StatusDotView()
    private let label = UILabel()
    private let chevronView = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear

        for view in [dotView, label, chevronView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }

        label.attributedText = Self.styled("Not Checked", size: 17,
                                           weight: .semibold,
                                           color: UIKitTheme.textPrimary,
                                           kern: -0.1)

        let chevron = UIKitTheme.symbolImage(["chevron.right"],
                                             pointSize: 12,
                                             weight: .semibold,
                                             tint: UIKitTheme.textMuted)
        chevronView.image = chevron
        chevronView.isHidden = true
        chevronView.contentMode = .center

        NSLayoutConstraint.activate([
            dotView.leadingAnchor.constraint(equalTo: leadingAnchor),
            dotView.centerYAnchor.constraint(equalTo: centerYAnchor),
            dotView.widthAnchor.constraint(equalToConstant: 12),
            dotView.heightAnchor.constraint(equalToConstant: 12),

            label.leadingAnchor.constraint(equalTo: dotView.trailingAnchor,
                                           constant: 10),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),

            chevronView.leadingAnchor.constraint(equalTo: label.trailingAnchor,
                                                 constant: 8),
            chevronView.trailingAnchor.constraint(equalTo: trailingAnchor),
            chevronView.centerYAnchor.constraint(equalTo: centerYAnchor),
            chevronView.widthAnchor.constraint(equalToConstant: 16),

            heightAnchor.constraint(equalToConstant: 24),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("Storyboard init is not supported; this app builds its UI in code.")
    }

    /// Push the engine's status into the row.
    func update(text: String, kind: AppModel.StatusColorKind, isRunning: Bool,
                reduceMotion: Bool) {
        label.attributedText = Self.styled(text, size: 17, weight: .semibold,
                                           color: UIKitTheme.textPrimary,
                                           kern: -0.1)
        dotView.update(kind: kind, pulsing: isRunning && !reduceMotion)
    }

    /// The row is tappable only once evidence is available (completed
    /// scans); the chevron mirrors that state.
    func setTappable(_ tappable: Bool) {
        chevronView.isHidden = !tappable
        isUserInteractionEnabled = tappable
        accessibilityTraits = tappable ? .button : .none
    }

    private static func styled(_ text: String, size: CGFloat, weight: UIFont.Weight,
                               color: UIColor, kern: CGFloat) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [
            .font: UIFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color,
            .kern: kern,
        ])
    }
}

// MARK: - Status dot

/// Status dot: idle gray, pulsing orange while scanning, glowing state
/// color on completion (reference `.dot` styles).
final class StatusDotView: UIView {

    private let dotLayer = CALayer()
    private let ringLayer = CAShapeLayer()
    private var glowColor: UIColor = .clear

    override init(frame: CGRect) {
        super.init(frame: CGRect(x: 0, y: 0, width: 12, height: 12))
        layer.addSublayer(ringLayer)
        layer.addSublayer(dotLayer)
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) {
        fatalError("Storyboard init is not supported; this app builds its UI in code.")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let dotFrame = CGRect(x: (bounds.width - 10) / 2, y: (bounds.height - 10) / 2,
                              width: 10, height: 10)
        dotLayer.frame = dotFrame
        dotLayer.cornerRadius = 5
        dotLayer.shadowPath = UIBezierPath(ovalIn: dotFrame).cgPath
        let ringFrame = CGRect(x: (bounds.width - 12) / 2, y: (bounds.height - 12) / 2,
                               width: 12, height: 12)
        ringLayer.frame = ringFrame
        ringLayer.path = UIBezierPath(ovalIn: ringFrame).cgPath
        CATransaction.commit()
    }

    func update(kind: AppModel.StatusColorKind, pulsing: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let color = kind.uiColor
        dotLayer.backgroundColor = color.cgColor
        glowColor = (kind == .neutral || kind == .running) ? .clear
            : color.withAlphaComponent(0.55)
        dotLayer.shadowColor = glowColor.cgColor
        dotLayer.shadowOpacity = glowColor == .clear ? 0 : 0.55
        dotLayer.shadowRadius = 2.5
        dotLayer.shadowOffset = .zero
        ringLayer.strokeColor = UIKitTheme.stateRunning.withAlphaComponent(0.45).cgColor
        ringLayer.fillColor = UIColor.clear.cgColor
        ringLayer.lineWidth = 2
        CATransaction.commit()
        setPulsing(pulsing)
    }

    /// Expanding ring pulse (reference `@keyframes pulse`).
    private func setPulsing(_ pulsing: Bool) {
        ringLayer.removeAnimation(forKey: "pulse-scale")
        ringLayer.removeAnimation(forKey: "pulse-fade")
        guard pulsing else { return }

        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 1.0
        scale.toValue = 2.0
        scale.duration = 1.6
        scale.repeatCount = .infinity
        scale.timingFunction = CAMediaTimingFunction(name: .easeOut)
        ringLayer.add(scale, forKey: "pulse-scale")

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1.0
        fade.toValue = 0.0
        fade.duration = 1.6
        fade.repeatCount = .infinity
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        ringLayer.add(fade, forKey: "pulse-fade")
    }
}

// MARK: - Big button

final class ScanButtonView: UIControl {

    private let gradientLayer = CAGradientLayer()
    private let iconView = UIImageView()
    private let titleLabel = UILabel()

    private var mode: AppModel.ButtonMode = .start {
        didSet { guard mode != oldValue else { return }; renderContent() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        layer.cornerRadius = UIKitTheme.buttonRadius

        gradientLayer.cornerRadius = UIKitTheme.buttonRadius
        gradientLayer.startPoint = CGPoint(x: 0.5, y: 0)
        gradientLayer.endPoint = CGPoint(x: 0.5, y: 1)
        layer.insertSublayer(gradientLayer, at: 0)

        let stack = UIStackView(arrangedSubviews: [iconView, titleLabel])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 9
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        titleLabel.attributedText = Self.titleText("Start Scan")
        iconView.contentMode = .center

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: UIKitTheme.buttonHeight),
        ])

        addTarget(self, action: #selector(pressed), for: .touchDown)
        addTarget(self, action: #selector(released),
                  for: [.touchUpInside, .touchUpOutside, .touchCancel])
        renderContent()
    }

    required init?(coder: NSCoder) {
        fatalError("Storyboard init is not supported; this app builds its UI in code.")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradientLayer.frame = bounds
        CATransaction.commit()
    }

    func setMode(_ newMode: AppModel.ButtonMode) {
        mode = newMode
    }

    // MARK: Content per mode

    private func renderContent() {
        let isCancel = mode == .cancel
        gradientLayer.colors = isCancel
            ? [UIKitTheme.cancelButtonTop.cgColor, UIKitTheme.cancelButtonBottom.cgColor]
            : [UIKitTheme.buttonGradientTop.cgColor, UIKitTheme.buttonGradientBottom.cgColor]
        // Reference page: only the blue button casts a glow.
        layer.shadowColor = isCancel
            ? UIColor.clear.cgColor
            : UIKitTheme.buttonGradientBottom.withAlphaComponent(0.55).cgColor
        layer.shadowOpacity = isCancel ? 0 : 1
        layer.shadowRadius = 7
        layer.shadowOffset = CGSize(width: 0, height: 6)

        let (iconNames, title, accessibility): ([String], String, String) = {
            switch mode {
            case .start: return (["magnifyingglass"], "Start Scan", "Start scan")
            case .cancel: return (["stop.fill"], "Cancel", "Cancel scan")
            case .again: return (["arrow.clockwise"], "Check Again", "Scan again")
            }
        }()
        let icon = UIKitTheme.symbolImage(iconNames, pointSize: 17, weight: .semibold,
                                          tint: .white)
        iconView.image = icon
        iconView.isHidden = icon == nil
        titleLabel.attributedText = Self.titleText(title)
        self.accessibilityLabel = accessibility
    }

    private static func titleText(_ text: String) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        return NSAttributedString(string: text, attributes: [
            .font: UIFont.systemFont(ofSize: 17, weight: .semibold),
            .foregroundColor: UIColor.white,
            .kern: -0.1,
            .paragraphStyle: paragraph,
        ])
    }

    // MARK: Press feedback (reference `:active` scale .975)

    @objc private func pressed() {
        UIView.animate(withDuration: 0.15) { self.transform = .init(scaleX: 0.975, y: 0.975) }
    }

    @objc private func released() {
        UIView.animate(withDuration: 0.15) { self.transform = .identity }
    }
}
