import Charts
import SwiftUI

// Detailebene im Menüleisten-Fenster (Konzept-Integration.md). Gleiche Vorlage für alle
// vier Kennzahlen, entworfen für eine Spalte von 320 pt:
// Zeitraum → Verlauf → Hinweise → Aufschlüsselung → Apps im Zeitraum (aufklappbar bis zu den Prozessen).

/// Zeitraum des Verlaufs.
enum HistoryRange: Int, CaseIterable, Identifiable {
    case quarter = 900, hour = 3600, day = 86_400

    var id: Self { self }
    var title: String {
        switch self {
        case .quarter: tr("15 Min.", "15 min")
        case .hour: tr("1 Std.", "1 h")
        case .day: tr("24 Std.", "24 h")
        }
    }
}

/// Gedämpfte, farbenblind-sichere Kategorienfarben für die stärksten Apps.
/// Bewusst ohne Orange und Rot: Die sind Warnungen vorbehalten.
let palette: [Color] = [
    Color(red: 0.27, green: 0.47, blue: 0.70),   // Blau
    Color(red: 0.35, green: 0.68, blue: 0.67),   // Petrol
    Color(red: 0.45, green: 0.63, blue: 0.33),   // Grün
    Color(red: 0.62, green: 0.45, blue: 0.68),   // Violett
    Color(red: 0.62, green: 0.55, blue: 0.38),   // Sand
]
private let otherColor = Color.gray.opacity(0.35)
/// In der schmalen Spalte höchstens drei Apps im Verlauf, sonst wird die Legende unlesbar.
private let topCount = 3

private func unit(_ metric: Metric) -> String {
    switch metric {
    case .power: "W"
    case .cpu: "%"
    case .memory: "GB"
    case .network: "B/s"
    }
}

/// Wert in Anzeigeeinheiten, ohne Einheit.
private func display(_ value: Double, _ metric: Metric) -> String {
    switch metric {
    case .power, .memory:
        value.formatted(.number.precision(.fractionLength(value < 1 ? 2 : 1)))
    case .cpu:
        "\(Int(value.rounded()))"
    case .network:
        networkRate(value).number
    }
}

private func withUnit(_ value: Double, _ metric: Metric) -> String {
    switch metric {
    case .network: networkRateText(value)
    case .cpu: display(value, metric) + percentSign
    default: display(value, metric) + "\u{00A0}" + unit(metric)
    }
}

/// Achsenbeschriftung: ganze Zahlen ohne Nachkommastellen („0 W“ statt „0,00 W“).
private func axisLabel(_ value: Double, _ metric: Metric) -> String {
    if metric == .network { return value == 0 ? "0" : networkRateText(value) }
    if metric == .cpu { return "\(Int(value.rounded()))\(percentSign)" }
    return value == value.rounded() ? "\(Int(value))\u{00A0}\(unit(metric))" : withUnit(value, metric)
}

/// Energie: unter 0,1 Wh in mWh, damit kleine Verbraucher nicht als „0,00 Wh“ erscheinen.
private func energy(_ wattHours: Double) -> String {
    if wattHours < 0.1 { return "\(Int((wattHours * 1000).rounded()))\u{00A0}mWh" }
    return wattHours.formatted(.number.precision(.fractionLength(wattHours < 10 ? 2 : 1))) + "\u{00A0}Wh"
}

/// Anteil in Prozent; sehr kleine Anteile als „< 1 %“ statt „0 %“.
private func shareText(_ share: Double) -> String {
    share < 0.005 ? "<\u{00A0}1\(percentSign)" : "\(Int((share * 100).rounded()))\(percentSign)"
}

private func duration(_ seconds: Double) -> String {
    let total = Int(seconds.rounded())
    if total < 60 { return "\(total)\u{00A0}s" }
    if total < 3600 { return tr("\(total / 60)\u{00A0}Min.", "\(total / 60)\u{00A0}min") }
    let hours = total / 3600
    let minutes = total % 3600 / 60
    return tr("\(hours)\u{00A0}Std. \(minutes)\u{00A0}Min.", "\(hours)\u{00A0}h \(minutes)\u{00A0}min")
}

private func time(_ date: Date) -> String {
    date.formatted(date: .omitted, time: .shortened)
}

func formatWatts(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(value < 1 ? 2 : 1))) + "\u{00A0}W"
}

/// Speicher in MB bis 1 GB, darüber in GB (Basis 1024), wie in der Übersicht.
private func memoryText(_ value: UInt64) -> String {
    let megabytes = Double(value) / 1_048_576
    if megabytes < 1000 { return "\(Int(megabytes.rounded()))\u{00A0}MB" }
    return (megabytes / 1024).formatted(.number.precision(.fractionLength(1))) + "\u{00A0}GB"
}

/// Ein Wert einer Fläche im gestapelten Verlauf.
private struct Entry: Identifiable {
    let date: Date
    let name: String
    let value: Double
    var id: String { "\(date.timeIntervalSinceReferenceDate)-\(name)" }
}

/// Eine Zeile von „Apps im Zeitraum“.
private struct UsageRow: Identifiable {
    let name: String
    /// Hauptwert (Wh, CPU-Zeit in Kern-Sekunden, Ø Speicher in GB, übertragene Byte).
    let value: Double
    /// Spitze im Zeitraum (nur Speicher).
    var peak: Double = 0
    /// Anteil am Ganzen, 0…1.
    let share: Double
    var isServices = false
    var id: String { name }
}

/// Zustand der gewählten Kennzahl in Worten; Farbe nur, wenn er Aufmerksamkeit verdient.
func metricState(_ metric: Metric, _ point: HistoryPoint?) -> (text: String, color: Color)? {
    switch metric {
    case .power, .network:
        return nil
    case .cpu:
        switch ProcessInfo.processInfo.thermalState {
        case .serious, .critical: return (tr("Gedrosselt wegen Wärme", "Throttled (heat)"), .red)
        case .fair: return (tr("Warm", "Warm"), .orange)
        default: break
        }
        guard let load = point?.cpu else { return nil }
        if load < 0.4 { return (tr("Normal", "Normal"), .secondary) }
        return load < 0.75 ? (tr("Erhöht", "Elevated"), .secondary) : (tr("Hoch", "High"), .orange)
    case .memory:
        switch point?.pressure {
        case .normal: return (tr("Speicherdruck normal", "Memory pressure normal"), .secondary)
        case .warning: return (tr("Speicher wird knapp", "Memory getting low"), .orange)
        case .critical: return (tr("Speicher ist knapp", "Memory low"), .red)
        case nil: return nil
        }
    }
}

/// Sekunden seit der letzten Eingabe an Tastatur, Maus oder Trackpad.
func idleSeconds() -> TimeInterval {
    CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
}

