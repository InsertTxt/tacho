import Foundation

/// Ein Insight: ein Satz, eine Belegzahl, höchstens eine Aktion (Konzept, Abschnitt 2.3).
struct Insight: Identifiable, Equatable {
    /// Nur Warnungen erreichen die Übersicht (Konzept-Integration, Vertrag 5).
    enum Tone { case info, warning, critical }

    enum Action: Equatable {
        /// Normales Beenden einer App (nie „Sofort beenden“, siehe Entscheidung 4).
        case quit(app: String)
        case openDisplaySettings
        case stopAwake
        /// Zeile in „Apps im Zeitraum“ aufklappen (App-Name oder „Hintergrunddienste“).
        case showProcesses(row: String)

        var title: String {
            switch self {
            case .quit(let app): tr("\(app) beenden", "Quit \(app)")
            case .openDisplaySettings: tr("Displays öffnen", "Open Displays")
            case .stopAwake: tr("Wach halten ausschalten", "Turn Off Keep Awake")
            case .showProcesses: tr("Prozesse anzeigen", "Show Processes")
            }
        }
    }

    let id: String
    let symbol: String
    let title: String
    let detail: String
    var tone = Tone.info
    /// Kurzfassung für die Warnzeile der Übersicht; ohne Angabe der Titel.
    var headline: String?
    var action: Action?
    /// Kleiner = wichtiger. Gezeigt werden höchstens drei.
    let priority: Int
}

/// Was die Regeln über den Zustand außerhalb des Verlaufs wissen müssen.
struct InsightContext {
    var battery: PowerStatus.Battery?
    var awakeSince: Date?
    /// Sekunden seit der letzten Eingabe (Tastatur, Maus, Trackpad).
    var idleSeconds: TimeInterval = 0
    /// App im Vordergrund: Ihr wird kein Beenden vorgeschlagen, mit ihr wird gerade gearbeitet.
    var frontmost: String?
    var now = Date()
}

/// Regeln für die Seite „Leistung“. Jede Regel liefert nur dann ein Insight,
/// wenn ihre Bedingung eindeutig erfüllt ist; Spitzen allein lösen keine aus.
enum PowerInsights {
    static func evaluate(_ points: [HistoryPoint], context: InsightContext) -> [Insight] {
        [awakeWhileIdle(context),
         runtime(points, context),
         batteryShare(points, context),
         displayDominates(points),
         batteryHealth(context)]
            .compactMap { $0 }
            .sorted { $0.priority < $1.priority }
    }

    /// Mittlere Leistung je App über die Punkte (W), nach Dauer gewichtet.
    static func averageWatts(_ points: [HistoryPoint]) -> [String: Double] {
        let span = points.reduce(0.0) { $0 + $1.interval }
        guard span > 0 else { return [:] }
        var sums: [String: Double] = [:]
        for point in points {
            for app in point.apps { sums[app.name, default: 0] += app.watts * point.interval }
        }
        return sums.mapValues { $0 / span }
    }

    static func average(_ points: [HistoryPoint], _ value: (HistoryPoint) -> Double) -> Double {
        let span = points.reduce(0.0) { $0 + $1.interval }
        guard span > 0 else { return 0 }
        return points.reduce(0.0) { $0 + value($1) * $1.interval } / span
    }

