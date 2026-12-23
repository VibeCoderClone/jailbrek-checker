//
//  ScanEngine.swift
//  JailbreakChecker
//
//  Scanning orchestration and app state. Responsibilities:
//    - build the step plan from ScanOptions (base + deep steps),
//    - run modules sequentially off the main actor, updating step
//      rows, the progress bar, and the log box as each step finishes,
//    - prevent duplicate/concurrent scans (phase machine + guard),
//    - support cooperative cancellation,
//    - feed collected evidence into RiskScorer and produce the report.
//
//  Deliberate deviation from the report's CredenceEngine (§6.5), which
//  fans probes out on a global queue: this is an interactive scanner,
//  so steps run sequentially with UI updates between them. The probes
//  are millisecond-scale (§6.6), so the whole scan completes in well
//  under a second on hardware — no artificial pacing is added.
//

import Foundation
import Combine

// MARK: - Display types

enum StepState: Equatable {
    case pending
    case running
    case done
    case indicators      // step produced evidence
    case inconclusive    // ran, nothing found, some probes unknown
    case unavailable     // skipped (Simulator gating, disabled step)
    case error           // unexpected failure — scan continues
}

struct StepDisplay: Identifiable {
    let id: String
    let title: String
    var state: StepState
    var note: String?
}

struct LogEntry: Identifiable {
    let id = UUID()
    let time: TimeInterval
    let text: String
    let level: LogLevel
}

enum LogLevel {
    case info      // step summaries
    case verbose   // detail lines (verbose mode)
    case ok        // clean results / completion
    case bad       // detection / failure lines
}

/// Final deliverable of one scan, rendered by EvidenceSheet.
struct ScanReport {
    let verdict: CredenceVerdict
    let outcomes: [ModuleOutcome]
    let deviceFacts: [String: String]
    let startedAt: Date
    let duration: TimeInterval
    let options: ScanOptions
    let simulator: Bool
}

// MARK: - Engine

@MainActor
final class ScanEngine: ObservableObject {

    enum Phase: Equatable {
        case idle
        case running
        case completed
        case cancelled
    }

    // MARK: Published state (UI bindings)

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var steps: [StepDisplay] = []
    @Published private(set) var logs: [LogEntry] = []
    @Published private(set) var progress: Double = 0
    @Published private(set) var progressVisible = false
    @Published private(set) var currentStepLabel = ""
    @Published private(set) var report: ScanReport?
    @Published var options = ScanOptions()

    private var scanTask: Task<Void, Never>?
    private var scanStartDate: Date?
    /// Identity of the currently-active scan. A stale task (Cancel
    /// followed immediately by Check Again while a module is still
    /// running) compares against this before every state write, so late
    /// module completions can never mutate the newer scan's published
    /// state (see execute's phase guards).
    private var activeScanID = UUID()

    /// Status-row text for the current phase/verdict.
    var statusText: String {
        switch phase {
        case .idle: return "Not Checked"
        case .running: return "Checking Device…"
        case .cancelled: return "Scan Cancelled"
        case .completed:
            guard let verdict = report?.verdict else { return "Not Checked" }
            switch verdict.band {
            case .clean:   return "No Jailbreak Detected"
            case .suspect: return "Suspicious Indicators"
            case .elevated: return "Jailbreak Indicators Found"
            case .hostile: return "High-Confidence Jailbreak"
            }
        }
    }

    /// Accent for the status dot.
    var statusColorKind: AppModel.StatusColorKind {
        switch phase {
        case .idle: return .neutral
        case .running: return .running
        case .cancelled: return .neutral
        case .completed:
            switch report?.verdict.band {
            case .clean: return .ok
            case .suspect: return .warn
            case .elevated: return .elevated
            case .hostile: return .bad
            default: return .neutral
            }
        }
    }

    /// Button mode: Start / Cancel / Check Again.
    var buttonMode: AppModel.ButtonMode {
        phase == .running ? .cancel : (phase == .idle ? .start : .again)
    }

    /// Tap target for the evidence sheet (completed scans only).
    var evidenceAvailable: Bool {
        phase == .completed && report != nil
    }

    // MARK: Plan

