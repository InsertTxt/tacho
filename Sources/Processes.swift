import Darwin
import Foundation

/// Werte eines Prozesses in einer Messung (nur für den Verlauf erhoben).
struct ProcessSample: Sendable {
    let pid: pid_t
    /// Zuständige App bzw. zuständiger Dienst (PID).
    let owner: pid_t
    /// Mittel über das Messintervall; 1,0 = ein voll ausgelasteter Kern.
    let cpu: Double
    let watts: Double
    let memory: UInt64
    /// CPU-Zeit seit dem Prozessstart in Sekunden.
    let cpuTime: Double
    /// Netzwerk nach außen, Byte pro Sekunde.
    var networkIn: Double = 0
    var networkOut: Double = 0
}

/// Was sich für eine PID nicht ändert: Name, Startzeit, Nutzer. Der Elternprozess
/// ändert sich nur, wenn er endet; das genügt für die Herkunftsangabe.
struct ProcessMeta {
    let name: String
    let parent: pid_t
    let start: Date?
    let uid: uid_t
}

/// Zwischenspeicher für Prozessdaten, damit nicht jede Messung hunderte sysctl-Aufrufe macht.
final class ProcessDirectory {
    private var cache: [pid_t: ProcessMeta] = [:]
    private var paths: [pid_t: String] = [:]

    func meta(_ pid: pid_t) -> ProcessMeta {
        if let known = cache[pid] { return known }
        let meta = Self.read(pid)
        cache[pid] = meta
        return meta
    }

    /// Frisch gelesen, ohne Zwischenspeicher (vor dem Beenden: PID noch derselbe Prozess?).
    static func read(_ pid: pid_t) -> ProcessMeta {
        let info = EnergySampler.kinfo(pid)
        let start = info.map {
            let time = $0.kp_proc.p_un.__p_starttime
            return Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_usec) / 1e6)
        }
        return ProcessMeta(name: EnergySampler.processName(pid),
                           parent: info?.kp_eproc.e_ppid ?? 0,
                           start: start,
                           uid: info?.kp_eproc.e_ucred.cr_uid ?? 0)
    }

    /// Pfad der ausführbaren Datei (nur für eigene Prozesse lesbar).
    func path(_ pid: pid_t) -> String? {
        if let known = paths[pid] { return known }
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        let path = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        paths[pid] = path
        return path
    }

    /// Einträge von PIDs verwerfen, die an einen neuen Prozess gegangen sind.
    func forget(_ pids: Set<pid_t>) {
        for pid in pids {
            cache[pid] = nil
            paths[pid] = nil
        }
    }

    /// Einträge beendeter Prozesse verwerfen.
    func prune(keeping alive: Set<pid_t>) {
        cache = cache.filter { alive.contains($0.key) }
        paths = paths.filter { alive.contains($0.key) }
    }
}

/// Gleichnamige Prozesse einer App, zusammengefasst („22× python“).
struct ProcessGroup: Identifiable {
    let name: String
    var pids: [pid_t] = []
    /// Davon gerade rechnend (mindestens 2 % eines Kerns), wie beim Hinweis „Dauerläufer“.
    var busy = 0
    var cpu = 0.0
    var watts = 0.0
    var memory: UInt64 = 0
    var network = 0.0
    /// Start des ältesten Prozesses der Gruppe.
    var start: Date?
    /// Nächster aussagekräftiger Vorfahr, etwa „claude“ für Python-Prozesse aus Claude Code.
    var origin: String?
    var path: String?
    /// Alle Prozesse gehören dem angemeldeten Nutzer und lassen sich beenden.
    var ownProcesses = true

    var id: String { name }
    var count: Int { pids.count }

    func value(_ metric: Metric) -> Double {
        switch metric {
        case .power: watts
        case .cpu: cpu
        case .memory: Double(memory)
        case .network: network
        }
    }
}

enum ProcessGroups {
    /// Zwischenglieder, die als Herkunft nichts aussagen.
    private static let shells: Set<String> = ["zsh", "-zsh", "bash", "-bash", "sh", "fish", "login",
                                              "env", "tmux", "screen", "sudo", "caffeinate"]

    /// Prozesse nach Namen gruppiert, nach der Kennzahl sortiert.
    static func make(_ processes: [ProcessSample], owner: String?, metric: Metric,
                     directory: ProcessDirectory) -> [ProcessGroup] {
        var groups: [String: ProcessGroup] = [:]
        let me = getuid()
        for process in processes {
            let meta = directory.meta(process.pid)
            var group = groups[meta.name] ?? ProcessGroup(name: meta.name)
            group.pids.append(process.pid)
            if process.cpu >= 0.02 { group.busy += 1 }
            group.cpu += process.cpu
            group.watts += process.watts
            group.memory += process.memory
            group.network += process.networkIn + process.networkOut
            if let start = meta.start, start < group.start ?? .distantFuture {
                group.start = start
                group.origin = origin(of: process.pid, name: meta.name, owner: owner, directory: directory)
            }
            if meta.uid != me { group.ownProcesses = false }
            groups[meta.name] = group
        }
        return groups.values
            .map { group in
                var group = group
                group.path = group.pids.first.flatMap { directory.path($0) }
                return group
            }
            .sorted { $0.value(metric) > $1.value(metric) }
    }

