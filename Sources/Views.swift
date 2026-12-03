import ServiceManagement
import SwiftUI

// Gestaltungsregeln (Systemvertrag):
// 1. Eine Ansicht, eine Kennzahl: Leistung, CPU, Speicher oder Netzwerk. Die gewählte Kennzahl
//    bestimmt große Zahl, Rangliste und Balken; die anderen Werte gibt es im Tooltip.
// 2. Eine Zahl dominiert: die Summe der gewählten Kennzahl.
// 3. Balken zeigen immer den Anteil am Ganzen; die blasse Spur dahinter ist das Ganze.
// 4. Farbe nur für Zustände: Akzentfarbe = „ein“ (für alle Schalter), Orange = Warnung,
//    Rot = kritisch, Grün = lädt. Daten bleiben einfarbig in Abstufungen der Textfarbe.
// 5. Glas nur auf dem Einstellungsfeld; alles andere liegt auf dem Fensterglas.
// 6. Seltene Befehle liegen hinter dem Zahnrad.
// Details (Konzept-Integration.md): zwei Ebenen im selben Fenster. Die große Zahl führt
// in die Detailebene und wieder zurück (dazu Esc); Umschalter und Zahl bleiben stehen.
/// Eingeschaltete Schalter und ihre Symbole: immer in der Akzentfarbe des Systems.
/// Auch „Zugeklappt weiterlaufen“ – die Warnung trägt der Text darunter, nicht die Farbe.
private let accent = Color.accentColor
private let warning = Color.orange
private let tileRadius: CGFloat = 16
/// Breite der Inhaltsspalte; alle Elemente teilen dieselbe linke und rechte Kante.
private let columnWidth: CGFloat = 320

private func number(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(value < 1 ? 2 : 1)))
}

/// Wert mit Einheit, verbunden durch ein geschütztes Leerzeichen.
private func watts(_ value: Double) -> String {
    number(value) + "\u{00A0}W"
}

/// Prozessorlast wie in der Aktivitätsanzeige: 100 % = ein Kern, mehrere Kerne > 100 %.
private func percent(_ cpu: Double) -> String {
    "\(Int((cpu * 100).rounded()))\(percentSign)"
}

private let gigabyte = 1_073_741_824.0

/// Speicher in MB bis 1 GB, darüber in GB mit einer Nachkommastelle (Basis 1024).
private func bytes(_ value: UInt64) -> String {
    let megabytes = Double(value) / 1_048_576
    if megabytes < 1000 { return "\(Int(megabytes.rounded()))\u{00A0}MB" }
    return (megabytes / 1024).formatted(.number.precision(.fractionLength(1))) + "\u{00A0}GB"
}

/// Wert einer App in der gewählten Kennzahl, mit Einheit.
private func formatted(_ app: AppPower, _ metric: Metric) -> String {
    switch metric {
    case .power: watts(app.watts)
    case .cpu: percent(app.cpu)
    case .memory: bytes(app.memory)
    case .network: networkRateText(app.network)
    }
}

/// Alle drei Werte für den Tooltip: Details auf Nachfrage.
private func details(_ app: AppPower) -> String {
    let processes = app.processes == 1 ? tr("1 Prozess", "1 process")
        : tr("\(app.processes) Prozesse", "\(app.processes) processes")
    return "\(app.name) · \(processes)\n"
        + tr("\(watts(app.watts)) · \(percent(app.cpu)) CPU · \(bytes(app.memory)) Speicher\n",
             "\(watts(app.watts)) · \(percent(app.cpu)) CPU · \(bytes(app.memory)) memory\n")
        + tr("Netzwerk: \(networkRateText(app.networkIn)) empfangen, \(networkRateText(app.networkOut)) gesendet",
             "Network: \(networkRateText(app.networkIn)) received, \(networkRateText(app.networkOut)) sent")
}

/// Hinweis bei Problemen: Symbol und Text, damit die Bedeutung nicht nur an der Farbe hängt.
private struct ProblemText: View {
    let text: String
    var color = warning
    init(_ text: String, color: Color = warning) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.caption)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Animation nur, wenn „Bewegung reduzieren“ in den Bedienungshilfen aus ist.
