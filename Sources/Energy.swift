import AppKit
import Darwin
import IOKit

/// Die vier Kennzahlen; jede hat ihre eigene Rangliste.
enum Metric: String, CaseIterable, Identifiable {
    case power, cpu, memory, network

    var id: Self { self }

    /// Begriffe wie in den Reitern der Aktivitätsanzeige.
    var title: String {
        switch self {
        case .power: tr("Leistung", "Power")
        case .cpu: tr("CPU", "CPU")
        case .memory: tr("Speicher", "Memory")
        case .network: tr("Netzwerk", "Network")
        }
    }

    func value(of app: AppPower) -> Double {
        switch self {
        case .power: app.watts
        case .cpu: app.cpu
        case .memory: Double(app.memory)
        case .network: app.network
        }
    }

    /// Kleinster Wert, ab dem eine App in der Rangliste erscheint.
    var threshold: Double {
        switch self {
        case .power: 0.005
        case .cpu: 0.005
        case .memory: 1_048_576
        case .network: 512
        }
    }
}

/// Datenrate (Byte pro Sekunde) als Zahl und Einheit, dezimal wie bei Netzwerken üblich.
func networkRate(_ bytesPerSecond: Double) -> (number: String, unit: String) {
    let kilo = bytesPerSecond / 1000
    if kilo < 1000 {
        return (kilo.formatted(.number.precision(.fractionLength(kilo < 10 ? 1 : 0))), "KB/s")
    }
    let mega = kilo / 1000
    return (mega.formatted(.number.precision(.fractionLength(mega < 10 ? 1 : 0))), "MB/s")
}

func networkRateText(_ bytesPerSecond: Double) -> String {
    let rate = networkRate(bytesPerSecond)
    return rate.number + "\u{00A0}" + rate.unit
}

/// Übertragene Datenmenge: KB, MB, GB (dezimal).
func networkAmount(_ bytes: Double) -> String {
    let units = ["KB", "MB", "GB", "TB"]
    var value = bytes / 1000
    var index = 0
    while value >= 1000, index < units.count - 1 {
        value /= 1000
        index += 1
    }
    return value.formatted(.number.precision(.fractionLength(value < 10 && index > 0 ? 1 : 0)))
        + "\u{00A0}" + units[index]
}


/// App-Symbol in kleiner Auflösung für den Cache: Die App zeichnet Symbole nur in 20×20 pt,
/// das volle Symbol (bis 512 px) belegte pro App leicht ein Megabyte und summierte sich
/// über die Laufzeit zu Dutzenden Megabyte.
func smallAppIcon(_ image: NSImage) -> NSImage {
    let target = NSSize(width: 32, height: 32)
    if let rep = image.bestRepresentation(for: NSRect(origin: .zero, size: target), context: nil, hints: nil) {
        let small = NSImage(size: rep.size)
        small.addRepresentation(rep)
        return small
    }
    let small = NSImage(size: target)
    small.lockFocus()
    image.draw(in: NSRect(origin: .zero, size: target), from: .zero, operation: .sourceOver, fraction: 1)
    small.unlockFocus()
    return small
}

/// Verbrauch einer App (inkl. ihrer Hilfsprozesse): Leistung, Prozessor, Speicher.
struct AppPower: Identifiable {
    let id: pid_t
    let name: String
    /// Gesetzt, wenn es sich um eine richtige App handelt (aktivier- und beendbar).
    let app: NSRunningApplication?
    let icon: NSImage?
    let watts: Double
    /// Prozessorlast wie in der Aktivitätsanzeige: 1,0 = ein voll ausgelasteter Kern.
    var cpu: Double = 0
    /// Physischer Speicher („Speicher“ in der Aktivitätsanzeige) in Byte.
    var memory: UInt64 = 0
    /// Anzahl der Prozesse, die dieser App zugerechnet werden.
    var processes = 1
    /// Netzwerk in Byte pro Sekunde, nur Verkehr nach außen (ohne Verkehr im Mac selbst).
    var networkIn: Double = 0
    var networkOut: Double = 0
    var network: Double { networkIn + networkOut }
}

