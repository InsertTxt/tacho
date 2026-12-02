import AppKit
import Observation

/// Werte einer App in einem Messintervall (Mittelwerte über das Intervall).
struct AppSnapshot: Sendable {
    let name: String
    var watts: Double
    /// 1,0 = ein voll ausgelasteter Kern.
    var cpu: Double
    var memory: UInt64
    /// Byte pro Sekunde, nur Verkehr nach außen.
    var networkIn: Double = 0
    var networkOut: Double = 0
    var network: Double { networkIn + networkOut }
}

/// Ein Messpunkt des Verlaufs. Leistung und CPU sind Mittelwerte über `interval`
/// Sekunden vor `date`; Speicher ist der Stand zu `date`.
struct HistoryPoint: Identifiable {
    var date: Date
    var interval: TimeInterval
    var systemWatts: Double
    /// Leistung aus dem Netzteil (0 im Akkubetrieb). Differenz zu systemWatts:
    /// positiv = Akku lädt, negativ = Akku liefert.
    var powerIn: Double
    /// Anteil aller Kerne, 0…1.
    var cpu: Double
    var cores: Int
    var memoryUsed: UInt64
    var memoryTotal: UInt64
    var memoryWired: UInt64 = 0
    var memoryCompressed: UInt64 = 0
    var pressure: MemoryPressure
    var swapUsed: UInt64 = 0
    /// Kumulativ seit Systemstart; die Differenz zweier Punkte ist die Auslagerung dazwischen.
    var swappedOut: UInt64 = 0
    /// Netzwerk des ganzen Macs im Intervall, Byte pro Sekunde.
    var networkIn: Double = 0
    var networkOut: Double = 0
    /// Die stärksten Apps je Kennzahl; alles Weitere steckt in der Differenz zur Summe.
    var apps: [AppSnapshot]
    var services: AppSnapshot

    var id: Date { date }

    /// Summe der Kennzahl in Anzeigeeinheiten: W, % aller Kerne, GB, Byte pro Sekunde.
    func total(_ metric: Metric) -> Double {
        switch metric {
        case .power: systemWatts
        case .cpu: cpu * 100
        case .memory: Double(memoryUsed) / 1_073_741_824
        case .network: networkIn + networkOut
        }
    }

    /// Wert einer App in denselben Anzeigeeinheiten wie `total`.
    func value(_ app: AppSnapshot, _ metric: Metric) -> Double {
        switch metric {
        case .power: app.watts
        case .cpu: app.cpu / Double(max(cores, 1)) * 100
        case .memory: Double(app.memory) / 1_073_741_824
        case .network: app.network
        }
    }
}

/// Verlauf der letzten 24 Stunden, nur im Arbeitsspeicher.
///
/// Im Hintergrund ein Punkt pro Minute, bei offenem Verlaufsfenster alle 5 Sekunden.
/// Die Zähler des Kernels (Energie, CPU-Zeit) und der Leistungstelemetrie sind kumulativ:
/// Jeder Punkt trägt deshalb den Mittelwert seines Intervalls, auch bei seltener Messung.
/// Nicht erfasst wird nur, was ein Prozess verbraucht, der zwischen zwei Messungen startet
/// und wieder endet; diese Last steckt in der Summe des Macs, aber bei keiner App.
@MainActor @Observable
final class HistoryStore {
    static let retention: TimeInterval = 24 * 3600
    /// Bis zu diesem Alter bleiben dichte Punkte erhalten, danach eine Minute je Punkt.
    static let denseWindow: TimeInterval = 15 * 60

    private(set) var points: [HistoryPoint] = []
    /// Akkuzustand der letzten Messung (für Restlaufzeit und Akkuanteil).
    private(set) var battery: PowerStatus.Battery?

