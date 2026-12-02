import Foundation

/// Sprache der Oberfläche: Deutsch, wenn das System Deutsch bevorzugt, sonst Englisch.
///
/// Die App meldet beide Sprachen an (de.lproj, en.lproj, Entwicklungssprache Englisch);
/// macOS wählt daraus anhand der bevorzugten Sprachen des Nutzers. Zahlen, Uhrzeiten und
/// Datumsangaben folgen davon unabhängig dem Regionalformat (`Locale.current`).
enum UILanguage {
    static let isGerman: Bool = {
        // Für den Prüfstand ohne App-Bundle: TACHO_LANGUAGE=de oder en.
        if let forced = ProcessInfo.processInfo.environment["TACHO_LANGUAGE"] { return forced.hasPrefix("de") }
        let chosen = Bundle.main.preferredLocalizations.first { $0 == "de" || $0 == "en" }
            ?? Locale.preferredLanguages.first ?? "en"
        return chosen.hasPrefix("de")
    }()
}

/// Text in der Sprache der Oberfläche. Beide Fassungen stehen nebeneinander, damit jede
/// Sprache ihre eigene Satzstellung behält (Interpolationen werden je Sprache gebaut).
@inline(__always)
func tr(_ german: String, _ english: String) -> String {
    UILanguage.isGerman ? german : english
}

/// Prozentzeichen nach der Zahl: deutsch „42 %“ (geschütztes Leerzeichen), englisch „42%“.
let percentSign: String = UILanguage.isGerman ? "\u{00A0}%" : "%"