private func motion(_ reduce: Bool) -> Animation? {
    reduce ? nil : .smooth(duration: 0.3)
}

/// Ein Teil der Anteilsleiste im Kopf, mit Beschriftung darunter.
private struct Segment: Identifiable {
    let label: String
    let value: Double
    let text: String
    var id: String { label }
}

/// Was der Kopf für eine Kennzahl zeigt.
private struct Summary {
    let value: String
    let unit: String
    /// Kleiner Zusatz rechts neben der Zahl, z. B. „von 32 GB“.
    var context: String?
    /// Das Ganze, an dem die Leiste gemessen wird.
    let whole: Double
    let segments: [Segment]
    var tint: Color = .primary
}

/// Fasst Glasflächen zusammen. Liquid Glass gibt es ab macOS 26; auf macOS 14 und 15
/// liegt der Inhalt ohne Glas direkt im Menüleisten-Fenster.
private struct GlassGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: 8) { content }
        } else {
            content
        }
    }
}

private extension View {
    /// Grund des Einstellungsfelds: Glas ab macOS 26, darunter die leise Fläche der Hinweiskarten.
    @ViewBuilder
    func tileBackground() -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular, in: .rect(cornerRadius: tileRadius))
        } else {
            background(.primary.opacity(0.05), in: .rect(cornerRadius: tileRadius))
        }
    }
}

struct ContentView: View {
    @ObservedObject var model: PowerModel
    @ObservedObject var sleep: SleepController
    @ObservedObject var history: HistoryStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showSettings = false
    @State private var servicesExpanded = false
    @State private var hoveringSummary = false
    /// Detailebene sichtbar; beim Öffnen des Fensters immer aus (Vertrag 6).
    @State private var detail = false
    /// Zeile, die die Detailebene beim Öffnen aufklappt (aus der Warnzeile).
    @State private var detailTarget: String?
    @AccessibilityFocusState private var heroFocused: Bool

    /// Wechsel zwischen Übersicht und Detailebene: Feder ohne Überschwingen, sonst Überblenden.
    private func setDetail(_ open: Bool, target: String? = nil) {
        detailTarget = open ? target : nil
        withAnimation(reduceMotion ? .easeInOut(duration: 0.15) : .smooth(duration: 0.3)) {
            detail = open
            if open { showSettings = false }
        }
        heroFocused = true
    }

    var body: some View {
        GlassGroup {
            VStack(alignment: .leading, spacing: 18) {
                header
                if detail {
                    DetailPanel(model: model, sleep: sleep, history: history, initialTarget: detailTarget)
                        .transition(.opacity)
                } else {
                    VStack(alignment: .leading, spacing: 18) {
                        appList
                        toggles
                        if showSettings { settings }
                        footer
                    }
                    .transition(.opacity)
                }
            }
            // Feste Spaltenbreite: Alle Elemente teilen dieselbe linke und rechte Kante.
            .frame(width: columnWidth)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 12)
        // Esc führt aus der Detailebene zurück; erst in der Übersicht schließt es das Fenster.
        .onExitCommand { if detail { setDetail(false) } }
        .keyPressEscapeCompat {
            guard detail else { return false }
            setDetail(false)
            return true
        }
        .background {
            // ⌘1 bis ⌘4 wechseln die Kennzahl, auf beiden Ebenen.
            ForEach(Array(Metric.allCases.enumerated()), id: \.element) { index, item in
                Button("") { model.metric = item }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                    .hidden()
            }
        }
        .onAppear {
            model.start()
            sleep.refresh()
        }
        .onDisappear {
            model.stop()
            detail = false
            detailTarget = nil
        }
    }

    /// Die wichtigste Warnung der gewählten Kennzahl, falls es eine gibt (Vertrag 5).
    private var warningInsight: Insight? {
        let recent = history.points.filter { Date().timeIntervalSince($0.date) <= 2 * 3600 }
        return insights(for: model.metric, points: recent, history: history, sleep: sleep)
            .first { $0.tone != .info }
    }

    // MARK: Kopf – Kennzahl wählen, Summe groß, Anteilsleiste mit Beschriftung

