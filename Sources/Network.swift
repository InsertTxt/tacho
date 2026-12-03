import Darwin
import Foundation

/// Netzwerkzähler eines Prozesses in Byte.
struct NetworkCounters: Sendable {
    var received: UInt64
    var sent: UInt64
}

/// Stand der Netzwerkzähler aller Prozesse zu einem Zeitpunkt.
struct NetworkSnapshot: Sendable {
    /// Zeitpunkt der letzten Tabelle von nettop (Betriebszeit in Nanosekunden).
    var time: UInt64
    /// Byte je Prozess, seit der Monitor läuft; die Zähler steigen nur.
    var counters: [pid_t: NetworkCounters]
}

/// Verkehr je Prozess nach außen, gezählt von einem dauerhaft laufenden nettop.
///
/// Ein einzelner Aufruf von nettop zeigt nur die gerade offenen Verbindungen: Was sich zwischen
/// zwei Messungen öffnet und wieder schließt, fehlte (gemessen kam so nur ein Viertel bis die
/// Hälfte des Verkehrs bei den Apps an). Ein laufendes nettop führt die Zähler je Prozess über
/// geschlossene Verbindungen hinweg fort. Nicht zuordnen lässt sich weiterhin, was ein Prozess
/// überträgt, der zwischen zwei Messungen startet und endet.
///
/// nettop hängt an einem Pseudo-Terminal. Für die Ausgabe, weil es in eine Pipe blockweise
/// puffert (eine Tabelle käme erst nach Minuten an); für die Eingabe, weil es mit /dev/null
/// als Eingabe in einer Dauerschleife über einen ganzen Kern verbraucht (gemessen), mit einem
/// Terminal dagegen fast nichts (0,02 s CPU in 12 s). Es braucht keine Root-Rechte.
///
/// Gestartet wird es über eine Shell als Aufsicht: Sie wartet an einer Pipe, deren anderes Ende
/// Tacho hält, und beendet nettop, sobald dieses Ende schließt – also auch, wenn Tacho abstürzt
/// oder hart beendet wird. Von allein endete nettop dann nicht.
final class NetworkMonitor: @unchecked Sendable {
    static let shared = NetworkMonitor()

    private let lock = NSLock()
    private var totals: [pid_t: NetworkCounters] = [:]
    /// Wann ein Prozess zuletzt in einer Tabelle stand; danach richtet sich das Aufräumen.
    private var lastSeen: [pid_t: UInt64] = [:]
    private var tableTime: UInt64 = 0
    /// Abstand der Tabellen in Sekunden: 2 bei offenem Fenster, sonst 30.
    private var interval = 30
    private var child: pid_t = 0
    /// Schreibende der Pipe zur Aufsicht; es zu schließen beendet nettop.
    private var control: Int32 = -1
    /// Zählt bei jedem Start hoch; ein beendeter Leser räumt nur seinen eigenen Lauf ab.
    private var run = 0
    private var lastStart: UInt64 = 0

    /// Einträge von Prozessen, die so lange in keiner Tabelle mehr standen, werden verworfen.
    private static let retention: UInt64 = 300 * 1_000_000_000
    /// Frühestens so lange nach einem Start wird nettop erneut gestartet (falls es abbricht).
    private static let restartDelay: UInt64 = 20 * 1_000_000_000

    /// Abstand der Tabellen. Ein Wechsel startet nettop neu; die Zähler bleiben erhalten.
    func setInterval(_ seconds: Int) {
        lock.lock()
        defer { lock.unlock() }
        guard seconds != interval else { return }
        interval = seconds
        guard child != 0 else { return }
        end()
        start()
    }

    /// Aktueller Stand; startet nettop beim ersten Aufruf. nil, bis die erste Tabelle da ist.
    func snapshot() -> NetworkSnapshot? {
        lock.lock()
        defer { lock.unlock() }
        if child == 0 { start() }
        return tableTime == 0 ? nil : NetworkSnapshot(time: tableTime, counters: totals)
    }

    /// Beendet nettop (beim Beenden der App).
    func stop() {
        lock.lock()
        defer { lock.unlock() }
        end()
    }

    /// Beendet den laufenden nettop über die Aufsicht; der Aufrufer hält die Sperre.
    private func end() {
        if control >= 0 { close(control) }
        control = -1
        child = 0
        run += 1
    }