/// Alle Hinweise der Kennzahl, nach Wichtigkeit; ausgeblendete fehlen.
@MainActor
func insights(for metric: Metric, points: [HistoryPoint], history: HistoryStore,
              sleep: SleepController) -> [Insight] {
    let all: [Insight] = switch metric {
    case .power:
        PowerInsights.evaluate(points, context: InsightContext(
            battery: history.battery, awakeSince: sleep.awakeSince, idleSeconds: history.recentIdle(),
            frontmost: history.frontmost))
    case .cpu:
        CPUInsights.evaluate(runners: history.runners, cores: points.last?.cores ?? 1,
                             thermal: ProcessInfo.processInfo.thermalState)
    case .memory:
        MemoryInsights.evaluate(points, context: .init(inactivity: { history.inactivity(of: $0) }))
    case .network:
        NetworkInsights.evaluate(points)
    }
    // Beenden wird nur für echte Apps vorgeschlagen, nie für Systemdienste (loginwindow, Dock …).
    let quittable = history.quittableApps
    let safe: [Insight] = all.compactMap { insight in
        guard case .quit(let app) = insight.action, !quittable.contains(app) else { return insight }
        // „Ruhende App beenden“ ergibt ohne Beenden keinen Sinn; sonst bleibt der Hinweis ohne Aktion.
        if insight.id.hasPrefix("idle-") { return nil }
        var copy = insight
        copy.action = nil
        return copy
    }
    return safe.filter { !history.isDismissed($0.id) }.sorted { $0.priority < $1.priority }
}

struct DetailPanel: View {
    @Bindable var model: PowerModel
    let sleep: SleepController
    let history: HistoryStore
    /// Zeile, die beim Öffnen aufgeklappt wird (Aktion der Warnzeile in der Übersicht).
    var initialTarget: String?

    @State private var range = HistoryRange.hour
    /// Aufgeklappte Zeilen in „Apps im Zeitraum“.
    @State private var expanded: Set<String> = []
    @State private var scrollTarget: String?
    @State private var terminating: ProcessGroup?
    @State private var cores = CoreMonitor()
    @State private var contentHeight: CGFloat = 300
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var metric: Metric { model.metric }
    private var others: String {
        metric == .power ? tr("System und Übrige", "System & Other") : tr("Übrige", "Other")
    }

    /// Höchstens so hoch, dass das Menüleisten-Fenster auf den Bildschirm passt.
    private var maxHeight: CGFloat {
        let screen = NSScreen.main?.visibleFrame.height ?? 800
        return min(600, max(260, screen - 330))
    }