    private var header: some View {
        let summary = summary(for: model.metric)
        return VStack(alignment: .leading, spacing: 14) {
            StableSegments(label: tr("Kennzahl", "Metric"), items: Metric.allCases.map { ($0, $0.title) },
                           selection: $model.metric, width: columnWidth)

            Button { setDetail(!detail) } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        if detail {
                            // Zurück liegt auf demselben Element, das hineinführt.
                            Image(systemName: "chevron.left")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.trailing, 4)
                                .transition(.opacity)
                        }
                        Text(summary.value)
                            .font(.system(size: 46, weight: .light))
                            .tracking(-1)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text(summary.unit)
                            .font(.system(size: 22, weight: .light))
                            .foregroundStyle(.secondary)
                        if let context = summary.context {
                            Text(context)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        if model.metric == .power, let battery = model.power.battery {
                            batteryBadge(battery)
                        }
                    }
                    .accessibilityElement(children: .combine)

                    if !detail {
                        ShareBar(segments: summary.segments, whole: summary.whole, tint: summary.tint)
                            .frame(height: 6)
                            .accessibilityHidden(true)

                        HStack(spacing: 12) {
                            ForEach(Array(summary.segments.enumerated()), id: \.element.id) { index, segment in
                                HStack(spacing: 5) {
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(summary.tint.opacity(ShareBar.opacity(index)))
                                        .frame(width: 8, height: 8)
                                    Text("\(Text(segment.label).foregroundStyle(.secondary)) \(segment.text)")
                                }
                            }
                            Spacer(minLength: 4)
                            // Leiser Hinweis, dass die Zahl in die Details führt.
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.tertiary)
                                .opacity(hoveringSummary ? 1 : 0.6)
                        }
                        .font(.caption)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Leise Hervorhebung beim Überfahren zeigt, dass der Kopf ein Knopf ist.
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(.primary.opacity(hoveringSummary ? 0.05 : 0))
                    .padding(-8)
            )
            .onHover { hoveringSummary = $0 }
            .help(detail ? tr("Zurück zur Übersicht", "Back to Overview") : tr("Verlauf und Details", "History and Details"))
            .accessibilityLabel(detail ? tr("Zurück zur Übersicht, \(model.metric.title)", "Back to Overview, \(model.metric.title)")
                                : model.metric.title)
            .accessibilityHint(detail ? "" : tr("Zeigt Verlauf und Details", "Shows history and details"))
            .accessibilityFocused($heroFocused)