    /// Step plan, ordered to mirror the reference UI's step list. Deep
    /// steps are inserted inline: the extended overlay sweep after the
    /// anchor step, the tripwire re-verification after the tripwire
    /// step (the reference page inserts deep probes at fixed positions).
    ///
    /// The heuristic families (PF-4 tripwires, PF-8 exception ports)
    /// are experimental (ScanOptions) and only join the plan when the
    /// user opts in from the Options sheet.
    private func buildPlan() -> [any DetectionModule] {
        var plan: [any DetectionModule] = [
            EnvironmentProbeModule(),
            LegacyArtifactsModule(),
            OverlayAnchorsModule(),
        ]
        if options.deepScan {
            plan.append(ExtendedOverlayModule())
        }
        let coreModules: [any DetectionModule] = [
            MountIntegrityModule(),
            SchemeHandlerModule(),
            LoadedImageModule(),
        ]
        plan.append(contentsOf: coreModules)
        if options.tripwireChecks {
            plan.append(TripwireModule())
            if options.deepScan {
                plan.append(TripwireRecheckModule())
            }
        }
        if options.exceptionPortChecks {
            plan.append(ExceptionPortModule())
        }
        plan.append(AppIntegrityModule())
        return plan
    }

    /// Number of steps the next scan will run with the current options.
    /// Drives the idle hero card's probe-count chip.
    var plannedStepCount: Int { buildPlan().count }

    var plannedSteps: [StepDisplay] {
        buildPlan().map { StepDisplay(id: $0.id, title: $0.title, state: .pending, note: nil) }
    }

    // MARK: Actions

    func startScan(env: any DeviceEnvironment) {
        // Guard against duplicate or conflicting scans.
        guard phase != .running else { return }
        scanTask?.cancel()

        phase = .running
        let scanID = UUID()
        activeScanID = scanID
        steps = []
        logs = []
        progress = 0
        progressVisible = true
        currentStepLabel = "preparing…"
        report = nil

        let plan = buildPlan()
        let options = self.options
        let session = ScanSession()
        scanStartDate = Date()

        var modeMarkers: [String] = []
        if options.deepScan { modeMarkers.append("deep scan") }
        if options.tripwireChecks { modeMarkers.append("tripwires") }
        if options.exceptionPortChecks { modeMarkers.append("exception ports") }
        if options.verboseLogs { modeMarkers.append("verbose") }
        addLog("scan started" + (modeMarkers.isEmpty ? "" : " · " + modeMarkers.joined(separator: " · ")),
               level: .info)

        scanTask = Task { [weak self] in
            await self?.execute(plan: plan, env: env, options: options, session: session,
                                scanID: scanID)
        }
    }

    func cancelScan() {
        guard phase == .running else { return }
        scanTask?.cancel()
        // The task observes cancellation between steps; reset now so the
        // UI returns to the reference page's cancel behaviour (hint row
        // restored, progress hidden).
        phase = .cancelled
        steps = []
        logs = []
        progress = 0
        progressVisible = false
        currentStepLabel = ""
        report = nil
    }

    // MARK: Execution