    var body: some View {
        let end = history.points.last?.date ?? Date()
        let start = end.addingTimeInterval(-Double(range.rawValue))
        let points = history.points.filter { $0.date > start }
        let top = topApps(points)
        let colors = history.colorSlots(for: top, slots: palette.count)

        VStack(alignment: .leading, spacing: 12) {
            summary(points)
            StableSegments(label: tr("Zeitraum", "Period"), items: HistoryRange.allCases.map { ($0, $0.title) },
                           selection: $range)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        if points.count < 2 {
                            recording
                        } else {
                            VStack(alignment: .leading, spacing: 8) {
                                chart(points, top: top, colors: colors, domain: start...end)
                                legend(top, colors: colors)
                                if metric == .memory { pressureLine(points) }
                            }
                            insightList(insights(for: metric, points: points, history: history, sleep: sleep))
                            breakdown(points, colors: colors)
                            usageList(points, colors: colors)
                        }
                    }
                    .padding(.bottom, 4)
                    // Die Bildlaufleiste liegt im Fensterrand, nicht über dem Inhalt.
                    .padding(.trailing, scrollerGutter)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                }
                .frame(height: min(contentHeight, maxHeight))
                .padding(.trailing, -scrollerGutter)
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: scrollTarget) { _, target in
                    guard let target else { return }
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.35)) {
                        proxy.scrollTo(target, anchor: .top)
                    }
                    scrollTarget = nil
                }
            }
        }
        .confirmationDialog(terminationTitle, isPresented: terminationShown, presenting: terminating) { group in
            Button(tr("Beenden", "Quit"), role: .destructive) { terminate(group) }
        } message: { _ in
            Text(tr("Die Prozesse erhalten das normale Signal zum Beenden. "
                    + "Nicht gesicherte Arbeit in ihnen kann verloren gehen.",
                    "The processes receive the normal quit signal. Unsaved work in them may be lost."))
        }
        .onAppear {
            history.detailOpen = true
            model.detailOpen = true
            // Kleinster Zeitraum, der die Aufzeichnung fasst, damit der Verlauf nicht fast leer beginnt.
            let recorded = history.points.first.map { Date().timeIntervalSince($0.date) } ?? 0
            range = recorded < 20 * 60 ? .quarter : recorded < 2 * 3600 ? .hour : .day
            if let initialTarget {
                expanded.insert(initialTarget)
                // Erst springen, wenn die Liste gemessen und die Ebene eingeblendet ist.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { scrollTarget = initialTarget }
            }
        }
        .onDisappear {
            history.detailOpen = false
            model.detailOpen = false
        }
    }

    // MARK: Zeitraum – Zustand, Mittel, Spitze

    private func summary(_ points: [HistoryPoint]) -> some View {
        let weighted = points.reduce(0.0) { $0 + $1.total(metric) * $1.interval }
        let span = points.reduce(0.0) { $0 + $1.interval }
        let peak = points.max { $0.total(metric) < $1.total(metric) }
        // Speicherdruck steht als eigene Zeile unter dem Verlauf; hier nur Wärme bzw. Last.
        let state = metric == .memory ? nil : metricState(metric, points.last)
        var parts: [String] = []
        if span > 0, let peak {
            let average = withUnit(weighted / span, metric)
            let highest = withUnit(peak.total(metric), metric)
            let at = time(peak.date)
            parts.append(tr("Ø\u{00A0}\(average)", "Avg\u{00A0}\(average)"))
            parts.append(tr("Spitze \(highest) um \(at)", "Peak \(highest) at \(at)"))
        }
        let stateText = Text(state.map { $0.text + "  " } ?? "").foregroundStyle(state?.color ?? .secondary)
        let figures = Text(parts.joined(separator: " · ")).foregroundStyle(.secondary)
        return Text("\(stateText)\(figures)")
            .font(.callout)
            .monospacedDigit()
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var recording: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(tr("Der Verlauf wird aufgezeichnet. Erste Werte erscheinen in wenigen Sekunden.",
                    "Recording history. First values appear in a few seconds."))
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 140)
    }

    // MARK: Verlauf – gestapelte Flächen, drei stärkste Apps und der Rest

    /// Die Apps mit dem größten Anteil im Zeitraum (nach Dauer gewichtet).
    private func topApps(_ points: [HistoryPoint]) -> [String] {
        var sums: [String: Double] = [:]
        for point in points {
            for app in point.apps {
                sums[app.name, default: 0] += point.value(app, metric) * point.interval
            }
        }
        return sums.filter { $0.value > 0 }
            .sorted { $0.value > $1.value }
            .prefix(topCount)
            .map(\.key)
    }

    private func entries(_ points: [HistoryPoint], top: [String]) -> [Entry] {
        var result: [Entry] = []
        result.reserveCapacity(points.count * (top.count + 1))
        for point in points {
            var sum = 0.0
            for name in top {
                let value = point.apps.first { $0.name == name }.map { point.value($0, metric) } ?? 0
                sum += value
                result.append(Entry(date: point.date, name: name, value: value))
            }
            result.append(Entry(date: point.date, name: others, value: max(0, point.total(metric) - sum)))
        }
        return result
    }

    /// Punkte je Zeitraum im Diagramm: etwa einer je Bildpunkt der Spalte. Mehr zeichnet nur
    /// dieselben Bildpunkte mehrfach (24 Stunden wären sonst 1600 Punkte auf 290 pt).
    private static let chartPoints = 300.0

    private func chart(_ points: [HistoryPoint], top: [String], colors: [String: Int],
                       domain: ClosedRange<Date>) -> some View {
        let thinned = HistoryStore.thinned(points, bucket: Double(range.rawValue) / Self.chartPoints)
        let data = entries(thinned, top: top)
        return HistoryChart(metric: metric, points: thinned, data: data,
                            names: top + [others],
                            styles: top.map { palette[colors[$0] ?? 0] } + [otherColor],
                            colors: colors,
                            pressured: metric == .memory ? pressureSpans(points) : [],
                            domain: domain,
                            yMaximum: yMaximum(points, stacked: stackPeak(data)),
                            summary: chartSummary(points, top: top))
    }

    /// Obergrenze der y-Achse: CPU immer 100 %, Speicher der eingebaute Speicher,
    /// Leistung die Spitze plus Luft. So bedeutet eine halbe Höhe überall „halb voll“.
    /// Höchste gestapelte Summe im Verlauf. Die Apps werden anders gemessen als die Summe
    /// des Macs und können sie kurz übertreffen; ohne das schnitte die Achse Spitzen ab.
    private func stackPeak(_ data: [Entry]) -> Double {
        var sums: [Date: Double] = [:]
        for entry in data { sums[entry.date, default: 0] += entry.value }
        return sums.values.max() ?? 0
    }

    private func yMaximum(_ points: [HistoryPoint], stacked: Double) -> Double {
        switch metric {
        case .cpu: return 100
        case .memory: return max((Double(points.last?.memoryTotal ?? 0) / 1_073_741_824).rounded(.up), 1)
        case .power:
            let peak = max(points.map { $0.total(.power) }.max() ?? 1, stacked)
            return max(5, (peak * 1.15 / 5).rounded(.up) * 5)
        case .network:
            // Runde Stufen in Byte pro Sekunde: 10 KB/s, 100 KB/s, 1 MB/s, …, jeweils 1-2-5.
            let peak = max(points.map { $0.total(.network) }.max() ?? 0, stacked, 10_000) * 1.1
            let magnitude = pow(10, floor(log10(peak)))
            let step = [1.0, 2, 5, 10].first { magnitude * $0 >= peak } ?? 10
            return magnitude * step
        }
    }

    /// Legende in zwei Spalten; lange Namen werden in der Mitte gekürzt statt umbrochen.
    private func legend(_ top: [String], colors: [String: Int]) -> some View {
        let items = top.map { ($0, palette[colors[$0] ?? 0]) } + [(others, otherColor)]
        return LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading),
                                   GridItem(.flexible(), alignment: .leading)],
                         alignment: .leading, spacing: 4) {
            ForEach(items, id: \.0) { name, color in
                HStack(spacing: 5) {
                    Circle().fill(color).frame(width: 7, height: 7)
                    Text(name).lineLimit(1).truncationMode(.middle)
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }

    private func chartSummary(_ points: [HistoryPoint], top: [String]) -> String {
        guard let peak = points.max(by: { $0.total(metric) < $1.total(metric) }) else { return "" }
        let leaders = top.prefix(2).joined(separator: tr(" und ", " and "))
        let highest = withUnit(peak.total(metric), metric)
        let at = time(peak.date)
        let mainly = leaders.isEmpty ? "" : tr(", hauptsächlich \(leaders)", ", mainly \(leaders)")
        return tr("Spitze \(highest) um \(at)", "Peak \(highest) at \(at)") + mainly
    }

    // MARK: Speicherdruck im Zeitraum

    /// Zusammenhängende Zeiten mit erhöhtem Speicherdruck.
    private func pressureSpans(_ points: [HistoryPoint]) -> [PressureSpan] {
        var spans: [PressureSpan] = []
        for point in points where point.pressure != .normal {
            let start = point.date.addingTimeInterval(-point.interval)
            if var last = spans.last, last.level == point.pressure, start.timeIntervalSince(last.end) < 1 {
                last.end = point.date
                spans[spans.count - 1] = last
            } else {
                spans.append(PressureSpan(start: start, end: point.date, level: point.pressure))
            }
        }
        return spans
    }

    /// Eine Zeile unter dem Verlauf: Speicherdruck im Zeitraum in Worten, mit Farbfeld.
    private func pressureLine(_ points: [HistoryPoint]) -> some View {
        let spans = pressureSpans(points)
        func minutes(_ level: MemoryPressure) -> Int {
            Int((spans.filter { $0.level == level }
                .reduce(0.0) { $0 + $1.end.timeIntervalSince($1.start) } / 60).rounded(.up))
        }
        let warning = minutes(.warning)
        let critical = minutes(.critical)
        var text = tr("Speicherdruck durchgehend normal, kein Handlungsbedarf",
                      "Memory pressure normal throughout, no action needed")
        if warning + critical > 0 {
            var parts: [String] = []
            if warning > 0 { parts.append(tr("\(warning)\u{00A0}Min. erhöht", "elevated for \(warning)\u{00A0}min")) }
            if critical > 0 { parts.append(tr("\(critical)\u{00A0}Min. kritisch", "critical for \(critical)\u{00A0}min")) }
            let last = spans.last.map { span in
                let until = time(span.end)
                return tr(", zuletzt bis \(until)", ", last until \(until)")
            } ?? ""
            text = tr("Speicherdruck ", "Memory pressure ") + parts.joined(separator: ", ") + last
        }
        return HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2)
                .fill(critical > 0 ? Color.red.opacity(0.5)
                      : warning > 0 ? Color.orange.opacity(0.5) : Color.primary.opacity(0.12))
                .frame(width: 12, height: 8)
            Text(text)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }

    // MARK: Hinweise – höchstens zwei, jeweils Satz, Beleg, Aktion

    @ViewBuilder
    private func insightList(_ insights: [Insight]) -> some View {
        let visible = Array(insights.prefix(2))
        if !visible.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                sectionTitle(tr("Hinweise", "Insights"))
                ForEach(visible) { insight in
                    InsightCard(insight: insight,
                                perform: { perform($0) },
                                dismiss: { history.dismiss(insight.id) })
                }
            }
        }
    }

    private func sectionTitle(_ title: String, _ note: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title).font(.callout.weight(.semibold))
            if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func perform(_ action: Insight.Action) {
        switch action {
        case .quit(let name):
            // Nur normales Beenden: Die App fragt selbst nach ungesicherten Änderungen.
            NSWorkspace.shared.runningApplications
                .first { $0.localizedName == name }?
                .terminate()
        case .openDisplaySettings:
            if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
        case .stopAwake:
            sleep.setIdleSleepAllowed(true)
        case .showProcesses(let row):
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { _ = expanded.insert(row) }
            scrollTarget = row
        }
    }

    // MARK: Aufschlüsselung – je Kennzahl eine Form

    @ViewBuilder
    private func breakdown(_ points: [HistoryPoint], colors: [String: Int]) -> some View {
        switch metric {
        case .power:
            let flow = EnergyFlowData(points: points, colors: colors)
            VStack(alignment: .leading, spacing: 10) {
                sectionTitle(tr("Wohin die Energie geht", "Where the energy goes"),
                             tr("Ø\u{00A0}im Zeitraum", "Avg\u{00A0}in period"))
                EnergyFlowView(flow: flow)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(tr("Wohin die Energie geht", "Where the energy goes"))
                    .accessibilityValue(flow.summary)
            }
        case .cpu:
            CoreGridSection(monitor: cores)
        case .memory:
            if let last = points.last { treemapSection(last, colors: colors) }
        case .network:
            directionSection(points, colors: colors)
        }
    }

    /// Empfangen links, gesendet rechts, je App eine Zeile: zeigt sofort, wer lädt und wer hochlädt.
    private func directionSection(_ points: [HistoryPoint], colors: [String: Int]) -> some View {
        var received: [String: Double] = [:]
        var sent: [String: Double] = [:]
        var totalIn = 0.0
        var totalOut = 0.0
        for point in points {
            totalIn += point.networkIn * point.interval
            totalOut += point.networkOut * point.interval
            for app in point.apps {
                received[app.name, default: 0] += app.networkIn * point.interval
                sent[app.name, default: 0] += app.networkOut * point.interval
            }
        }
        var all: [DirectionData] = []
        for name in Set(received.keys).union(sent.keys) {
            let down: Double = received[name] ?? 0
            let up: Double = sent[name] ?? 0
            if down + up >= 10_000 { all.append(DirectionData(name: name, down: down, up: up)) }
        }
        let rows = all.sorted { $0.down + $0.up > $1.down + $1.up }.prefix(5)
        let peaks: [Double] = rows.map { max($0.down, $0.up) }
        let scale = max(peaks.max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 10) {
            sectionTitle(tr("Empfangen und gesendet", "Received and sent"), tr("im Zeitraum", "in period"))
            Text(tr("Der Mac hat \(networkAmount(totalIn)) empfangen und \(networkAmount(totalOut)) gesendet.",
                    "The Mac received \(networkAmount(totalIn)) and sent \(networkAmount(totalOut))."))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            if rows.isEmpty {
                Text(tr("Kaum Datenverkehr im Zeitraum.", "Hardly any network traffic in this period."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                HStack {
                    Label(tr("Empfangen", "Received"), systemImage: "arrow.down")
                    Spacer()
                    Label(tr("Gesendet", "Sent"), systemImage: "arrow.up")
                        .labelStyle(TrailingIconLabelStyle())
                }
                .font(.caption2)
                .foregroundStyle(.tertiary)
                VStack(spacing: 8) {
                    ForEach(Array(rows), id: \.name) { row in
                        DirectionRow(name: row.name, down: row.down, up: row.up, scale: scale,
                                     color: colors[row.name].map { palette[$0] } ?? .primary.opacity(0.4))
                    }
                }
            }
        }
    }

    private func treemapSection(_ point: HistoryPoint, colors: [String: Int]) -> some View {
        let total = Double(point.memoryTotal)
        let usedText = MemoryInsights.gb(Double(point.memoryUsed))
        let compressedText = MemoryInsights.gb(Double(point.memoryCompressed))
        var facts = [tr("Belegt \(usedText)", "Used \(usedText)"),
                     tr("komprimiert \(compressedText)", "compressed \(compressedText)")]
        if point.swapUsed > 0 {
            let swappedText = MemoryInsights.gb(Double(point.swapUsed))
            facts.append(tr("ausgelagert \(swappedText)", "swapped \(swappedText)"))
        }
        let totalText = MemoryInsights.gb(total)
        return VStack(alignment: .leading, spacing: 10) {
            sectionTitle(tr("Aufteilung", "Breakdown"), tr("jetzt, \(totalText) gesamt", "now, \(totalText) total"))
            let map = treemapNodes(point, colors: colors)
            TreemapView(nodes: map.nodes, total: total) { row in
                perform(.showProcesses(row: row))
            }
            .frame(height: 200)
            VStack(alignment: .leading, spacing: 2) {
                Text(facts.joined(separator: " · "))
                    .monospacedDigit()
                if map.scaled {
                    Text(tr("Apps zählen komprimierten Speicher in voller Größe mit; "
                            + "ihre Flächen sind auf den tatsächlich belegten Speicher verkleinert.",
                            "Apps count compressed memory at full size; "
                            + "their areas are scaled down to the memory actually in use."))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    /// Apps (mit ihren Prozessen), Dienste, fest zugeteilter Speicher, frei.
    ///
    /// Die Flächen ergeben zusammen den eingebauten Speicher. Der Speicher je Prozess (wie in
    /// der Aktivitätsanzeige) enthält aber komprimierte Seiten in voller Größe und teils fest
    /// zugeteilten Speicher: Alle Prozesse plus „Fest zugeteilt“ sind mehr, als wirklich belegt
    /// ist (gemessen 12,4 GB gegenüber 10,8 GB). Ohne Abgleich fiele „Frei und Cache“ um die
    /// Differenz zu klein aus. Deshalb teilen sich die Prozesse anteilig die Fläche, die das
    /// System als belegt meldet; die Beschriftung nennt weiter ihren Wert aus der Messung.
    private func treemapNodes(_ point: HistoryPoint, colors: [String: Int]) -> (nodes: [TreemapNode], scaled: Bool) {
        let total = Double(point.memoryTotal)
        var byApp: [String: [ProcessSample]] = [:]
        var services: [ProcessSample] = []
        for process in history.processes {
            if let name = history.appNames[process.owner] {
                byApp[name, default: []].append(process)
            } else {
                services.append(process)
            }
        }
        func bytes(_ list: [ProcessSample]) -> Double { list.reduce(0) { $0 + Double($1.memory) } }
        func children(_ list: [ProcessSample], owner: String?, color: Color) -> [TreemapNode] {
            let sum = bytes(list)
            let groups = ProcessGroups.make(list, owner: owner, metric: .memory, directory: history.directory)
            var result: [TreemapNode] = []
            var rest = 0.0
            for group in groups {
                let value = Double(group.memory)
                if value >= sum * 0.04, result.count < 8 {
                    result.append(TreemapNode(
                        id: "\(owner ?? "dienste")/\(group.name)",
                        name: group.count > 1 ? "\(group.count)× \(group.name)" : group.name,
                        value: value, color: color,
                        detail: group.start.map { start in
                            let age = processAge(Date().timeIntervalSince(start))
                            return tr("seit \(age)", "for \(age)")
                        } ?? ""))
                } else {
                    rest += value
                }
            }
            // Viele kleine Prozesse (typisch für Dienste): keine Unterteilung, sie sagt nichts.
            if rest > sum * 0.5 { return [] }
            if rest > 0, !result.isEmpty {
                result.append(TreemapNode(id: "\(owner ?? "dienste")/rest", name: tr("Weitere", "More"), value: rest, color: color))
            }
            return result
        }
        func processes(_ count: Int) -> String {
            count == 1 ? tr("1 Prozess", "1 process") : tr("\(count) Prozesse", "\(count) processes")
        }

        var nodes: [TreemapNode] = []
        var others = 0.0
        var otherCount = 0
        for (name, list) in byApp.sorted(by: { bytes($0.value) > bytes($1.value) }) {
            let value = bytes(list)
            guard value >= total * 0.015, nodes.count < 10 else {
                others += value
                otherCount += 1
                continue
            }
            let slot = colors[name]
            let color = slot.map { palette[$0] } ?? Color.gray.opacity(0.42)
            nodes.append(TreemapNode(id: name, name: name, value: value, color: color, strong: slot != nil,
                                     children: children(list, owner: name, color: color),
                                     detail: processes(list.count), row: name))
        }
        if others > 0 {
            let appCount = tr("\(otherCount) Apps", otherCount == 1 ? "1 app" : "\(otherCount) apps")
            nodes.append(TreemapNode(id: "weitere", name: tr("Weitere Apps", "Other Apps"), value: others,
                                     color: Color.gray.opacity(0.3), detail: appCount))
        }
        let servicesValue = bytes(services)
        if servicesValue > 0 {
            let servicesName = tr("Hintergrunddienste", "Background Services")
            nodes.append(TreemapNode(id: "dienste", name: servicesName, value: servicesValue,
                                     color: Color.gray.opacity(0.3),
                                     children: children(services, owner: nil, color: Color.gray.opacity(0.3)),
                                     detail: processes(services.count), row: servicesName))
        }
        let wired = Double(point.memoryWired)
        let room = max(0, Double(point.memoryUsed) - wired)
        let footprints = nodes.reduce(0) { $0 + $1.value }
        var scaled = false
        if footprints > room, footprints > 0 {
            let factor = room / footprints
            for index in nodes.indices { nodes[index].weight = nodes[index].value * factor }
            // Erst erwähnen, wenn man es den Flächen ansieht.
            scaled = factor < 0.95
        } else if room - footprints >= total * 0.01 {
            nodes.append(TreemapNode(id: "system", name: tr("Übriges System", "Other System"),
                                     value: room - footprints, color: Color.gray.opacity(0.42),
                                     detail: tr("Belegt, aber keinem Prozess zugerechnet",
                                                "In use, not attributed to a process")))
        }
        if wired > 0 {
            nodes.append(TreemapNode(id: "wired", name: tr("Fest zugeteilt", "Wired"), value: wired,
                                     color: Color.gray.opacity(0.55),
                                     detail: tr("System und Treiber, nicht auslagerbar",
                                                "System and drivers, never swapped out")))
        }
        let used = nodes.reduce(0) { $0 + ($1.weight ?? $1.value) }
        if total - used > 0 {
            nodes.append(TreemapNode(id: "frei", name: tr("Frei und Cache", "Free & Cached"), value: total - used,
                                     color: Color.primary.opacity(0.05),
                                     detail: tr("Dateizwischenspeicher, sofort verfügbar",
                                                "File cache, available immediately")))
        }
        return (nodes, scaled)
    }

    // MARK: Apps im Zeitraum – Zeilen wie in der Übersicht, mit Pfeil zu den Prozessen

    private func usage(_ points: [HistoryPoint]) -> [UsageRow] {
        var value: [String: Double] = [:]
        var peak: [String: Double] = [:]
        var services = 0.0
        var servicesPeak = 0.0
        var whole = 0.0
        let span = points.reduce(0.0) { $0 + $1.interval }
        for point in points {
            let dt = point.interval
            switch metric {
            case .power:
                whole += point.systemWatts * dt / 3600
                for app in point.apps { value[app.name, default: 0] += app.watts * dt / 3600 }
                services += point.services.watts * dt / 3600
            case .cpu:
                whole += point.cpu * Double(point.cores) * dt
                for app in point.apps { value[app.name, default: 0] += app.cpu * dt }
                services += point.services.cpu * dt
            case .network:
                whole += point.total(.network) * dt
                for app in point.apps { value[app.name, default: 0] += app.network * dt }
                services += point.services.network * dt
            case .memory:
                let gb = 1_073_741_824.0
                whole = Double(point.memoryTotal) / gb
                for app in point.apps {
                    let used = Double(app.memory) / gb
                    value[app.name, default: 0] += used * dt / max(span, 1)
                    peak[app.name] = max(peak[app.name] ?? 0, used)
                }
                let used = Double(point.services.memory) / gb
                services += used * dt / max(span, 1)
                servicesPeak = max(servicesPeak, used)
            }
        }
        func share(_ x: Double) -> Double { whole > 0 ? x / whole : 0 }
        let minimum: Double = switch metric {
        case .power: 0.0005
        case .cpu: 1
        case .memory: 0.01
        case .network: 10_000
        }
        var rows = value.filter { $0.value >= minimum }
            .sorted { $0.value > $1.value }
            .prefix(8)
            .map { UsageRow(name: $0.key, value: $0.value, peak: peak[$0.key] ?? 0, share: share($0.value)) }
        if services >= minimum {
            rows.append(UsageRow(name: tr("Hintergrunddienste", "Background Services"), value: services, peak: servicesPeak,
                                 share: share(services), isServices: true))
        }
        return rows
    }

    private func formattedUsage(_ row: UsageRow) -> String {
        switch metric {
        case .power: energy(row.value)
        case .cpu: duration(row.value)
        case .memory: tr("Ø\u{00A0}", "Avg\u{00A0}") + withUnit(row.value, .memory)
        case .network: networkAmount(row.value)
        }
    }

    private func detail(_ row: UsageRow) -> String {
        let share = shareText(row.share)
        switch metric {
        case .power: return tr("\(share) der Energie im Zeitraum", "\(share) of energy in period")
        case .cpu: return tr("\(share) der Rechenzeit im Zeitraum", "\(share) of CPU time in period")
        case .memory:
            let peak = withUnit(row.peak, .memory)
            return tr("Spitze \(peak) im Zeitraum", "Peak \(peak) in period")
        case .network: return tr("\(share) des Datenverkehrs im Zeitraum", "\(share) of network traffic in period")
        }
    }

    private var listTitle: String {
        switch metric {
        case .power: tr("Energie im Zeitraum", "Energy in period")
        case .cpu: tr("Rechenzeit im Zeitraum", "CPU time in period")
        case .memory: tr("Speicher im Zeitraum", "Memory in period")
        case .network: tr("Daten im Zeitraum", "Data in period")
        }
    }

    private func usageList(_ points: [HistoryPoint], colors: [String: Int]) -> some View {
        let rows = usage(points)
        let running = Set(history.appNames.values)
        return VStack(alignment: .leading, spacing: 6) {
            sectionTitle(listTitle)
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    let expandable = row.isServices || running.contains(row.name)
                    let isOpen = expandable && expanded.contains(row.name)
                    UsageRowView(row: row, value: formattedUsage(row), detail: detail(row),
                                 icon: history.icons[row.name],
                                 color: colors[row.name].map { palette[$0] },
                                 expandable: expandable, expanded: isOpen) {
                        withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) {
                            if expanded.contains(row.name) {
                                expanded.remove(row.name)
                            } else {
                                expanded.insert(row.name)
                            }
                        }
                    }
                    .id(row.name)
                    if isOpen {
                        processList(row)
                            .transition(.opacity)
                    }
                }
            }
        }
    }

    /// Prozesse einer Zeile, jetzt gemessen; gleichnamige zusammengefasst.
    private func processList(_ row: UsageRow) -> some View {
        let members = history.processes.filter { process in
            let owner = history.appNames[process.owner]
            return row.isServices ? owner == nil : owner == row.name
        }
        let groups = ProcessGroups.make(members, owner: row.isServices ? nil : row.name,
                                        metric: metric, directory: history.directory)
        let shown = groups.prefix(6)
        let hidden = groups.dropFirst(shown.count).reduce(0) { $0 + $1.count }
        let more = hidden == 1 ? tr("1 weiterer Prozess", "1 more process")
            : tr("\(hidden) weitere Prozesse", "\(hidden) more processes")
        return VStack(alignment: .leading, spacing: 0) {
            // Die Zeile oben zeigt den Zeitraum, die Prozesse darunter den Moment: das vorweg sagen.
            Text(members.isEmpty ? tr("Läuft nicht mehr.", "No longer running.") : tr("Prozesse jetzt", "Processes now"))
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(.leading, processIndent)
                .padding(.bottom, 2)
            ForEach(Array(shown)) { group in
                ProcessRowView(group: group, metric: metric)
                    .contextMenu {
                        if group.ownProcesses {
                            Button(group.count > 1
                                   ? tr("\(group.count) Prozesse beenden …", "Quit \(group.count) Processes…")
                                   : tr("Prozess beenden …", "Quit Process…")) {
                                terminating = group
                            }
                        }
                    }
            }
            if hidden > 0 {
                Text(more)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .padding(.leading, processIndent)
                    .padding(.top, 2)
            }
        }
        .padding(.bottom, 6)
    }

    // MARK: Prozesse beenden (nur eigene, nur normales Beenden)

    private var terminationShown: Binding<Bool> {
        Binding(get: { terminating != nil }, set: { if !$0 { terminating = nil } })
    }

    private var terminationTitle: String {
        guard let group = terminating else { return "" }
        if group.count > 1 {
            return tr("\(group.count) \(group.name)-Prozesse beenden?", "Quit \(group.count) \(group.name) processes?")
        }
        return tr("\(group.name) beenden?", "Quit \(group.name)?")
    }

    private func terminate(_ group: ProcessGroup) {
        let me = getuid()
        for pid in group.pids {
            // Nur, wenn die PID noch derselbe Prozess ist (gleiche Startzeit) und uns gehört.
            let cached = history.directory.meta(pid)
            let fresh = ProcessDirectory.read(pid)
            guard fresh.uid == me, fresh.start != nil, fresh.start == cached.start else { continue }
            kill(pid, SIGTERM)
        }
        terminating = nil
    }
}

private struct PressureSpan {
    let start: Date
    var end: Date
    let level: MemoryPressure
}

/// Der Verlauf als eigene Ansicht: Die Zeigerposition ist ihr Zustand. Eine Mausbewegung wertet
/// so nur das Diagramm neu aus, nicht auch Hinweise, Aufschlüsselung und App-Liste darunter.
private struct HistoryChart: View {
    let metric: Metric
    /// Ausgedünnte Punkte des Zeitraums; aus ihnen stammen die Flächen und die Karte.
    let points: [HistoryPoint]
    let data: [Entry]
    let names: [String]
    let styles: [Color]
    let colors: [String: Int]
    let pressured: [PressureSpan]
    let domain: ClosedRange<Date>
    let yMaximum: Double
    /// Zusammenfassung für VoiceOver.
    let summary: String
    @State private var hovered: Date?

    var body: some View {
        let selected = hovered.flatMap { date in
            points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        }
        let timeLabel = tr("Zeit", "Time")
        let appLabel = tr("App", "App")
        return Chart {
            // Zeiten mit Speicherdruck als Hintergrund; bei normalem Druck bleibt er leer.
            ForEach(pressured, id: \.start) { span in
                RectangleMark(xStart: .value(timeLabel, span.start), xEnd: .value(timeLabel, span.end))
                    .foregroundStyle((span.level == .critical ? Color.red : Color.orange).opacity(0.14))
            }
            ForEach(data) { entry in
                AreaMark(x: .value(timeLabel, entry.date),
                         y: .value(unit(metric), entry.value),
                         stacking: .standard)
                    .foregroundStyle(by: .value(appLabel, entry.name))
                    .interpolationMethod(.monotone)
            }
            if let selected {
                RuleMark(x: .value(timeLabel, selected.date))
                    .foregroundStyle(.primary.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    // Innerhalb des Diagramms halten: Darüber schneidet der scrollende Bereich ab.
                    .annotation(position: .top, spacing: 4,
                                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        hoverCard(selected)
                    }
            }
        }
        .chartForegroundStyleScale(domain: names, range: styles)
        .chartXScale(domain: domain)
        .chartYScale(domain: 0...yMaximum)
        .chartXSelection(value: $hovered)
        .chartLegend(.hidden)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(.primary.opacity(0.08))
                AxisValueLabel {
                    if let number = value.as(Double.self) { Text(axisLabel(number, metric)) }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine().foregroundStyle(.primary.opacity(0.05))
                AxisValueLabel(format: .dateTime.hour().minute())
            }
        }
        .frame(height: 150)
        .padding(.top, 20)   // Platz für die Karte beim Überfahren
        .accessibilityLabel(tr("\(metric.title) im Verlauf", "\(metric.title) history"))
        .accessibilityValue(summary)
    }

    /// Karte beim Überfahren: Uhrzeit, Summe, die drei stärksten Apps in diesem Moment.
    private func hoverCard(_ point: HistoryPoint) -> some View {
        let leaders = point.apps
            .map { ($0.name, point.value($0, metric)) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
            .prefix(3)
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(time(point.date)).foregroundStyle(.secondary)
                Spacer(minLength: 12)
                Text(withUnit(point.total(metric), metric)).fontWeight(.medium)
            }
            ForEach(Array(leaders), id: \.0) { name, value in
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(colors[name].map { palette[$0] } ?? otherColor)
                        .frame(width: 8, height: 8)
                    Text(name).lineLimit(1)
                    Spacer(minLength: 12)
                    Text(withUnit(value, metric)).foregroundStyle(.secondary)
                }
            }
        }
        .font(.caption)
        .monospacedDigit()
        .padding(8)
        .frame(width: 190)
        .hoverCardBackground(cornerRadius: 8)
    }
}

