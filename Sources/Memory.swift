import SwiftUI

/// Ein Feld der Treemap: App, Dienst oder Systemanteil, optional mit Prozessen darin.
struct TreemapNode: Identifiable {
    let id: String
    let name: String
    /// Byte.
    let value: Double
    /// Byte, nach denen die Fläche bemessen wird, wenn sie vom Wert abweicht (siehe
    /// `treemapNodes`: Apps zählen komprimierten Speicher in voller Größe mit).
    var weight: Double?
    var color: Color
    /// Kräftige Füllung (Palette): Beschriftung weiß statt in Textfarbe.
    var strong = false
    var children: [TreemapNode] = []
    /// Zusatz für die Karte beim Überfahren, etwa „141 Prozesse“.
    var detail = ""
    /// Zeile in „Apps im Zeitraum“, die ein Klick aufklappt.
    var row: String?
}

/// Squarified-Layout (Bruls, Huizing, van Wijk 2000): Rechtecke möglichst quadratisch,
/// Reihenfolge der Werte bleibt erhalten.
enum Treemap {
    static func layout(_ values: [Double], in rect: CGRect) -> [CGRect] {
        var result = [CGRect](repeating: .zero, count: values.count)
        let total = values.reduce(0, +)
        guard total > 0, rect.width > 0, rect.height > 0 else { return result }
        let scale = Double(rect.width * rect.height) / total
        let areas = values.map { max($0, 0) * scale }
        var remaining = rect
        var start = 0
        while start < areas.count {
            let side = Double(min(remaining.width, remaining.height))
            var end = start + 1
            var best = worst(areas[start..<end], side)
            while end < areas.count {
                let next = worst(areas[start...end], side)
                if next > best { break }
                best = next
                end += 1
            }
            let row = areas[start..<end].reduce(0, +)
            if remaining.width >= remaining.height {
                let width = CGFloat(row) / remaining.height
                var y = remaining.minY
                for index in start..<end {
                    let height = width > 0 ? CGFloat(areas[index]) / width : 0
                    result[index] = CGRect(x: remaining.minX, y: y, width: width, height: height)
                    y += height
                }
                remaining = CGRect(x: remaining.minX + width, y: remaining.minY,
                                   width: max(0, remaining.width - width), height: remaining.height)
            } else {
                let height = CGFloat(row) / remaining.width
                var x = remaining.minX
                for index in start..<end {
                    let width = height > 0 ? CGFloat(areas[index]) / height : 0
                    result[index] = CGRect(x: x, y: remaining.minY, width: width, height: height)
                    x += width
                }
                remaining = CGRect(x: remaining.minX, y: remaining.minY + height,
                                   width: remaining.width, height: max(0, remaining.height - height))
            }
            start = end
        }
        return result
    }

    /// Schlechtestes Seitenverhältnis einer Reihe.
    private static func worst(_ row: ArraySlice<Double>, _ side: Double) -> Double {
        let sum = row.reduce(0, +)
        guard sum > 0, side > 0, let largest = row.max(), let smallest = row.min(), smallest > 0 else {
            return .infinity
        }
        return max(side * side * largest / (sum * sum), sum * sum / (side * side * smallest))
    }
}

/// Ein Feld der Treemap mit seinem Platz in der Fläche.
private struct TreemapPlaced {
    let node: TreemapNode
    let rect: CGRect
    /// Kopfzeile mit Name und Wert; leer, wenn das Feld zu klein für Prozesse ist.
    let header: CGRect?
    let children: [(node: TreemapNode, rect: CGRect)]
}

/// Treemap des Arbeitsspeichers: Fläche = gesamter Speicher, darin Apps, darin Prozesse.
///
/// Die Fläche selbst hängt nicht am Mauszeiger: Hervorhebung und Karte liegen in
/// `TreemapHover` darüber. Eine Mausbewegung vermisst und zeichnet so keine Beschriftung neu.
struct TreemapView: View {
    let nodes: [TreemapNode]
    let total: Double
    var open: (String) -> Void = { _ in }

    private typealias Placed = TreemapPlaced

    private static let gap: CGFloat = 2
    private static let headerHeight: CGFloat = 20