            if !detail { warningLine }
        }
    }

    /// Höchstens eine Zeile: die wichtigste Warnung; ein Klick öffnet die Detailebene.
    @ViewBuilder
    private var warningLine: some View {
        if let insight = warningInsight {
            let color: Color = insight.tone == .critical ? .red : warning
            Button {
                if case .showProcesses(let row) = insight.action {
                    setDetail(true, target: row)
                } else {
                    setDetail(true)
                }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    ProblemText(insight.headline ?? insight.title, color: color)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(color.opacity(0.7))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(tr("Details anzeigen", "Show Details"))
        } else if model.metric == .memory, model.load.pressure != .normal {
            // Noch kein Verlauf (gerade gestartet): Speicherdruck aus der Live-Messung.
            ProblemText(model.load.pressure == .critical
                        ? tr("Speicher ist knapp. macOS lagert stark aus.",
                             "Memory is low. macOS is swapping heavily.")
                        : tr("Speicher wird knapp. macOS komprimiert und lagert aus.",
                             "Memory is getting low. macOS is compressing and swapping."),
                        color: model.load.pressure == .critical ? .red : warning)
        }
    }

    private func summary(for metric: Metric) -> Summary {
        let load = model.load
        switch metric {
        case .power:
            let total = model.power.systemWatts ?? model.appsWatts
            let apps = min(model.appsWatts, total)
            var segments = [Segment(label: model.helper == .installed ? tr("Apps und Dienste", "Apps & Services") : "Apps",
                                    value: apps, text: watts(apps))]
            if model.power.systemWatts != nil {
                segments.append(Segment(label: tr("Display und System", "Display & System"), value: total - apps,
                                        text: watts(total - apps)))
            }
            // Die Telemetrie liefert nur etwa einmal pro Minute neue Werte: als Mittel ausweisen,
            // damit die Zahl nicht wie ein Sekundenwert neben den Apps steht.
            return Summary(value: number(total), unit: "W",
                           context: model.power.averaged ? tr("Ø\u{00A0}1\u{00A0}Min.", "1‑min\u{00A0}avg") : nil,
                           whole: total, segments: segments)
        case .cpu:
            let user = load.cpuUser ?? 0
            let system = load.cpuSystem ?? 0
            return Summary(value: load.cpu == nil ? "–" : "\(Int(((user + system) * 100).rounded()))",
                           unit: "%", context: tr("von \(load.cores) Kernen", "of \(load.cores) cores"), whole: 1,
                           segments: [Segment(label: tr("Nutzer", "User"), value: user, text: percent(user)),
                                      Segment(label: "System", value: system, text: percent(system))])
        case .memory:
            let total = Double(load.memoryTotal)
            let used = Double(load.memoryUsed) / gigabyte
            let tint: Color = load.pressure == .critical ? .red : load.pressure == .warning ? warning : .primary
            return Summary(
                value: used.formatted(.number.precision(.fractionLength(1))), unit: "GB",
                context: tr("von \(Int((total / gigabyte).rounded()))\u{00A0}GB",
                             "of \(Int((total / gigabyte).rounded()))\u{00A0}GB"), whole: total,
                segments: [Segment(label: "Apps", value: Double(load.memoryApp), text: bytes(load.memoryApp)),
                           Segment(label: tr("Fest", "Wired"), value: Double(load.memoryWired), text: bytes(load.memoryWired)),
                           Segment(label: tr("Komprimiert", "Compressed"), value: Double(load.memoryCompressed),
                                   text: bytes(load.memoryCompressed))],
                tint: tint)
        case .network:
            let received = load.networkIn ?? 0
            let sent = load.networkOut ?? 0
            let rate = networkRate(received + sent)
            return Summary(value: load.network == nil ? "–" : rate.number, unit: rate.unit,
                           whole: received + sent,
                           segments: [Segment(label: tr("Empfangen", "Received"), value: received, text: networkRateText(received)),
                                      Segment(label: tr("Gesendet", "Sent"), value: sent, text: networkRateText(sent))])
        }
    }

    /// Akkustand neben der Leistung: einfarbig, grün beim Laden, rot fast leer.
    private func batteryBadge(_ battery: PowerStatus.Battery) -> some View {
        let color: Color = batteryLow ? .red : battery.charging ? .green : .secondary
        let time = battery.minutes.map { String(format: "%d:%02d", $0 / 60, $0 % 60) }
        let detail: String? = battery.charging ? time.map { tr("voll in \($0)", "full in \($0)") }
            : battery.external ? tr("Netzteil", "Power Adapter") : time.map { tr("noch \($0)", "\($0) left") }
        return HStack(spacing: 5) {
            VStack(alignment: .trailing, spacing: 0) {
                Text("\(battery.percent)\(percentSign)")
                if let detail { Text(detail).font(.caption) }
            }
            .font(.subheadline)
            .monospacedDigit()
            Image(systemName: sourceSymbol)
                .font(.system(size: 15))
                .symbolRenderingMode(.hierarchical)
        }
        .foregroundStyle(color)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(tr("Akku \(battery.percent)\u{00A0}%", "Battery \(battery.percent)%") + (detail.map { ", \($0)" } ?? ""))
    }

    private var batteryLow: Bool {
        guard let battery = model.power.battery else { return false }
        return battery.percent <= 20 && !battery.external
    }

    /// Symbol der Stromquelle: Netzteil, Akkustand oder (ohne Akku) der Blitz.
    /// Namen aus SF Symbols 1–3: Die neueren „battery.…percent“ gibt es erst ab macOS 14.
    private var sourceSymbol: String {
        guard let battery = model.power.battery else { return "bolt.fill" }
        if battery.external { return battery.charging ? "battery.100.bolt" : "powerplug.fill" }
        switch battery.percent {
        case 88...: return "battery.100"
        case 63...: return "battery.75"
        case 38...: return "battery.50"
        case 13...: return "battery.25"
        default: return "battery.0"
        }
    }

    // MARK: Rangliste – nach der gewählten Kennzahl, Balken = Anteil am Ganzen

    /// Das Ganze, an dem die Zeilenbalken gemessen werden.
    private var whole: Double {
        switch model.metric {
        case .power: model.power.systemWatts ?? model.appsWatts
        case .cpu: Double(model.load.cores)
        case .memory: Double(model.load.memoryTotal)
        // Apps können zusammen leicht über der Schnittstellen-Summe liegen (Messzeitpunkte).
        case .network: max(model.load.network ?? 0, model.apps.reduce(0) { $0 + $1.network }, 1)
        }
    }

    private var appList: some View {
        let metric = model.metric
        let services = model.servicesTotal.flatMap { metric.value(of: $0) >= metric.threshold ? $0 : nil }
        let top = Array(model.apps.filter { metric.value(of: $0) >= metric.threshold }
            .prefix(services != nil && servicesExpanded ? 5 : 6))
        return VStack(spacing: 0) {
            if top.isEmpty && services == nil {
                if model.servicesTotal == nil {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(tr("Messe …", "Measuring…")).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 60)
                } else {
                    // Gemessen, aber nichts über der Anzeigeschwelle (typisch: Netzwerk in Ruhe).
                    Text(metric == .network ? tr("Gerade kein Datenverkehr.", "No network traffic right now.")
                         : tr("Gerade keine messbare Last.", "No measurable load right now."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 60)
                }
            }
            ForEach(top) { app in
                AppRow(app: app, metric: metric, whole: whole)
            }
            if let services {
                ServicesRow(total: services, metric: metric, whole: whole,
                            expanded: $servicesExpanded, animation: motion(reduceMotion))
                if servicesExpanded {
                    ForEach(model.services.filter { metric.value(of: $0) >= metric.threshold }.prefix(4)) {
                        AppRow(app: $0, metric: metric, whole: whole, nested: true)
                    }
                }
            }
        }
        // Nur der Wechsel der Kennzahl bewegt die Zeilen; Messungen ersetzen sie still.
        .animation(motion(reduceMotion), value: metric)
        // Zeilen bis an den Rand der Spalte; die Hervorhebung ragt leicht hinaus.
        .padding(.horizontal, -8)
    }

    // MARK: Schalter – zwei Zeilen wie in der Liste, mit Systemschalter

    private var toggles: some View {
        let stayAwake = !sleep.idleSleepAllowed
        let lidAwake = !sleep.lidSleepEnabled
        return VStack(spacing: 0) {
            SwitchRow(symbol: "cup.and.saucer", title: tr("Wach halten", "Keep Awake"),
                      isOn: Binding(get: { stayAwake }, set: { sleep.setIdleSleepAllowed(!$0) })) {
                if stayAwake {
                    durationMenu
                } else if sleep.awakeFailed {
                    Text(tr("Nicht möglich. Erneut versuchen.", "Couldn’t turn on. Try again.")).foregroundStyle(warning)
                }
            }
            .help(tr("Verhindert, dass der Mac bei Inaktivität einschläft.",
                      "Prevents your Mac from sleeping when idle."))

            SwitchRow(symbol: "laptopcomputer", title: tr("Zugeklappt weiterlaufen", "Run with Lid Closed"),
                      isOn: Binding(get: { lidAwake }, set: { sleep.setLidSleepEnabled(!$0) })) {
                if sleep.lidChangePending {
                    Text(tr("Warte auf Admin-Passwort …", "Waiting for administrator password…"))
                } else if sleep.lidChangeFailed {
                    Label(tr("Ließ sich nicht ändern. Erneut versuchen.", "Couldn’t change setting. Try again."),
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(warning)
                } else if lidAwake {
                    // Der Wortlaut trägt die Warnung. Sekundäre Textfarbe statt Orange: passt sich
                    // hellem und dunklem Design an; Orange war in der kleinen Schrift schwer lesbar.
                    Text(tr("Auch nach Neustart. Kann warm werden.", "Stays on after restart. May get warm."))
                }
            }
            .disabled(sleep.lidChangePending)
            .help(tr("Lässt den Mac zugeklappt weiterlaufen. Fragt nach dem Admin-Passwort.",
                      "Keeps your Mac running with the lid closed. Asks for an administrator password."))
        }
        // Gleiche Kante wie die App-Liste.
        .padding(.horizontal, -8)
    }

    /// Dauer des Wachhaltens: der Zustandstext ist zugleich das Auswahlmenü.
    private var durationMenu: some View {
        Menu {
            Picker(tr("Wach halten für", "Keep awake for"), selection: $sleep.awakeHours) {
                Text(tr("1 Stunde", "1 hour")).tag(1)
                Text(tr("2 Stunden", "2 hours")).tag(2)
                Text(tr("4 Stunden", "4 hours")).tag(4)
                Text(tr("Unbegrenzt", "Indefinitely")).tag(0)
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 3) {
                Text(awakeState)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
            }
            .contentShape(Rectangle())
        }
        // Ohne Rahmen und Einzug: sitzt bündig unter dem Titel wie jede Zustandszeile.
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(tr("Dauer", "Duration"))
        .accessibilityValue(awakeState)
    }

    private var awakeState: String {
        if let until = sleep.awakeUntil {
            let time = until.formatted(date: .omitted, time: .shortened)
            return tr("bis \(time)\u{00A0}Uhr", "until \(time)")
        }
        return tr("unbegrenzt", "indefinitely")
    }

    // MARK: Einstellungen – alles Seltene an einem Ort

    private var settings: some View {
        VStack(alignment: .leading, spacing: 10) {
            settingRow(tr("Bei der Anmeldung starten", "Open at Login"),
                       isOn: Binding(get: { model.launchAtLogin },
                                     set: { model.setLaunchAtLogin($0) }))
            if model.launchAtLoginNeedsApproval {
                HStack(spacing: 6) {
                    ProblemText(tr("Freigabe in den Systemeinstellungen nötig.", "Approval required in System Settings."))
                    Button(tr("Anmeldeobjekte öffnen", "Open Login Items")) {
                        SMAppService.openSystemSettingsLoginItems()
                    }
                    .controlSize(.small)
                }
            } else if model.launchAtLoginFailed {
                ProblemText(tr("Autostart ließ sich nicht ändern. Erneut versuchen.",
                                "Couldn’t change Open at Login. Try again."))
            }
            HStack {
                Text(tr("In der Menüleiste", "In Menu Bar")).font(.callout)
                Spacer()
                Picker(tr("In der Menüleiste", "In Menu Bar"), selection: $model.menuBarMetric) {
                    Text(tr("Nur Symbol", "Icon Only")).tag(Metric?.none)
                    Divider()
                    ForEach(Metric.allCases) { Text($0.title).tag(Metric?.some($0)) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
                .controlSize(.small)
            }
            settingRow(tr("Weniger Systemverbrauch", "Lower system impact"),
                       isOn: Binding(get: { model.lowImpact },
                                     set: { model.lowImpact = $0; history.reschedule() }))
            Text(tr("Verlauf startet beim ersten Öffnen, Messungen im Hintergrund laufen seltener.",
                    "History starts on first open; background measurements run less often."))
                .font(.caption)
                .foregroundStyle(.secondary)
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(tr("Systemprozesse", "System processes")).font(.callout)
                    Text(helperState)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                helperButton
            }
        }
        .padding(14)
        .tileBackground()
    }

    private func settingRow(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .tint(accent)
        .controlSize(.mini)
    }

    private var helperState: String {
        switch model.helper {
        case .missing: return tr("Nicht gemessen", "Not measured")
        case .outdated: return tr("Helfer veraltet", "Helper outdated")
        case .installed: return tr("Gemessen über einen Helfer", "Measured via a helper")
        }
    }

    // MARK: Fuß – leise Textknöpfe

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let message = model.helperMessage {
                ProblemText(message)
            } else if model.helper == .outdated {
                ProblemText(tr("Der installierte Helfer ist veraltet. Systemprozesse fehlen in der Liste.",
                                "The installed helper is outdated. System processes are missing from the list."))
            }
            HStack(spacing: 14) {
                // Fehlen Systemprozesse, ist das Ergänzen der nächste sinnvolle Schritt und steht
                // hier; ist der Helfer installiert, liegt das Entfernen in den Einstellungen.
                if model.helper != .installed && !showSettings {
                    helperButton
                }
                Spacer()
                Button {
                    withAnimation(motion(reduceMotion)) { showSettings.toggle() }
                } label: {
                    Image(systemName: showSettings ? "gearshape.fill" : "gearshape")
                }
                .help(tr("Einstellungen", "Settings"))
                .accessibilityLabel(tr("Einstellungen", "Settings"))
                .accessibilityValue(showSettings ? tr("Eingeblendet", "Shown") : tr("Ausgeblendet", "Hidden"))
                Button(tr("Beenden", "Quit")) { NSApplication.shared.terminate(nil) }
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .font(.callout)
        }
    }

    private var helperButton: some View {
        let title: String
        let help: String
        switch model.helper {
        case .missing:
            title = tr("Systemprozesse anzeigen …", "Show System Processes…")
            help = tr("Installiert einen kleinen Helfer mit Root-Rechten. Fragt nach dem Admin-Passwort.",
                      "Installs a small helper with root privileges. Asks for an administrator password.")
        case .outdated:
            title = tr("Helfer erneuern …", "Update Helper…")
            help = tr("Ersetzt den veralteten Helfer. Fragt nach dem Admin-Passwort.",
                      "Replaces the outdated helper. Asks for an administrator password.")
        case .installed:
            title = tr("Entfernen …", "Remove…")
            help = tr("Entfernt den Helfer. Danach misst Tacho nur noch Apps.",
                      "Removes the helper. Tacho then measures apps only.")
        }
        return Button(model.helperBusy ? tr("Warte auf Admin-Passwort …", "Waiting for administrator password…") : title) {
            if model.helper == .installed { model.removeHelper() } else { model.installHelper() }
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .disabled(model.helperBusy)
        .help(help)
    }
}

/// Anteilsleiste: blasse Spur = das Ganze, Abschnitte in abgestuften Deckkräften derselben Farbe.
private struct ShareBar: View {
    let segments: [Segment]
    let whole: Double
    var tint: Color = .primary

    static func opacity(_ index: Int) -> Double { [0.6, 0.32, 0.18][min(index, 2)] }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.07))
                HStack(spacing: 1) {
                    ForEach(Array(segments.enumerated()), id: \.element.id) { index, segment in
                        Rectangle()
                            .fill(tint.opacity(Self.opacity(index)))
                            .frame(width: whole > 0 ? max(0, width * min(segment.value / whole, 1)) : 0)
                    }
                }
                .clipShape(Capsule())
            }
        }
    }
}

