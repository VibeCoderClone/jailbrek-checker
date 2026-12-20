//
//  UIKitOptionsSheet.swift
//  JailbreakCheckerUIKit
//
//  Options sheet for the UIKit target — port of the SwiftUI
//  OptionsSheet.swift. Two toggles apply to the next scan.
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

        // Header: Options · Done
        let headerLabel = UILabel()
        headerLabel.attributedText = NSAttributedString(string: "Options", attributes: [
            .font: UIFont.systemFont(ofSize: 16, weight: .semibold),
            .foregroundColor: UIKitTheme.textPrimary,
        ])
        let doneButton = UIButton(type: .system)
        doneButton.setTitle("Done", for: .normal)
        doneButton.setTitleColor(UIKitTheme.accent, for: .normal)
        doneButton.titleLabel?.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        doneButton.addTarget(self, action: #selector(doneTapped), for: .touchUpInside)

        let header = UIStackView(arrangedSubviews: [headerLabel, doneButton])
        header.axis = .horizontal
        header.alignment = .center
        header.translatesAutoresizingMaskIntoConstraints = false

        // Toggle group.
        let deepRow = ToggleRowView(title: "Deep Scan",
                                    subtitle: "adds extended filesystem and tripwire re-verification steps",
                                    isOn: engine.options.deepScan) { [weak self] isOn in
            // The engine is MainActor-isolated (shared with SwiftUI);
            // hop so the toggle write lands on the main actor.
            Task { @MainActor [weak self] in
                self?.engine.options.deepScan = isOn
            }
        }
        let verboseRow = ToggleRowView(title: "Verbose Logs",
                                       subtitle: "show detailed probe output in the log box",
                                       isOn: engine.options.verboseLogs) { [weak self] isOn in
            Task { @MainActor [weak self] in
                self?.engine.options.verboseLogs = isOn
            }
        }

        let divider = UIView()
        divider.backgroundColor = UIKitTheme.divider
        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.heightAnchor.constraint(equalToConstant: 1).isActive = true

        let groupStack = UIStackView(arrangedSubviews: [deepRow, divider, verboseRow])
        groupStack.axis = .vertical
        groupStack.spacing = 0
        groupStack.translatesAutoresizingMaskIntoConstraints = false

        let groupCard = UIView()
        groupCard.backgroundColor = UIColor.white.withAlphaComponent(0.05)
        groupCard.layer.cornerRadius = UIKitTheme.groupRadius
        groupCard.layer.borderColor = UIColor.white.withAlphaComponent(0.07).cgColor
        groupCard.layer.borderWidth = 1
        groupCard.layer.masksToBounds = true
        groupCard.translatesAutoresizingMaskIntoConstraints = false
        groupCard.addSubview(groupStack)

        // Fine print.
        let finePrint = UILabel()
        finePrint.numberOfLines = 0
        finePrint.textAlignment = .center
        finePrint.attributedText = NSAttributedString(
            string: "Changes apply to the next scan. No option changes what the probes read — only how much is checked and how much detail is shown.",
            attributes: [
                .font: UIFont.systemFont(ofSize: 11),
                .foregroundColor: UIColor(hex: 0x767E8F),
            ])
        finePrint.translatesAutoresizingMaskIntoConstraints = false

        for subview in [header, groupCard, finePrint] {
            view.addSubview(subview)
        }

        NSLayoutConstraint.activate([
            dragIndicator.topAnchor.constraint(equalTo: view.topAnchor),
            dragIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            dragIndicator.widthAnchor.constraint(equalToConstant: 36),
            dragIndicator.heightAnchor.constraint(equalToConstant: 13),

            header.topAnchor.constraint(equalTo: view.topAnchor, constant: 24),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),

            groupCard.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 14),
            groupCard.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            groupCard.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            groupStack.topAnchor.constraint(equalTo: groupCard.topAnchor),
            groupStack.bottomAnchor.constraint(equalTo: groupCard.bottomAnchor),
            groupStack.leadingAnchor.constraint(equalTo: groupCard.leadingAnchor),
            groupStack.trailingAnchor.constraint(equalTo: groupCard.trailingAnchor),

            finePrint.topAnchor.constraint(equalTo: groupCard.bottomAnchor, constant: 12),
            finePrint.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            finePrint.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
        ])
    }

    @objc private func doneTapped() {
        dismiss(animated: true)
    }
}

// MARK: - Toggle row

private final class ToggleRowView: UIView {

    private let switchView = UISwitch()
    private var onToggle: (Bool) -> Void

    init(title: String, subtitle: String, isOn: Bool, onToggle: @escaping (Bool) -> Void) {
        super.init(frame: .zero)
        backgroundColor = .clear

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

        let row = UIStackView(arrangedSubviews: [textStack, switchView])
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