    /// Startet nettop; der Aufrufer hält die Sperre.
    private func start() {
        let now = DispatchTime.now().uptimeNanoseconds
        // Bricht nettop von selbst ab, nicht in Dauerschleife neu starten.
        guard lastStart == 0 || now - lastStart >= Self.restartDelay || interval != startedInterval else { return }
        var master: Int32 = 0
        var slave: Int32 = 0
        guard openpty(&master, &slave, nil, nil, nil) == 0 else { return }
        var pipeEnds: [Int32] = [0, 0]
        guard pipe(&pipeEnds) == 0 else {
            close(master)
            close(slave)
            return
        }
        // Nichts davon an andere Hilfsprogramme vererben: Ein fremder Prozess mit dem
        // Schreibende der Pipe hielte nettop am Leben.
        for descriptor in [master, slave, pipeEnds[0], pipeEnds[1]] {
            _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
        }
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_adddup2(&actions, pipeEnds[0], STDIN_FILENO)
        posix_spawn_file_actions_adddup2(&actions, slave, STDOUT_FILENO)
        posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_adddup2(&actions, slave, 3)

        // nettop im Hintergrund mit dem Terminal (Deskriptor 3) als Eingabe; `read` kehrt
        // zurück, wenn Tacho sein Ende der Pipe schließt oder nicht mehr läuft.
        // SIGKILL statt SIGTERM: In seiner Startphase überging nettop SIGTERM (gemessen) und
        // lief dann ohne Aufsicht weiter. Es hält keinen Zustand, der ein Aufräumen bräuchte.
        // Intervall als benannter Parameter $1, nicht interpoliert: So landet kein Wert
        // ungeprüft in der Shell-Zeile.
        let script = "/usr/bin/nettop -P -L 0 -s \"$1\" -x -n -t external -J bytes_in,bytes_out <&3 & "
            + "read line; kill -9 $!"
        let arguments = ["/bin/sh", "-c", script, "sh", String(interval)]
        var argv: [UnsafeMutablePointer<CChar>?] = arguments.map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        var env: [UnsafeMutablePointer<CChar>?] = [nil]
        var pid: pid_t = 0
        let spawned = posix_spawn(&pid, arguments[0], &actions, nil, &argv, &env)
        close(slave)
        close(pipeEnds[0])
        guard spawned == 0 else {
            close(master)
            close(pipeEnds[1])
            return
        }
        child = pid
        control = pipeEnds[1]
        run += 1
        lastStart = now
        startedInterval = interval
        let run = run
        let descriptor = master
        let started = pid
        let thread = Thread { [self] in read(descriptor, child: started, run: run) }
        thread.name = "Tacho nettop"
        thread.qualityOfService = .utility
        thread.start()
    }

    private var startedInterval = 0

    /// Liest die Tabellen eines Laufs, bis nettop endet. Läuft auf einem eigenen Thread.
    private func read(_ descriptor: Int32, child pid: pid_t, run: Int) {
        // Zählerstände dieses Laufs je Prozess. Die erste Tabelle ist nur der Ausgangsstand:
        // Sie enthält, was die offenen Verbindungen schon vor dem Start übertragen haben.
        var seen: [pid_t: NetworkCounters] = [:]
        var tables = 0
        var pending = [UInt8]()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            let count = Darwin.read(descriptor, &buffer, buffer.count)
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else { break }
            pending.append(contentsOf: buffer[..<count])
            guard let end = pending.lastIndex(of: UInt8(ascii: "\n")) else { continue }
            let text = String(decoding: pending[...end], as: UTF8.self)
            pending.removeSubrange(...end)
            let now = DispatchTime.now().uptimeNanoseconds

            lock.lock()
            guard run == self.run else {
                lock.unlock()
                break
            }
            for line in text.split(whereSeparator: \.isNewline) {
                let fields = line.split(separator: ",", omittingEmptySubsequences: false)
                guard fields.count >= 3 else { continue }
                if fields[1] == "bytes_in" {
                    tables += 1
                    tableTime = now
                    for (pid, time) in lastSeen where now - time > Self.retention {
                        lastSeen[pid] = nil
                        totals[pid] = nil
                    }
                    continue
                }
                guard let dot = fields[0].lastIndex(of: "."),
                      let pid = pid_t(fields[0][fields[0].index(after: dot)...]),
                      let received = UInt64(fields[1]), let sent = UInt64(fields[2]) else { continue }
                let current = NetworkCounters(received: received, sent: sent)
                defer { seen[pid] = current }
                lastSeen[pid] = now
                guard tables > 1 else { continue }
                // Ohne Vorwert: Zeile neu in diesem Lauf, alles darin ist seit dem Start geflossen.
                // Kleiner als der Vorwert: PID neu vergeben, der Zähler beginnt von vorn.
                let previous = seen[pid] ?? NetworkCounters(received: 0, sent: 0)
                var total = totals[pid] ?? NetworkCounters(received: 0, sent: 0)
                total.received += received >= previous.received ? received - previous.received : received
                total.sent += sent >= previous.sent ? sent - previous.sent : sent
                totals[pid] = total
            }
            lock.unlock()
        }
        close(descriptor)
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0 && errno == EINTR {}
        lock.lock()
        if run == self.run {
            // nettop ist von selbst geendet: Aufsicht abräumen, der nächste Abruf startet neu.
            if control >= 0 { close(control) }
            control = -1
            child = 0
        }
        lock.unlock()
    }
}