/// Eine Listenzeile: Symbol, Name, Wert der gewählten Kennzahl; darunter der Anteil am Ganzen.
private struct MeterRow<Leading: View, Accessory: View>: View {
    let name: String
    let value: String
    /// Anteil am Ganzen, 0…1.
    let share: Double
    var muted = false
    let details: String
    @ViewBuilder let leading: Leading
    @ViewBuilder let accessory: Accessory

    var body: some View {
        HStack(spacing: 10) {
            leading.frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(muted ? .secondary : .primary)
                    accessory
                    Spacer(minLength: 8)
                    Text(value)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                // Skaliert statt neu vermessen: Eine neue Messung ändert nur die Zeichnung,
                // nicht das Layout der Zeile.
                Capsule()
                    .fill(.primary.opacity(0.06))
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(.primary.opacity(muted ? 0.22 : 0.4))
                            .scaleEffect(x: max(0.006, min(share, 1)), anchor: .leading)
                    }
                    .frame(height: 3)
            }
        }
        .font(.callout)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        // Details auf Nachfrage: alle drei Kennzahlen und die Zahl der Prozesse.
        .help(details)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(name)
        .accessibilityValue(value)
    }
}

private struct RowHighlight: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        content.background(
            RoundedRectangle(cornerRadius: 8).fill(.primary.opacity(active ? 0.07 : 0))
        )
    }
}

