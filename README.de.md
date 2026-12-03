# Tacho

**Wie stark arbeitet dein Mac gerade, und warum?** Tacho beantwortet das in der Menüleiste: Leistung, CPU, Speicher und Netzwerk, je App, mit 24-Stunden-Verlauf und Hinweisen in Klartext.

[English version](README.md)

## Screenshots

![Tacho in der Menüleiste, Übersicht geöffnet](assets/screenshots/menubar-overview.png)

![Detail Leistung: 1-Stunden-Verlauf, Hinweis mit konkreter Schätzung, Energieaufteilung](assets/screenshots/details-power.png)

![Detail Speicher: 24-Stunden-Verlauf mit Speicherdruck, Warnung, Treemap](assets/screenshots/details-memory.png)

![Detail CPU: Auslastung jedes Kerns der letzten 60 Sekunden](assets/screenshots/details-cpu.png)

Alle Screenshots sind mit fiktiven Daten simuliert.

## Wozu Tacho

Der Lüfter dreht auf, der Akku leert sich schneller als sonst, oder der Mac reagiert träge. Die Aktivitätsanzeige kann das erklären, ist aber ein großes Fenster voller Zahlen. Tacho ist einen Klick entfernt in der Menüleiste und beantwortet drei Fragen:

- **Was ist gerade los?** Eine große Zahl für die gewählte Kennzahl, darunter die Apps, die sie verursachen.
- **Seit wann?** Ein 24-Stunden-Verlauf zeigt, wann die Last begann und welche App dahintersteckt.
- **Was kann ich tun?** Kurze Hinweise in Klartext, jeweils mit einer konkreten Aktion, wo sie hilft. Zum Beispiel: „10 python-Prozesse aus Claude rechnen seit 12 Min. und belegen zusammen 9,4 von 10 Kernen.“ Oder: „Bei der Last der letzten 10 Minuten reicht der Akku noch 2:08 Std. Ohne Claude etwa 3:28 Std.“

Außerdem hält Tacho deinen Mac auf Wunsch wach, auch zugeklappt.

## Funktionen

**Menüleiste**
- Tacho-Symbol, auf Wunsch mit dem aktuellen Wert daneben: Leistung (W), CPU (%), Speicher (GB) oder Netzwerk (KB/s).
- Ein kleiner Punkt am Symbol zeigt, dass „Wach halten“ oder „Zugeklappt weiterlaufen“ an ist.

**Übersicht** (Klick auf das Symbol)
- Vier Kennzahlen: Leistung, CPU, Speicher, Netzwerk. Umschalten auch mit ⌘1 bis ⌘4.
- Die Apps mit dem größten Anteil, mit Anteilsbalken. Hilfsprozesse zählen zu ihrer App: Browser-Tabs zum Browser, Python-Prozesse aus einem Terminal zu diesem Terminal.
- Hintergrunddienste in einer aufklappbaren Zeile.
- Wenn etwas deine Aufmerksamkeit braucht, steht die wichtigste Warnung als eine Zeile da.
- Wach halten (1, 2, 4 Stunden oder unbegrenzt) und Zugeklappt weiterlaufen.

**Details** (Klick auf die große Zahl)
- Verlauf der letzten 15 Minuten, Stunde oder 24 Stunden, gestapelt nach App.
- Hinweise je Kennzahl. Zum Beispiel: Eine App hat 10 % einer Akkuladung verbraucht, Prozesse rechnen seit langem, der Mac drosselt wegen Wärme, der Speicher wird knapp, eine App wächst stetig im Speicher, eine App hat viele Daten übertragen.
- Eine Aufschlüsselung passend zur Kennzahl:
  - Leistung: wohin die Energie geht (Apps, Display und System, Akku lädt).
  - CPU: jeder Kern der letzten 60 Sekunden, nach Kernart getrennt, dazu die GPU.
  - Speicher: eine Treemap des gesamten Speichers bis hinunter zu den Prozessen.
  - Netzwerk: empfangen und gesendet je App.
- Je App ihre Prozesse, mit Laufzeit. Eigene Prozesse lassen sich beenden.

**Sonst**
- Englisch und Deutsch, je nach Systemsprache.
- Helles und dunkles Design, VoiceOver, „Bewegung reduzieren“.
- Optional **„Weniger Systemverbrauch“** (Einstellungen): Der 24-Stunden-Verlauf startet erst beim ersten Öffnen des Fensters, Hintergrund-Messungen (Menüleisten-Wert, nettop) laufen in größeren Abständen. Der Verbrauch im Hintergrund sinkt auf wenige Hundertstel Prozent eines Kerns.

