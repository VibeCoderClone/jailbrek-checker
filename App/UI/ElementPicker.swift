//
//  ElementPicker.swift
//  JailbreakChecker
//
//  Developer element picker. Views opt in with `.inspectable`; while
//  picking, tap or drag to see an element's name and attributes.
//

import SwiftUI
import UIKit

struct InspectorAttribute: Equatable {
    let key: String
    let value: String
}

struct PickedElement: Equatable, Identifiable {
    let id: ObjectIdentifier
    let name: String
    let attributes: [InspectorAttribute]
    let rect: CGRect
}

// MARK: - Registration

/// Invisible view the size of an element. Its frame is read only when
/// the picker asks, so scrolling and sheets need no extra bookkeeping.
final class InspectorProbe: UIView {
    var name = ""
    var attributes: [InspectorAttribute] = []
    var excluded = false
}

@MainActor
enum InspectorRegistry {
    static let probes = NSHashTable<InspectorProbe>.weakObjects()

    /// Elements currently on screen, clipped to their scroll views.
    static func visibleElements() -> [PickedElement] {
        probes.allObjects.compactMap { probe -> PickedElement? in
            guard !probe.excluded, let window = probe.window else { return nil }
            var rect = probe.convert(probe.bounds, to: window)
            var parent = probe.superview
            while let view = parent {
                if view.isHidden || view.alpha < 0.01 { return nil }
                if view is UIScrollView {
                    rect = rect.intersection(view.convert(view.bounds, to: window))
                }
                parent = view.superview
            }
            rect = rect.intersection(window.bounds)
            guard !rect.isNull, rect.width > 1, rect.height > 1 else { return nil }
            return PickedElement(id: ObjectIdentifier(probe), name: probe.name,
                                 attributes: probe.attributes, rect: rect)
        }
        .sorted { ($0.rect.minY, $0.rect.minX) < ($1.rect.minY, $1.rect.minX) }
    }
}

private struct InspectorProbeView: UIViewRepresentable {
    let name: String
    let attributes: [InspectorAttribute]
    let excluded: Bool

    func makeUIView(context: Context) -> InspectorProbe {
        let probe = InspectorProbe()
        probe.isUserInteractionEnabled = false
        InspectorRegistry.probes.add(probe)
        return probe
    }

    func updateUIView(_ probe: InspectorProbe, context: Context) {
        probe.name = name
        probe.attributes = attributes
        probe.excluded = excluded
    }
}

private struct InspectionHiddenKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Set on content that is covered by another page.
    var inspectionHidden: Bool {
        get { self[InspectionHiddenKey.self] }
        set { self[InspectionHiddenKey.self] = newValue }
    }
}

private struct Inspectable: ViewModifier {
    let name: String
    let attributes: [InspectorAttribute]
    @Environment(\.inspectionHidden) private var hidden

    func body(content: Content) -> some View {
        content.background(
            InspectorProbeView(name: name, attributes: attributes, excluded: hidden)
                .allowsHitTesting(false)
        )
    }
}

extension View {
    func inspectable(_ name: String,
                     _ attributes: KeyValuePairs<String, String> = [:]) -> some View {
        modifier(Inspectable(name: name,
                             attributes: attributes.map { InspectorAttribute(key: $0.key, value: $0.value) }))
    }
}

extension Color {
    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(r * 255 + 0.5), Int(g * 255 + 0.5), Int(b * 255 + 0.5))
    }
}

// MARK: - Picker state

@MainActor
final class PickerModel: ObservableObject {
    @Published var isPicking = true
    @Published private(set) var selected: PickedElement?
    @Published private(set) var elements: [PickedElement] = []
    /// Screen frame of the on/off button, which stays tappable when off.
    var buttonFrame: CGRect = .zero
    private let haptic = UISelectionFeedbackGenerator()

    func refresh() {
        let now = InspectorRegistry.visibleElements()
        if now != elements { elements = now }
        let current = now.first { $0.id == selected?.id }
        if current != selected { selected = current }
    }

    /// The smallest element under the finger wins.
    func pick(at point: CGPoint) {
        refresh()
        let hit = elements.filter { $0.rect.contains(point) }
            .min { $0.rect.width * $0.rect.height < $1.rect.width * $1.rect.height }
        guard let hit, hit.id != selected?.id else { return }
        haptic.selectionChanged()
        selected = hit
    }

    func togglePicking() {
        isPicking.toggle()
        selected = nil
        if isPicking { refresh() }
    }
}

// MARK: - Overlay

private let accent = Color(hex: 0x8FB8C9)

struct DeveloperOverlayView: View {
    @ObservedObject var picker: PickerModel
    let monitor: PerformanceMonitor

