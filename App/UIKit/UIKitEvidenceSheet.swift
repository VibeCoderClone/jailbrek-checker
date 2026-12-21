//
//  UIKitEvidenceSheet.swift
//  JailbreakCheckerUIKit
//
//  Post-scan evidence sheet for the UIKit target — port of the
//  SwiftUI EvidenceSheet.swift / OutcomeCardView: verdict banner,
//  applied scoring rules, device facts, and every module outcome with
//  per-signal findings labeled by tier (Hard/Strong/Weak) and
//  observation kind (Confirmed/Suspicious).
//

import UIKit

final class EvidenceSheetViewController: UIViewController {

    private let engine: ScanEngine

    init(engine: ScanEngine) {
        self.engine = engine
        super.init(nibName: nil, bundle: nil)
        // Presentation style must be set before presentViewController.
        modalPresentationStyle = .pageSheet
    }

    required init?(coder: NSCoder) {
        fatalError("Storyboard init is not supported; this app builds its UI in code.")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIKitTheme.pageBackground

        let scroll = UIScrollView()
        scroll.showsVerticalScrollIndicator = false
        scroll.alwaysBounceVertical = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)

        let content = UIStackView(arrangedSubviews: [])
        content.axis = .vertical
        content.alignment = .fill
        content.spacing = 16
        content.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(content)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor,
                                         constant: 24),
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor,
                                            constant: -24),
            content.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor,
                                             constant: 16),
            content.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor,
                                              constant: -16),
            content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor,
                                           constant: -32),
        ])

        guard let report = engine.report else {
            let placeholder = UILabel()
            placeholder.numberOfLines = 0
            placeholder.text = "No scan report available yet."
            placeholder.textColor = UIKitTheme.textMuted
            content.addArrangedSubview(placeholder)
            return
        }

        content.addArrangedSubview(verdictBanner(report))
        if !report.verdict.appliedRules.isEmpty {
            content.addArrangedSubview(ruleList(report.verdict.appliedRules))
        }
        content.addArrangedSubview(factsCard(report.deviceFacts))

        let sectionHeader = UILabel()
        sectionHeader.attributedText = NSAttributedString(string: "Findings by scan step",
                                                          attributes: [
            .font: UIFont.systemFont(ofSize: 14, weight: .semibold),
            .foregroundColor: UIKitTheme.textPrimary,
        ])
        content.setCustomSpacing(20, after: sectionHeader)
        content.addArrangedSubview(sectionHeader)

        for outcome in report.outcomes {
            content.addArrangedSubview(OutcomeCardView(outcome: outcome))
        }

        let disclaimer = UILabel()
        disclaimer.numberOfLines = 0
        disclaimer.attributedText = NSAttributedString(
            string: "This score is a calibrated estimate from public, read-only signals — not a guarantee. Evasion tools can hide from any client-side probe; use the result as one input in a larger trust decision. See the compliance notes shipped with this app's source for the full assessment.",
            attributes: [
                .font: UIFont.systemFont(ofSize: 11),
                .foregroundColor: UIKitTheme.textFine,
            ])
        content.addArrangedSubview(disclaimer)
        content.setCustomSpacing(6, after: disclaimer)
    }

    // MARK: Sections

    private func verdictBanner(_ report: ScanReport) -> UIView {
        let verdict = report.verdict
        let card = CardView()

        let dot = UIView()
        dot.backgroundColor = Self.bandColor(verdict.band)
        dot.layer.cornerRadius = 5
        dot.translatesAutoresizingMaskIntoConstraints = false
        dot.widthAnchor.constraint(equalToConstant: 10).isActive = true
        dot.heightAnchor.constraint(equalToConstant: 10).isActive = true

        let titleLabel = UILabel()
        titleLabel.attributedText = NSAttributedString(string: Self.bandTitle(verdict.band),
                                                       attributes: [
            .font: UIFont.systemFont(ofSize: 17, weight: .semibold),
            .foregroundColor: UIKitTheme.textPrimary,
        ])
        let scoreLabel = UILabel()
        scoreLabel.attributedText = NSAttributedString(
            string: String(format: "%.0f%%", verdict.score * 100),
            attributes: [
                .font: UIFont.monospacedSystemFont(ofSize: 17, weight: .semibold),
                .foregroundColor: Self.bandColor(verdict.band),
            ])
        let header = UIStackView(arrangedSubviews: [dot, titleLabel, scoreLabel])
        header.axis = .horizontal
        header.alignment = .center
        header.spacing = 10

        let explanation = UILabel()
        explanation.numberOfLines = 0
        explanation.attributedText = NSAttributedString(
            string: "Risk score = P(jailbreak | evidence), combined across \(verdict.independentGroups) independent Strong-or-better evidence group(s) (Weak corroboration is documented in the rules below).",
            attributes: [
                .font: UIFont.systemFont(ofSize: 12),
                .foregroundColor: UIKitTheme.textBody,
            ])

        let meta = UILabel()
        meta.numberOfLines = 0
        meta.attributedText = NSAttributedString(
            string: String(format: "Scan duration %.1f s · %@ mode",
                           report.duration,
                           report.options.deepScan ? "deep" : "standard"),
            attributes: [
                .font: UIFont.systemFont(ofSize: 11),
                .foregroundColor: UIKitTheme.textFine,
            ])

        let stack = UIStackView(arrangedSubviews: [header, explanation, meta])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 10
        card.setContent(stack)
        return card
    }

    private func ruleList(_ rules: [String]) -> UIView {
        let card = CardView()
        let title = UILabel()
        title.attributedText = NSAttributedString(string: "Scoring rules applied",
                                                  attributes: [
            .font: UIFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: UIKitTheme.textPrimary,
        ])
        let stack = UIStackView(arrangedSubviews: [title])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 8

        for rule in rules {
            let row = UIStackView()
            row.axis = .horizontal
            row.alignment = .top
            row.spacing = 8
            let icon = UIKitTheme.symbolImage(["func", "function"],
                                              pointSize: 11,
                                              tint: UIKitTheme.hintIcon)
            let iconView = UIImageView(image: icon)
            iconView.setContentHuggingPriority(.required, for: .horizontal)
            let label = UILabel()
            label.numberOfLines = 0
            label.attributedText = NSAttributedString(string: rule, attributes: [
                .font: UIFont.systemFont(ofSize: 12),
                .foregroundColor: UIKitTheme.textBody,
            ])
            row.addArrangedSubview(iconView)
            row.addArrangedSubview(label)
            stack.addArrangedSubview(row)
        }
        card.setContent(stack)
        return card
    }

    private func factsCard(_ facts: [String: String]) -> UIView {
        let card = CardView()
        let stack = UIStackView(arrangedSubviews: [])
        stack.axis = .vertical
        stack.spacing = 0
        let sorted = facts.sorted { $0.key < $1.key }
        for (index, pair) in sorted.enumerated() {
            let key = UILabel()
            key.attributedText = NSAttributedString(string: pair.key, attributes: [
                .font: UIFont.systemFont(ofSize: 13),
                .foregroundColor: UIKitTheme.textMuted,
            ])
            let value = UILabel()
            value.numberOfLines = 0
            value.textAlignment = .right
            value.attributedText = NSAttributedString(string: pair.value, attributes: [
                .font: UIFont.systemFont(ofSize: 13, weight: .medium),
                .foregroundColor: UIKitTheme.textPrimary,
            ])
            let row = UIStackView(arrangedSubviews: [key, value])
            row.axis = .horizontal
            row.alignment = .firstBaseline
            row.spacing = 12
            row.layoutMargins = UIEdgeInsets(top: 9, left: 14, bottom: 9, right: 14)
            row.isLayoutMarginsRelativeArrangement = true
            stack.addArrangedSubview(row)

            if index < sorted.count - 1 {
                let divider = UIView()
                divider.backgroundColor = UIKitTheme.divider
                divider.heightAnchor.constraint(equalToConstant: 1).isActive = true
                stack.addArrangedSubview(divider)
            }
        }
        card.setContent(stack)
        return card
    }

    // MARK: Styling helpers

    static func bandColor(_ band: CredenceBand) -> UIColor {
        switch band {
        case .clean: return UIKitTheme.stateOk
        case .suspect: return UIKitTheme.stateWarn
        case .elevated: return UIKitTheme.stateElevated
        case .hostile: return UIKitTheme.stateBad
        }
    }

    static func bandTitle(_ band: CredenceBand) -> String {
        switch band {
        case .clean: return "No Jailbreak Detected"
        case .suspect: return "Suspicious Indicators"
        case .elevated: return "Jailbreak Indicators Found"
        case .hostile: return "High-Confidence Jailbreak"
        }
    }
}