extension NSRunningApplication {
    /// Darf Tacho für diese App „Beenden“ anbieten? Nicht für Systemdienste mit
    /// Oberfläche (loginwindow, Dock, WindowManager, Kontrollzentrum …): Sie tauchen als
    /// Apps auf, aber loginwindow zu beenden meldet den Nutzer ab.
    var offersQuit: Bool {
        guard let bundleIdentifier, bundleIdentifier != "com.apple.loginwindow" else { return false }
        return activationPolicy == .regular || !bundleIdentifier.hasPrefix("com.apple.")
    }
}

/// Zählerstände eines Prozesses aus proc_pid_rusage.
struct ProcessCounters: Sendable {
    var energy: UInt64
    /// CPU-Zeit (Nutzer + System) in Mach-Ticks.
    var cpuTicks: UInt64
    var memory: UInt64
}

/// Rohdaten einer Messung: alles, was Hilfsprogramme und Kernel-Abfragen liefern. Das Einsammeln
/// blockiert (Helfer und nettop sind eigene Prozesse) und läuft deshalb abseits des Main-Threads;
/// die Auswertung in `EnergySampler.process` bleibt auf dem Main-Thread.
struct RawCounters: Sendable {
    /// Zeitpunkt des Einsammelns (Betriebszeit in Nanosekunden).
    var time: UInt64
    var processes: [pid_t: ProcessCounters] = [:]
    /// Zuständige Prozesse laut Root-Helfer; leer ohne Helfer.
    var owners: [pid_t: pid_t] = [:]
    /// Netzwerkzähler je Prozess; nil ohne Netzwerkmessung oder vor der ersten Tabelle.
    var network: NetworkSnapshot?
    /// Uhrzeit des Einsammelns; an ihr wird gemessen, ob ein Prozess seit der vorigen Messung startete.
    var wall = Date()
}

/// Nanosekunden pro Mach-Tick (auf Apple Silicon 125/3).
private let nanosPerTick: Double = {
    var info = mach_timebase_info_data_t()
    mach_timebase_info(&info)
    return info.denom == 0 ? 1 : Double(info.numer) / Double(info.denom)
}()

/// Ergebnis einer Messung: Apps einzeln, Hintergrunddienste gebündelt.
struct PowerSample {
    /// Die stärksten Apps je Kennzahl (Vereinigung der drei Ranglisten).
    var apps: [AppPower] = []
    /// Die stärksten Dienste je Kennzahl; die Summen aller Dienste stehen in servicesTotal.
    var services: [AppPower] = []
    /// Summe aller Hintergrunddienste als eine Sammelzeile.
    var servicesTotal = AppPower(id: -1, name: tr("Hintergrunddienste", "Background Services"), app: nil, icon: nil, watts: 0)
    /// Leistung aller gemessenen Prozesse zusammen.
    var total = 0.0
    /// Jeder Prozess einzeln; nur gefüllt, wenn `collectProcesses` an ist.
    var processes: [ProcessSample] = []
    /// Name je App-Besitzer (PID der App), für die Zuordnung der Prozesse.
    var appNames: [pid_t: String] = [:]
    /// PIDs, die seit der vorigen Messung an einen neuen Prozess gingen: Wer Namen oder
    /// Startzeit je PID zwischenspeichert, muss sie dafür verwerfen.
    var reusedPids: Set<pid_t> = []
}

// Private, aber stabile libsystem-Funktion (nutzt auch die Aktivitätsanzeige):
// liefert den Prozess, dem ein Hilfsprozess "gehört" (z. B. Safari für WebContent).
private typealias ResponsibleFn = @convention(c) (pid_t) -> pid_t
private let responsiblePid: ResponsibleFn? = {
    guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2),
                          "responsibility_get_pid_responsible_for_pid") else { return nil }
    return unsafeBitCast(sym, to: ResponsibleFn.self)
}()

