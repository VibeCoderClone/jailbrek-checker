//
//  UIKitOptionsSheet.swift
//  JailbreakCheckerUIKit
//
//  Options sheet for the UIKit target — port of the SwiftUI
//  OptionsSheet.swift: Scan-mode toggles plus the Experimental
//  section. The sheet content can outgrow the fixed medium height, so
//  it lives in a scroll view.
//
//  As in the SwiftUI target, the reference page's third toggle
//  ("Simulate Detection") is intentionally absent: a shipped scanner
//  must never be able to fabricate results (see COMPLIANCE.md).
//

import UIKit

final class OptionsSheetViewController: UIViewController {

    private let engine: ScanEngine
    private let transitionDelegate = MediumSheetTransition()

    init(engine: ScanEngine) {
        self.engine = engine
        // Custom medium-height presentation must be wired before
        // presentViewController reads the style + transitioning delegate.
        modalPresentationStyle = .custom
        transitioningDelegate = transitionDelegate
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("Storyboard init is not supported; this app builds its UI in code.")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = UIKitTheme.sheetSurface
        view.layer.cornerRadius = 10
        view.layer.masksToBounds = true

        let dragIndicator = DragIndicatorView()
        view.addSubview(dragIndicator)

        // Scroll container — the two-section sheet can exceed the
        // medium height on compact devices.
        let scrollView = UIScrollView()
        scrollView.alwaysBounceVertical = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        let contentStack = UIStackView(arrangedSubviews: buildContent())
        contentStack.axis = .vertical
        contentStack.alignment = .fill
        contentStack.spacing = 0
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        NSLayoutConstraint.activate([
            dragIndicator.topAnchor.constraint(equalTo: view.topAnchor),
            dragIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            dragIndicator.widthAnchor.constraint(equalToConstant: 36),
            dragIndicator.heightAnchor.constraint(equalToConstant: 13),

            scrollView.topAnchor.constraint(equalTo: view.topAnchor, constant: 24),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            contentStack.topAnchor.constraint(equalTo: scrollView.topAnchor),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor, constant: 16),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: -16),
            contentStack.widthAnchor.constraint(equalTo: scrollView.widthAnchor, constant: -32),
        ])
        scrollView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 18, right: 0)
    }

    @objc private func doneTapped() {
        dismiss(animated: true)
    }

    // MARK: Content

    private func buildContent() -> [UIView] {
        let header = UIStackView(arrangedSubviews: [makeHeaderLabel(), makeDoneButton()])
        header.axis = .horizontal
        header.alignment = .center
        header.translatesAutoresizingMaskIntoConstraints = false

        let scanHeader = sectionHeader(icon: "slider.horizontal.3", text: "SCAN MODE")
        let scanGroup = groupCard(rows: [
            toggleRow(icon: "scope",
                      title: "Deep Scan",
                      subtitle: "adds an extended filesystem sweep — and a tripwire re-check when tripwires are enabled",
                      isOn: engine.options.deepScan) { [weak self] isOn in
                Task { @MainActor [weak self] in self?.engine.options.deepScan = isOn }
            },
            toggleRow(icon: "doc.plaintext",
                      title: "Verbose Logs",
                      subtitle: "show detailed probe output in the log box",
                      isOn: engine.options.verboseLogs) { [weak self] isOn in
                Task { @MainActor [weak self] in self?.engine.options.verboseLogs = isOn }
            },
        ])

        let expHeader = sectionHeader(icon: "exclamationmark.triangle", text: "EXPERIMENTAL",
                                      tint: UIColor(hex: 0xFFD60A))
        let expNote = noteRow(icon: "exclamationmark.triangle.fill",
                              text: "Unvalidated heuristics — they can miss real jailbreaks or flag a clean device. Hits are scored like any other probe.")
        let expGroup = groupCard(rows: [
            toggleRow(icon: "link",
                      title: "Hook Tripwires",
                      subtitle: "reads libc prologues for hook patches (PF-4) — legit branch-shaped code can fire it",
                      isOn: engine.options.tripwireChecks) { [weak self] isOn in
                Task { @MainActor [weak self] in self?.engine.options.tripwireChecks = isOn }
            },
            toggleRow(icon: "waveform.path.ecg",
                      title: "Exception-port Audit",
                      subtitle: "self-inspects Mach exception ports for instrumentation (PF-8) — needs hardware validation",
                      isOn: engine.options.exceptionPortChecks) { [weak self] isOn in
                Task { @MainActor [weak self] in self?.engine.options.exceptionPortChecks = isOn }
            },
        ])

        // Vertical rhythm: header, 12, scan header, 8, group,
        // 20, experimental header, 8, note, 8, group.
        let stack = [header, spacer(12), scanHeader, spacer(8), scanGroup,
                     spacer(20), expHeader, spacer(8), expNote, spacer(8), expGroup]
        stack.forEach { $0.translatesAutoresizingMaskIntoConstraints = false }
        return stack
    }

    private func spacer(_ height: CGFloat) -> UIView {
        let v = UIView()
        v.heightAnchor.constraint(equalToConstant: height).isActive = true
        return v
    }

    private func makeHeaderLabel() -> UILabel {
        let label = UILabel()
        label.attributedText = NSAttributedString(string: "Options", attributes: [
            .font: UIFont.systemFont(ofSize: 16, weight: .semibold),
            .foregroundColor: UIKitTheme.textPrimary,
        ])
        return label
    }

    private func makeDoneButton() -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle("Done", for: .normal)
        button.setTitleColor(UIKitTheme.accent, for: .normal)
        button.titleLabel?.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        button.addTarget(self, action: #selector(doneTapped), for: .touchUpInside)
        return button
    }

    /// Icon + uppercase caption, mirroring the SwiftUI section header.
    private func sectionHeader(icon: String, text: String, tint: UIColor = UIKitTheme.textMuted) -> UIView {
        let imageView = UIImageView(image: UIImage(systemName: icon))
        imageView.tintColor = tint
        imageView.contentMode = .scaleAspectFit
        imageView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)

        let label = UILabel()
        label.attributedText = NSAttributedString(string: text, attributes: [
            .font: UIFont.systemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: UIKitTheme.textMuted,
        ])

        let row = UIStackView(arrangedSubviews: [imageView, label])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 7
        row.accessibilityIdentifier = text
        return row
    }

    /// Amber fine print with a leading icon (Experimental caveat).
    private func noteRow(icon: String, text: String) -> UIView {
        let imageView = UIImageView(image: UIImage(systemName: icon))
        imageView.tintColor = UIColor(hex: 0xFFD60A).withAlphaComponent(0.8)
        imageView.contentMode = .scaleAspectFit
        imageView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 12, weight: .regular)
        imageView.setContentHuggingPriority(.required, for: .horizontal)
        imageView.setContentCompressionResistancePriority(.required, for: .horizontal)

        let label = UILabel()
        label.numberOfLines = 0
        label.attributedText = NSAttributedString(string: text, attributes: [
            .font: UIFont.systemFont(ofSize: 11.5),
            .foregroundColor: UIColor(hex: 0x8A92A2),
        ])

        let row = UIStackView(arrangedSubviews: [imageView, label])
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = 8
        row.isLayoutMarginsRelativeArrangement = true
        row.layoutMargins = UIEdgeInsets(top: 0, left: 4, bottom: 0, right: 4)
        return row
    }

    /// Rounded translucent card holding toggle rows with hairline dividers.
    private func groupCard(rows: [UIView]) -> UIView {
        let stack = UIStackView(arrangedSubviews: rows)
        stack.axis = .vertical
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false

        let card = UIView()
        card.backgroundColor = UIColor.white.withAlphaComponent(0.05)
        card.layer.cornerRadius = UIKitTheme.groupRadius
        card.layer.borderColor = UIColor.white.withAlphaComponent(0.07).cgColor
        card.layer.borderWidth = 1
        card.layer.masksToBounds = true
        card.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor),
        ])
        return card
    }

    private func toggleRow(icon: String,
                           title: String,
                           subtitle: String,
                           isOn: Bool,
                           onToggle: @escaping (Bool) -> Void) -> UIView {
        ToggleRowView(icon: icon, title: title, subtitle: subtitle, isOn: isOn, onToggle: onToggle)
    }
}

