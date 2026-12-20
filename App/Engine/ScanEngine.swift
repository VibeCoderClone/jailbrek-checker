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
import SwiftUI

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
    var statusColorKind: AppTheme.StatusColorKind {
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
    var buttonMode: AppTheme.ButtonMode {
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
            TripwireModule(),
        ]
        plan.append(contentsOf: coreModules)
        if options.deepScan {
            plan.append(TripwireRecheckModule())
        }
        plan.append(AppIntegrityModule())
        return plan
    }

    // MARK: Actions

    func startScan(env: any DeviceEnvironment) {
        // Guard against duplicate or conflicting scans.
        guard phase != .running else { return }
        scanTask?.cancel()

        phase = .running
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

        addLog("scan started" + (options.deepScan ? " · deep scan" : "") + (options.verboseLogs ? " · verbose" : ""),
               level: .info)

        scanTask = Task { [weak self] in
            await self?.execute(plan: plan, env: env, options: options, session: session)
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
                         session: ScanSession) async {
        let totalWeight = plan.reduce(0.0) { $0 + $1.progressWeight }
        var completedWeight = 0.0
        var evidence: [Evidence] = []
        var outcomes: [ModuleOutcome] = []
        var deviceFacts: [String: String] = [:]

        for module in plan {
            // Phase guard: covers both cooperative cancellation and the
            // user resetting via the Cancel button mid-step (prevents
            // stale rows from being appended after a reset).
            guard phase == .running, !Task.isCancelled else { return }
            steps.append(StepDisplay(id: module.id,
                                     title: module.title,
                                     state: .pending,
                                     note: nil))
            currentStepLabel = module.title
            setStep(module.id, state: .running)
            do {
                let outcome = try await module.run(env: env,
                                                   options: options,
                                                   session: session)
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
            } catch is CancellationError {
                return
            } catch {
                setStep(module.id, state: .error)
                addLog("step failed: \(module.title) — \(error.localizedDescription)", level: .bad)
                outcomes.append(ModuleOutcome(moduleID: module.id,
                                              result: .error,
                                              note: error.localizedDescription))
            }

            completedWeight += module.progressWeight
            progress = min(1, completedWeight / max(totalWeight, 0.1))
            // Yield so the row state, progress bar, and logs render
            // between steps (pure cooperative scheduling — no artificial
            // delay).
            await Task.yield()
        }

        if Task.isCancelled || phase != .running { return }

        // Scoring step — Layer 3 is pure and synchronous (§5.5).
        currentStepLabel = "Finishing up"
        let verdict = RiskScorer.score(evidence)

        deviceFacts["Device"] = deviceSummary(env: env)
        deviceFacts["Simulator"] = env.isSimulator ? "yes" : "no"
        deviceFacts["Scan mode"] = options.deepScan ? "deep scan" : "standard"
        deviceFacts["Evidence items"] = String(evidence.count)
        deviceFacts["Correlating groups"] = String(verdict.independentGroups)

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
    /// "absent"-style lines stay neutral so clean context does not
    /// read as a finding.
    private func logLevel(for result: ModuleResultKind, line: String) -> LogLevel {
        switch result {
        case .indicators:
            let lowered = line.lowercased()
            return (lowered.contains("absent") || lowered.hasPrefix("  →")) ? .info : .bad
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
