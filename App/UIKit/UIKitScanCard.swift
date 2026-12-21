//
//  UIKitScanCard.swift
//  JailbreakCheckerUIKit
//
//  The scan card for the UIKit target — hint row, step list with its
//  state icons, and the log box, ported from the SwiftUI
//  ScanCardView / HintRowView / StepListView / StepIconView /
//  LogBoxView in Components.swift.
//
//  Layout notes: the card body is one vertical UIStackView so hidden
//  sections (hint ↔ steps/log switch) collapse exactly like the
//  SwiftUI conditionals did. The steps scroll view follows its
//  content height up to the cap set by the root view controller
//  (min(260, 42% of the column height)), then clips and scrolls.
//

import UIKit

// MARK: - Card container

final class ScanCardView: UIView {

    private let hintRow = HintRowView()
    private let stepsScroll = UIScrollView()
    private let stepsStack = UIStackView()
    private let logBox = LogBoxView()

    /// Opens the verbose logs full screen (expand button on the log box).
    var onExpandLogs: (() -> Void)? {
        didSet { logBox.onExpand = onExpandLogs }
    }

    /// Steps-list height cap, set by the root view controller on layout
    /// (reference: min(260, 42% of the column height)).
    private var stepsHeightCap: NSLayoutConstraint!

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear

        layer.cornerRadius = UIKitTheme.cardRadius
        layer.backgroundColor = UIKitTheme.cardSurface.cgColor
        layer.borderColor = UIKitTheme.cardBorder.cgColor
        layer.borderWidth = 1
        // Reference shadow: black 65%, radius 25, y 18.
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.65
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width: 0, height: 9)

        stepsScroll.showsVerticalScrollIndicator = false
        stepsScroll.alwaysBounceVertical = false
        stepsScroll.translatesAutoresizingMaskIntoConstraints = false

        stepsStack.axis = .vertical
        stepsStack.spacing = 0
        stepsStack.translatesAutoresizingMaskIntoConstraints = false
        stepsScroll.addSubview(stepsStack)

        // Card body: one collapsible column (hidden sections vanish,
        // like the SwiftUI `if` branches).
        let body = UIStackView(arrangedSubviews: [hintRow, stepsScroll, logBox])
        body.axis = .vertical
        body.alignment = .fill
        body.spacing = 0
        body.setCustomSpacing(4, after: stepsScroll) // reference log box gap
        body.translatesAutoresizingMaskIntoConstraints = false
        addSubview(body)

        NSLayoutConstraint.activate([
            stepsStack.topAnchor.constraint(equalTo: stepsScroll.contentLayoutGuide.topAnchor),
            stepsStack.bottomAnchor.constraint(equalTo: stepsScroll.contentLayoutGuide.bottomAnchor),
            stepsStack.leadingAnchor.constraint(equalTo: stepsScroll.contentLayoutGuide.leadingAnchor),
            stepsStack.trailingAnchor.constraint(equalTo: stepsScroll.contentLayoutGuide.trailingAnchor),
            stepsStack.widthAnchor.constraint(equalTo: stepsScroll.frameLayoutGuide.widthAnchor),

            body.topAnchor.constraint(equalTo: topAnchor),
            body.leadingAnchor.constraint(equalTo: leadingAnchor),
            body.trailingAnchor.constraint(equalTo: trailingAnchor),
            body.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        // Follow the content up to the cap: content-following equality
        // sits below the required ≤ cap, so oversize clips + scrolls.
        let contentFollow = stepsScroll.heightAnchor
            .constraint(equalTo: stepsStack.heightAnchor)
        contentFollow.priority = UILayoutPriority(999)
        contentFollow.isActive = true
        stepsHeightCap = stepsScroll.heightAnchor
            .constraint(lessThanOrEqualToConstant: 260)
        stepsHeightCap.isActive = true
        // (Log box squeeze behavior: LogBoxView's internal height
        // equality is required, so when the card is squeezed on small
        // screens the step list absorbs the shortfall and scrolls —
        // verbose lines are never compressed out of view.)

        render(mode: .hint)
    }

    required init?(coder: NSCoder) {
        fatalError("Storyboard init is not supported; this app builds its UI in code.")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Re-measure the log box now that the width is final.
        logBox.reflowForWidth()
    }

    /// Root view controller drives the GeometryReader-equivalent cap:
    /// min(260, 42% of the column height).
    func setStepsMaxHeight(_ height: CGFloat) {
        stepsHeightCap.constant = height
    }

    /// The log box's frame in window coordinates — the launch/target
    /// rect for the full-screen expand transition. `nil` while the box
    /// is hidden (hint mode or verbose logs off).
    func logsBoxFrameInWindow() -> CGRect? {
        guard !logBox.isHidden, logBox.window != nil else { return nil }
        return logBox.convert(logBox.bounds, to: nil)
    }

    private enum CardMode { case hint, steps }

    private func render(mode: CardMode) {
        hintRow.isHidden = mode == .steps
        stepsScroll.isHidden = mode == .hint
        logBox.isHidden = mode == .hint
    }

    /// Push engine state into the card (mirror of the SwiftUI
    /// ScanCardView parameters).
    func update(steps: [StepDisplay],
                logs: [LogEntry],
                showSteps: Bool,
                showLogs: Bool,
                isSimulatorHint: Bool) {
        if showSteps {
            render(mode: .steps)
            rebuildSteps(steps)
            logBox.isHidden = !showLogs
            if showLogs {
                logBox.update(entries: logs)
            }
        } else {
            render(mode: .hint)
            hintRow.setText(isSimulator: isSimulatorHint)
        }
    }

    private func rebuildSteps(_ steps: [StepDisplay]) {
        for view in stepsStack.arrangedSubviews {
            stepsStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        for (index, step) in steps.enumerated() {
            stepsStack.addArrangedSubview(StepRowView(step: step))
            if index < steps.count - 1 {
                // Reference rows indent their separator 60pt.
                stepsStack.addArrangedSubview(StepDividerView())
            }
        }
        // Keep the viewport anchored at the newest row while scanning.
        DispatchQueue.main.async {
            let bottom = self.stepsScroll.contentSize.height - self.stepsScroll.bounds.height
            self.stepsScroll.setContentOffset(CGPoint(x: 0, y: max(0, bottom)), animated: false)
        }
    }
}

/// 1pt separator inset 60pt from the leading edge (reference rows).
final class StepDividerView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        let line = UIView()
        line.backgroundColor = UIKitTheme.divider
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 60),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.topAnchor.constraint(equalTo: topAnchor),
            line.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(equalToConstant: 1),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("Storyboard init is not supported; this app builds its UI in code.")
    }
}

