import ServiceManagement
import SwiftUI

@main
enum Main {
    static func main() {
        let arguments = CommandLine.arguments

        // Diagnose ohne UI: Tacho --dump
        if arguments.contains("--dump") {
            let sampler = EnergySampler()
            sampler.helperPath = HelperIntegrity.isInstalled() ? HelperIntegrity.helperPath : nil
            // Ohne Netzwerk: Die Diagnose gibt es nicht aus und soll kein nettop starten.
            _ = sampler.sample(network: false)
            Thread.sleep(forTimeInterval: 2)
            let result = sampler.sample(network: false)
            if let system = PowerStatus.read().systemWatts {
                print(String(format: tr("System gesamt: %.1f W", "System total: %.1f W"), system))
            }
            for app in (result?.apps ?? []).sorted(by: { $0.watts > $1.watts }) {
                print(String(format: "%7.2f W  %5.1f %%  %7.1f MB  %@", app.watts, app.cpu * 100,
                             Double(app.memory) / 1_048_576, app.name))
            }
            if let all = result?.servicesTotal {
                print(String(format: tr("%7.2f W  %5.1f %%  %7.1f MB  Hintergrunddienste (%d Prozesse)",
                                        "%7.2f W  %5.1f %%  %7.1f MB  Background Services (%d processes)"),
                             all.watts, all.cpu * 100, Double(all.memory) / 1_048_576, all.processes))
            }
            for service in result?.services ?? [] {
                print(String(format: "  %7.2f W  %@", service.watts, service.name))
            }
            return
        }

        LegacySettings.migrate()
        TachoApp.main()
    }
}

struct TachoApp: App {
    @StateObject private var model = PowerModel()
    @StateObject private var sleep = SleepController()
    @StateObject private var history = HistoryStore()

    var body: some Scene {
        MenuBarExtra {
            ContentView(model: model, sleep: sleep, history: history)
        } label: {
            Image(nsImage: MenuBarIcon.image(awake: !sleep.idleSleepAllowed || !sleep.lidSleepEnabled,
                                             text: model.menuBarText, metric: model.menuBarMetric))
        }
        .menuBarExtraStyle(.window)
    }
}

/// Eintrag in der Menüleiste: ein Tacho, weil die App zeigt, wie stark der Mac gerade arbeitet;
/// daneben auf Wunsch der Wert. Ist „Wach halten“ oder „Zugeklappt weiterlaufen“ an, sitzt oben
/// rechts ein freigestellter Punkt.
///
/// Symbol und Text werden in ein Bild fester Breite gezeichnet. Ein eigener Text in der
/// Menüleiste wäre so breit wie sein Wert („9 W“ schmaler als „12 W“); dann rückten die
/// Symbole daneben und das Fenster bei jeder Änderung ein Stück.
@MainActor
enum MenuBarIcon {
    private static var symbolCache: [Bool: NSImage] = [:]
    private static var last: (key: String, image: NSImage)?

