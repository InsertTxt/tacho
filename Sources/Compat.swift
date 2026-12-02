import AppKit
import Charts
import SwiftUI

// Kompatibilitätsschicht für macOS 13 (Ventura). APIs, die es erst ab macOS 14 gibt,
// werden über #available abgefangen und fallen darunter auf eine gleichwertige ältere
// Lösung zurück. Ab macOS 14 verhält sich die App wie zuvor.

// MARK: - onChange

extension View {
    /// onChange(of:) mit dem neuen Wert; ab macOS 14 über die (alt, neu)-Variante,
    /// darunter über die ältere Einkommastellen-Variante.
    @ViewBuilder
    func onChangeCompat<V: Equatable>(of value: V, action: @escaping (V) -> Void) -> some View {
        if #available(macOS 14, *) {
            onChange(of: value) { _, new in action(new) }
        } else {
            onChange(of: value) { new in action(new) }
        }
    }
}

// MARK: - ScrollView

extension View {
    /// scrollBounceBehavior(.basedOnSize) ab macOS 13.3; darunter ohne Änderung.
    @ViewBuilder
    func scrollBounceBehaviorCompat() -> some View {
        if #available(macOS 13.3, *) {
            scrollBounceBehavior(.basedOnSize)
        } else {
            self
        }
    }
}

// MARK: - Mauszeiger (Hover)

/// NSView, das Mausbewegungen im eigenen Koordinatenraum meldet
/// (nil = Zeiger hat die Fläche verlassen).
private final class PointerNSView: NSView {
    var onMove: ((CGPoint?) -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    private func local(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    override func mouseMoved(with event: NSEvent) { onMove?(local(event)) }
    override func mouseEntered(with event: NSEvent) { onMove?(local(event)) }
    override func mouseExited(with event: NSEvent) { onMove?(nil) }
}

/// Representable-Hülle für PointerNSView.
private struct PointerProbe: NSViewRepresentable {
    let onMove: (CGPoint?) -> Void

    func makeNSView(context: Context) -> PointerNSView {
        let view = PointerNSView()
        view.onMove = onMove
        return view
    }

    func updateNSView(_ nsView: PointerNSView, context: Context) {
        nsView.onMove = onMove
    }

    static func dismantleNSView(_ nsView: PointerNSView, coordinator: Coordinator) {}
    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator {}
}

extension View {
    /// onContinuousHover (ab macOS 14); darunter NSTrackingArea über PointerProbe.
    /// action erhält die Position oder nil, wenn der Zeiger die Fläche verlässt.
    @ViewBuilder
    func onHoverTrackingCompat(action: @escaping (CGPoint?) -> Void) -> some View {
        if #available(macOS 14, *) {
            onContinuousHover { phase in
                if case .active(let location) = phase { action(location) } else { action(nil) }
            }
        } else {
            overlay {
                PointerProbe(onMove: action)
            }
        }
    }
}

// MARK: - Tastendruck (Esc)

/// Hängt einen lokalen Event-Monitor für die Esc-Taste ein.
private struct EscapeProbe: NSViewRepresentable {
    let perform: () -> Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.charactersIgnoringModifiers == "\u{1B}", perform() { return nil }
            return event
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        if let monitor = coordinator.monitor { NSEvent.removeMonitor(monitor) }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator {
        var monitor: Any?
    }
}

extension View {
    /// onKeyPress(.escape) ab macOS 14; darunter lokaler NSEvent-Monitor.
    /// perform() == true heißt „behandelt“, das Event wird dann verschluckt.
    @ViewBuilder
    func keyPressEscapeCompat(perform: @escaping () -> Bool) -> some View {
        if #available(macOS 14, *) {
            onKeyPress(.escape) { perform() ? .handled : .ignored }
        } else {
            background(EscapeProbe(perform: perform))
        }
    }
}

// MARK: - Charts

extension View {
    /// chartXSelection ab macOS 14; darunter Zeiger-Verfolgung über PointerProbe, die die
    /// x-Position grob auf den Plotbereich abbildet (y-Achsenbeschriftung links ca. 34 pt).
    @ViewBuilder
    func chartXSelectionCompat(value: Binding<Date?>, domain: ClosedRange<Date>) -> some View {
        if #available(macOS 14, *) {
            chartXSelection(value: value)
        } else {
            GeometryReader { geometry in
                self.overlay {
                    PointerProbe { point in
                        guard let point else { value.wrappedValue = nil; return }
                        let left: CGFloat = 34
                        let right: CGFloat = 6
                        let width = max(1, geometry.size.width - left - right)
                        let fraction = min(1, max(0, (point.x - left) / width))
                        value.wrappedValue = domain.lowerBound.addingTimeInterval(
                            fraction * domain.upperBound.timeIntervalSince(domain.lowerBound))
                    }
                }
            }
        }
    }
}

extension ChartContent {
    /// annotation mit overflowResolution ab macOS 14; darunter die einfache Variante.
    @ViewBuilder
    func annotationCompat<Content: View>(position: AnnotationPosition, spacing: CGFloat,
                                         content: @escaping () -> Content) -> some ChartContent {
        if #available(macOS 14, *) {
            annotation(position: position, spacing: spacing,
                       overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart)),
                       content: content)
        } else {
            annotation(position: position, spacing: spacing, content: content)
        }
    }
}
