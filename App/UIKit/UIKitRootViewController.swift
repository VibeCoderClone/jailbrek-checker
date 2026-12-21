//
//  UIKitRootViewController.swift
//  JailbreakCheckerUIKit
//
//  Main screen for the UIKit target — port of the SwiftUI ContentView.
//  Fog background · top bar (no icon) · status row · scan card ·
//  progress · big scan button · options / evidence sheets.
//
//  The engine, environment, plan, and scoring are the exact shared
//  components the SwiftUI target uses (Core/, ScanEngine,
//  LiveDeviceEnvironment) — only the view layer differs. Engine state
//  arrives through Combine objectWillChange; every render reads the
//  current values, mirroring SwiftUI's body re-evaluation.
//

import UIKit
import Combine

final class RootViewController: UIViewController {

    // MARK: Engine + environment

    /// The single live environment instance for the app's lifetime.
    private let environment = LiveDeviceEnvironment()
    /// Shared scan engine (same type the SwiftUI target drives).
    private let engine = ScanEngine()
    private var cancellables: Set<AnyCancellable> = []

    // MARK: Views

    private let fogView = FogBackgroundView()
    private let topBar = TopBarView()
    private let statusRow = StatusRowView()
    private let scanCard = ScanCardView()
    private let progressSection = ProgressSectionView()
    private let scanButton = ScanButtonView()
    private let footer = UIStackView(arrangedSubviews: [])

    // Full-screen verbose logs presentation. The transition delegate is
    // retained here because UIKit holds it weakly.
    private var logsTransition: LogsExpandTransition?
    private weak var presentedLogsVC: VerboseLogsViewController?

    /// Flexible spacers mirroring the two SwiftUI `Spacer(minLength: 6)`.
    private let spacerA = UILayoutGuide()
    private let spacerB = UILayoutGuide()

    private var didPlayEntrance = false

    // MARK: Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIKitTheme.pageBackground
        view.accessibilityIdentifier = "root"