    /// Alle Prozesse der letzten Messung, für den Prozessbaum im Verlaufsfenster.
    private(set) var processes: [ProcessSample] = []
    /// App-Name je Besitzer-PID; Prozesse ohne Eintrag gehören zu Hintergrunddiensten.
    private(set) var appNames: [pid_t: String] = [:]
    /// Prozessgruppen, die seit einiger Zeit viel rechnen (Hinweis „Dauerläufer“).
    private(set) var runners: [RunnerGroup] = []
    @ObservationIgnored let directory = ProcessDirectory()
    /// Seit wann gemessen wird; Untergrenze für „nicht im Vordergrund seit …“.
    @ObservationIgnored let trackingStart = Date()
    /// Wann eine App zuletzt im Vordergrund war (nach Name).
    @ObservationIgnored private(set) var lastActive: [String: Date] = [:]
    @ObservationIgnored private(set) var frontmost: String?
    @ObservationIgnored private var activationObserver: NSObjectProtocol?
    @ObservationIgnored private var runnerTracker = RunnerTracker()
    /// Zuletzt beobachtete lange Pause ohne Eingabe (mindestens 10 Minuten).
    @ObservationIgnored private var longIdle: (seconds: TimeInterval, at: Date)?
    /// Betriebszeit ohne Ruhezustand bei der letzten Messung, in Nanosekunden.
    @ObservationIgnored private var lastUptime: UInt64 = 0

    /// Verlaufsfenster offen: dichter messen.
    var detailOpen = false {
        didSet {
            if detailOpen { everOpened = true }
            if detailOpen != oldValue { schedule() }
        }
    }
    /// Schon einmal geöffnet: Ab dann zeichnet der Verlauf auch im Hintergrund (ggf. seltener).
    private var everOpened = false

    @ObservationIgnored private let sampler = EnergySampler()
    @ObservationIgnored private let loadSampler = SystemLoadSampler()
    @ObservationIgnored private var meter = PowerMeter()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastDate: Date?
    /// Symbole je App-Name, für die Tabelle im Verlaufsfenster.
    @ObservationIgnored private(set) var icons: [String: NSImage] = [:]
    /// Weggeklickte Insights mit Zeitpunkt; erscheinen eine Stunde lang nicht erneut.
    private(set) var dismissed: [String: Date] = [:]

    func dismiss(_ id: String) { dismissed[id] = Date() }

    func isDismissed(_ id: String) -> Bool {
        dismissed[id].map { Date().timeIntervalSince($0) < 3600 } ?? false
    }

    /// Feste Farbe je App, damit eine App auf allen Seiten gleich aussieht.
    @ObservationIgnored private var colorSlots: [String: Int] = [:]