/// Schalterzeile im Raster der App-Liste: Symbol, Titel mit Zustand darunter, Systemschalter.
/// Eingeschaltet tragen Symbol und Schalter die Akzentfarbe, ausgeschaltet ist das Symbol grau.
private struct SwitchRow<Detail: View>: View {
    let symbol: String
    let title: String
    @Binding var isOn: Bool
    @ViewBuilder let detail: Detail

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 14))
                .foregroundStyle(isOn ? AnyShapeStyle(accent) : AnyShapeStyle(.secondary))
                .frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout)
                detail
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn)
                .toggleStyle(.switch)
                .tint(accent)
                .controlSize(.mini)
                .labelsHidden()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(minHeight: 40)
    }
}

/// Eine App: Klick holt sie nach vorn; beim Überfahren wird ihr Symbol zum Beenden-Knopf.
private struct AppRow: View {
    let app: AppPower
    let metric: Metric
    let whole: Double
    /// Dienst innerhalb der aufgeklappten Gruppe.
    var nested = false
    @State private var hovering = false

    /// Beenden gibt es nur für Apps, nicht für Systemdienste wie loginwindow oder Dock.
    private var offersQuit: Bool { app.app?.offersQuit == true }
    private var quittable: Bool { hovering && offersQuit }

    private var meter: some View {
        MeterRow(name: app.name, value: formatted(app, metric),
                 share: whole > 0 ? metric.value(of: app) / whole : 0,
                 muted: nested, details: details(app)) {
            if let icon = app.icon {
                Image(nsImage: icon).resizable().opacity(quittable ? 0 : 1)
            } else {
                Image(systemName: nested ? "circle.fill" : "gearshape.fill")
                    .resizable()
                    .padding(nested ? 8 : 3)
                    .foregroundStyle(.tertiary)
                    .opacity(quittable ? 0 : 1)
            }
        } accessory: {
            EmptyView()
        }
    }