        buildLayout()
        wireActions()
        observeEngine()
        render()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Reference cap: min(260, 42% of the column height).
        scanCard.setStepsMaxHeight(min(260, view.bounds.height * 0.42))
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        .lightContent
    }

    // MARK: Layout (mirrors ContentView.mainColumn)

    private func buildLayout() {
        fogView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(fogView)

        let container = UIView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.backgroundColor = .clear
        view.addSubview(container)

        footer.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for view in [progressSection, scanButton] {
            footer.addArrangedSubview(view)
        }
        footer.axis = .vertical
        footer.alignment = .fill
        footer.spacing = 0
        footer.setCustomSpacing(14, after: progressSection)
        footer.setCustomSpacing(0, after: scanButton)
        footer.translatesAutoresizingMaskIntoConstraints = false

        for subview in [topBar, statusRow, scanCard, footer] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(subview)
        }
        for guide in [spacerA, spacerB] {
            container.addLayoutGuide(guide)
        }

        // "All checks run locally on this device" fine print removed by
        // request (2025-12); the evidence sheet carries the same facts.

        NSLayoutConstraint.activate([
            // Fog covers the whole screen (ignoresSafeArea).
            fogView.topAnchor.constraint(equalTo: view.topAnchor),
            fogView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            fogView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            fogView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            // Column: maxWidth 430, centered, inset from the safe area
            // by (16, 20, 18, 20) like the SwiftUI padding.
            container.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            container.widthAnchor.constraint(lessThanOrEqualToConstant: UIKitTheme.contentMaxWidth),
            container.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor,
                                           constant: 16),
            container.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor,
                                              constant: -18),
            container.leadingAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.leadingAnchor,
                                               constant: 20),
            container.trailingAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.trailingAnchor,
                                                constant: -20),

            topBar.topAnchor.constraint(equalTo: container.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: container.trailingAnchor),

            spacerA.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            spacerA.bottomAnchor.constraint(equalTo: statusRow.topAnchor),
            spacerA.heightAnchor.constraint(greaterThanOrEqualToConstant: 6),

            statusRow.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            statusRow.trailingAnchor.constraint(equalTo: container.trailingAnchor),

            scanCard.topAnchor.constraint(equalTo: statusRow.bottomAnchor, constant: 18),
            scanCard.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scanCard.trailingAnchor.constraint(equalTo: container.trailingAnchor),

            spacerB.topAnchor.constraint(equalTo: scanCard.bottomAnchor),
            spacerB.bottomAnchor.constraint(equalTo: footer.topAnchor),
            spacerB.heightAnchor.constraint(greaterThanOrEqualToConstant: 6),

            footer.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        // Distribute leftover space evenly across the two spacers
        // (SwiftUI Spacers share the extra height equally).
        let equal = spacerA.heightAnchor.constraint(equalTo: spacerB.heightAnchor)
        equal.priority = UILayoutPriority(999)
        equal.isActive = true
    }

    // MARK: Actions

    private func wireActions() {
        topBar.onGear = { [weak self] in
            self?.showOptions()
        }
        scanButton.addTarget(self, action: #selector(mainButtonTapped), for: .touchUpInside)
        statusRow.addTarget(self, action: #selector(statusRowTapped), for: .touchUpInside)
        scanCard.onExpandLogs = { [weak self] in
            self?.showFullLogs()
        }
    }

    @objc private func mainButtonTapped() {
        // Mirror ContentView.handleMainButton.
        if engine.phase == .running {
            engine.cancelScan()
        } else {
            engine.startScan(env: environment)
        }
    }

    @objc private func statusRowTapped() {
        guard engine.evidenceAvailable else { return }
        showEvidence()
    }

    private func showOptions() {
        let sheet = OptionsSheetViewController(engine: engine)
        present(sheet, animated: true)
    }

    private func showEvidence() {
        let sheet = EvidenceSheetViewController(engine: engine)
        present(sheet, animated: true)
    }

    /// Full-screen verbose logs: zooms out of the scan card's log box
    /// (frame + corner-radius spring, dim scrim, staged content) and
    /// collapses back into it on close — the UIKit twin of the SwiftUI
    /// target's panel in ContentView.
    private func showFullLogs() {
        guard presentedLogsVC == nil else { return }
        let logsVC = VerboseLogsViewController(entries: engine.logs)
        let transition = LogsExpandTransition()
        transition.sourceFrameProvider = { [weak self] in
            self?.scanCard.logsBoxFrameInWindow()
        }
        logsVC.transitioningDelegate = transition
        logsVC.onClose = { [weak logsVC] in
            logsVC?.dismiss(animated: true)
        }
        logsTransition = transition
        presentedLogsVC = logsVC
        present(logsVC, animated: true)
    }

    // MARK: Engine binding

    private func observeEngine() {
        engine.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                // objectWillChange fires *before* the mutation lands;
                // hop to the next main-actor turn so render() sees the
                // final state (SwiftUI does the same via its update
                // cycle).
                Task { @MainActor [weak self] in
                    self?.render()
                }
            }
            .store(in: &cancellables)
    }

    /// Push all current engine state into the views (idempotent).
    @MainActor private func render() {
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        statusRow.update(text: engine.statusText,
                         kind: engine.statusColorKind,
                         isRunning: engine.phase == .running,
                         reduceMotion: reduceMotion)
        statusRow.setTappable(engine.evidenceAvailable)
        scanCard.update(steps: engine.steps,
                        logs: engine.logs,
                        showSteps: engine.phase == .running || engine.phase == .completed,
                        showLogs: engine.options.verboseLogs,
                        isSimulatorHint: environment.isSimulator)
        progressSection.isHidden = !engine.progressVisible
        progressSection.update(progress: engine.progress,
                               currentStep: engine.currentStepLabel)
        scanButton.setMode(engine.buttonMode)
        // Live-update the full-screen reader while a scan streams lines.
        presentedLogsVC?.setEntries(engine.logs)
    }

    // MARK: Entrance animation (staggered like the reference page)

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didPlayEntrance else { return }
        didPlayEntrance = true

        if UIAccessibility.isReduceMotionEnabled {
            return
        }

        // (delay, view) pairs matching ContentView's stagger.
        let targets: [(Double, UIView)] = [
            (0.05, topBar),
            (0.14, statusRow),
            (0.22, scanCard),
            (0.32, footer),
        ]
        for (delay, target) in targets {
            target.alpha = 0
            target.transform = CGAffineTransform(translationX: 0, y: 16)
            let timing = UICubicTimingParameters(controlPoint1: CGPoint(x: 0.22, y: 0.7),
                                                 controlPoint2: CGPoint(x: 0.3, y: 1))
            let animator = UIViewPropertyAnimator(duration: 0.7, timingParameters: timing)
            animator.addAnimations {
                target.alpha = 1
                target.transform = .identity
            }
            animator.startAnimation(afterDelay: delay)
        }
    }
}