    /// Vorfahren durchgehen, Shells und gleichnamige Eltern überspringen. Ist der
    /// Vorfahr die App selbst, braucht es keine Angabe.
    private static func origin(of pid: pid_t, name: String, owner: String?,
                               directory: ProcessDirectory) -> String? {
        var current = directory.meta(pid).parent
        for _ in 0..<10 {
            guard current > 1 else { return nil }
            let meta = directory.meta(current)
            // Vorfahr existiert nicht mehr (veraltete Eltern-PID): keine Herkunft statt „aus PID 4711“.
            guard meta.start != nil else { return nil }
            if meta.name != name, !shells.contains(meta.name) {
                return meta.name == owner ? nil : meta.name
            }
            current = meta.parent
        }
        return nil
    }
}

/// Gleichnamige Prozesse einer App, die seit einiger Zeit zusammen viel rechnen.
struct RunnerGroup: Identifiable {
    let id: String
    /// App, der die Prozesse zugerechnet werden; nil = Hintergrunddienst.
    let owner: String?
    let name: String
    let count: Int
    /// Summe in Kernen.
    let cpu: Double
    let memory: UInt64
    let since: Date
}

/// Verfolgt, seit wann Prozessgruppen viel rechnen. Gruppiert wird, weil bei voller
/// Auslastung viele gleichartige Prozesse je nur einen Bruchteil eines Kerns bekommen:
/// 22 Python-Prozesse zu je 44 % fallen bei „ein Prozess über 80 %“ durch.
struct RunnerTracker {
    /// Ab dieser Last (Kerne) gilt eine Gruppe als rechnend, unter `release` nicht mehr.
    static let threshold = 0.8
    static let release = 0.5

    private var since: [String: Date] = [:]

    mutating func update(_ processes: [ProcessSample], appNames: [pid_t: String],
                         directory: ProcessDirectory, now: Date, interval: TimeInterval) -> [RunnerGroup] {
        struct Sum {
            var owner: pid_t
            var name: String
            var count = 0
            var cpu = 0.0
            var cpuTime = 0.0
            var memory: UInt64 = 0
            var start: Date?
        }
        var sums: [String: Sum] = [:]
        for process in processes where process.cpu >= 0.02 && process.pid > 0 {
            let meta = directory.meta(process.pid)
            let key = "\(process.owner)|\(meta.name)"
            var sum = sums[key] ?? Sum(owner: process.owner, name: meta.name)
            sum.count += 1
            sum.cpu += process.cpu
            sum.cpuTime += process.cpuTime
            sum.memory += process.memory
            if let start = meta.start, start < sum.start ?? .distantFuture { sum.start = start }
            sums[key] = sum
        }

        var next: [String: Date] = [:]
        for (key, sum) in sums {
            if let known = since[key], sum.cpu >= Self.release {
                next[key] = known
            } else if sum.cpu >= Self.threshold {
                // Neu erkannt: Hat die Gruppe seit ihrem Start im Schnitt so viel gerechnet,
                // gilt der Start als Beginn. So stimmt „seit“ auch nach einem Neustart von Tacho.
                var begin = now.addingTimeInterval(-interval)
                if let start = sum.start {
                    let age = now.timeIntervalSince(start)
                    if age > interval, sum.cpuTime / age >= Self.threshold { begin = start }
                }
                next[key] = begin
            }
        }
        since = next

        return next.compactMap { key, begin in
            guard let sum = sums[key] else { return nil }
            return RunnerGroup(id: key, owner: appNames[sum.owner], name: sum.name, count: sum.count,
                               cpu: sum.cpu, memory: sum.memory, since: begin)
        }
        .sorted { $0.cpu > $1.cpu }
    }
}

/// Laufzeit, so grob wie nötig: „40 s“, „12 Min.“, „2 Std. 5 Min.“, „15 Std.“, „3 Tagen“.
/// Bewusst nicht „2:05 Std.“, das sieht in einer Spalte wie eine Uhrzeit aus.
func processAge(_ seconds: TimeInterval) -> String {
    let minutes = Int(seconds / 60)
    if minutes < 1 { return "\(max(Int(seconds), 1))\u{00A0}s" }
    if minutes < 60 { return tr("\(minutes)\u{00A0}Min.", "\(minutes)\u{00A0}min") }
    if minutes < 10 * 60 {
        let rest = minutes % 60
        let hours = minutes / 60
        return rest > 0
            ? tr("\(hours)\u{00A0}Std. \(rest)\u{00A0}Min.", "\(hours)\u{00A0}h \(rest)\u{00A0}min")
            : tr("\(hours)\u{00A0}Std.", "\(hours)\u{00A0}h")
    }
    if minutes < 48 * 60 { return tr("\(minutes / 60)\u{00A0}Std.", "\(minutes / 60)\u{00A0}h") }
    return tr("\(minutes / 1440)\u{00A0}Tagen", "\(minutes / 1440)\u{00A0}days")
}