// MARK: - Hint row

final class HintRowView: UIView {

    private let iconView = UIImageView()
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear

        iconView.contentMode = .center
        iconView.isHidden = true // set in setText (image availability)

        // Icon + text in a horizontal stack so a missing SF Symbol
        // collapses the icon slot and the text stays flush-left.
        let row = UIStackView(arrangedSubviews: [iconView, label])
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = 11
        row.layoutMargins = UIEdgeInsets(top: 16, left: 18, bottom: 16, right: 18)
        row.isLayoutMarginsRelativeArrangement = true
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)

        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 20),
        ])
        label.numberOfLines = 0
    }

    required init?(coder: NSCoder) {
        fatalError("Storyboard init is not supported; this app builds its UI in code.")
    }

    func setText(isSimulator: Bool) {
        let text = isSimulator
            ? "This is the iOS Simulator: hardware-only probes are gated off here (§5.8), so most steps will report unavailable. Run on a physical device for a meaningful scan."
            : "Run a scan to check this device for jailbreak signatures. Every probe is read-only — nothing on this device is installed, modified, or sent anywhere."
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        paragraph.lineBreakMode = .byWordWrapping
        label.attributedText = NSAttributedString(string: text, attributes: [
            .font: UIFont.systemFont(ofSize: 13),
            .foregroundColor: UIKitTheme.textBody,
            .paragraphStyle: paragraph,
        ])
        let icon = UIKitTheme.symbolImage(["shield.lefthalf.filled", "shield.fill", "shield"],
                                          pointSize: 17, tint: UIKitTheme.hintIcon)
        iconView.image = icon
        iconView.isHidden = icon == nil
    }
}

// MARK: - Step row

final class StepRowView: UIView {

    private let iconView = StepIconView()
    private let titleLabel = UILabel()
    private let noteLabel = UILabel()