    static func clock(_ minutes: Double) -> String {
        let total = Int(minutes.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private static func watts(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1))) + "\u{00A0}W"
    }

    private static func wattHours(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(value < 10 ? 1 : 0))) + "\u{00A0}Wh"
    }

    /// Wach halten ist lange an, aber niemand benutzt den Mac.
    static func awakeWhileIdle(_ context: InsightContext) -> Insight? {
        guard let since = context.awakeSince else { return nil }
        let awake = context.now.timeIntervalSince(since)
        guard awake >= 3600, context.idleSeconds >= 30 * 60 else { return nil }
        let on = clock(awake / 60)
        let idle = Int(context.idleSeconds / 60)
        return Insight(
            id: "awake-idle", symbol: "cup.and.saucer",
            title: tr("Wach halten ist seit \(on)\u{00A0}Std. an, "
                + "der Mac wurde zuletzt \(idle)\u{00A0}Min. lang nicht benutzt.",
                "Keep Awake has been on for \(on)\u{00A0}h, "
                + "and the Mac hasn’t been used for \(idle)\u{00A0}min."),
            detail: tr("Ohne Wach halten würde er von selbst in den Ruhezustand gehen.",
                       "Without Keep Awake, it would go to sleep on its own."),
            tone: .warning, headline: tr("Wach halten lief, während der Mac unbenutzt war.",
                                         "Keep Awake was on while the Mac wasn’t in use."),
            action: .stopAwake, priority: 0)
    }

    /// Restlaufzeit bei der Last der letzten 10 Minuten, mit Gegenrechnung ohne die stärkste App.
    static func runtime(_ points: [HistoryPoint], _ context: InsightContext) -> Insight? {
        guard let battery = context.battery, !battery.external,
              let remaining = battery.remainingWattHours else { return nil }
        let recent = points.filter { context.now.timeIntervalSince($0.date) <= 600 }
        guard recent.count >= 2 else { return nil }
        let load = average(recent) { $0.systemWatts }
        guard load > 1 else { return nil }
        let hours = remaining / load
        let left = clock(hours * 60)
        var title = tr("Bei der Last der letzten 10 Minuten reicht der Akku noch \(left)\u{00A0}Std.",
                       "At the load of the last 10 minutes, the battery will last another \(left)\u{00A0}h.")
        var detail = tr("\(wattHours(remaining)) übrig, Ø\u{00A0}\(watts(load))",
                        "\(wattHours(remaining)) left, Avg\u{00A0}\(watts(load))")
        var action: Insight.Action?
        if let (app, appLoad) = averageWatts(recent).max(by: { $0.value < $1.value }),
           appLoad >= load * 0.15, load - appLoad > 1 {
            let without = clock(remaining / (load - appLoad) * 60)
            title += tr(" Ohne \(app) etwa \(without)\u{00A0}Std.",
                        " Without \(app), about \(without)\u{00A0}h.")
            detail += tr(" · \(app) braucht Ø\u{00A0}\(watts(appLoad))",
                         " · \(app) uses Avg\u{00A0}\(watts(appLoad))")
            if app != context.frontmost { action = .quit(app: app) }
        }
        return Insight(id: "runtime", symbol: "battery.50percent", title: title, detail: detail,
                       tone: hours < 1 ? .warning : .info,
                       headline: tr("Der Akku reicht noch etwa \(left)\u{00A0}Std.",
                                    "The battery will last about \(left)\u{00A0}h."),
                       action: action, priority: 1)
    }

    /// Wie viel einer Akkuladung die stärkste App im Zeitraum verbraucht hat.
    static func batteryShare(_ points: [HistoryPoint], _ context: InsightContext) -> Insight? {
        guard let full = context.battery?.fullWattHours, full > 0,
              let first = points.first else { return nil }
        var energy: [String: Double] = [:]
        var total = 0.0
        for point in points {
            total += point.systemWatts * point.interval / 3600
            for app in point.apps { energy[app.name, default: 0] += app.watts * point.interval / 3600 }
        }
        guard let (app, wattHours) = energy.max(by: { $0.value < $1.value }) else { return nil }
        let share = wattHours / full
        guard share >= 0.01 else { return nil }
        let since = first.date.addingTimeInterval(-first.interval)
        let span = context.now.timeIntervalSince(since)
        // Nur „letzte Stunde“ und „24 Stunden“ sagen, wenn es wirklich so viel ist.
        let time = since.formatted(date: .omitted, time: .shortened)
        let period = span >= 23.5 * 3600 ? tr("in den letzten 24 Stunden", "in the last 24 hours")
            : span >= 50 * 60 && span <= 70 * 60 ? tr("in der letzten Stunde", "in the last hour")
            : tr("seit \(time)\u{00A0}Uhr", "since \(time)")
        let percent = Int((share * 100).rounded())
        let used = Self.wattHours(wattHours)
        let capacity = Self.wattHours(full)
        let ofTotal = Int((wattHours / max(total, 0.001) * 100).rounded())
        return Insight(
            id: "battery-share", symbol: "chart.pie",
            title: tr("\(app) hat \(period) \(percent)\u{00A0}% einer Akkuladung verbraucht.",
                      "\(app) has used \(percent)% of a battery charge \(period)."),
            detail: tr("\(used) von \(capacity)"
                + " · \(ofTotal)\u{00A0}% der gesamten Energie",
                "\(used) of \(capacity) · \(ofTotal)% of total energy"),
            priority: 2)
    }

    /// Display und System brauchen deutlich mehr als alle Apps zusammen.
    static func displayDominates(_ points: [HistoryPoint]) -> Insight? {
        guard points.count >= 3 else { return nil }
        let system = average(points) { $0.systemWatts }
        let apps = average(points) { point in
            point.apps.reduce(0) { $0 + $1.watts } + point.services.watts
        }
        guard system > 8 else { return nil }
        let rest = max(0, system - apps) / system
        guard rest >= 0.7 else { return nil }
        let display = Int((rest * 100).rounded())
        let appShare = Int(((1 - rest) * 100).rounded())
        return Insight(
            id: "display", symbol: "sun.max",
            title: tr("Display und System brauchen \(display)\u{00A0}% der Energie, "
                + "alle Apps zusammen nur \(appShare)\u{00A0}%.",
                "Display & System use \(display)% of the energy, all apps together only \(appShare)%."),
            detail: tr("Eine geringere Bildschirmhelligkeit spart dann meist mehr als das Beenden von Apps.",
                       "Lowering the screen brightness then usually saves more than quitting apps."),
            action: .openDisplaySettings, priority: 3)
    }

    /// Akku deutlich gealtert; nur zeigen, wenn auffällig.
    static func batteryHealth(_ context: InsightContext) -> Insight? {
        guard let health = context.battery?.health, health < 0.8 else { return nil }
        let cycles = context.battery?.cycles.map {
            tr(" · \($0) Ladezyklen", $0 == 1 ? " · 1 charge cycle" : " · \($0) charge cycles")
        } ?? ""
        let percent = Int((health * 100).rounded())
        return Insight(
            id: "battery-health", symbol: "battery.25percent",
            title: tr("Der Akku hat noch \(percent)\u{00A0}% seiner ursprünglichen Kapazität.",
                      "The battery has \(percent)% of its original capacity left."),
            detail: tr("Die Laufzeit ist entsprechend kürzer als im Neuzustand\(cycles).",
                       "Battery life is correspondingly shorter than when new\(cycles)."),
            tone: .warning,
            headline: tr("Der Akku hat noch \(percent)\u{00A0}% seiner Kapazität.",
                         "The battery has \(percent)% of its capacity left."),
            priority: 4)
    }
}