## Datenschutz und Kosten

- **Kein Netzwerkzugriff, kein Konto, kein Tracking.** Der einzige netzwerkbezogene Code liest Verkehrszähler. Für die Werte je App lässt Tacho das Systemwerkzeug `nettop` als Kindprozess mitlaufen; es endet zusammen mit Tacho.
- **Nichts wird auf die Platte geschrieben.** Der 24-Stunden-Verlauf liegt nur im Arbeitsspeicher und ist nach einem Neustart weg.
- **Wenig Last** (gemessen auf einem MacBook mit M-Chip):
  - Etwa 0,05 % CPU im Hintergrund, mit Wert in der Menüleiste.
  - Etwa 1 % CPU bei offenem Fenster.
  - Etwa 35 MB Arbeitsspeicher.

## Voraussetzungen

- macOS 14 (Sonoma) oder neuer. Unter macOS 26 (Tahoe) nutzt das Fenster Liquid Glass, unter macOS 14 und 15 hat es einen schlichten Hintergrund.
- Mac mit Apple Silicon oder Intel — der macOS-13-Build ist eine Universal-Binary (arm64 + x86_64)

Tacho wird unter macOS 26 entwickelt und getestet. Es baut für macOS 14 und 15, ist dort aber noch nicht getestet. Rückmeldungen sind willkommen.

## Installation

### Herunterladen (ohne Werkzeuge)

1. `Tacho.zip` aus dem neuesten [Release](../../releases/latest) laden und entpacken.
2. `Tacho.app` in den Ordner „Programme“ ziehen und öffnen.
3. Beim ersten Öffnen meldet macOS, dass die App nicht überprüft werden kann. Tacho ist lokal signiert, aber nicht von Apple beglaubigt; das setzt ein kostenpflichtiges Entwicklerkonto voraus. Öffne Systemeinstellungen › Datenschutz & Sicherheit, scrolle nach unten und klicke auf **Dennoch öffnen**. Das ist nur einmal nötig.

### Aus dem Quellcode bauen

Zum Bauen brauchst du **Xcode 26**, auch für macOS 14 oder 15. Die Command Line Tools allein genügen nicht: Aktuelle SwiftUI-Eigenschaften wie `@State` sind Makros, deren Compiler-Plugin nur mit Xcode ausgeliefert wird.

```bash
git clone https://github.com/InsertTxt/tacho.git
cd tacho
./build.sh install
```

`build.sh install` baut die App, signiert sie lokal (ad hoc), kopiert sie nach `/Applications/Tacho.app` und startet sie. Weil du sie auf deinem eigenen Mac gebaut hast, blockiert Gatekeeper sie nicht.

- `./build.sh` baut nur, die App liegt dann in `build/Tacho.app`.
- `./build.sh release` packt sie zusätzlich als `build/Tacho.zip` für ein GitHub-Release.

### Optional: Systemprozesse messen

Ohne Hilfe lässt macOS eine App nur Energie, Rechenzeit und Speicher der Prozesse lesen, die dir gehören. Systemprozesse (WindowServer, kernel_task, Spotlight usw.) würden fehlen.

Um sie einzubeziehen, klick unten im Fenster auf **Systemprozesse anzeigen …** und gib einmal dein Administratorpasswort ein. Tacho installiert dann einen kleinen Helfer unter `/Library/PrivilegedHelperTools/local.tacho.helper`:

- **Minimal:** Er besteht aus rund 30 Zeilen C (`Helper/helper.c`). Er nimmt keine Argumente, liest keine Dateien und baut keine Netzwerkverbindung auf. Er gibt je Prozess eine Zeile aus (Energie, Rechenzeit, Speicher) und beendet sich.
- **Vor jedem Aufruf geprüft:** Tacho führt den Helfer nur aus, wenn er root gehört, anderen Nutzern keine Rechte gibt und bytegleich mit dem gebauten Helfer ist. Seine SHA-256-Prüfsumme ist in die App einkompiliert.
- **Jederzeit entfernbar:** über Einstellungen (Zahnrad) › Systemprozesse › Entfernen ….

### Bei der Anmeldung starten

