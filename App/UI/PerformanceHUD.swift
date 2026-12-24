//
//  PerformanceHUD.swift
//  JailbreakChecker
//
//  Performance HUD and element picker, toggled by shaking the device.
//  They live in their own window so they stay above sheets. It takes
//  touches only while picking, and on the picker button.
//
//  Every value is measured. CPU, RAM and threads cover this app only.
//

import SwiftUI
import UIKit
import Darwin

// MARK: - Shake to toggle

extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        super.motionEnded(motion, with: event)
        if motion == .motionShake, let scene = windowScene {
            PerformanceHUD.toggle(in: scene)
        }
    }
}

/// Lets touches through to the app unless `claims` says otherwise.
private final class HUDWindow: UIWindow {
    var claims: ((CGPoint) -> Bool)?

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        claims?(point) ?? false
    }
}

@MainActor
enum PerformanceHUD {
    private static var window: UIWindow?
    private static var monitor: PerformanceMonitor?

    static func toggle(in scene: UIWindowScene) {
        if let shown = window {
            monitor?.stop()
            shown.isHidden = true
            monitor = nil
            window = nil
            return
        }
        let newMonitor = PerformanceMonitor()
        let picker = PickerModel()
        let host = UIHostingController(
            rootView: DeveloperOverlayView(picker: picker, monitor: newMonitor))
        host.view.backgroundColor = .clear

        let overlay = HUDWindow(windowScene: scene)
        overlay.claims = { [weak picker] point in
            guard let picker else { return false }
            return picker.isPicking || picker.buttonFrame.contains(point)
        }
        overlay.windowLevel = .alert + 1
        overlay.overrideUserInterfaceStyle = .dark
        overlay.rootViewController = host
        overlay.isHidden = false

        newMonitor.start()
        monitor = newMonitor
        window = overlay
    }
}

// MARK: - Sampling

@MainActor
final class PerformanceMonitor: NSObject, ObservableObject {
    nonisolated static let historyLength = 17
    nonisolated static let threadRows = 5

    struct ThreadLoad: Identifiable {
        let id: UInt64
        let name: String
        let usage: Double
    }

    @Published private(set) var fps: Int?
    @Published private(set) var cpu: Double?
    @Published private(set) var memory: String?
    @Published private(set) var threads: [ThreadLoad] = []
    @Published private(set) var cpuHistory: [Double] = []

    private var link: CADisplayLink?
    private var windowStart: CFTimeInterval = 0
    private var frames = 0

    func start() {
        sampleSystem()
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// Must be called: CADisplayLink retains its target.
    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard windowStart > 0 else {
            windowStart = link.timestamp
            return
        }
        frames += 1
        let elapsed = link.timestamp - windowStart
        guard elapsed >= 0.5 else { return }
        // A long gap means the app was suspended, not that it dropped frames.
        if elapsed < 1.5 { fps = Int((Double(frames) / elapsed).rounded()) }
        sampleSystem()
        frames = 0
        windowStart = link.timestamp
    }

    private func sampleSystem() {
        memory = Self.appMemory()
        guard let usage = threadUsage() else { return }
        cpu = usage.total
        threads = usage.busiest
        cpuHistory.append(usage.total)
        if cpuHistory.count > Self.historyLength {
            cpuHistory.removeFirst(cpuHistory.count - Self.historyLength)
        }
    }

    /// CPU use of this app, summed over its threads (100% = one core),
    /// and its busiest threads.
    private func threadUsage() -> (total: Double, busiest: [ThreadLoad])? {
        var list: thread_act_array_t?
        var count: mach_msg_type_number_t = 0
        guard task_threads(mach_task_self_, &list, &count) == KERN_SUCCESS,
              let ports = list else { return nil }
        defer {
            for i in 0..<Int(count) {
                mach_port_deallocate(mach_task_self_, ports[i])
            }
            vm_deallocate(mach_task_self_,
                          vm_address_t(UInt(bitPattern: ports)),
                          vm_size_t(Int(count) * MemoryLayout<thread_t>.stride))
        }

        var total = 0.0
        var samples: [(port: thread_t, id: UInt64, usage: Double)] = []

        for i in 0..<Int(count) {
            var info = thread_basic_info()
            var size = mach_msg_type_number_t(
                MemoryLayout<thread_basic_info>.size / MemoryLayout<integer_t>.size)
            let result = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                    thread_info(ports[i], thread_flavor_t(THREAD_BASIC_INFO), $0, &size)
                }
            }
            guard result == KERN_SUCCESS, info.flags & TH_FLAGS_IDLE == 0 else { continue }