/// Regeln für die Seite „CPU“.
enum CPUInsights {
    /// So lange muss eine Gruppe rechnen, bevor sie als Dauerläufer gilt.
    static let minimumDuration: TimeInterval = 5 * 60

    static func evaluate(runners: [RunnerGroup], cores: Int,
                         thermal: ProcessInfo.ThermalState, now: Date = Date()) -> [Insight] {
        var result: [Insight] = []
        if let throttled = throttled(thermal) { result.append(throttled) }
        let long = runners.filter { now.timeIntervalSince($0.since) >= minimumDuration }.prefix(2)
        for (index, group) in long.enumerated() {
            result.append(runner(group, cores: cores, now: now, priority: 1 + index))
        }
        return result
    }

    private static func cores(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)))
    }

    /// „22 python-Prozesse aus Claude rechnen seit 39 Min. …“
    static func runner(_ group: RunnerGroup, cores total: Int, now: Date, priority: Int) -> Insight {
        let source = group.owner.flatMap { $0 == group.name ? nil : tr(" aus \($0)", " from \($0)") } ?? ""
        let duration = processAge(now.timeIntervalSince(group.since))
        let used = cores(group.cpu)
        let load = tr("\(used) von \(total) Kernen", "\(used) of \(total) cores")
        let count = group.count
        let name = group.name
        let title = count > 1
            ? tr("\(count) \(name)-Prozesse\(source) rechnen seit \(duration) "
                + "und belegen zusammen \(load).",
                "\(count) \(name) processes\(source) have been busy for \(duration) "
                + "and use \(load) together.")
            : tr("\(name)\(source) rechnet seit \(duration) und belegt \(load).",
                 "\(name)\(source) has been busy for \(duration) and uses \(load).")
        let percent = Int((group.cpu / Double(max(total, 1)) * 100).rounded())
        let share = tr("\(percent)\u{00A0}% der Rechenleistung", "\(percent)% of computing power")
        let each = Int((group.cpu / Double(count) * 100).rounded())
        let detail = count > 1
            ? tr("je Ø\u{00A0}\(each)\u{00A0}% eines Kerns · \(share)",
                 "Avg\u{00A0}\(each)% of one core each · \(share)")
            : share
        let headline = count > 1
            ? tr("\(count) \(name)-Prozesse\(source) belegen \(used) Kerne.",
                 "\(count) \(name) processes\(source) use \(used) cores.")
            : tr("\(name)\(source) belegt \(used) Kerne.",
                 "\(name)\(source) uses \(used) cores.")
        // Warnung erst, wenn die Gruppe mindestens die Hälfte aller Kerne belegt.
        return Insight(id: "runner-\(group.id)", symbol: "cpu", title: title, detail: detail,
                       tone: group.cpu >= Double(total) / 2 ? .warning : .info, headline: headline,
                       action: .showProcesses(row: group.owner ?? tr("Hintergrunddienste", "Background Services")),
                       priority: priority)
    }

    static func throttled(_ thermal: ProcessInfo.ThermalState) -> Insight? {
        let level: String
        switch thermal {
        case .serious: level = tr("ernst", "serious")
        case .critical: level = tr("kritisch", "critical")
        default: return nil
        }
        return Insight(
            id: "thermal", symbol: "thermometer.high",
            title: tr("Der Mac drosselt seine Leistung wegen Wärme.",
                      "The Mac is reducing its performance due to heat."),
            detail: tr("Wärmezustand \(level). Programme laufen langsamer, bis er abgekühlt ist.",
                       "Thermal state: \(level). Apps run slower until the Mac has cooled down."),
            tone: .warning, headline: tr("Der Mac drosselt wegen Wärme.", "The Mac is throttling due to heat."),
            priority: 0)
    }
}