    init() {
        sampler.smoothing = false
        sampler.collectProcesses = true
        prime()
        schedule()
        observeAppList()
        let own = ProcessInfo.processInfo.processIdentifier
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != own {
            frontmost = front.localizedName
        }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            // Das eigene Menüleisten-Fenster zählt nicht: „Vordergrund“ bleibt die App,
            // in der gearbeitet wurde, auch während man in Tacho nachsieht.
            guard let app, app.processIdentifier != own else { return }
            let name = app.localizedName
            MainActor.assumeIsolated { self?.activated(name) }
        }
    }

    /// Namen der Apps, für die Tacho „Beenden“ anbieten darf. Die Abfrage aller laufenden Apps
    /// kostet gemessen rund 10 ms; sie läuft deshalb nur, wenn eine App gestartet oder beendet
    /// wurde, nicht bei jeder Auswertung der Hinweise.
    var quittableApps: Set<String> {
        if let cached = quittableCache { return cached }
        var names: Set<String> = []
        for app in NSWorkspace.shared.runningApplications where app.offersQuit {
            if let name = app.localizedName { names.insert(name) }
        }
        quittableCache = names
        return names
    }
    @ObservationIgnored private var quittableCache: Set<String>?
    @ObservationIgnored private var appListObservers: [NSObjectProtocol] = []

    private func observeAppList() {
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            appListObservers.append(NSWorkspace.shared.notificationCenter.addObserver(
                forName: name, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.quittableCache = nil }
            })
        }
    }

    /// Längste Zeit ohne Eingabe, die gerade noch andauert oder eben erst endete. Wer das
    /// Fenster öffnet, hat den Mac schon berührt; die Pause davor ist die, die zählt.
    func recentIdle(now: Date = Date()) -> TimeInterval {
        let current = idleSeconds()
        if let longIdle, now.timeIntervalSince(longIdle.at) < 900 { return max(current, longIdle.seconds) }
        return current
    }

    /// Die bisher vorderste App war bis jetzt aktiv; die neue ab jetzt.
    private func activated(_ name: String?) {
        let now = Date()
        // Selten genug für eine neue Abfrage; fängt Apps ab, die ihre Rolle zur Laufzeit ändern.
        quittableCache = nil
        if let frontmost { lastActive[frontmost] = now }
        if let name { lastActive[name] = now }
        frontmost = name
    }

    /// Sekunden, seit die App zuletzt im Vordergrund war; `known` = false, wenn sie es
    /// seit dem Start von Tacho nie war (dann ist der Wert eine Untergrenze).
    func inactivity(of name: String, now: Date = Date()) -> (seconds: TimeInterval, known: Bool) {
        if name == frontmost { return (0, true) }
        if let last = lastActive[name] { return (now.timeIntervalSince(last), true) }
        return (now.timeIntervalSince(trackingStart), false)
    }

    /// Eine Messung ist unterwegs; die nächste wartet, statt sich dahinter zu stauen.
    @ObservationIgnored private var sampling = false
    /// Zählt bei jedem Neuaufsetzen hoch; Ergebnisse älterer Messungen werden verworfen.
    @ObservationIgnored private var generation = 0

    /// Setzt die Zähler neu auf: Die nächste Messung liefert nur den Vergleichswert.
    private func prime() {
        sampler.reset()
        sampling = false
        generation += 1
        _ = loadSampler.sample()
        // Ausgangsstand der Leistungszähler: Der nächste Punkt mittelt ab hier.
        meter = PowerMeter()
        var status = PowerStatus.read(includeBattery: false)
        meter.apply(&status)
        lastDate = Date()
        lastUptime = DispatchTime.now().uptimeNanoseconds
        measure { _, _ in }
    }

    /// Sammelt die Zählerstände im Hintergrund ein (der Helfer ist ein eigener Prozess)
    /// und wertet sie auf dem Main-Actor aus.
    private func measure(_ completion: @escaping @MainActor @Sendable (HistoryStore, PowerSample?) -> Void) {
        guard !sampling else { return }
        sampling = true
        sampler.helperPath = HelperIntegrity.isInstalled() ? HelperIntegrity.helperPath : nil
        let generation = generation
        EnergySampler.collectInBackground(helperPath: sampler.helperPath) { [weak self] raw in
            guard let self, generation == self.generation else { return }
            self.sampling = false
            completion(self, self.sampler.process(raw))
        }
    }

    /// Nach Änderung von „Weniger Systemverbrauch“ (Einstellungen) neu planen.
    func reschedule() { schedule() }

    private func schedule() {
        timer?.invalidate()
        timer = nil
        let lowImpact = UserDefaults.standard.bool(forKey: "lowImpact")
        // „Weniger Systemverbrauch“ und das Fenster war noch nie offen: kein Hintergrund-Verlauf.
        if lowImpact && !detailOpen && !everOpened { return }
        let interval: TimeInterval = detailOpen ? 5 : (lowImpact ? 300 : 60)
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.record() }
        }
        // Großzügige Toleranz im Hintergrund: macOS darf Wecker bündeln.
        timer.tolerance = detailOpen ? 0.5 : 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        if detailOpen { record() }
    }

    func record() {
        let now = Date()
        let idle = idleSeconds()
        if idle >= 600 { longIdle = (idle, now) }
        // Nach dem Ruhezustand: Zähler neu aufsetzen, statt Stunden zu einem Punkt zu mitteln.
        if let lastDate, now.timeIntervalSince(lastDate) > 5 * 60 {
            prime()
            runnerTracker = RunnerTracker()
            runners = []
            return
        }
        measure { store, sample in store.append(sample) }
    }

    /// Hängt den Messpunkt an, sobald die Zählerstände da sind.
    private func append(_ sample: PowerSample?) {
        let now = Date()
        guard let sample, let lastDate else {
            self.lastDate = now
            return
        }
        let load = loadSampler.sample()
        // Dauer aus der Betriebszeit: Die Zähler des Kernels stehen im Ruhezustand still.
        // Mit der Wanduhr zählte ein kurzer Ruhezustand (unter 5 Minuten) als Zeit unter Last.
        let uptime = DispatchTime.now().uptimeNanoseconds
        let awake = lastUptime != 0 && uptime > lastUptime ? Double(uptime - lastUptime) / 1e9 : 0
        let interval = min(now.timeIntervalSince(lastDate), awake > 0 ? awake : .infinity)
        self.lastDate = now
        lastUptime = uptime
        guard interval > 0.5 else { return }

        for app in sample.apps where icons[app.name] == nil {
            if let icon = app.icon { icons[app.name] = smallAppIcon(icon) }
        }
        let services = sample.servicesTotal
        // Mittlere Leistung seit dem vorigen Punkt aus den Zählern der Telemetrie, kein Sekundenwert.
        var power = PowerStatus.read()
        meter.apply(&power)
        battery = power.battery
        let systemWatts = power.systemWatts ?? sample.total
        let point = HistoryPoint(
            date: now, interval: interval,
            systemWatts: systemWatts,
            powerIn: power.powerIn ?? systemWatts,
            cpu: load.cpu ?? 0, cores: load.cores,
            memoryUsed: load.memoryUsed, memoryTotal: load.memoryTotal,
            memoryWired: load.memoryWired, memoryCompressed: load.memoryCompressed,
            pressure: load.pressure, swapUsed: load.swapUsed, swappedOut: load.swappedOut,
            networkIn: load.networkIn ?? sample.apps.reduce(0) { $0 + $1.networkIn },
            networkOut: load.networkOut ?? sample.apps.reduce(0) { $0 + $1.networkOut },
            apps: Self.merged(sample.apps.map {
                AppSnapshot(name: $0.name, watts: $0.watts, cpu: $0.cpu, memory: $0.memory,
                            networkIn: $0.networkIn, networkOut: $0.networkOut)
            }),
            services: AppSnapshot(name: services.name, watts: services.watts,
                                  cpu: services.cpu, memory: services.memory,
                                  networkIn: services.networkIn, networkOut: services.networkOut))
        points.append(point)
        compact(now: now)

        processes = sample.processes
        appNames = sample.appNames
        directory.forget(sample.reusedPids)
        directory.prune(keeping: Set(sample.processes.map(\.pid)))
        runners = runnerTracker.update(sample.processes, appNames: sample.appNames,
                                       directory: directory, now: now, interval: interval)
    }

    /// Gleichnamige Apps (z. B. zwei Instanzen) zu einem Eintrag zusammenfassen.
    private static func merged(_ apps: [AppSnapshot]) -> [AppSnapshot] {
        var byName: [String: AppSnapshot] = [:]
        for app in apps {
            if var existing = byName[app.name] {
                existing.watts += app.watts
                existing.cpu += app.cpu
                existing.memory += app.memory
                existing.networkIn += app.networkIn
                existing.networkOut += app.networkOut
                byName[app.name] = existing
            } else {
                byName[app.name] = app
            }
        }
        return Array(byName.values)
    }

    /// Entfernt Punkte älter als 24 Stunden und fasst Punkte älter als 15 Minuten auf
    /// je eine Minute zusammen – nach Dauer gewichtet, damit keine Energie verloren geht.
    private func compact(now: Date) {
        points.removeAll { now.timeIntervalSince($0.date) > Self.retention }
        let denseStart = now.addingTimeInterval(-Self.denseWindow)
        var result: [HistoryPoint] = []
        result.reserveCapacity(points.count)
        for point in points {
            if point.date < denseStart, let previous = result.last,
               previous.date < denseStart, previous.interval + point.interval <= 65 {
                result[result.count - 1] = Self.combine(previous, point)
            } else {
                result.append(point)
            }
        }
        points = result
    }

    /// Fasst Punkte zu Körben fester Dauer zusammen (nach Dauer gewichtet, wie `compact`),
    /// für Diagramme, die weniger Bildpunkte breit sind, als der Zeitraum Punkte hat.
    /// Die Körbe liegen an festen Uhrzeiten: Ein neuer Messpunkt verschiebt die älteren nicht.
    static func thinned(_ points: [HistoryPoint], bucket: TimeInterval) -> [HistoryPoint] {
        guard bucket > 0 else { return points }
        var result: [HistoryPoint] = []
        result.reserveCapacity(points.count)
        var current = Int.min
        for point in points {
            let index = Int((point.date.timeIntervalSinceReferenceDate / bucket).rounded(.down))
            if index == current, let previous = result.last {
                result[result.count - 1] = combine(previous, point)
            } else {
                result.append(point)
                current = index
            }
        }
        return result
    }

    private static func combine(_ a: HistoryPoint, _ b: HistoryPoint) -> HistoryPoint {
        let total = a.interval + b.interval
        func mix(_ x: Double, _ y: Double) -> Double { (x * a.interval + y * b.interval) / total }
        var apps: [String: AppSnapshot] = [:]
        for app in a.apps {
            apps[app.name] = AppSnapshot(name: app.name, watts: app.watts * a.interval / total,
                                         cpu: app.cpu * a.interval / total, memory: app.memory,
                                         networkIn: app.networkIn * a.interval / total,
                                         networkOut: app.networkOut * a.interval / total)
        }
        for app in b.apps {
            var entry = apps[app.name]
                ?? AppSnapshot(name: app.name, watts: 0, cpu: 0, memory: 0)
            entry.watts += app.watts * b.interval / total
            entry.cpu += app.cpu * b.interval / total
            entry.networkIn += app.networkIn * b.interval / total
            entry.networkOut += app.networkOut * b.interval / total
            entry.memory = app.memory
            apps[app.name] = entry
        }
        var merged = b
        merged.interval = total
        merged.systemWatts = mix(a.systemWatts, b.systemWatts)
        merged.powerIn = mix(a.powerIn, b.powerIn)
        merged.cpu = mix(a.cpu, b.cpu)
        merged.networkIn = mix(a.networkIn, b.networkIn)
        merged.networkOut = mix(a.networkOut, b.networkOut)
        merged.apps = Array(apps.values)
        merged.services = AppSnapshot(name: b.services.name,
                                      watts: mix(a.services.watts, b.services.watts),
                                      cpu: mix(a.services.cpu, b.services.cpu),
                                      memory: b.services.memory,
                                      networkIn: mix(a.services.networkIn, b.services.networkIn),
                                      networkOut: mix(a.services.networkOut, b.services.networkOut))
        return merged
    }

    /// Feste Palettenplätze für die übergebenen Apps: Wer schon einen Platz hatte, behält
    /// ihn, solange er in dieser Auswahl frei ist; die übrigen bekommen freie Plätze.
    func colorSlots(for names: [String], slots: Int) -> [String: Int] {
        var result: [String: Int] = [:]
        var used: Set<Int> = []
        for name in names {
            if let slot = colorSlots[name], slot < slots, !used.contains(slot) {
                result[name] = slot
                used.insert(slot)
            }
        }
        for name in names where result[name] == nil {
            let slot = (0..<slots).first { !used.contains($0) } ?? 0
            result[name] = slot
            used.insert(slot)
            colorSlots[name] = slot
        }
        return result
    }
}
