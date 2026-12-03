import Foundation
import IOKit.pwr_mgt

/// Ergebnis eines Hilfsprogramms (pmset, osascript).
struct RunResult: Sendable {
    let status: Int32
    let output: String
    let error: String

    /// Die Passwortabfrage wurde mit „Abbrechen“ geschlossen (AppleScript-Fehler -128).
    var cancelled: Bool { error.contains("-128") }
    var succeeded: Bool { status == 0 }
}

/// Text für ein doppeltes Anführungszeichen in einem AppleScript-Stringliteral escapen,
/// damit weder „\" noch „\\“ das Literal beenden oder ein Zeichen auslassen können.
func appleScriptEscaped(_ text: String) -> String {
    text.replacingOccurrences(of: "\\", with: "\\\\")
        .replacingOccurrences(of: "\"", with: "\\\"")
}

/// Steuert die beiden Ruhezustand-Schalter.
@MainActor
final class SleepController: ObservableObject {
    /// true = Mac darf bei Inaktivität einschlafen (Normalzustand).
    @Published private(set) var idleSleepAllowed = true
    /// Zeitpunkt, zu dem das Wachhalten automatisch endet; nil = unbegrenzt.
    @Published private(set) var awakeUntil: Date?
    /// Seit wann der Mac wach gehalten wird; nil = nicht wach gehalten.
    @Published private(set) var awakeSince: Date?
    /// Gewählte Dauer des Wachhaltens in Stunden; 0 = bis zum Ausschalten.
    @Published var awakeHours: Int {
        didSet {
            UserDefaults.standard.set(awakeHours, forKey: "awakeHours")
            if !idleSleepAllowed { scheduleExpiry() }
        }
    }
    /// Gesetzt, wenn sich das Wachhalten nicht einschalten ließ.
    @Published private(set) var awakeFailed = false
    /// true = Zuklappen versetzt den Mac in den Ruhezustand (Normalzustand).
    @Published private(set) var lidSleepEnabled = true
    @Published private(set) var lidChangePending = false
    /// Gesetzt, wenn pmset fehlschlug (nicht bei „Abbrechen“); bleibt bis zum nächsten Versuch.
    @Published private(set) var lidChangeFailed = false

    private var assertion: IOPMAssertionID = 0
    private var expiry: Timer?

    init() {
        awakeHours = UserDefaults.standard.integer(forKey: "awakeHours")
        // Gleich beim Start lesen: Das Symbol in der Menüleiste zeigt den Zustand, auch bevor
        // das Fenster je geöffnet wurde.
        refresh()
    }

    // MARK: Automatischer Ruhezustand – braucht keine Admin-Rechte, gilt solange die App läuft.

    func setIdleSleepAllowed(_ allowed: Bool) {
        awakeFailed = false
        if allowed {
            if assertion != 0 { IOPMAssertionRelease(assertion) }
            assertion = 0
            expiry?.invalidate()
            expiry = nil
            awakeUntil = nil
            awakeSince = nil
            idleSleepAllowed = true
        } else if assertion == 0 {
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                tr("Tacho hält den Mac wach", "Tacho is keeping the Mac awake") as CFString,
                &assertion)
            guard result == kIOReturnSuccess else {
                assertion = 0
                awakeFailed = true
                return
            }
            idleSleepAllowed = false
            awakeSince = Date()
            scheduleExpiry()
        }
    }

    private func scheduleExpiry() {
        expiry?.invalidate()
        expiry = nil
        guard awakeHours > 0 else {
            awakeUntil = nil
            return
        }
        let until = Date().addingTimeInterval(Double(awakeHours) * 3600)
        awakeUntil = until
        // Der Timer läuft auf dem Main-RunLoop, also auf dem Main-Actor.
        let timer = Timer(fire: until, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.setIdleSleepAllowed(true) }
        }
        timer.tolerance = 30
        RunLoop.main.add(timer, forMode: .common)
        expiry = timer
    }

    // MARK: Ruhezustand bei zugeklapptem Deckel – systemweite pmset-Einstellung, braucht Admin-Passwort.

    func setLidSleepEnabled(_ enabled: Bool) {
        guard !lidChangePending else { return }
        lidChangePending = true
        lidChangeFailed = false
        let prompt = enabled
            ? tr("Tacho möchte den Ruhezustand beim Zuklappen wieder einschalten.",
                 "Tacho wants to let the Mac sleep again when the lid is closed.")
            : tr("Tacho möchte den Ruhezustand beim Zuklappen ausschalten.",
                 "Tacho wants to keep the Mac running when the lid is closed.")
        let script = "do shell script \"/usr/bin/pmset -a disablesleep \(enabled ? 0 : 1)\" "
            + "with prompt \"\(appleScriptEscaped(prompt))\" with administrator privileges"
        Self.run("/usr/bin/osascript", ["-e", script]) { [weak self] result in
            guard let self else { return }
            self.lidChangePending = false
            self.lidChangeFailed = !result.succeeded && !result.cancelled
            self.refresh()
        }
    }

    /// Wird bei jedem Öffnen des Fensters aufgerufen.
    func refresh() {
        // Timer pausieren im Ruhezustand – abgelaufene Fristen hier nachholen.
        if let until = awakeUntil, until <= Date() { setIdleSleepAllowed(true) }
        Self.run("/usr/bin/pmset", ["-g"]) { [weak self] result in
            let disabled = result.output.range(of: #"SleepDisabled\s+1"#,
                                               options: .regularExpression) != nil
            self?.lidSleepEnabled = !disabled
        }
    }

    /// Führt ein Programm im Hintergrund aus und meldet das Ergebnis auf dem Main-Actor.
    nonisolated static func run(_ path: String, _ arguments: [String],
                                completion: @escaping @MainActor @Sendable (RunResult) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe
            var result = RunResult(status: -1, output: "", error: "")
            if (try? process.run()) != nil {
                // Fehlerausgabe ist kurz; Standardausgabe zuerst lesen, damit nichts blockiert.
                let out = outPipe.fileHandleForReading.readDataToEndOfFile()
                let err = errPipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                result = RunResult(status: process.terminationStatus,
                                   output: String(decoding: out, as: UTF8.self),
                                   error: String(decoding: err, as: UTF8.self))
            }
            DispatchQueue.main.async { completion(result) }
        }
    }
}