/// Liest die vom Kernel pro Prozess gezählte Energie (Nanojoule) und bildet daraus Watt.
final class EnergySampler {
    private var last: [pid_t: ProcessCounters] = [:]
    private var lastTime: UInt64 = 0
    private var helperOwners: [pid_t: pid_t] = [:]
    /// Zuständige App je Prozess; ändert sich zur Laufzeit eines Prozesses nicht.
    /// Spart pro Messung einige hundert sysctl-Aufrufe, seit auch Speicher gezählt wird.
    private var ownerCache: [pid_t: pid_t] = [:]
    /// Gleitender Mittelwert pro App, damit die Liste nicht bei jeder Messung springt.
    private var smoothed: [pid_t: Double] = [:]
    private var smoothedCPU: [pid_t: Double] = [:]
    /// Apps der letzten Messung; startet eine neue, werden Zuordnungen ohne App neu ermittelt.
    private var knownApps: Set<pid_t> = []
    private var iconCache: [pid_t: NSImage] = [:]

    /// Pfad zum installierten Root-Helfer; nil = nur eigene Prozesse messen.
    var helperPath: String?
    /// Gleitender Mittelwert für die Live-Liste; der Verlauf misst ohne Glättung,
    /// damit jeder Punkt den echten Mittelwert seines Intervalls trägt.
    var smoothing = true
    /// Werte je Prozess mitliefern (Verlauf: Prozessbaum und Dauerläufer).
    var collectProcesses = false
    /// Uhrzeit der vorigen Messung.
    private var lastWall: Date?
    private var lastNetwork: [pid_t: NetworkCounters] = [:]
    private var lastNetworkTime: UInt64 = 0
    private var networkRates: [pid_t: (in: Double, out: Double)] = [:]