    var body: some View {
        ZStack {
            if picker.isPicking { PickerSurface(picker: picker) }
            PerformanceHUDView(monitor: monitor)
                .opacity(picker.selected == nil ? 1 : 0.2)
                .allowsHitTesting(false)
            if picker.isPicking { PickerHighlight(picker: picker) }
            button
                .padding(.top, 2)
                .padding(.trailing, 72)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
    }

    private var button: some View {
        Button { picker.togglePicking() } label: {
            Image(systemName: "viewfinder")
                .font(.title3)
                .foregroundColor(picker.isPicking ? .black : .white)
                .frame(width: 44, height: 44)
                .background(Circle().fill(picker.isPicking ? accent : Color.black.opacity(0.72)))
        }
        .accessibilityLabel(picker.isPicking ? "Stop picking elements" : "Pick elements")
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { picker.buttonFrame = geo.frame(in: .global) }
                    .onChange(of: geo.frame(in: .global)) { picker.buttonFrame = $0 }
            }
        )
    }
}

/// Catches touches and draws a faint outline around everything pickable.
private struct PickerSurface: View {
    @ObservedObject var picker: PickerModel
    @State private var revealed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let ticker = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    /// Outlines snap in one after another, top to bottom.
    private func outline(_ rect: CGRect, order: Int) -> some View {
        let reveal: Animation? = reduceMotion ? nil
            : Animation.spring(response: 0.35, dampingFraction: 0.7).delay(Double(order) * 0.03)
        return RoundedRectangle(cornerRadius: 8)
            .strokeBorder(accent.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            .frame(width: rect.width, height: rect.height)
            .scaleEffect(revealed || reduceMotion ? 1 : 1.12)
            .opacity(revealed ? 1 : 0)
            .offset(x: rect.minX, y: rect.minY)
            .animation(reveal, value: revealed)
            .allowsHitTesting(false)
    }

    var body: some View {
        GeometryReader { screen in
            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.12)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                        .onChanged { picker.pick(at: $0.location) })

                ForEach(Array(picker.elements.enumerated()), id: \.element.id) { index, element in
                    if element.rect.height < screen.size.height * 0.6 {
                        outline(element.rect, order: index)
                    }
                }
            }
        }
        .ignoresSafeArea()
        .onAppear {
            picker.refresh()
            // Next run loop, so the hidden state is drawn first.
            DispatchQueue.main.async { revealed = true }
        }
        .onReceive(Self.ticker) { _ in picker.refresh() }
    }
}

/// The spring-loaded highlight and its tooltip.
private struct PickerHighlight: View {
    @ObservedObject var picker: PickerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { screen in
            ZStack(alignment: .topLeading) {
                if let element = picker.selected {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(accent.opacity(0.18))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(accent, lineWidth: 2))
                        .frame(width: element.rect.width + 6, height: element.rect.height + 6)
                        .offset(x: element.rect.minX - 3, y: element.rect.minY - 3)
                        .transition(.opacity)
                    tooltip(for: element, in: screen.size)
                } else {
                    Text("Tap or drag to inspect. Shake to close.")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.black.opacity(0.85)))
                        .padding(.bottom, 100)
                        .frame(width: screen.size.width, height: screen.size.height, alignment: .bottom)
                }
            }
            .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.72),
                       value: picker.selected)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    /// Below the element if it fits, else above, else near the bottom.
    private func tooltip(for element: PickedElement, in size: CGSize) -> some View {
        let width: CGFloat = 260
        let rect = element.rect
        let all = element.attributes + [
            InspectorAttribute(key: "size", value: "\(Int(rect.width)) × \(Int(rect.height))"),
            InspectorAttribute(key: "origin", value: "\(Int(rect.minX)), \(Int(rect.minY))"),
        ]
        let estimated = CGFloat(48 + 18 * all.count)
        let below = rect.maxY + 12 + estimated < size.height - 24
        let above = !below && rect.minY - 12 - estimated > 48
        let x = max(12, min(size.width - width - 12, rect.midX - width / 2))

        return card(element.name, all)
            .frame(width: width)
            .id(element.id)
            .transition(reduceMotion ? .opacity
                        : .scale(scale: 0.8, anchor: below ? .top : .bottom).combined(with: .opacity))
            .padding(.leading, x)
            .padding(.top, below ? rect.maxY + 12 : 0)
            .padding(.bottom, below ? 0 : (above ? size.height - rect.minY + 12 : 40))
            .frame(width: size.width, height: size.height,
                   alignment: below ? .topLeading : .bottomLeading)
    }

    private func card(_ name: String, _ attributes: [InspectorAttribute]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.system(size: 13, weight: .bold)).foregroundColor(accent).lineLimit(2)
            ForEach(Array(attributes.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .top, spacing: 6) {
                    Text(item.key).foregroundColor(Color(hex: 0xA4ADB0))
                    Spacer(minLength: 8)
                    if item.value.hasPrefix("#"), let rgb = UInt32(item.value.dropFirst(), radix: 16) {
                        Circle().fill(Color(hex: rgb)).frame(width: 10, height: 10)
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 1))
                    }
                    Text(item.value).lineLimit(3).multilineTextAlignment(.trailing)
                }
            }
        }
        .font(.system(size: 11, design: .monospaced))
        .foregroundColor(.white)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.9)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(accent.opacity(0.5), lineWidth: 1))
    }
}