/// Regeln für die Seite „Speicher“. Leitgedanke: Belegte GB sind kein Problem,
/// Speicherdruck schon. Bei normalem Druck beruhigt die Seite, statt zum Beenden zu raten.
enum MemoryInsights {
    struct Context {
        /// Sekunden seit dem letzten Vordergrund; `known` = false heißt „mindestens“.
        var inactivity: (String) -> (seconds: TimeInterval, known: Bool)
        var now = Date()
    }

    static let gigabyte = 1_073_741_824.0

    static func gb(_ bytes: Double) -> String {
        let value = bytes / gigabyte
        if value < 1 { return "\(Int((bytes / 1_048_576).rounded()))\u{00A0}MB" }
        return value.formatted(.number.precision(.fractionLength(1))) + "\u{00A0}GB"
    }

    static func evaluate(_ points: [HistoryPoint], context: Context) -> [Insight] {
        guard let last = points.last else { return [] }
        let recent = points.filter { context.now.timeIntervalSince($0.date) <= 1800 }
        let swapped = swappedOut(points, now: context.now)
        let strained = recent.contains { $0.pressure != .normal } || swapped >= 512 * 1_048_576
        // Bei durchgehend normalem Druck sagt das die Zeile unter dem Verlauf; eine Karte wäre doppelt.
        var result: [Insight] = last.pressure != .normal || strained ? [classification(last, strained: strained)] : []
        if let swap = swap(swapped, point: last) { result.append(swap) }
        if strained { result += idle(points, context: context).prefix(2) }
        result += growth(points, now: context.now).prefix(1)
        return result.sorted { $0.priority < $1.priority }
    }