private struct DirectionData {
    let name: String
    let down: Double
    let up: Double
}

extension View {
    /// Deckender Grund für Karten beim Überfahren. Kein Material: Ein Material im
    /// Liquid-Glass-Fenster ließ das ganze Fenster durchlässiger zeichnen (Inhalte anderer
    /// Fenster schienen durch, die Trennstriche der Segmente verrutschten).
    func hoverCardBackground(cornerRadius: CGFloat) -> some View {
        background {
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(Color(nsColor: .windowBackgroundColor))
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(.primary.opacity(0.12), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
        }
    }
}

/// Eine App im Richtungsdiagramm: Name, links empfangen, rechts gesendet (gleicher Maßstab).
private struct DirectionRow: View {
    let name: String
    let down: Double
    let up: Double
    let scale: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(networkAmount(down)).foregroundStyle(.secondary)
                Spacer(minLength: 6)
                Text(name).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 6)
                Text(networkAmount(up)).foregroundStyle(.secondary)
            }
            .font(.caption)
            .monospacedDigit()
            GeometryReader { geometry in
                let half = (geometry.size.width - 2) / 2
                HStack(spacing: 2) {
                    ZStack(alignment: .trailing) {
                        Capsule().fill(.primary.opacity(0.06))
                        Capsule().fill(color)
                            .frame(width: max(down > 0 ? 2 : 0, half * CGFloat(down / scale)))
                    }
                    .frame(width: half)
                    ZStack(alignment: .leading) {
                        Capsule().fill(.primary.opacity(0.06))
                        Capsule().fill(color.opacity(0.6))
                            .frame(width: max(up > 0 ? 2 : 0, half * CGFloat(up / scale)))
                    }
                    .frame(width: half)
                }
            }
            .frame(height: 5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(tr("\(networkAmount(down)) empfangen, \(networkAmount(up)) gesendet",
                               "\(networkAmount(down)) received, \(networkAmount(up)) sent"))
    }
}

