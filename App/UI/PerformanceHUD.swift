//
//  PerformanceHUD.swift
//  JailbreakChecker
//
//  Performance HUD, toggled by shaking the device. It lives in its own
//  window so it stays above sheets, and it never intercepts touches.
//
//  Every value is measured. GPU time shows "n/a" because this app has
//  no supported way to read it.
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
        let host = UIHostingController(rootView: PerformanceHUDView(monitor: newMonitor))
        host.view.backgroundColor = .clear

        let overlay = UIWindow(windowScene: scene)
        overlay.windowLevel = .alert + 1
        overlay.isUserInteractionEnabled = false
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

    @Published private(set) var fps: Int?
    @Published private(set) var cpu: Double?
    @Published private(set) var memory: String?
    @Published private(set) var topThread: (name: String, usage: Double)?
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
        memory = Self.deviceMemory()
        guard let usage = Self.threadUsage() else { return }
        cpu = usage.total
        topThread = (usage.topName, usage.topUsage)
        cpuHistory.append(usage.total)
        if cpuHistory.count > Self.historyLength {
            cpuHistory.removeFirst(cpuHistory.count - Self.historyLength)
        }
    }

    /// CPU use of this app, summed over its threads (100% = one core).
    private static func threadUsage() -> (total: Double, topName: String, topUsage: Double)? {
        var list: thread_act_array_t?
        var count: mach_msg_type_number_t = 0
        guard task_threads(mach_task_self_, &list, &count) == KERN_SUCCESS,
              let threads = list else { return nil }
        defer {
            for i in 0..<Int(count) {
                mach_port_deallocate(mach_task_self_, threads[i])
            }
            vm_deallocate(mach_task_self_,
                          vm_address_t(UInt(bitPattern: threads)),
                          vm_size_t(Int(count) * MemoryLayout<thread_t>.stride))
        }

        // Sampling runs on the main thread.
        let mainThread = pthread_mach_thread_np(pthread_self())
        var total = 0.0
        var topName = "none"
        var topUsage = 0.0

        for i in 0..<Int(count) {
            var info = thread_basic_info()
            var size = mach_msg_type_number_t(
                MemoryLayout<thread_basic_info>.size / MemoryLayout<integer_t>.size)
            let result = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                    thread_info(threads[i], thread_flavor_t(THREAD_BASIC_INFO), $0, &size)
                }
            }
            guard result == KERN_SUCCESS, info.flags & TH_FLAGS_IDLE == 0 else { continue }

            let usage = Double(info.cpu_usage) / Double(TH_USAGE_SCALE) * 100
            total += usage
            if usage > topUsage {
                topUsage = usage
                topName = threads[i] == mainThread ? "Main thread" : threadName(threads[i])
            }
        }
        return (total, topName, topUsage)
    }

    private static func threadName(_ thread: thread_t) -> String {
        guard let handle = pthread_from_mach_thread_np(thread) else { return "Worker" }
        var buffer = [CChar](repeating: 0, count: 64)
        guard pthread_getname_np(handle, &buffer, buffer.count) == 0, buffer[0] != 0 else {
            return "Worker"
        }
        return String(cString: buffer)
    }

    /// Device-wide memory in use (active + wired + compressed) / installed.
    private static func deviceMemory() -> String? {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }

        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        var pageSize: vm_size_t = 0
        guard result == KERN_SUCCESS,
              host_page_size(host, &pageSize) == KERN_SUCCESS else { return nil }

        let pages = UInt64(stats.active_count) + UInt64(stats.wire_count)
            + UInt64(stats.compressor_page_count)
        let gigabyte = 1_073_741_824.0
        let used = Double(pages) * Double(pageSize) / gigabyte
        let installed = Double(ProcessInfo.processInfo.physicalMemory) / gigabyte
        return String(format: "%.1f / %.0f GB", used, installed)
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
            row("GPU", "n/a")
            row("CPU", monitor.cpu.map { percent($0) } ?? "–")
            row("RAM", monitor.memory ?? "–")
            graph
                .frame(width: 144, height: 24)
                .padding(.vertical, 4)
                .accessibilityLabel("CPU sample graph")
            row("Top: \(monitor.topThread?.name ?? "–")",
                monitor.topThread.map { percent($0.usage) } ?? "–")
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