    /// Einordnung: steht immer da. Bei normalem Druck beruhigend, sonst mit den größten Apps.
    static func classification(_ point: HistoryPoint, strained: Bool) -> Insight {
        let usedBytes = gb(Double(point.memoryUsed))
        let totalGB = Int((Double(point.memoryTotal) / gigabyte).rounded())
        let used = tr("\(usedBytes) von \(totalGB)\u{00A0}GB belegt", "\(usedBytes) of \(totalGB)\u{00A0}GB used")
        let leaders = point.apps.sorted { $0.memory > $1.memory }.prefix(2)
            .map { "\($0.name) (\(gb(Double($0.memory))))" }
            .joined(separator: tr(" und ", " and "))
        switch point.pressure {
        case .normal:
            return Insight(
                id: "memory-ok", symbol: "memorychip",
                title: tr("\(used). Speicherdruck normal, kein Handlungsbedarf.",
                          "\(used). Memory pressure normal, no action needed."),
                detail: strained
                    ? tr("In der letzten halben Stunde war der Speicher zeitweise knapp.",
                         "Memory was low at times in the last half hour.")
                    : tr("macOS nutzt freien Speicher absichtlich als Zwischenspeicher. "
                        + "Entscheidend ist der Speicherdruck, nicht die belegten GB.",
                        "macOS deliberately uses free memory as a cache. "
                        + "What matters is memory pressure, not the GB in use."),
                priority: 0)
        case .warning, .critical:
            let critical = point.pressure == .critical
            return Insight(
                id: "memory-pressure", symbol: "memorychip",
                title: critical
                    ? tr("\(used). Der Speicher ist knapp, macOS komprimiert und lagert aus.",
                         "\(used). Memory is low, so macOS is compressing and swapping.")
                    : tr("\(used). Der Speicher wird knapp, macOS komprimiert und lagert aus.",
                         "\(used). Memory is running low, so macOS is compressing and swapping."),
                detail: leaders.isEmpty ? tr("Programme können langsamer reagieren.", "Apps may respond more slowly.")
                    : tr("Am meisten belegen \(leaders).", "Using the most memory: \(leaders)."),
                tone: critical ? .critical : .warning,
                headline: critical ? tr("Speicher ist knapp. macOS lagert stark aus.",
                                        "Memory is low. macOS is swapping heavily.")
                    : tr("Speicher wird knapp. macOS komprimiert und lagert aus.",
                         "Memory is running low. macOS is compressing and swapping."),
                priority: 0)
        }
    }

    /// In der letzten Stunde auf die SSD ausgelagerte Menge (Byte).
    static func swappedOut(_ points: [HistoryPoint], now: Date) -> Double {
        let hour = points.filter { now.timeIntervalSince($0.date) <= 3600 }
        guard let first = hour.first, let last = hour.last, last.swappedOut >= first.swappedOut else { return 0 }
        return Double(last.swappedOut - first.swappedOut)
    }

    static func swap(_ bytes: Double, point: HistoryPoint) -> Insight? {
        guard bytes >= 512 * 1_048_576 else { return nil }
        let amount = gb(bytes)
        let file = gb(Double(point.swapUsed))
        return Insight(
            id: "swap", symbol: "externaldrive",
            title: tr("macOS hat in der letzten Stunde \(amount) auf die SSD ausgelagert.",
                      "macOS swapped out \(amount) to the SSD in the last hour."),
            detail: tr("Auslagern ist langsamer als Arbeitsspeicher und erklärt kurze Ruckler. "
                + "Auslagerungsdatei jetzt: \(file).",
                "Swap is slower than memory and explains brief stutters. "
                + "Swap file now: \(file)."),
            tone: .warning, headline: tr("macOS lagert aus: \(amount) in der letzten Stunde.",
                                         "macOS is swapping: \(amount) in the last hour."),
            priority: 1)
    }