    /// Startet den Helfer direkt per posix_spawn, mit leerer Umgebung. Foundations
    /// Process+Pipe brauchte dafür gemessen 70–76 ms auf dem Main-Thread, dies 8–10 ms.
    private static func runHelper(_ path: String, arguments: [String] = []) -> String {
        var fds: [Int32] = [0, 0]
        guard pipe(&fds) == 0 else { return "" }
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_adddup2(&actions, fds[1], STDOUT_FILENO)
        posix_spawn_file_actions_addclose(&actions, fds[0])
        posix_spawn_file_actions_addclose(&actions, fds[1])

        var pid: pid_t = 0
        var argv: [UnsafeMutablePointer<CChar>?] = ([path] + arguments).map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        var env: [UnsafeMutablePointer<CChar>?] = [nil]
        let spawned = posix_spawn(&pid, path, &actions, nil, &argv, &env)
        close(fds[1])
        defer { close(fds[0]) }
        guard spawned == 0 else { return "" }

        // Höchstens zwei Sekunden warten: Ein hängendes Hilfsprogramm soll weder die Messung
        // dauerhaft aufhalten noch (bei --dump auf dem Main-Thread) das Programm einfrieren.
        let deadline = DispatchTime.now().uptimeNanoseconds + 2_000_000_000
        var output = [UInt8]()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            let now = DispatchTime.now().uptimeNanoseconds
            var descriptor = pollfd(fd: fds[0], events: Int16(POLLIN), revents: 0)
            let ready = now < deadline ? poll(&descriptor, 1, Int32((deadline - now) / 1_000_000)) : 0
            if ready < 0 && errno == EINTR { continue }
            guard ready > 0 else {
                kill(pid, SIGKILL)
                output = []
                break
            }
            let count = read(fds[0], &buffer, buffer.count)
            if count > 0 {
                output.append(contentsOf: buffer[..<count])
            } else if count < 0 && errno == EINTR {
                continue
            } else {
                break
            }
        }
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0 && errno == EINTR {}
        return String(decoding: output, as: UTF8.self)
    }

    /// Raten je Prozess aus zwei Ständen des Netzwerk-Monitors. Dessen Zähler steigen nur;
    /// ein Prozess ohne Vorwert ist seit dem vorigen Stand hinzugekommen und zählt ganz.
    private func updateNetwork(_ snapshot: NetworkSnapshot) {
        // Noch keine neue Tabelle von nettop: Die letzten Raten gelten weiter.
        guard snapshot.time != lastNetworkTime else { return }
        if lastNetworkTime != 0, snapshot.time > lastNetworkTime {
            let seconds = Double(snapshot.time - lastNetworkTime) / 1e9
            var rates: [pid_t: (in: Double, out: Double)] = [:]
            for (pid, counters) in snapshot.counters {
                let previous = lastNetwork[pid] ?? NetworkCounters(received: 0, sent: 0)
                let received = counters.received > previous.received
                    ? Double(counters.received - previous.received) / seconds : 0
                let sent = counters.sent > previous.sent ? Double(counters.sent - previous.sent) / seconds : 0
                if received + sent > 0 { rates[pid] = (received, sent) }
            }
            networkRates = rates
        }
        lastNetwork = snapshot.counters
        lastNetworkTime = snapshot.time
    }

    /// Sammelt die Zählerstände aller Prozesse ein. Blockiert für die Dauer des Helfers
    /// (üblich 5–10 ms, bei einem hängenden Helfer bis zu 2 s) und fasst keinen Zustand an:
    /// darf auf jedem Thread laufen.
    static func collect(helperPath: String?, network: Bool = true) -> RawCounters {
        var raw = RawCounters(time: DispatchTime.now().uptimeNanoseconds)
        if let path = helperPath {
            // Root-Helfer sieht alle Prozesse, auch die des Systems.
            for line in runHelper(path).split(separator: "\n") {
                let parts = line.split(separator: " ")
                guard parts.count == 5, let pid = pid_t(parts[0]),
                      let energy = UInt64(parts[1]), let owner = pid_t(parts[2]),
                      let ticks = UInt64(parts[3]), let memory = UInt64(parts[4]) else { continue }
                raw.processes[pid] = ProcessCounters(energy: energy, cpuTicks: ticks, memory: memory)
                raw.owners[pid] = owner
            }
        }
        if raw.processes.isEmpty {
            for pid in allPids() {
                if let counters = counters(pid) { raw.processes[pid] = counters }
            }
        }
        if network { raw.network = NetworkMonitor.shared.snapshot() }
        return raw
    }

    /// Wie `collect`, aber im Hintergrund; das Ergebnis kommt auf dem Main-Actor an.
    static func collectInBackground(helperPath: String?,
                                    completion: @escaping @MainActor @Sendable (RawCounters) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let raw = collect(helperPath: helperPath)
            DispatchQueue.main.async { completion(raw) }
        }
    }

    func reset() {
        lastNetwork = [:]
        lastNetworkTime = 0
        networkRates = [:]
        lastWall = nil
        last = [:]
        lastTime = 0
        smoothed = [:]
        smoothedCPU = [:]
        ownerCache = [:]
        knownApps = []
        iconCache = [:]
    }

    /// Misst und wertet in einem Schritt aus; blockiert den aufrufenden Thread. Nur für --dump
    /// und Prüfstände – die App sammelt mit `collectInBackground` und wertet mit `process` aus.
    /// Gibt nil zurück, solange noch kein Vergleichswert vorliegt.
    func sample(network: Bool = true) -> PowerSample? {
        process(Self.collect(helperPath: helperPath, network: network))
    }

    /// Wertet eingesammelte Zählerstände gegen die der vorigen Messung aus.
    /// Gibt nil zurück, solange noch kein Vergleichswert vorliegt.
    func process(_ raw: RawCounters) -> PowerSample? {
        let now = raw.time
        let current = raw.processes
        helperOwners = raw.owners
        ownerCache = ownerCache.filter { current[$0.key] != nil }
        if let network = raw.network { updateNetwork(network) }
        let previousWall = lastWall
        defer {
            last = current
            lastTime = now
            lastWall = raw.wall
        }
        guard lastTime != 0, now > lastTime else { return nil }
        let seconds = Double(now - lastTime) / 1e9

        var apps: [pid_t: NSRunningApplication] = [:]
        for app in NSWorkspace.shared.runningApplications {
            apps[app.processIdentifier] = app
        }

        let appPids = Set(apps.keys)
        if appPids != knownApps {
            ownerCache = ownerCache.filter { appPids.contains($0.value) }
            knownApps = appPids
        }

        var wattsByOwner: [pid_t: Double] = [:]
        var cpuByOwner: [pid_t: Double] = [:]
        var memoryByOwner: [pid_t: UInt64] = [:]
        var networkByOwner: [pid_t: (in: Double, out: Double)] = [:]
        var processes: [ProcessSample] = []
        if collectProcesses { processes.reserveCapacity(current.count) }
        var reused: Set<pid_t> = []
        let zero = ProcessCounters(energy: 0, cpuTicks: 0, memory: 0)
        for (pid, counters) in current {
            // Vergleichswert. Ohne ihn zählte ein Prozess erst ab seiner zweiten Messung: Was er
            // im Intervall seines Starts verbraucht, fehlte (bei 60 s Takt bis zu einer Minute).
            var previous = last[pid]
            if let known = previous, counters.cpuTicks < known.cpuTicks {
                // CPU-Zeit sinkt nie: Die PID gehört jetzt einem neuen Prozess.
                previous = zero
                ownerCache[pid] = nil
                reused.insert(pid)
            } else if previous == nil, let previousWall, let start = Self.startTime(pid), start >= previousWall {
                // Seit der vorigen Messung gestartet: Die Zähler seit dem Start gehören ins Intervall.
                previous = zero
            }
            let owner = owner(of: pid, apps: apps)
            memoryByOwner[owner, default: 0] += counters.memory
            var watts = 0.0
            var cpu = 0.0
            if let previous {
                if counters.energy > previous.energy {
                    watts = Double(counters.energy - previous.energy) / 1e9 / seconds
                    wattsByOwner[owner, default: 0] += watts
                }
                if counters.cpuTicks > previous.cpuTicks {
                    cpu = Double(counters.cpuTicks - previous.cpuTicks) * nanosPerTick / 1e9 / seconds
                    cpuByOwner[owner, default: 0] += cpu
                }
            }
            let network = networkRates[pid] ?? (0, 0)
            if network.in + network.out > 0 {
                let sum = networkByOwner[owner] ?? (0, 0)
                networkByOwner[owner] = (sum.in + network.in, sum.out + network.out)
            }
            if collectProcesses {
                processes.append(ProcessSample(
                    pid: pid, owner: owner, cpu: cpu, watts: watts, memory: counters.memory,
                    cpuTime: Double(counters.cpuTicks) * nanosPerTick / 1e9,
                    networkIn: network.in, networkOut: network.out))
            }
        }

        // Glätten: ca. 10 Sekunden Gedächtnis bei 2-Sekunden-Takt.
        let alpha = smoothing && !smoothed.isEmpty ? 0.35 : 1.0
        var next: [pid_t: Double] = [:]
        for (pid, watts) in wattsByOwner {
            next[pid] = smoothed[pid].map { $0 * (1 - alpha) + watts * alpha } ?? watts
        }
        for (pid, old) in smoothed where next[pid] == nil && current[pid] != nil {
            let decayed = old * (1 - alpha)
            if decayed >= 0.003 { next[pid] = decayed }
        }
        smoothed = next
        var nextCPU: [pid_t: Double] = [:]
        for pid in Set(cpuByOwner.keys).union(smoothedCPU.keys) {
            let value = cpuByOwner[pid] ?? 0
            let blended = smoothedCPU[pid].map { $0 * (1 - alpha) + value * alpha } ?? value
            if blended >= 0.0005 { nextCPU[pid] = blended }
        }
        smoothedCPU = nextCPU

        var processCount: [pid_t: Int] = [:]
        for pid in current.keys { processCount[ownerCache[pid] ?? pid, default: 0] += 1 }

        // Besitzer aufteilen in Apps und Dienste. Frisch gestartete Apps fehlen der
        // Liste manchmal noch – für die stärksten Unbekannten nachschlagen.
        var appOwners: [pid_t] = []
        var serviceOwners: [pid_t] = []
        var lookups = 0
        for pid in memoryByOwner.keys.sorted(by: { (next[$0] ?? 0) > (next[$1] ?? 0) }) {
            if apps[pid] == nil, lookups < 6, (next[pid] ?? 0) > 0 {
                lookups += 1
                if let found = NSRunningApplication(processIdentifier: pid) { apps[pid] = found }
            }
            if apps[pid] != nil { appOwners.append(pid) } else { serviceOwners.append(pid) }
        }

        func values(_ pid: pid_t) -> [Double] {
            let network = networkByOwner[pid].map { $0.in + $0.out } ?? 0
            return [next[pid] ?? 0, nextCPU[pid] ?? 0, Double(memoryByOwner[pid] ?? 0), network]
        }
        /// Die stärksten n je Kennzahl; nur deren Namen und Symbole werden aufgelöst.
        func leaders(_ owners: [pid_t], _ count: Int) -> [pid_t] {
            var chosen: Set<pid_t> = []
            for index in 0..<4 {
                let ranked = owners.map { ($0, values($0)[index]) }.filter { $0.1 > 0 }
                for (pid, _) in ranked.sorted(by: { $0.1 > $1.1 }).prefix(count) { chosen.insert(pid) }
            }
            return Array(chosen)
        }

        var sample = PowerSample()
        sample.total = next.values.reduce(0, +)
        sample.reusedPids = reused
        if collectProcesses {
            sample.processes = processes
            for pid in appOwners { sample.appNames[pid] = apps[pid]?.localizedName ?? Self.processName(pid) }
        }
        for pid in leaders(appOwners, 8) {
            guard let app = apps[pid] else { continue }
            if iconCache[pid] == nil, let icon = app.icon { iconCache[pid] = smallAppIcon(icon) }
            sample.apps.append(AppPower(id: pid,
                                        name: app.localizedName ?? Self.processName(pid),
                                        app: app, icon: iconCache[pid], watts: next[pid] ?? 0,
                                        cpu: nextCPU[pid] ?? 0, memory: memoryByOwner[pid] ?? 0,
                                        processes: processCount[pid] ?? 1,
                                        networkIn: networkByOwner[pid]?.in ?? 0,
                                        networkOut: networkByOwner[pid]?.out ?? 0))
        }
        for pid in serviceOwners {
            sample.servicesTotal = AppPower(
                id: -1, name: tr("Hintergrunddienste", "Background Services"), app: nil, icon: nil,
                watts: sample.servicesTotal.watts + (next[pid] ?? 0),
                cpu: sample.servicesTotal.cpu + (nextCPU[pid] ?? 0),
                memory: sample.servicesTotal.memory + (memoryByOwner[pid] ?? 0),
                processes: sample.servicesTotal.processes + (processCount[pid] ?? 1),
                networkIn: sample.servicesTotal.networkIn + (networkByOwner[pid]?.in ?? 0),
                networkOut: sample.servicesTotal.networkOut + (networkByOwner[pid]?.out ?? 0))
        }
        sample.servicesTotal.processes -= 1
        for pid in leaders(serviceOwners, 5) {
            var name = Self.processName(pid)
            if name.hasPrefix("com.apple.") { name.removeFirst("com.apple.".count) }
            sample.services.append(AppPower(id: pid, name: name, app: nil, icon: nil,
                                            watts: next[pid] ?? 0, cpu: nextCPU[pid] ?? 0,
                                            memory: memoryByOwner[pid] ?? 0,
                                            processes: processCount[pid] ?? 1,
                                            networkIn: networkByOwner[pid]?.in ?? 0,
                                            networkOut: networkByOwner[pid]?.out ?? 0))
        }
        iconCache = iconCache.filter { entry in sample.apps.contains { $0.id == entry.key } }
        return sample
    }

    /// Zuständige App eines Prozesses; Kommandozeilen-Prozesse werden über die
    /// Elternkette der App zugeordnet, aus der sie gestartet wurden.
    private func owner(of pid: pid_t, apps: [pid_t: NSRunningApplication]) -> pid_t {
        if let cached = ownerCache[pid] { return cached }
        let found = resolveOwner(of: pid, apps: apps)
        ownerCache[pid] = found
        return found
    }

    private func resolveOwner(of pid: pid_t, apps: [pid_t: NSRunningApplication]) -> pid_t {
        let first = responsible(pid)
        var current = first
        for _ in 0..<12 {
            if apps[current] != nil { return current }
            let parent = Self.parentPid(current)
            guard parent > 1 else { break }
            current = responsible(parent)
        }
        return first
    }

    private func responsible(_ pid: pid_t) -> pid_t {
        if let known = helperOwners[pid] { return known }
        guard let fn = responsiblePid else { return pid }
        let owner = fn(pid)
        return owner > 0 ? owner : pid
    }

    /// Kernel-Prozessinfo; funktioniert im Gegensatz zu libproc auch für Root-Prozesse.
    static func kinfo(_ pid: pid_t) -> kinfo_proc? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info
    }

    /// Startzeit eines Prozesses laut Kernel.
    private static func startTime(_ pid: pid_t) -> Date? {
        kinfo(pid).map {
            let time = $0.kp_proc.p_un.__p_starttime
            return Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_usec) / 1e6)
        }
    }

    private static func parentPid(_ pid: pid_t) -> pid_t {
        kinfo(pid)?.kp_eproc.e_ppid ?? 0
    }

    private static func allPids() -> [pid_t] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) + 64)
        let filled = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard filled > 0 else { return [] }
        return pids.prefix(Int(filled)).filter { $0 > 0 }
    }

    private static func counters(_ pid: pid_t) -> ProcessCounters? {
        var info = rusage_info_v6()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V6, $0)
            }
        }
        guard result == 0 else { return nil }
        return ProcessCounters(energy: info.ri_energy_nj,
                               cpuTicks: info.ri_user_time + info.ri_system_time,
                               memory: info.ri_phys_footprint)
    }

    static func processName(_ pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 256)
        proc_name(pid, &buffer, UInt32(buffer.count))
        var name = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) },
                          as: UTF8.self)
        if name.isEmpty, let info = kinfo(pid) {
            name = withUnsafePointer(to: info.kp_proc.p_comm) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXCOMLEN) + 1) {
                    String(cString: $0)
                }
            }
        }
        return name.isEmpty ? "PID \(pid)" : name
    }
}