/// Symbol rechts vom Text („Gesendet ↑“), passend zur rechten Seite des Diagramms.
private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.title
            configuration.icon
        }
    }
}

/// Breite des Fensterrands rechts, in dem die Bildlaufleiste liegt (Rand des Fensters: 16 pt).
private let scrollerGutter: CGFloat = 14

/// Einzug der Prozesszeilen: bündig mit dem App-Namen (Pfeil 8, Symbol 20, je 8 Abstand, Rand 4).
private let processIndent: CGFloat = 4 + 8 + 8 + 20 + 8

/// Zeile wie in der Übersicht (Symbol, Name, Wert, Anteilsbalken), mit Pfeil zum Aufklappen.
private struct UsageRowView: View {
    let row: UsageRow
    let value: String
    let detail: String
    let icon: NSImage?
    /// Farbe der App im Verlauf; nur für die stärksten gesetzt.
    let color: Color?
    var expandable = false
    var expanded = false
    var toggle: () -> Void = {}
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.tertiary)
                .rotationEffect(.degrees(expanded ? 90 : 0))
                .frame(width: 8)
                .opacity(expandable ? 1 : 0)
            Group {
                if let icon {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: row.isServices ? "gearshape.2" : "app.dashed")
                        .resizable().scaledToFit().padding(2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(row.name).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 8)
                    Text(value).foregroundStyle(.secondary)
                }
                Capsule()
                    .fill(.primary.opacity(0.06))
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(color ?? .primary.opacity(0.4))
                            .scaleEffect(x: max(0.006, min(row.share, 1)), anchor: .leading)
                    }
                    .frame(height: 3)
            }
        }
        .font(.callout)
        .monospacedDigit()
        .padding(.vertical, 5)
        .padding(.horizontal, 4)
        .background(RoundedRectangle(cornerRadius: 7).fill(.primary.opacity(hovering && expandable ? 0.06 : 0)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { if expandable { toggle() } }
        .help(detail)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(row.name)
        .accessibilityValue("\(value), \(detail)")
        .accessibilityAddTraits(expandable ? .isButton : [])
        .accessibilityHint(expandable
                           ? (expanded ? tr("Prozesse zuklappen", "Hide processes") : tr("Prozesse anzeigen", "Show processes"))
                           : "")
    }
}