    init(step: StepDisplay) {
        super.init(frame: .zero)
        backgroundColor = .clear

        let textStack = UIStackView(arrangedSubviews: [titleLabel, noteLabel])
        textStack.axis = .vertical
        textStack.alignment = .leading
        textStack.spacing = 1

        let row = UIStackView(arrangedSubviews: [iconView, textStack])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 13
        row.layoutMargins = UIEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
        row.isLayoutMarginsRelativeArrangement = true
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)

        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 22),
            iconView.heightAnchor.constraint(equalToConstant: 22),
        ])

        noteLabel.font = UIFont.systemFont(ofSize: 11)
        noteLabel.textColor = UIKitTheme.textMuted
        noteLabel.numberOfLines = 2

        apply(step: step)
    }

    required init?(coder: NSCoder) {
        fatalError("Storyboard init is not supported; this app builds its UI in code.")
    }

    private func apply(step: StepDisplay) {
        let showsNote = step.state == .unavailable || step.state == .inconclusive
            || step.state == .error
        noteLabel.isHidden = !showsNote || step.note == nil
        noteLabel.text = showsNote ? step.note : nil

        // Mirror the SwiftUI label classes: running / detected rows are
        // medium weight; idle rows are muted.
        let (color, weight): (UIColor, UIFont.Weight) = {
            switch step.state {
            case .pending: return (UIKitTheme.textStepIdle, .regular)
            case .running: return (UIKitTheme.textPrimary, .medium)
            case .done: return (UIKitTheme.textStepDone, .regular)
            case .indicators: return (UIKitTheme.stepFail, .medium)
            case .inconclusive: return (UIKitTheme.textStepIdle, .regular)
            case .unavailable, .error: return (UIColor(hex: 0x7A8394), .regular)
            }
        }()
        titleLabel.attributedText = NSAttributedString(string: step.title, attributes: [
            .font: UIFont.systemFont(ofSize: 14, weight: weight),
            .foregroundColor: color,
        ])
        iconView.setState(step.state)
    }
}

// MARK: - Step icon

/// Step icons: pending ring, running spinner, done check, fail cross,
/// amber warning, gray minus — matching the reference icon states.
final class StepIconView: UIView {

    private let ringLayer = CAShapeLayer()
    private let arcLayer = CAShapeLayer()
    private let imageView = UIImageView()

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 22, height: 22))
        layer.addSublayer(ringLayer)
        layer.addSublayer(arcLayer)
        imageView.contentMode = .center
        imageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.centerXAnchor.constraint(equalTo: centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("Storyboard init is not supported; this app builds its UI in code.")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let ringRect = bounds.insetBy(dx: 0.15, dy: 0.15)
        ringLayer.frame = bounds
        ringLayer.path = UIBezierPath(ovalIn: ringRect).cgPath
        ringLayer.strokeColor = UIColor(hex: 0x7A8394).withAlphaComponent(0.5).cgColor
        ringLayer.fillColor = UIColor.clear.cgColor
        ringLayer.lineWidth = 1.7

        let arcRect = bounds.insetBy(dx: 1, dy: 1)
        arcLayer.frame = bounds
        arcLayer.path = UIBezierPath(ovalIn: arcRect).cgPath
        arcLayer.strokeColor = UIKitTheme.stateRunningIcon.cgColor
        arcLayer.fillColor = UIColor.clear.cgColor
        arcLayer.lineWidth = 2.4
        arcLayer.lineCap = .round
        arcLayer.strokeStart = 0
        arcLayer.strokeEnd = 0.7
        CATransaction.commit()
    }

    func setState(_ state: StepState) {
        imageView.image = nil
        ringLayer.isHidden = true
        arcLayer.isHidden = true
        arcLayer.removeAnimation(forKey: "spin")

        switch state {
        case .pending:
            ringLayer.isHidden = false
        case .running:
            arcLayer.isHidden = false
            let spin = CABasicAnimation(keyPath: "transform.rotation")
            spin.fromValue = 0
            spin.toValue = CGFloat.pi * 2
            spin.duration = 1
            spin.repeatCount = .infinity
            spin.timingFunction = CAMediaTimingFunction(name: .linear)
            arcLayer.add(spin, forKey: "spin")
        case .done:
            imageView.image = UIKitTheme.symbolImage(["checkmark.circle.fill"],
                                                     pointSize: 21,
                                                     tint: UIKitTheme.stateOk)
        case .indicators:
            imageView.image = UIKitTheme.symbolImage(["xmark.circle.fill"],
                                                     pointSize: 21,
                                                     tint: UIKitTheme.stateBad)
        case .inconclusive:
            imageView.image = UIKitTheme.symbolImage(["exclamationmark.circle.fill"],
                                                     pointSize: 21,
                                                     tint: UIKitTheme.stateElevated)
        case .unavailable, .error:
            imageView.image = UIKitTheme.symbolImage(["minus.circle"],
                                                     pointSize: 21,
                                                     tint: UIColor(hex: 0x7A8394))
        }
        imageView.isHidden = imageView.image == nil
    }
}