/// Gesamtleistung und Akkuzustand laut Akku-Telemetrie (nur Laptops).
struct PowerStatus {
    struct Battery {
        let percent: Int
        let charging: Bool
        let external: Bool
        let watts: Double
        /// Restlaufzeit bzw. Zeit bis voll, falls das System sie schon kennt.
        let minutes: Int?
        /// Energieinhalt in Wh: voll, aktuell, im Neuzustand (aus den Rohwerten in mAh).
        var fullWattHours: Double?
        var remainingWattHours: Double?
        var designWattHours: Double?
        var cycles: Int?

        /// Kapazität im Verhältnis zum Neuzustand, z. B. 0,92.
        var health: Double? {
            guard let fullWattHours, let designWattHours, designWattHours > 0 else { return nil }
            return fullWattHours / designWattHours
        }
    }

    /// Aufsummierte Zähler der Telemetrie (mW je Zählschritt, ein Schritt je Sekunde).
    struct Telemetry {
        var load: UInt64
        var loadCount: UInt64
        var input: UInt64
    }

    /// Leistung des ganzen Macs. Frisch gelesen ist das der letzte Sekundenwert der Telemetrie,
    /// den macOS nur etwa einmal pro Minute erneuert; `PowerMeter` ersetzt ihn durch den
    /// Mittelwert seit der vorigen Aktualisierung.
    var systemWatts: Double?
    /// Leistung, die aus dem Netzteil kommt; 0 im Akkubetrieb, nil ohne Telemetrie.
    var powerIn: Double?
    /// true, wenn `systemWatts` ein Mittelwert aus den Zählern ist und kein Sekundenwert.
    var averaged = false
    var telemetry: Telemetry?
    var battery: Battery?