/// Prozessgruppe unter einer aufgeklappten App: zwei Zeilen, damit Name und Wert Platz haben.
private struct ProcessRowView: View {
    let group: ProcessGroup
    let metric: Metric

    private var value: String {
        switch metric {
        case .power: formatWatts(group.watts)
        case .cpu: "\(Int((group.cpu * 100).rounded()))\(percentSign)"
        case .memory: memoryText(group.memory)
        case .network: networkRateText(group.network)
        }
    }

    private var detail: String {
        var parts: [String] = []
        if let origin = group.origin { parts.append(tr("aus \(origin)", "from \(origin)")) }
        if metric == .cpu, group.count > 1, group.busy > 0 {
            let percent = Int((group.cpu / Double(group.busy) * 100).rounded())
            let each = tr("je \(percent)\u{00A0}%", "\(percent)% each")
            let busy = group.busy
            parts.append(busy == group.count ? each
                         : busy == 1 ? tr("1 davon rechnet", "1 of them busy")
                         : tr("\(busy) rechnen, \(each)", "\(busy) busy, \(each)"))
        }
        if let start = group.start {
            let age = processAge(Date().timeIntervalSince(start))
            parts.append(tr("seit \(age)", "for \(age)"))
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                Text(group.count > 1 ? "\(group.count)× \(group.name)" : group.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                Text(value).foregroundStyle(.secondary)
            }
            .font(.caption)
            if !detail.isEmpty {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .monospacedDigit()
        .padding(.leading, processIndent)
        .padding(.trailing, 4)
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .help(group.path ?? group.name)
        .accessibilityElement(children: .combine)
    }
}

/// Hinweiskarte: Symbol, Satz, Beleg, eine Aktion; ausblendbar für eine Stunde.
private struct InsightCard: View {
    let insight: Insight
    let perform: (Insight.Action) -> Void
    let dismiss: () -> Void

    private var symbolStyle: AnyShapeStyle {
        switch insight.tone {
        case .info: AnyShapeStyle(.secondary)
        case .warning: AnyShapeStyle(.orange)
        case .critical: AnyShapeStyle(.red)
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: insight.symbol)
                .font(.system(size: 14))
                .foregroundStyle(symbolStyle)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 3) {
                Text(insight.title)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Text(insight.detail)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let action = insight.action {
                    Button(action.title) { perform(action) }
                        .controlSize(.small)
                        .padding(.top, 3)
                }
            }
            Spacer(minLength: 4)
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(tr("Für eine Stunde ausblenden", "Hide for an hour"))
            .accessibilityLabel(tr("Hinweis ausblenden", "Hide insight"))
        }
        .padding(10)
        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 10))
    }
}