    /// Apps, die viel belegen, nichts rechnen und lange nicht im Vordergrund waren.
    static func idle(_ points: [HistoryPoint], context: Context) -> [Insight] {
        guard let last = points.last else { return [] }
        let minimum = max(512 * 1_048_576, Double(last.memoryTotal) * 0.02)
        let hour = points.filter { context.now.timeIntervalSince($0.date) <= 3600 }
        let span = hour.reduce(0.0) { $0 + $1.interval }
        var result: [Insight] = []
        for app in last.apps.sorted(by: { $0.memory > $1.memory }) where Double(app.memory) >= minimum {
            let away = context.inactivity(app.name)
            guard away.seconds >= 3600, span > 0 else { continue }
            let cpu = hour.reduce(0.0) { sum, point in
                sum + (point.apps.first { $0.name == app.name }?.cpu ?? 0) * point.interval
            } / span
            guard cpu <= 0.02 else { continue }
            let duration = processAge(away.seconds)
            let since = away.known ? tr("seit \(duration)", "for \(duration)")
                : tr("seit über \(duration)", "for over \(duration)")
            let percent = Int((cpu * 100).rounded())
            let load = percent < 1 ? tr("unter 1\u{00A0}%", "under 1%")
                : tr("Ø\u{00A0}\(percent)\u{00A0}%", "Avg\u{00A0}\(percent)%")
            let memory = gb(Double(app.memory))
            result.append(Insight(
                id: "idle-\(app.name)", symbol: "moon.zzz",
                title: tr("\(app.name) belegt \(memory) und war \(since) nicht im Vordergrund.",
                          "\(app.name) uses \(memory) and hasn’t been in the foreground \(since)."),
                detail: tr("Rechnet kaum (\(load) eines Kerns). "
                    + "Beenden gibt etwa \(memory) frei.",
                    "Barely using the CPU (\(load) of one core). "
                    + "Quitting frees about \(memory)."),
                action: .quit(app: app.name), priority: 2 + result.count))
        }
        return result
    }

    /// Stetiges Wachstum über mindestens eine Stunde (lineare Regression, hohe Güte).
    static func growth(_ points: [HistoryPoint], now: Date) -> [Insight] {
        guard let last = points.last else { return [] }
        var best: [(name: String, hours: Double, rate: Double, from: Double, to: Double)] = []
        for app in last.apps {
            var found: (hours: Double, rate: Double, from: Double, to: Double)?
            for hours in [1.0, 2, 4, 8, 24] {
                let window = points.filter { now.timeIntervalSince($0.date) <= hours * 3600 }
                guard let first = window.first, now.timeIntervalSince(first.date) >= hours * 3600 * 0.9 else { break }
                let samples = window.compactMap { point in
                    point.apps.first { $0.name == app.name }
                        .map { (point.date.timeIntervalSince(first.date) / 3600, Double($0.memory)) }
                }
                guard samples.count >= max(6, Int(Double(window.count) * 0.9)),
                      let fit = regression(samples), fit.r2 >= 0.8,
                      fit.slope >= 200 * 1_048_576,
                      fit.slope * hours >= 300 * 1_048_576 else { break }
                found = (hours, fit.slope, samples.first!.1, samples.last!.1)
            }
            if let found { best.append((app.name, found.hours, found.rate, found.from, found.to)) }
        }
        return best.sorted { $0.rate > $1.rate }.map { item in
            let hours = Int(item.hours)
            let rate = gb(item.rate)
            let from = gb(item.from)
            let to = gb(item.to)
            return Insight(
                id: "growth-\(item.name)", symbol: "chart.line.uptrend.xyaxis",
                title: tr("\(item.name) wächst seit \(hours)\u{00A0}Std. um etwa "
                    + "\(rate) pro Stunde.",
                    "\(item.name) has been growing by about \(rate) per hour for \(hours)\u{00A0}h."),
                detail: tr("Von \(from) auf \(to). Stetiges Wachstum kann auf ein "
                    + "Speicherleck hindeuten; ein Neustart der App gibt den Speicher frei.",
                    "From \(from) to \(to). Steady growth can indicate a memory leak; "
                    + "restarting the app frees the memory."),
                action: .quit(app: item.name), priority: 4)
        }
    }