// MARK: - Toggle row

private final class ToggleRowView: UIView {

    private let switchView = UISwitch()
    private var onToggle: (Bool) -> Void

    init(icon: String, title: String, subtitle: String, isOn: Bool, onToggle: @escaping (Bool) -> Void) {
        super.init(frame: .zero)
        backgroundColor = .clear

        // Icon badge — the UIKit twin of the settings-button look.
        let badge = UIImageView(image: UIImage(systemName: icon))
        badge.tintColor = UIColor(hex: 0xC6CCDA)
        badge.contentMode = .scaleAspectFit
        badge.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)

        let badgeHolder = UIView()
        badgeHolder.backgroundColor = UIColor.white.withAlphaComponent(0.07)
        badgeHolder.layer.cornerRadius = 16
        badgeHolder.layer.borderColor = UIColor.white.withAlphaComponent(0.10).cgColor
        badgeHolder.layer.borderWidth = 1
        badgeHolder.layer.masksToBounds = true
        badgeHolder.translatesAutoresizingMaskIntoConstraints = false
        badgeHolder.addSubview(badge)
        badge.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            badgeHolder.widthAnchor.constraint(equalToConstant: 32),
            badgeHolder.heightAnchor.constraint(equalToConstant: 32),
            badge.centerXAnchor.constraint(equalTo: badgeHolder.centerXAnchor),
            badge.centerYAnchor.constraint(equalTo: badgeHolder.centerYAnchor),
        ])
        badgeHolder.setContentHuggingPriority(.required, for: .horizontal)
        badgeHolder.setContentCompressionResistancePriority(.required, for: .horizontal)
        badgeHolder.isAccessibilityElement = false

        let titleLabel = UILabel()
        titleLabel.attributedText = NSAttributedString(string: title, attributes: [
            .font: UIFont.systemFont(ofSize: 14.5, weight: .medium),
            .foregroundColor: UIKitTheme.textPrimary,
        ])
        let subtitleLabel = UILabel()
        subtitleLabel.numberOfLines = 0
        subtitleLabel.attributedText = NSAttributedString(string: subtitle, attributes: [
            .font: UIFont.systemFont(ofSize: 11.5),
            .foregroundColor: UIKitTheme.toggleSubtitle,
        ])

        let textStack = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        textStack.axis = .vertical
        textStack.alignment = .leading
        textStack.spacing = 2

        switchView.isOn = isOn
        switchView.onTintColor = UIKitTheme.stateOk
        switchView.accessibilityLabel = title
        switchView.translatesAutoresizingMaskIntoConstraints = false
        switchView.addTarget(self, action: #selector(toggleChanged), for: .valueChanged)
        self.onToggle = onToggle

        let row = UIStackView(arrangedSubviews: [badgeHolder, textStack, switchView])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 12
        row.layoutMargins = UIEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
        row.isLayoutMarginsRelativeArrangement = true
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)

        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    @objc private func toggleChanged() {
        onToggle(switchView.isOn)
    }

    required init?(coder: NSCoder) {
        fatalError("Storyboard init is not supported; this app builds its UI in code.")
    }
}