    static func read(includeBattery: Bool = true) -> PowerStatus {
        var status = PowerStatus()
        let service = IOServiceGetMatchingService(kIOMainPortDefault,
                                                  IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return status }
        defer { IOObjectRelease(service) }
        func property(_ key: String) -> Any? {
            IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue()
        }

        if let telemetry = property("PowerTelemetryData") as? [String: Any],
           let milliwatts = (telemetry["SystemLoad"] as? NSNumber)?.doubleValue, milliwatts > 0 {
            status.systemWatts = milliwatts / 1000
            status.powerIn = ((telemetry["SystemPowerIn"] as? NSNumber)?.doubleValue ?? 0) / 1000
            if let load = (telemetry["AccumulatedSystemLoad"] as? NSNumber)?.uint64Value,
               let count = (telemetry["SystemLoadAccumulatorCount"] as? NSNumber)?.uint64Value {
                status.telemetry = Telemetry(
                    load: load, loadCount: count,
                    input: (telemetry["AccumulatedSystemPowerIn"] as? NSNumber)?.uint64Value ?? 0)
            }
        }
        guard includeBattery,
              let percent = (property("CurrentCapacity") as? NSNumber)?.intValue
        else { return status }

        let milliamps = (property("Amperage") as? NSNumber)?.int64Value ?? 0
        let millivolts = (property("Voltage") as? NSNumber)?.int64Value ?? 0
        let minutes = (property("TimeRemaining") as? NSNumber)?.intValue ?? 0
        var battery = Battery(
            percent: percent,
            charging: property("IsCharging") as? Bool ?? false,
            external: property("ExternalConnected") as? Bool ?? false,
            watts: abs(Double(milliamps) * Double(millivolts)) / 1e6,
            minutes: minutes > 0 && minutes < 6000 ? minutes : nil)

        // Rohwerte in mAh; in Wh über die Nennspannung (3,85 V je Zelle, Zellen aus der
        // gemessenen Spannung). Die Messspannung schwankt mit Ladung und Last.
        if let data = property("BatteryData") as? [String: Any], millivolts > 0 {
            func milliampHours(_ key: String) -> Double? {
                guard let value = (data[key] as? NSNumber)?.doubleValue, value > 0 else { return nil }
                return value
            }
            let cells = max(1, (Double(millivolts) / 1000 / 3.8).rounded())
            let volts = cells * 3.85
            battery.fullWattHours = milliampHours("AppleRawMaxCapacity").map { $0 * volts / 1000 }
            battery.remainingWattHours = milliampHours("AppleRawCurrentCapacity").map { $0 * volts / 1000 }
            battery.designWattHours = milliampHours("DesignCapacity").map { $0 * volts / 1000 }
        }
        battery.cycles = (property("CycleCount") as? NSNumber)?.intValue
        status.battery = battery
        return status
    }
}