/// Durchschnittliche Energieflüsse im Zeitraum, in Watt.
struct EnergyFlowData {
    struct Part: Identifiable {
        let name: String
        let watts: Double
        let color: Color
        var id: String { name }
    }

    var adapter = 0.0
    var batteryOut = 0.0
    var charging = 0.0
    var system = 0.0
    /// Verbraucher: stärkste Apps, Weitere, Display und System, Akku lädt (in dieser Reihenfolge).
    var sinks: [Part] = []

    var sources: [Part] {
        var result: [Part] = []
        if adapter > 0.1 {
            result.append(Part(name: tr("Netzteil", "Power Adapter"), watts: adapter, color: .primary.opacity(0.45)))
        }
        if batteryOut > 0.1 {
            result.append(Part(name: tr("Akku", "Battery"), watts: batteryOut, color: .primary.opacity(0.3)))
        }
        return result
    }

    init(points: [HistoryPoint], colors: [String: Int]) {
        system = PowerInsights.average(points) { $0.systemWatts }
        adapter = PowerInsights.average(points) { $0.powerIn }
        charging = max(0, adapter - system)
        batteryOut = max(0, system - adapter)

        let apps = PowerInsights.averageWatts(points).sorted { $0.value > $1.value }
        let services = PowerInsights.average(points) { $0.services.watts }
        var appsTotal = apps.reduce(0) { $0 + $1.value } + services
        // Messungenauigkeit: Apps können minimal über der Systemleistung liegen.
        let scale = appsTotal > system && appsTotal > 0 ? system / appsTotal : 1
        appsTotal *= scale
        for (name, watts) in apps.prefix(3) where watts * scale >= 0.05 {
            sinks.append(Part(name: name, watts: watts * scale,
                              color: colors[name].map { palette[$0] } ?? .gray))
        }
        let shown = sinks.reduce(0) { $0 + $1.watts }
        let further = appsTotal - shown
        if further >= 0.05 {
            sinks.append(Part(name: tr("Weitere Apps und Dienste", "Other Apps & Services"), watts: further, color: .primary.opacity(0.3)))
        }
        let rest = system - appsTotal
        if rest >= 0.05 {
            sinks.append(Part(name: tr("Display und System", "Display & System"), watts: rest, color: .primary.opacity(0.15)))
        }
        if charging > 0.1 {
            sinks.append(Part(name: tr("Akku lädt", "Battery charging"), watts: charging, color: .green))
        }
    }

