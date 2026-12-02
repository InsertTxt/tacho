import AppKit
import SwiftUI

/// Segment-Steuerelement von macOS mit fest gleich breiten Segmenten.
///
/// Der segmentierte `Picker` von SwiftUI verteilt die Breite nach der Länge der Beschriftungen
/// und vermisst sie beim Überfahren neu; die Segmente zuckten dann um Bruchteile eines Punkts.
/// Hier ist jede Segmentbreite einmal festgelegt und ändert sich nur, wenn sich die Gesamtbreite ändert.
struct StableSegments<Value: Hashable>: NSViewRepresentable {
    let label: String
    let items: [(value: Value, title: String)]
    @Binding var selection: Value
    /// Gesamtbreite; nil = so breit, dass das längste Segment passt (alle gleich breit).
    var width: CGFloat?

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl(labels: items.map(\.title), trackingMode: .selectOne,
                                         target: context.coordinator,
                                         action: #selector(Coordinator.changed(_:)))
        control.segmentStyle = .automatic
        control.segmentDistribution = .fillEqually
        control.setAccessibilityLabel(label)
        control.setContentHuggingPriority(.required, for: .vertical)
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.parent = self
        let index = items.firstIndex { $0.value == selection } ?? -1
        if control.selectedSegment != index { control.selectedSegment = index }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView control: NSSegmentedControl,
                      context: Context) -> CGSize? {
        let natural = control.intrinsicContentSize
        guard let width else {
            // Alle Segmente so breit wie das breiteste, damit nichts nachrutscht.
            let widest = (0..<control.segmentCount).map { index in
                NSAttributedString(string: control.label(forSegment: index) ?? "",
                                   attributes: [.font: control.font ?? .systemFont(ofSize: 13)])
                    .size().width
            }.max() ?? 0
            return CGSize(width: ((widest + 24) * CGFloat(control.segmentCount)).rounded(.up),
                          height: natural.height)
        }
        return CGSize(width: width, height: natural.height)
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    @MainActor
    final class Coordinator: NSObject {
        var parent: StableSegments

        init(parent: StableSegments) { self.parent = parent }

        @objc func changed(_ sender: NSSegmentedControl) {
            guard parent.items.indices.contains(sender.selectedSegment) else { return }
            parent.selection = parent.items[sender.selectedSegment].value
        }
    }
}