            let usage = Double(info.cpu_usage) / Double(TH_USAGE_SCALE) * 100
            total += usage

            var id = UInt64(ports[i])
            if let handle = pthread_from_mach_thread_np(ports[i]) {
                pthread_threadid_np(handle, &id)
            }
            samples.append((ports[i], id, usage))
        }

        // Ties (mostly idle threads at 0%) keep a fixed order.
        samples.sort { $0.usage != $1.usage ? $0.usage > $1.usage : $0.id < $1.id }

        // Sampling runs on the main thread.
        let mainThread = pthread_mach_thread_np(pthread_self())
        let busiest = samples.prefix(Self.threadRows).map { sample in
            ThreadLoad(id: sample.id,
                       name: sample.port == mainThread ? "Main thread"
                           : Self.threadName(sample.port),
                       usage: sample.usage)
        }
        return (total, busiest)
    }

    private static func threadName(_ thread: thread_t) -> String {
        if let handle = pthread_from_mach_thread_np(thread) {
            var buffer = [CChar](repeating: 0, count: 64)
            if pthread_getname_np(handle, &buffer, buffer.count) == 0, buffer[0] != 0 {
                // "com.apple.uikit.eventfetch-thread" -> "eventfetch-thread"
                let full = String(cString: buffer)
                return full.split(separator: ".").last.map { String($0) } ?? full
            }
        }
        return "<anonymous>"
    }

    /// This app's memory footprint, the figure Xcode's memory gauge tracks.
    private static func appMemory() -> String? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return String(format: "%.1f MB", Double(info.phys_footprint) / 1_048_576)
    }
}

// MARK: - View

struct PerformanceHUDView: View {
    @ObservedObject var monitor: PerformanceMonitor

    var body: some View {
        panel
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var panel: some View {
        VStack(spacing: 0) {
            row("FPS", monitor.fps.map { String($0) } ?? "–")
            row("CPU", monitor.cpu.map { percent($0) } ?? "–")
            row("RAM", monitor.memory ?? "–")
            graph
                .frame(width: 144, height: 24)
                .padding(.vertical, 4)
                .accessibilityLabel("CPU sample graph")
            ForEach(monitor.threads) { thread in
                row(thread.name, percent(thread.usage))
            }
        }
        .font(.system(size: 11, design: .monospaced))
        .foregroundColor(AppTheme.textPrimary)
        .padding(.init(top: 14, leading: 16, bottom: 10, trailing: 16))
        .frame(width: 176)
        .background(RoundedRectangle(cornerRadius: 28).fill(Color.black.opacity(0.72)))
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Text(label).foregroundColor(Color(hex: 0xA4ADB0)).lineLimit(1)
            Spacer(minLength: 0)
            Text(value).lineLimit(1).fixedSize()
        }
        .frame(height: 16)
    }

    private func percent(_ value: Double) -> String {
        String(format: "%.0f%%", value)
    }

    private var graph: some View {
        let values = monitor.cpuHistory
        return Canvas { context, size in
            guard values.count > 1 else { return }
            let ceiling = max(100, values.max() ?? 100)
            let step = size.width / CGFloat(PerformanceMonitor.historyLength - 1)
            let first = PerformanceMonitor.historyLength - values.count
            let points = values.enumerated().map { index, value in
                CGPoint(x: CGFloat(first + index) * step,
                        y: size.height - 1 - (size.height - 2) * CGFloat(value / ceiling))
            }
            var path = Path()
            path.move(to: points[0])
            for (a, b) in zip(points, points.dropFirst()) {
                let middle = (a.x + b.x) / 2
                path.addCurve(to: b,
                              control1: CGPoint(x: middle, y: a.y),
                              control2: CGPoint(x: middle, y: b.y))
            }
            context.stroke(path, with: .color(Color(hex: 0x8FB8C9)), lineWidth: 1.4)
        }
    }
}