    var summary: String {
        var parts = sources.map { "\($0.name) \(formatWatts($0.watts))" }
        parts.append("Mac \(formatWatts(system))")
        parts += sinks.map { "\($0.name) \(formatWatts($0.watts))" }
        return parts.joined(separator: ", ")
    }
}

/// Wohin die Energie geht: Quelle als Satz, Verbraucher als eine Anteilsleiste mit Liste.
/// Ein Flussdiagramm hatte mit nur einer Quelle (dem Normalfall) keine Bänder zu zeigen.
private struct EnergyFlowView: View {
    let flow: EnergyFlowData

    private var source: String {
        let battery = tr("Akku", "Battery")
        let parts = flow.sources.map { part in
            let watts = formatWatts(part.watts)
            return part.name == battery
                ? tr("aus dem Akku \(watts)", "\(watts) from the battery")
                : tr("aus dem Netzteil \(watts)", "\(watts) from the power adapter")
        }
        let total = formatWatts(flow.system)
        return tr("Der Mac braucht \(total)", "The Mac draws \(total)")
            + (parts.isEmpty ? "." : ", " + parts.joined(separator: tr(" und ", " and ")) + ".")
    }

    var body: some View {
        let total = max(flow.sinks.reduce(0) { $0 + $1.watts }, 0.001)
        VStack(alignment: .leading, spacing: 8) {
            Text(source)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            GeometryReader { geometry in
                HStack(spacing: 2) {
                    ForEach(flow.sinks) { sink in
                        Rectangle()
                            .fill(sink.color)
                            .frame(width: max(2, (geometry.size.width - 2 * CGFloat(flow.sinks.count - 1))
                                              * CGFloat(sink.watts / total)))
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 8)
            VStack(alignment: .leading, spacing: 3) {
                ForEach(flow.sinks) { sink in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2).fill(sink.color).frame(width: 8, height: 8)
                        Text(sink.name).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 8)
                        Text("\(Int((sink.watts / total * 100).rounded()))\(percentSign)")
                            .foregroundStyle(.tertiary)
                        Text(formatWatts(sink.watts))
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 52, alignment: .trailing)
                    }
                }
            }
            .font(.caption)
            .monospacedDigit()
        }
    }
}