    private static var font: NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
    }

    /// Breitester Wert je Kennzahl; bestimmt die feste Breite.
    private static func widest(_ metric: Metric) -> [String] {
        switch metric {
        case .power: ["888 W"]
        case .cpu: ["100" + percentSign]
        case .memory: [ProcessInfo.processInfo.physicalMemory >= 100 << 30 ? "888,8 GB" : "88,8 GB"]
        case .network: ["888 KB/s", "8,8 MB/s", "88 MB/s", "888 MB/s"]
        }
    }

    static func image(awake: Bool, text: String?, metric: Metric?) -> NSImage {
        let key = "\(awake)|\(text ?? "")|\(metric?.rawValue ?? "")"
        if let last, last.key == key { return last.image }
        let symbol = self.symbol(awake: awake)
        guard let text, let metric else {
            last = (key, symbol)
            return symbol
        }
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        let width = widest(metric).map { NSAttributedString(string: $0, attributes: attributes).size().width }
            .max() ?? 0
        // Unveränderlich, also von jedem Thread aus lesbar (siehe drawn(size:_:)).
        nonisolated(unsafe) let value = NSAttributedString(string: text, attributes: attributes)
        let gap: CGFloat = 4
        let size = NSSize(width: (symbol.size.width + gap + width).rounded(.up),
                          height: max(symbol.size.height, value.size().height).rounded(.up))
        let image = drawn(size: size) { _ in
            symbol.draw(in: NSRect(x: 0, y: (size.height - symbol.size.height) / 2,
                                   width: symbol.size.width, height: symbol.size.height))
            // Linksbündig am Symbol; der Rest der festen Breite bleibt frei.
            value.draw(at: NSPoint(x: symbol.size.width + gap, y: (size.height - value.size().height) / 2))
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = (awake ? tr("Tacho, Mac wird wach gehalten, ", "Tacho, keeping Mac awake, ")
                                                 : "Tacho, ") + text
        last = (key, image)
        return image
    }

    /// Bild mit Zeichen-Handler, der auf jedem Thread laufen darf. Ein Closure, das in diesem
    /// @MainActor-Typ entsteht, wäre in Swift 6 an den Main-Thread gebunden, und Swift prüft das
    /// beim Aufruf. AppKit zeichnet das Menüleistenbild aber nicht immer auf dem Main-Thread; dann
    /// bräche die App beim Start ab (_dispatch_assert_queue_fail) und bliebe unsichtbar.
    /// @Sendable macht den Handler nonisolated, die Prüfung entfällt.
    nonisolated private static func drawn(size: NSSize,
                                          _ handler: @escaping @Sendable (NSRect) -> Bool) -> NSImage {
        NSImage(size: size, flipped: false, drawingHandler: handler)
    }

    /// SF Symbols für den Tacho, das erste vorhandene gilt. „gauge.with.dots.needle.33percent“
    /// gibt es erst ab macOS 14 (SF Symbols 5); unter macOS 13 fehlt es. „gauge.medium“
    /// (SF Symbols 4, macOS 13) und „speedometer“ (SF Symbols 1) sind die Rückfälle.
    private static let gaugeSymbolNames = ["gauge.with.dots.needle.33percent", "gauge.medium", "speedometer"]

    /// Der Tacho allein, in beiden Zuständen gleich groß.
    private static func symbol(awake: Bool) -> NSImage {
        if let cached = symbolCache[awake] { return cached }
        let configuration = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular, scale: .large)
        // Nie ein leeres Bild: Ohne Symbol und ohne Wert (auf Intel-Macs gibt es keine
        // Leistungstelemetrie, also keinen Wert bei „Leistung“) wäre der Eintrag in der
        // Menüleiste null Punkt breit. Die App liefe dann unsichtbar und wirkte, als starte sie nicht.
        let gauge = gaugeSymbolNames.lazy
            .compactMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration) }
            .first ?? drawnGauge()
        let size = NSSize(width: gauge.size.width + 3, height: gauge.size.height)
        let image = drawn(size: size) { _ in
            gauge.draw(in: NSRect(origin: .zero, size: gauge.size))
            if awake {
                let dot = NSRect(x: size.width - 6.5, y: size.height - 6.5, width: 6, height: 6)
                NSGraphicsContext.current?.compositingOperation = .clear
                NSBezierPath(ovalIn: dot.insetBy(dx: -1.5, dy: -1.5)).fill()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
                NSColor.black.setFill()
                NSBezierPath(ovalIn: dot).fill()
            }
            return true
        }
        // Vorlage: macOS färbt das Symbol passend zur Menüleiste (hell, dunkel, hervorgehoben).
        image.isTemplate = true
        image.accessibilityDescription = awake ? tr("Tacho, Mac wird wach gehalten", "Tacho, keeping Mac awake") : "Tacho"
        symbolCache[awake] = image
        return image
    }

    /// Letzter Rückfall, falls keines der SF Symbols vorhanden ist: ein gezeichneter Tacho
    /// (Bogen mit Nadel) in Menüleistengröße.
    private static func drawnGauge() -> NSImage {
        let size = NSSize(width: 19, height: 16)
        return drawn(size: size) { _ in
            NSColor.black.set()
            let center = NSPoint(x: size.width / 2, y: 4.5)
            let arc = NSBezierPath()
            arc.appendArc(withCenter: center, radius: 8, startAngle: -20, endAngle: 200)
            arc.lineWidth = 1.6
            arc.lineCapStyle = .round
            arc.stroke()
            let needle = NSBezierPath()
            needle.move(to: center)
            needle.line(to: NSPoint(x: center.x - 3.5, y: center.y + 5.5))
            needle.lineWidth = 1.6
            needle.lineCapStyle = .round
            needle.stroke()
            NSBezierPath(ovalIn: NSRect(x: center.x - 1.6, y: center.y - 1.6, width: 3.2, height: 3.2)).fill()
            return true
        }
    }
}