    private func execute(plan: [any DetectionModule],
                         env: any DeviceEnvironment,
                         options: ScanOptions,
                         session: ScanSession,
                         scanID: UUID) async {
        let totalWeight = plan.reduce(0.0) { $0 + $1.progressWeight }
        var completedWeight = 0.0
        var evidence: [Evidence] = []
        var outcomes: [ModuleOutcome] = []
        var deviceFacts: [String: String] = [:]

        // A stale task must not touch the newer scan's state. Modules
        // are non-throwing and never observe cancellation mid-run, so
        // the only defenses are the phase/generation guards here.
        let isStale = { [weak self] in
            guard let self else { return true }
            return self.phase != .running || self.activeScanID != scanID || Task.isCancelled
        }

        for module in plan {
            // Phase guard: covers cooperative cancellation, the user
            // resetting via Cancel mid-step, and a superseded scan.
            guard !isStale() else { return }
            steps.append(StepDisplay(id: module.id,
                                     title: module.title,
                                     state: .pending,
                                     note: nil))
            currentStepLabel = module.title
            setStep(module.id, state: .running)
            let outcome = await module.run(env: env,
                                           options: options,
                                           session: session)
            // The module may have outlived its scan (Cancel + Check
            // Again while it was running). Drop stale results BEFORE
            // any published-state write.
            guard !isStale() else { return }
            outcomes.append(outcome)
            evidence.append(contentsOf: outcome.evidence)

            for line in outcome.logLines {
                addLog(line, level: logLevel(for: outcome.result, line: line))
            }
            if options.verboseLogs {
                for line in outcome.verboseLines {
                    addLog(line, level: .verbose)
                }
            }
            if let note = outcome.note {
                addLog(note, level: .verbose)
            }

            let state: StepState
            switch outcome.result {
            case .clean: state = .done
            case .indicators: state = .indicators
            case .inconclusive: state = .inconclusive
            case .unavailable: state = .unavailable
            case .error: state = .error
            }
            setStep(module.id, state: state, note: outcome.note)

            completedWeight += module.progressWeight
            progress = min(1, completedWeight / max(totalWeight, 0.1))
            // Yield so the row state, progress bar, and logs render
            // between steps (pure cooperative scheduling — no artificial
            // delay).
            await Task.yield()
        }

        guard !isStale() else { return }

        // Scoring step — Layer 3 is pure and synchronous (§5.5).
        currentStepLabel = "Finishing up"
        let verdict = RiskScorer.score(evidence)

        deviceFacts["Device"] = deviceSummary(env: env)
        deviceFacts["Simulator"] = env.isSimulator ? "yes" : "no"
        var modeFacts: [String] = [options.deepScan ? "deep scan" : "standard"]
        if options.tripwireChecks { modeFacts.append("tripwires") }
        if options.exceptionPortChecks { modeFacts.append("exception ports") }
        deviceFacts["Scan mode"] = modeFacts.joined(separator: " + ")
        deviceFacts["Evidence items"] = String(evidence.count)
        // Verdict.independentGroups counts Strong-or-better groups only
        // (the gate's corroborating set); Weak groups are documented in
        // the verdict's applied rules.
        deviceFacts["Independent groups (Strong+)"] = String(verdict.independentGroups)

        let duration = scanStartDate.map { Date().timeIntervalSince($0) } ?? 0
        let built = ScanReport(verdict: verdict,
                               outcomes: outcomes,
                               deviceFacts: deviceFacts,
                               startedAt: scanStartDate ?? Date(),
                               duration: duration,
                               options: options,
                               simulator: env.isSimulator)

        for rule in verdict.appliedRules {
            addLog(rule, level: .verbose)
        }
        switch verdict.band {
        case .clean:
            addLog(String(format: "result: no jailbreak signatures found (score %.1f%%)", verdict.score * 100),
                   level: .ok)
        case .suspect:
            addLog(String(format: "result: suspicious indicators present (score %.1f%%)", verdict.score * 100),
                   level: .bad)
        case .elevated:
            addLog(String(format: "result: jailbreak indicators present (score %.1f%%)", verdict.score * 100),
                   level: .bad)
        case .hostile:
            addLog(String(format: "result: high-confidence jailbreak signatures (score %.1f%%)", verdict.score * 100),
                   level: .bad)
        }

        report = built
        progress = 1
        currentStepLabel = "scan complete"
        progressVisible = true
        phase = .completed
    }

    private func deviceSummary(env: any DeviceEnvironment) -> String {
        let machine = env.sysctlString("hw.machine") ?? "unknown"
        let os = env.sysctlString("kern.osversion") ?? "?"
        return "\(machine) · iOS \(os)"
    }

    private func setStep(_ id: String, state: StepState, note: String? = nil) {
        if let idx = steps.firstIndex(where: { $0.id == id }) {
            steps[idx].state = state
            steps[idx].note = note
        }
    }

    /// Summary lines from a module that produced evidence are red;
    /// "absent"-style and inventory-count lines stay neutral so clean
    /// context does not read as a finding.
    private func logLevel(for result: ModuleResultKind, line: String) -> LogLevel {
        switch result {
        case .indicators:
            let lowered = line.lowercased()
            // Neutral context lines that can appear alongside evidence:
            // per-path "absent" rows and the dyld inventory count.
            let neutral = lowered.contains("absent") || lowered.contains("dyld inventory")
            return neutral ? .info : .bad
        case .clean: return .ok
        case .inconclusive, .unavailable, .error: return .info
        }
    }

    private func addLog(_ text: String, level: LogLevel) {
        let start = scanStartDate ?? Date()
        logs.append(LogEntry(time: Date().timeIntervalSince(start),
                             text: text,
                             level: level))
        // Reference UI caps the log box at 60 lines.
        if logs.count > 60 {
            logs.removeFirst(logs.count - 60)
        }
    }
}