// MARK: - Card container

/// Rounded translucent card used by every section (reference `.card`).
final class CardView: UIView {

    private let content = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        content.axis = .vertical
        content.alignment = .fill
        content.spacing = 10
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: topAnchor, constant: 16),
            content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("Storyboard init is not supported; this app builds its UI in code.")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = UIKitTheme.cardRadius
    }

    /// Fill the card with a pre-built section stack (its arranged
    /// subviews are adopted; spacing 10 between blocks).
    func setContent(_ section: UIStackView) {
        content.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for view in section.arrangedSubviews {
            content.addArrangedSubview(view)
        }
    }
}

// MARK: - One module's outcome card

final class OutcomeCardView: UIView {

    private let outcome: ModuleOutcome

    init(outcome: ModuleOutcome) {
        self.outcome = outcome
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        layer.cornerRadius = UIKitTheme.cardRadius
        layer.backgroundColor = UIKitTheme.cardSurface.cgColor
        layer.borderColor = UIKitTheme.cardBorder.cgColor
        layer.borderWidth = 1

        let stack = UIStackView(arrangedSubviews: [])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -14),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
        ])

        // Header: result badge + module title.
        let badge = resultBadge(outcome.result)
        let title = UILabel()
        title.attributedText = NSAttributedString(string: Self.title(for: outcome.moduleID),
                                                  attributes: [
            .font: UIFont.systemFont(ofSize: 14, weight: .semibold),
            .foregroundColor: UIKitTheme.textPrimary,
        ])
        let header = UIStackView(arrangedSubviews: [badge, title])
        header.axis = .horizontal
        header.alignment = .center
        header.spacing = 10
        stack.addArrangedSubview(header)

        if outcome.evidence.isEmpty {
            let empty = UILabel()
            empty.numberOfLines = 0
            empty.attributedText = NSAttributedString(string: Self.emptyStateText(outcome),
                                                      attributes: [
                .font: UIFont.systemFont(ofSize: 12),
                .foregroundColor: UIKitTheme.textBody,
            ])
            stack.addArrangedSubview(empty)
        }

        for item in outcome.evidence {
            let block = evidenceBlock(item)
            stack.addArrangedSubview(block)
        }

        if let note = outcome.note, !outcome.evidence.isEmpty {
            let noteLabel = UILabel()
            noteLabel.numberOfLines = 0
            noteLabel.attributedText = NSAttributedString(string: note, attributes: [
                .font: UIFont.systemFont(ofSize: 11),
                .foregroundColor: UIKitTheme.textMuted,
            ])
            stack.addArrangedSubview(noteLabel)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("Storyboard init is not supported; this app builds its UI in code.")
    }

    // MARK: Pieces

    private func resultBadge(_ result: ModuleResultKind) -> UIView {
        let (names, color): ([String], UIColor) = {
            switch result {
            case .clean: return (["checkmark.circle.fill"], UIKitTheme.stateOk)
            case .indicators: return (["xmark.circle.fill"], UIKitTheme.stateBad)
            case .inconclusive: return (["exclamationmark.circle.fill"], UIKitTheme.stateElevated)
            case .unavailable: return (["minus.circle"], UIColor(hex: 0x7A8394))
            case .error: return (["exclamationmark.triangle.fill"], UIKitTheme.stateBad)
            }
        }()
        let view = UIImageView(image: UIKitTheme.symbolImage(names, pointSize: 15, tint: color))
        view.setContentHuggingPriority(.required, for: .horizontal)
        return view
    }

    private func evidenceBlock(_ item: Evidence) -> UIView {
        let container = UIView()
        container.backgroundColor = UIKitTheme.chipSurface
        container.layer.cornerRadius = 10
        container.translatesAutoresizingMaskIntoConstraints = false

        let chips = UIStackView(arrangedSubviews: [
            Self.makeChip(text: Self.tierText(item.tier).0,
                          color: Self.tierText(item.tier).1),
            Self.makeChip(text: Self.observationText(item.observation).0,
                          color: Self.observationText(item.observation).1),
        ])
        chips.axis = .horizontal
        chips.alignment = .leading
        chips.spacing = 6

        let detail = UILabel()
        detail.numberOfLines = 0
        detail.attributedText = NSAttributedString(string: item.detail, attributes: [
            .font: UIFont.systemFont(ofSize: 12),
            .foregroundColor: UIKitTheme.textPrimary,
        ])

        let group = UILabel()
        group.numberOfLines = 0
        group.attributedText = NSAttributedString(string: "group: \(item.correlationGroup)",
                                                  attributes: [
            .font: UIFont.monospacedSystemFont(ofSize: 10.5, weight: .regular),
            .foregroundColor: UIKitTheme.textFine,
        ])

        let stack = UIStackView(arrangedSubviews: [chips, detail, group])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -10),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10),
        ])
        return container
    }

    private static func tierText(_ tier: EvidenceTier) -> (String, UIColor) {
        switch tier {
        case .hard: return ("HARD", UIKitTheme.stateBad)
        case .strong: return ("STRONG", UIKitTheme.stateElevated)
        case .low: return ("WEAK", UIKitTheme.textMuted)
        }
    }

    private static func observationText(_ kind: ObservationKind) -> (String, UIColor) {
        kind == .observed ? ("CONFIRMED", UIKitTheme.stateOk) : ("SUSPICIOUS", UIKitTheme.stateWarn)
    }

    static func makeChip(text: String, color: UIColor) -> UIView {
        let container = UIView()
        container.backgroundColor = color.withAlphaComponent(0.14)
        container.layer.borderColor = color.withAlphaComponent(0.35).cgColor
        container.layer.borderWidth = 1
        let label = UILabel()
        label.attributedText = NSAttributedString(string: text, attributes: [
            .font: UIFont.monospacedSystemFont(ofSize: 9.5, weight: .bold),
            .foregroundColor: color,
        ])
        label.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 3),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -3),
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 7),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -7),
        ])
        container.layer.cornerRadius = 9 // capsule for the fixed chip height
        return container
    }

    private static func emptyStateText(_ outcome: ModuleOutcome) -> String {
        switch outcome.result {
        case .clean:
            return "No indicators found. All probes for this step completed with clean results."
        case .inconclusive:
            return "No evidence collected. Some probes returned unknown (unreadable or unavailable) — treated as zero update, never as negative evidence."
        case .unavailable:
            return outcome.note ?? "Step did not run on this device class (hardware-only probe gating)."
        case .error:
            return outcome.note ?? "This step failed unexpectedly; the rest of the scan was unaffected."
        case .indicators:
            return "Indicators found."
        }
    }

    private static func title(for moduleID: String) -> String {
        switch moduleID {
        case EnvironmentProbeModule.moduleID: return EnvironmentProbeModule().title
        case LegacyArtifactsModule.moduleID: return LegacyArtifactsModule().title
        case OverlayAnchorsModule.moduleID: return OverlayAnchorsModule().title
        case ExtendedOverlayModule.moduleID: return ExtendedOverlayModule().title
        case MountIntegrityModule.moduleID: return MountIntegrityModule().title
        case SchemeHandlerModule.moduleID: return SchemeHandlerModule().title
        case LoadedImageModule.moduleID: return LoadedImageModule().title
        case TripwireModule.moduleID: return TripwireModule().title
        case TripwireRecheckModule.moduleID: return TripwireRecheckModule().title
        case ExceptionPortModule.moduleID: return ExceptionPortModule().title
        case AppIntegrityModule.moduleID: return AppIntegrityModule().title
        default: return moduleID
        }
    }
}