// MARK: - Log box

final class LogBoxView: UIView {

    private let textView = UITextView()
    private var heightConstraint: NSLayoutConstraint!

    /// Opens the verbose logs full screen. `nil` hides the button.
    var onExpand: (() -> Void)? {
        didSet { expandButton.isHidden = onExpand == nil }
    }

    private let expandButton = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear

        layer.cornerRadius = 10
        layer.backgroundColor = UIKitTheme.logSurface.cgColor
        layer.borderColor = UIKitTheme.logBorder.cgColor
        layer.borderWidth = 1
        // The reference page faded the log box's top edge; the fade made
        // the lines under it unreadable, so it was removed — every line
        // is now fully visible and the box scrolls freely.

        textView.isEditable = false
        textView.isScrollEnabled = true
        textView.showsHorizontalScrollIndicator = false
        textView.showsVerticalScrollIndicator = true
        textView.backgroundColor = .clear
        textView.textContainerInset = UIEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        textView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(textView)

        // Full-screen expand control (top-trailing corner, like the
        // SwiftUI target's log box).
        let expandImage = UIKitTheme.symbolImage(["arrow.up.left.and.arrow.down.right"],
                                                 pointSize: 11,
                                                 weight: .semibold,
                                                 tint: UIColor(hex: 0xC6CCDA))
        expandButton.setImage(expandImage, for: .normal)
        expandButton.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        expandButton.layer.borderColor = UIColor.white.withAlphaComponent(0.10).cgColor
        expandButton.layer.borderWidth = 1
        expandButton.layer.cornerRadius = 13
        expandButton.layer.masksToBounds = true
        expandButton.accessibilityLabel = "Open verbose logs full screen"
        expandButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(expandButton)

        heightConstraint = heightAnchor.constraint(equalToConstant: 60)
        // Required: the box always keeps its measured content height (up
        // to the 132pt cap below); the flexible step list yields first.
        heightConstraint.isActive = true
        let cap = heightAnchor
            .constraint(lessThanOrEqualToConstant: UIKitTheme.logBoxMaxHeight)
        cap.isActive = true

        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: topAnchor),
            textView.bottomAnchor.constraint(equalTo: bottomAnchor),
            textView.leadingAnchor.constraint(equalTo: leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: trailingAnchor),

            expandButton.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            expandButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            expandButton.widthAnchor.constraint(equalToConstant: 26),
            expandButton.heightAnchor.constraint(equalToConstant: 26),
        ])

        expandButton.addTarget(self, action: #selector(expandTapped), for: .touchUpInside)
        expandButton.isHidden = true
    }

    required init?(coder: NSCoder) {
        fatalError("Storyboard init is not supported; this app builds its UI in code.")
    }

    @objc private func expandTapped() {
        onExpand?()
    }

    func update(entries: [LogEntry]) {
        let font = UIFont.monospacedSystemFont(ofSize: 11, weight: .regular)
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
        reflowForWidth()
    }

    /// Size the box to its content (up to the 132pt cap) and keep the
    /// newest line visible. Called from update() and on layout.
    func reflowForWidth() {
        guard bounds.width > 24, textView.attributedText.length > 0 else { return }
        let textWidth = bounds.width - 24 // textContainerInset
        let textHeight = textView.attributedText.boundingRect(
            with: CGSize(width: textWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil).height
        let contentHeight = textHeight + 20 // inset
        heightConstraint.constant = min(UIKitTheme.logBoxMaxHeight, ceil(contentHeight))
        // Autoscroll to the newest line (SwiftUI ScrollViewReader behavior).
        DispatchQueue.main.async {
            let bottom = CGPoint(x: 0,
                                 y: max(0, self.textView.contentSize.height
                                        - self.textView.bounds.height))
            self.textView.setContentOffset(bottom, animated: false)
        }
    }
}