Einschalten unter Einstellungen (Zahnrad) › **Bei der Anmeldung starten**.

## Gut zu wissen

- **Wach halten** nutzt eine normale Energie-Zusicherung von macOS. Es braucht kein Passwort und endet, wenn du Tacho beendest.
- **Zugeklappt weiterlaufen** ändert eine systemweite Einstellung (`pmset disablesleep`). Es braucht dein Administratorpasswort und **bleibt auch nach einem Neustart aktiv**, bis du es wieder ausschaltest. Ein zugeklapptes MacBook in einer Tasche kann warm werden. Solange es an ist, zeigt Tacho einen Punkt am Symbol.
- **Werte je App sind Messungen von macOS.** Energie und Rechenzeit kommen aus den Zählern des Kernels je Prozess, die Gesamtleistung aus der Leistungstelemetrie des Akkus. Sie stimmen gut mit der Aktivitätsanzeige überein, aber nicht auf die Nachkommastelle.
- **Die Gesamtleistung ist ein Minutenmittel.** macOS erneuert die Leistungstelemetrie des Akkus nur etwa einmal pro Minute. Tacho zeigt das exakte Mittel zwischen zwei Aktualisierungen, gekennzeichnet mit „Ø 1 Min.“, statt des einzelnen Sekundenwerts, den die Telemetrie auch enthält.
- **Sehr kurzlebige Prozesse werden keiner App zugerechnet.** Ein Prozess, der zwischen zwei Messungen startet und endet (alle 2 Sekunden bei offenem Fenster, alle 60 Sekunden im Hintergrund), hinterlässt keine Zähler. Seine Last steckt in der Summe des Macs, erscheint aber unter „Übrige“ statt bei seiner App. Typisch sind Builds und Skripte, die viele kleine Prozesse starten.
- **Netzwerk** zählt nur Verkehr nach außen, nicht den Verkehr zwischen Prozessen auf deinem Mac. Die Werte je App liegen etwas unter der Summe: Die Summe wird an der Netzwerkschnittstelle gezählt und enthält Paket-Overhead und Systemverkehr, der zu keinem Prozess gehört.

## Deinstallieren

1. Falls eingeschaltet, zuerst **Zugeklappt weiterlaufen** ausschalten. Sonst schläft dein Mac zugeklappt weiterhin nicht ein.
2. Falls installiert, den Helfer entfernen: Einstellungen › Systemprozesse › Entfernen ….
3. Tacho beenden und `/Applications/Tacho.app` löschen.

Tacho speichert nur wenige Einstellungen, etwa die gewählte Kennzahl. Du entfernst sie mit `defaults delete local.tacho`.

## Wie gemessen wird

| Wert | Quelle |
|---|---|
| Energie, Rechenzeit, Speicher je Prozess | `proc_pid_rusage` (`ri_energy_nj`, Nutzer- und Systemzeit, `ri_phys_footprint`) |
| Zu welcher App ein Prozess gehört | der laut macOS zuständige Prozess, sonst die Kette der Elternprozesse |
| Gesamtleistung, Netzteil, Akku | `AppleSmartBattery` (`PowerTelemetryData`: aufsummierte Zähler, gemittelt zwischen zwei Aktualisierungen; `BatteryData`) |
| CPU-Last, je Kern | `host_statistics`, `host_processor_info`; Kernarten aus dem Gerätebaum |
| GPU-Auslastung | `IOAccelerator` (`PerformanceStatistics`) |
| Speicher, Speicherdruck, Auslagerung | `host_statistics64`, `kern.memorystatus_vm_pressure_level`, `vm.swapusage` |
| Netzwerk je Prozess | ein dauerhaft laufendes `nettop` (nur Verkehr nach außen), damit auch geschlossene Verbindungen zählen |
| Netzwerk gesamt | Zähler der Schnittstellen (`NET_RT_IFLIST2`, nur WLAN, Ethernet und Mobilfunk) |
| Wärme | `ProcessInfo.thermalState` |

## Projektaufbau

```
Sources/        SwiftUI-App (Menüleiste, Übersicht, Detailebene, Messung, Hinweise)
Helper/         der optionale Root-Helfer (C)
Icon/           Programmsymbol (Icon Composer, Liquid Glass)
build.sh        Bauen und Installieren ohne Xcode-Projekt
Konzept-*.md    Gestaltungsnotizen
```

## Lizenz

[MIT](LICENSE)