    var body: some View {
        if let running = app.app {
            appRow(running)
        } else {
            // Dienste lassen sich weder nach vorn holen noch beenden: kein Knopf.
            meter.accessibilityElement(children: .combine)
        }
    }

    private func appRow(_ running: NSRunningApplication) -> some View {
        Button {
            running.activate()
        } label: {
            meter
        }
        .buttonStyle(.plain)
        .accessibilityHint(tr("Nach vorn holen", "Brings the app to the front"))
        // Der Beenden-Knopf erscheint nur beim Überfahren; Tastatur und VoiceOver
        // erreichen dieselbe Aktion hierüber und über das Kontextmenü.
        .accessibilityActions {
            if offersQuit { Button(tr("\(app.name) beenden", "Quit \(app.name)")) { running.terminate() } }
        }
        .overlay(alignment: .leading) {
            if quittable {
                Button {
                    running.terminate()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .resizable()
                        .foregroundStyle(.secondary)
                        .frame(width: 16, height: 16)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.leading, 8)
                .help(tr("\(app.name) beenden", "Quit \(app.name)"))
                .accessibilityLabel(tr("\(app.name) beenden", "Quit \(app.name)"))
            }
        }
        .modifier(RowHighlight(active: hovering))
        .onHover { hovering = $0 }
        .contextMenu {
            Button(tr("Nach vorn holen", "Bring to Front")) { running.activate() }
            if offersQuit {
                Divider()
                Button(tr("Beenden", "Quit")) { running.terminate() }
                Button(tr("Sofort beenden", "Force Quit"), role: .destructive) { running.forceTerminate() }
            }
        }
    }
}

/// Alle Hintergrunddienste als eine Zeile; Klick klappt die stärksten auf.
private struct ServicesRow: View {
    let total: AppPower
    let metric: Metric
    let whole: Double
    @Binding var expanded: Bool
    let animation: Animation?
    @State private var hovering = false

    var body: some View {
        Button {
            withAnimation(animation) { expanded.toggle() }
        } label: {
            MeterRow(name: tr("Hintergrunddienste", "Background Services"), value: formatted(total, metric),
                     share: whole > 0 ? metric.value(of: total) / whole : 0,
                     details: details(total)) {
                Image(systemName: "gearshape.2")
                    .resizable()
                    .scaledToFit()
                    .padding(2)
                    .foregroundStyle(.secondary)
            } accessory: {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(expanded ? 90 : 0))
            }
        }
        .buttonStyle(.plain)
        .modifier(RowHighlight(active: hovering))
        .onHover { hovering = $0 }
        .accessibilityHint(expanded ? tr("Zuklappen", "Collapses the list") : tr("Aufklappen", "Expands the list"))
    }
}