/// Bildet aus den aufsummierten Zählern der Telemetrie die mittlere Leistung.
///
/// macOS erneuert die Telemetrie nur etwa einmal pro Minute. Der Einzelwert darin ist die
/// Leistung einer Sekunde und schwankt stark (gemessen 14,2 W, während das Minutenmittel
/// 5,7 W war); als „Leistung jetzt“ oder als Mittel eines Verlaufspunkts taugt er nicht.
/// Die Zähler daneben summieren jede Sekunde auf: Ihre Differenz ist das exakte Mittel der
/// Zeit zwischen zwei Aktualisierungen. Bis zur nächsten Aktualisierung gilt das letzte Mittel.
struct PowerMeter {
    private var last: PowerStatus.Telemetry?
    private var mean: (system: Double, input: Double)?

    /// Ersetzt die Sekundenwerte in `status` durch das Mittel, sobald eines vorliegt.
    mutating func apply(_ status: inout PowerStatus) {
        guard let now = status.telemetry else { return }
        if let last {
            if now.loadCount > last.loadCount, now.load >= last.load {
                let steps = Double(now.loadCount - last.loadCount)
                let system = Double(now.load - last.load) / steps / 1000
                // Der Netzteil-Zähler steht im Akkubetrieb still; geteilt wird durch die Schritte
                // des ganzen Intervalls, damit ein teils eingestecktes Netzteil richtig mittelt.
                let input = now.input >= last.input ? Double(now.input - last.input) / steps / 1000 : 0
                // Unplausibles (Zählerfehler) verwerfen und beim Sekundenwert bleiben.
                mean = system > 0 && system < 500 ? (system, input) : nil
            } else if now.loadCount < last.loadCount {
                mean = nil   // Zähler neu gestartet
            }
        }
        last = now
        if let mean {
            status.systemWatts = mean.system
            status.powerIn = mean.input
            status.averaged = true
        }
    }
}