/// Übernimmt einmalig die Einstellungen aus der Zeit, als die App „Stromblick“ hieß
/// (Kennzahl, Menüleisten-Anzeige, Dauer von „Wach halten“).
enum LegacySettings {
    static func migrate() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "migratedFromStromblick"),
              let legacy = UserDefaults(suiteName: "local.stromblick") else { return }
        for key in ["metric", "menuBarMetric", "menuBarWatts", "awakeHours"]
        where defaults.object(forKey: key) == nil {
            if let value = legacy.object(forKey: key) { defaults.set(value, forKey: key) }
        }
        defaults.set(true, forKey: "migratedFromStromblick")
    }
}

/// Zustand des Root-Helfers für Systemprozesse.
enum HelperState {
    case missing
    /// Datei vorhanden, besteht aber die Prüfung nicht (alte Version oder falsche Rechte).
    case outdated
    case installed
}

/// Misst die Apps nur, solange das Fenster offen ist. Im Hintergrund läuft höchstens
/// eine Abfrage der Gesamtleistung alle 30 Sekunden (für die Menüleiste, abschaltbar).
///
/// ObservableObject statt @Observable (macOS 14+): damit die App auch auf macOS 13 läuft.
/// Nur die von Ansichten gelesenen Werte sind @Published; die Menüleiste wird so nicht bei
/// jeder Messung der App-Liste neu ausgewertet.
@MainActor
final class PowerModel: ObservableObject {
    /// Apps und Dienste, sortiert nach der gewählten Kennzahl.
    @Published private(set) var apps: [AppPower] = []
    @Published private(set) var services: [AppPower] = []
    @Published private(set) var servicesTotal: AppPower?
    /// Leistung aller gemessenen Prozesse zusammen.
    @Published private(set) var appsWatts: Double = 0

    /// Gewählte Kennzahl; wird gemerkt und ordnet die Liste sofort neu (ohne Verzögerung).
    @Published var metric: Metric {
        didSet {
            UserDefaults.standard.set(metric.rawValue, forKey: "metric")
            apps = apps.sorted { metric.value(of: $0) > metric.value(of: $1) }
            services = services.sorted { metric.value(of: $0) > metric.value(of: $1) }
        }
    }
    @Published private(set) var power = PowerStatus()
    /// Prozessor und Speicher des ganzen Systems; nur bei offenem Fenster gemessen.
    @Published private(set) var load = SystemLoad()
    /// Text neben dem Blitz; wird nur gesetzt, wenn er sich ändert.
    @Published private(set) var menuBarText: String?

    private let sampler = EnergySampler()
    private let loadSampler = SystemLoadSampler()
    /// Mittelt die Systemleistung über die Zeit zwischen zwei Aktualisierungen der Telemetrie.
    private var meter = PowerMeter()
    private var timer: Timer?
    private var backgroundTimer: Timer?
    /// Eigene Messung für die Menüleiste bei geschlossenem Fenster (CPU und Netzwerk sind
    /// Raten zwischen zwei Messungen und dürfen sich den Zähler nicht mit dem Fenster teilen).
    private let menuBarSampler = SystemLoadSampler()
    /// Systemwerte für die Menüleiste: bei offenem Fenster die des Fensters, sonst die eigenen.
    private var menuBarLoad = SystemLoad()

    /// „Weniger Systemverbrauch“ (Einstellungen): Verlauf erst ab erstem Öffnen des Fensters,
    /// Hintergrund-Messungen (Menüleiste, nettop) in größeren Abständen.
    @Published var lowImpact: Bool {
        didSet {
            UserDefaults.standard.set(lowImpact, forKey: "lowImpact")
            updateBackgroundTimer()
            if timer == nil { NetworkMonitor.shared.setInterval(lowImpact ? 60 : 30) }
        }
    }