    /// Steigung (pro x-Einheit) und Bestimmtheitsmaß.
    static func regression(_ samples: [(Double, Double)]) -> (slope: Double, r2: Double)? {
        let n = Double(samples.count)
        guard n >= 3 else { return nil }
        let mx = samples.reduce(0) { $0 + $1.0 } / n
        let my = samples.reduce(0) { $0 + $1.1 } / n
        var sxy = 0.0, sxx = 0.0, syy = 0.0
        for (x, y) in samples {
            sxy += (x - mx) * (y - my)
            sxx += (x - mx) * (x - mx)
            syy += (y - my) * (y - my)
        }
        guard sxx > 0, syy > 0 else { return nil }
        return (sxy / sxx, sxy * sxy / (sxx * syy))
    }
}

/// Regeln für die Seite „Netzwerk“.
enum NetworkInsights {
    /// Ab dieser Menge in der letzten Stunde ist eine App einen Hinweis wert.
    static let threshold = 500.0 * 1_000_000

    static func evaluate(_ points: [HistoryPoint], now: Date = Date()) -> [Insight] {
        let hour = points.filter { now.timeIntervalSince($0.date) <= 3600 }
        guard let first = hour.first else { return [] }
        var received: [String: Double] = [:]
        var sent: [String: Double] = [:]
        var total = 0.0
        for point in hour {
            total += (point.networkIn + point.networkOut) * point.interval
            for app in point.apps {
                received[app.name, default: 0] += app.networkIn * point.interval
                sent[app.name, default: 0] += app.networkOut * point.interval
            }
        }
        let span = now.timeIntervalSince(first.date.addingTimeInterval(-first.interval))
        let time = first.date.addingTimeInterval(-first.interval).formatted(date: .omitted, time: .shortened)
        let period = span < 50 * 60
            ? tr("seit \(time)\u{00A0}Uhr", "since \(time)")
            : tr("in der letzten Stunde", "in the last hour")
        var amounts: [(String, Double)] = []
        for name in Set(received.keys).union(sent.keys) {
            let amount: Double = (received[name] ?? 0) + (sent[name] ?? 0)
            if amount >= threshold { amounts.append((name, amount)) }
        }
        let names = amounts.sorted { $0.1 > $1.1 }.prefix(2)
        return names.enumerated().map { index, item in
            let (name, amount) = item
            let down = received[name] ?? 0
            let up = sent[name] ?? 0
            let sending = !(down >= up * 4) && up >= down * 4
            let verb = down >= up * 4 ? tr("empfangen", "received")
                : sending ? tr("gesendet", "sent") : tr("übertragen", "transferred")
            let percent = total > 0 ? Int((amount / total * 100).rounded()) : 0
            let share = total > 0 ? tr(" · \(percent)\u{00A0}% des Datenverkehrs", " · \(percent)% of network traffic") : ""
            let transferred = networkAmount(amount)
            let received = networkAmount(down)
            let sent = networkAmount(up)
            return Insight(
                id: "network-\(name)", symbol: sending ? "arrow.up.circle" : "arrow.down.circle",
                title: tr("\(name) hat \(period) \(transferred) \(verb).",
                          "\(name) \(verb) \(transferred) \(period)."),
                detail: tr("\(received) empfangen, \(sent) gesendet\(share)",
                           "\(received) received, \(sent) sent\(share)"),
                priority: index)
        }
    }
}