    var body: some View {
        GeometryReader { geometry in
            let placed = place(in: CGRect(origin: .zero, size: geometry.size))
            Canvas { context, _ in
                for item in placed { draw(item, in: &context) }
            }
            .overlay {
                TreemapHover(placed: placed, size: geometry.size, total: total, open: open)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(tr("Speicheraufteilung", "Memory breakdown"))
        .accessibilityValue(nodes.map { "\($0.name) \(MemoryInsights.gb($0.value))" }.joined(separator: ", "))
    }

    private func place(in bounds: CGRect) -> [Placed] {
        let rects = Treemap.layout(nodes.map { $0.weight ?? $0.value }, in: bounds)
        return zip(nodes, rects).map { node, rect in
            let inner = rect.insetBy(dx: Self.gap / 2, dy: Self.gap / 2)
            guard !node.children.isEmpty, inner.width >= 90, inner.height >= 64 else {
                return Placed(node: node, rect: inner, header: nil, children: [])
            }
            let header = CGRect(x: inner.minX, y: inner.minY, width: inner.width, height: Self.headerHeight)
            let body = CGRect(x: inner.minX, y: inner.minY + Self.headerHeight,
                              width: inner.width, height: inner.height - Self.headerHeight)
            let childRects = Treemap.layout(node.children.map(\.value), in: body)
            return Placed(node: node, rect: inner, header: header,
                          children: zip(node.children, childRects).map { ($0, $1.insetBy(dx: 0.5, dy: 0.5)) })
        }
    }

    private func draw(_ item: Placed, in context: inout GraphicsContext) {
        let shape = Path(roundedRect: item.rect, cornerRadius: 4)
        context.fill(shape, with: .color(item.node.color))
        var layer = context
        layer.clip(to: shape)
        for child in item.children {
            // Prozesse: etwas heller als die Kopfzeile, getrennt durch feine Fugen.
            layer.fill(Path(child.rect), with: .color(.white.opacity(item.node.strong ? 0.14 : 0.25)))
            label(child.node.name, value: child.node.value, in: child.rect, strong: item.node.strong,
                  primary: false, context: &layer)
        }
        label(item.node.name, value: item.node.value, in: item.header ?? item.rect, strong: item.node.strong,
              primary: true, context: &layer)
    }

    /// Name und Wert oben links. Passt der Name nicht, wird er gekürzt („Simulator…“);
    /// nur wenn nicht einmal das geht, bleibt das Feld unbeschriftet (die Karte trägt es dann).
    private func label(_ name: String, value: Double, in rect: CGRect, strong: Bool, primary: Bool,
                       context: inout GraphicsContext) {
        guard rect.width >= 40, rect.height >= 17 else { return }
        let color: Color = strong ? .white : .primary
        let font: Font = primary ? .callout.weight(.medium) : .caption
        let width = rect.width - 12
        let unbounded = CGSize(width: CGFloat.infinity, height: CGFloat.infinity)
        func resolved(_ string: String) -> GraphicsContext.ResolvedText {
            context.resolve(Text(string).font(font).foregroundStyle(color))
        }
        // Längstes Präfix, das mit „…“ in die Breite passt.
        var title = name
        if resolved(title).measure(in: unbounded).width > width {
            var characters = Array(name)
            while characters.count > 3 {
                characters.removeLast()
                let candidate = String(characters).trimmingCharacters(in: .whitespaces) + "…"
                if resolved(candidate).measure(in: unbounded).width <= width {
                    title = candidate
                    break
                }
            }
            if title == name { return }
        }
        let nameText = resolved(title)
        let nameSize = nameText.measure(in: unbounded)
        context.draw(nameText, at: CGPoint(x: rect.minX + 6, y: rect.minY + 3), anchor: .topLeading)
        let amount = context.resolve(Text(MemoryInsights.gb(value)).font(font).monospacedDigit()
            .foregroundStyle(color.opacity(0.75)))
        let amountSize = amount.measure(in: unbounded)
        if rect.height >= nameSize.height * 2 + 6, amountSize.width <= width {
            context.draw(amount, at: CGPoint(x: rect.minX + 6, y: rect.minY + 3 + nameSize.height),
                         anchor: .topLeading)
        } else if nameSize.width + 6 + amountSize.width <= width {
            context.draw(amount, at: CGPoint(x: rect.minX + 12 + nameSize.width, y: rect.minY + 3),
                         anchor: .topLeading)
        }
    }
}

/// Liegt über der Treemap und trägt alles, was am Mauszeiger hängt: Rahmen um das Feld
/// unter dem Zeiger, Karte mit den Werten, Klick auf ein Feld.
private struct TreemapHover: View {
    let placed: [TreemapPlaced]
    let size: CGSize
    let total: Double
    let open: (String) -> Void
    @State private var pointer: CGPoint?

    var body: some View {
        let hit = pointer.flatMap { point in placed.first { $0.rect.contains(point) } }
        let child = pointer.flatMap { point in hit?.children.first { $0.rect.contains(point) }?.node }
        Color.clear
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let location): pointer = location
                case .ended: pointer = nil
                }
            }
            .onTapGesture { location in
                if let row = placed.first(where: { $0.rect.contains(location) })?.node.row { open(row) }
            }
            .overlay {
                if let hit {
                    Path(roundedRect: hit.rect, cornerRadius: 4)
                        .stroke(.primary.opacity(0.7), lineWidth: 1.5)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topLeading) {
                if let pointer, let hit {
                    card(hit.node, child: child)
                        .offset(cardOffset(pointer, in: size))
                        .allowsHitTesting(false)
                }
            }
    }

    private func card(_ node: TreemapNode, child: TreemapNode?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(node.name).fontWeight(.medium).lineLimit(1)
                Spacer(minLength: 12)
                Text(MemoryInsights.gb(node.value))
            }
            Text([share(node.value), node.detail].filter { !$0.isEmpty }.joined(separator: " · "))
                .foregroundStyle(.secondary)
            if let child, child.id != node.id {
                Divider().padding(.vertical, 2)
                HStack {
                    Text(child.name).lineLimit(1)
                    Spacer(minLength: 12)
                    Text(MemoryInsights.gb(child.value)).foregroundStyle(.secondary)
                }
                if !child.detail.isEmpty {
                    Text(child.detail).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            if node.row != nil {
                Text(tr("Klicken zeigt die Prozesse in der Tabelle", "Click to show processes in the list")).foregroundStyle(.tertiary)
            }
        }
        .font(.caption)
        .monospacedDigit()
        .padding(10)
        .frame(width: 240, alignment: .leading)
        .hoverCardBackground(cornerRadius: 10)
    }

    private func share(_ value: Double) -> String {
        guard total > 0 else { return "" }
        let percent = value / total * 100
        let rounded = Int(percent.rounded())
        return percent < 1
            ? tr("< 1 % des Speichers", "< 1% of memory")
            : tr("\(rounded)\u{00A0}% des Speichers", "\(rounded)% of memory")
    }

    private func cardOffset(_ point: CGPoint, in size: CGSize) -> CGSize {
        let width: CGFloat = 240
        let height: CGFloat = 110
        let x = point.x + 16 + width > size.width ? point.x - 16 - width : point.x + 16
        let y = min(max(0, point.y + 16), max(0, size.height - height))
        return CGSize(width: max(0, x), height: y)
    }
}