    init() {
        metric = UserDefaults.standard.string(forKey: "metric").flatMap(Metric.init) ?? .power
        lowImpact = UserDefaults.standard.bool(forKey: "lowImpact")
        // Früher ein Schalter „Watt in der Menüleiste“; „aus“ bleibt beim Umstieg „Nichts“.
        if let stored = UserDefaults.standard.string(forKey: "menuBarMetric") {
            menuBarMetric = Metric(rawValue: stored)
        } else {
            // Ohne Leistungstelemetrie (Intel-Macs, Macs ohne Akku) bliebe „Leistung“ ohne Wert;
            // dann zeigt die Menüleiste beim ersten Start die CPU.
            let hasPower = PowerStatus.read(includeBattery: false).systemWatts != nil
            menuBarMetric = UserDefaults.standard.object(forKey: "menuBarWatts") as? Bool == false ? nil
                : hasPower ? .power : .cpu
        }
        updateBackgroundTimer()
        // nettop läuft als eigener Prozess mit; beim Beenden von Tacho mit beenden.
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                               object: nil, queue: .main) { _ in
            NetworkMonitor.shared.stop()
        }
    }

    // MARK: Messung bei offenem Fenster

    /// Detailebene offen: Die Rangliste ist dann nicht zu sehen, die Messung je App ruht
    /// (die Verlaufsmessung läuft dort ohnehin alle 5 Sekunden).
    var detailOpen = false {
        didSet {
            guard detailOpen != oldValue, !detailOpen, timer != nil else { return }
            // Zurück in der Übersicht: neu aufsetzen, sonst mittelte der erste Wert über die ganze Pause.
            resetSampler()
            tick()
            tickSoon()
        }
    }
    /// Eine Messung ist unterwegs; die nächste wartet, statt sich dahinter zu stauen.
    private var sampling = false
    /// Zählt bei jedem Neuaufsetzen hoch; Ergebnisse älterer Messungen werden verworfen.
    private var generation = 0

    private func resetSampler() {
        sampler.reset()
        sampling = false
        generation += 1
    }

    /// Raten brauchen zwei Messungen: die zweite gleich nachschieben, nicht erst nach 2 s.
    private func tickSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.timer != nil else { return }
                self.tick()
            }
        }
    }

    func start() {
        stop()
        refreshHelper()
        refreshLaunchAtLogin()
        resetSampler()
        loadSampler.reset()
        // Bei offenem Fenster liefert nettop alle 2 Sekunden eine Tabelle, sonst alle 30.
        NetworkMonitor.shared.setInterval(2)
        // Sofort messen (Ausgangsstand), kurz darauf noch einmal: Raten brauchen zwei Messungen.
        tick()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        tickSoon()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        // Eine Messung, die noch unterwegs ist, gehört zum geschlossenen Fenster: verwerfen.
        sampling = false
        generation += 1
        // Das Fenster öffnet immer in der Übersicht.
        detailOpen = false
        NetworkMonitor.shared.setInterval(lowImpact ? 60 : 30)
        // Letzten Fensterwert stehen lassen, bis die Hintergrundmessung den nächsten hat;
        // aber nur, wenn das Fenster schon gemessen hat.
        if load.memoryTotal > 0 { menuBarLoad = load }
    }

    private func tick() {
        var status = PowerStatus.read()
        meter.apply(&status)
        setPower(status)
        let newLoad = loadSampler.sample()
        if newLoad != load { load = newLoad }
        updateMenuBarText()
        // Ohne Animation: Messwerte, die alle 2 Sekunden kommen, wechseln sofort.
        // Eine Animation hier kostete gemessen das Vier- bis Zehnfache an CPU.
        // In der Detailebene braucht nur ein Mac ohne Leistungstelemetrie die Summe der Apps
        // (große Zahl bei „Leistung“); sonst ruht die Messung je App dort.
        if detailOpen, metric != .power || power.systemWatts != nil { return }
        guard !sampling else { return }
        sampling = true
        let generation = generation
        // Der Helfer ist ein eigener Prozess: im Hintergrund abwarten, hier nur auswerten.
        EnergySampler.collectInBackground(helperPath: sampler.helperPath) { [weak self] raw in
            guard let self, generation == self.generation else { return }
            self.sampling = false
            guard let result = self.sampler.process(raw) else { return }
            let metric = self.metric
            self.apps = self.stabilized(result.apps)
            self.services = result.services.sorted { metric.value(of: $0) > metric.value(of: $1) }
            self.servicesTotal = result.servicesTotal
            self.appsWatts = result.total
        }
    }

    /// Behält die bisherige Reihenfolge bei und lässt Zeilen erst tauschen, wenn die untere
    /// die obere deutlich übertrifft. Sonst wechseln fast gleich starke Apps ständig die Plätze.
    private func stabilized(_ new: [AppPower]) -> [AppPower] {
        var rank: [pid_t: Int] = [:]
        for (index, app) in apps.enumerated() { rank[app.id] = index }
        let value = metric.value
        var list = new.sorted {
            (rank[$0.id] ?? Int.max, -value($0)) < (rank[$1.id] ?? Int.max, -value($1))
        }
        var swapped = true
        while swapped {
            swapped = false
            for i in list.indices.dropFirst()
            where value(list[i]) > value(list[i - 1]) * 1.25 + metric.threshold {
                list.swapAt(i, i - 1)
                swapped = true
            }
        }
        return list
    }

    private func setPower(_ status: PowerStatus) {
        power = status
        updateMenuBarText()
    }

    // MARK: Watt-Anzeige in der Menüleiste

    /// Welche Kennzahl neben dem Blitz steht; nil = nur das Symbol.
    @Published var menuBarMetric: Metric? {
        didSet {
            UserDefaults.standard.set(menuBarMetric?.rawValue ?? "none", forKey: "menuBarMetric")
            updateBackgroundTimer()
            updateMenuBarText()
        }
    }

    /// Kurzer Text für die Menüleiste: „12 W“, „34 %“, „23,5 GB“, „1,2 MB/s“.
    private func updateMenuBarText() {
        // Bei offenem Fenster dessen Werte; fehlt dort einer (gleich nach dem Öffnen brauchen
        // Raten zwei Messungen), gilt der letzte Wert der Hintergrundmessung.
        let live = timer != nil ? self.load : menuBarLoad
        let cpu = live.cpu ?? menuBarLoad.cpu
        let network = live.network ?? menuBarLoad.network
        let memory = live.memoryTotal > 0 ? live : menuBarLoad
        let text: String? = switch menuBarMetric {
        case nil: nil
        case .power: power.systemWatts.map { "\(Int($0.rounded())) W" }
        case .cpu: cpu.map { "\(Int(($0 * 100).rounded()))\(percentSign)" }
        case .memory: memory.memoryTotal > 0
            ? (Double(memory.memoryUsed) / 1_073_741_824).formatted(.number.precision(.fractionLength(1))) + " GB"
            : nil
        case .network: network.map { networkRateText($0).replacingOccurrences(of: "\u{00A0}", with: " ") }
        }
        // Kein Wert: den alten stehen lassen, statt den Eintrag kurz schmaler werden zu lassen.
        if menuBarMetric != nil, text == nil { return }
        if text != menuBarText { menuBarText = text }
    }

    /// Misst bei geschlossenem Fenster nur, was die Menüleiste zeigt. Raten (CPU, Netzwerk)
    /// alle 10 s, damit sie zeitnah sind; Leistung und Speicher alle 30 s.
    private func updateBackgroundTimer() {
        backgroundTimer?.invalidate()
        backgroundTimer = nil
        guard let metric = menuBarMetric else { return }
        menuBarSampler.reset()
        backgroundSample(metric)
        if metric == .cpu || metric == .network {
            // Raten brauchen zwei Messungen: die zweite gleich nachschieben, nicht erst nach 10 s.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.timer == nil, self.menuBarMetric == metric else { return }
                    self.backgroundSample(metric)
                }
            }
        }
        let interval: TimeInterval = metric == .cpu || metric == .network ? (lowImpact ? 30 : 10) : (lowImpact ? 60 : 30)
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                // Bei offenem Fenster aktualisiert tick() ohnehin alle 2 Sekunden.
                guard let self, self.timer == nil, let metric = self.menuBarMetric else { return }
                self.backgroundSample(metric)
            }
        }
        timer.tolerance = interval / 3
        RunLoop.main.add(timer, forMode: .common)
        backgroundTimer = timer
    }

    private func backgroundSample(_ metric: Metric) {
        if metric == .power {
            var status = PowerStatus.read(includeBattery: false)
            meter.apply(&status)
            power.systemWatts = status.systemWatts
            power.averaged = status.averaged
        } else {
            menuBarLoad = menuBarSampler.sample()
        }
        updateMenuBarText()
    }

    // MARK: Start bei der Anmeldung

    @Published private(set) var launchAtLogin = false
    /// macOS verlangt eine Freigabe in den Systemeinstellungen (Anmeldeobjekte).
    @Published private(set) var launchAtLoginNeedsApproval = false
    @Published private(set) var launchAtLoginFailed = false

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLoginFailed = false
        } catch {
            launchAtLoginFailed = true
        }
        refreshLaunchAtLogin()
    }

    private func refreshLaunchAtLogin() {
        let status = SMAppService.mainApp.status
        launchAtLogin = status == .enabled || status == .requiresApproval
        launchAtLoginNeedsApproval = status == .requiresApproval
    }

    // MARK: Root-Helfer für Systemprozesse

    @Published private(set) var helper = HelperState.missing
    @Published private(set) var helperBusy = false
    /// Fehlermeldung zum Helfer; bleibt bis zum nächsten Versuch stehen.
    @Published private(set) var helperMessage: String?

    /// Der Helfer zählt nur, wenn die Prüfung in HelperIntegrity besteht:
    /// Root-Besitz, setuid, keine Rechte außerhalb der Admin-Gruppe, bytegleich.
    func refreshHelper() {
        if HelperIntegrity.isInstalled() {
            helper = .installed
        } else {
            helper = HelperIntegrity.isPresent() ? .outdated : .missing
        }
        sampler.helperPath = helper == .installed ? HelperIntegrity.helperPath : nil
    }

    /// Installiert den Helfer neu; ersetzt dabei auch einen veralteten.
    func installHelper() {
        guard !helperBusy else { return }
        guard let source = Bundle.main.path(forResource: "tacho-helper", ofType: nil),
              HelperIntegrity.sha256(of: source) == HelperHash.sha256
        else {
            helperMessage = tr("Der mitgelieferte Helfer fehlt oder ist verändert. "
                + "Tacho neu installieren.",
                "The bundled helper is missing or has been modified. Reinstall Tacho.")
            return
        }
        helperBusy = true
        helperMessage = nil
        let escaped = appleScriptEscaped(source)
        // Im selben Schritt den Helfer unter dem früheren Namen entfernen (nur eine Passwortabfrage).
        let script = "do shell script \"/bin/mkdir -p /Library/PrivilegedHelperTools && "
            + "/bin/rm -f \(HelperIntegrity.legacyHelperPath) && "
            + "/usr/bin/install -o root -g admin -m 4750 \" & quoted form of \"\(escaped)\" & "
            + "\" \(HelperIntegrity.helperPath)\" "
            + "with prompt \"" + appleScriptEscaped(tr("Tacho möchte einen Helfer installieren, um auch Systemprozesse zu messen.",
                                    "Tacho wants to install a helper to measure system processes too.")) + "\" "
            + "with administrator privileges"
        SleepController.run("/usr/bin/osascript", ["-e", script]) { [weak self] result in
            guard let self else { return }
            self.helperBusy = false
            self.refreshHelper()
            if !result.cancelled && self.helper != .installed {
                self.helperMessage = tr("Installation fehlgeschlagen. Erneut versuchen.", "Installation failed. Try again.")
            }
            if self.timer != nil { self.start() }
        }
    }

    /// Entfernt die Root-Binary; danach misst Tacho wieder nur eigene Prozesse.
    func removeHelper() {
        guard helper != .missing, !helperBusy else { return }
        helperBusy = true
        helperMessage = nil
        let script = "do shell script \"/bin/rm -f \(HelperIntegrity.helperPath) \(HelperIntegrity.legacyHelperPath)\" "
            + "with prompt \"" + appleScriptEscaped(tr("Tacho möchte den Helfer für Systemprozesse entfernen.",
                                    "Tacho wants to remove the helper for system processes.")) + "\" "
            + "with administrator privileges"
        SleepController.run("/usr/bin/osascript", ["-e", script]) { [weak self] result in
            guard let self else { return }
            self.helperBusy = false
            self.refreshHelper()
            if !result.cancelled && self.helper != .missing {
                self.helperMessage = tr("Entfernen fehlgeschlagen. Erneut versuchen.", "Removal failed. Try again.")
            }
        }
    }
}
