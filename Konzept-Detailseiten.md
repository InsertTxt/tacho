# Stromblick – Konzept für die Detailseiten

Stand: 2. Dezember 2026. Status: Konzept, noch nicht umgesetzt.

## 1. Ausgangslage und Problem

Das Menüleisten-Fenster beantwortet eine Frage: **Wer verbraucht gerade was?** Es zeigt einen Moment und keinen Verlauf. Deshalb kann es drei Fragen nicht beantworten, die man eigentlich stellt:

- **Seit wann?** Ist die Last eine Spitze oder ein Dauerzustand?
- **Warum?** Welche Prozesse stecken hinter einer App? Ein Beispiel von heute: Claude stand bei 910 % CPU, weil neun Python-Prozesse aus Claude Code mitgezählt wurden.
- **Was tun?** Was bringt es, eine App zu beenden? Was ist normal, und was ist ein Problem?

Problemsatz:

> Wer Stromblick nutzt, will verstehen, warum der Mac warm wird, der Akku schnell leer ist oder der Speicher knapp wird. Das scheitert, weil die App nur Momentaufnahmen zeigt (Ursache auf der Ebene Konzept und Daten). Es fehlen Verlauf, Aufschlüsselung und Einordnung.

**Erfolgskriterium:** Nach höchstens 10 Sekunden auf einer Detailseite lässt sich ein Satz der Form „X verursacht Y seit Z, und das kann ich tun“ sagen, ohne die Aktivitätsanzeige zu öffnen.

## 2. Systemvertrag (gilt für alle drei Seiten)

1. **Das Menüleisten-Fenster bleibt der Blick, die Detailseite ist das Verstehen.** Die Detailseite wiederholt nicht die Rangliste, sondern ergänzt Zeit, Ursache und Einordnung.
2. **Gleiche Vorlage für alle drei Seiten.** Gleiche Abschnitte in gleicher Reihenfolge; nur die Spezialvisualisierung unterscheidet sich.
3. **Ein Insight ist ein Satz mit Beleg und Aktion.** Kein Insight ohne Zahl, die ihn stützt. Keiner ohne Grund, ihn zu zeigen. Höchstens drei gleichzeitig.
4. **Farbe nur für Zustände.** Daten sind einfarbig in Abstufungen. Orange steht für Warnung, Rot für kritisch und die Akzentfarbe für Auswahl. Einzige Ausnahme sind Apps im gestapelten Verlauf (siehe Abschnitt 6).
5. **Begriffe wie in der Aktivitätsanzeige:** CPU, Speicher, Speicherdruck, Komprimiert, Fest zugeteilt.
6. **Messen kostet fast nichts.** Im Hintergrund höchstens 0,1 % CPU; Verlauf nur im Arbeitsspeicher, kein Netzwerk.

## 3. Gemeinsame Seitenvorlage

Jede Detailseite hat fünf Abschnitte, von oben nach unten:

| # | Abschnitt | Zweck | Form |
|---|---|---|---|
| 1 | **Kopf** | Wo stehe ich? | Aktueller Wert groß, daneben der Zustand in Worten („Normal“, „Erhöht“, „Hoch“) und der Zeitraum (15 Min · 1 Std · 24 Std) |
| 2 | **Verlauf** | Seit wann? | Flächendiagramm über den Zeitraum, gestapelt nach den 5 stärksten Apps plus „Rest“; Überfahren zeigt Wert und Apps zu diesem Zeitpunkt |
| 3 | **Insights** | Was ist auffällig, was tun? | 0–3 Karten: Satz, Belegzahl, eine Aktion |
| 4 | **Aufschlüsselung** | Woraus besteht es? | Die eine Spezialvisualisierung je Kennzahl (siehe Abschnitt 4) |
| 5 | **Apps im Zeitraum** | Wer genau? | Tabelle, sortierbar, aufklappbar bis auf Prozessebene |

Der Verlauf ist das Rückgrat. Ein Klick auf einen Zeitpunkt oder das Aufziehen eines Bereichs filtert die Tabelle auf diesen Zeitraum („Was lief um 14:20?“).

## 4. Konzept je Gruppe

### 4.1 Leistung

**Leitfrage:** Wohin geht die Energie, und wie lange reicht der Akku?

**Insights** (jeweils nur, wenn die Bedingung zutrifft):

- **Akkuanteil heute:** „Claude hat heute 18 % deines Akkus verbraucht.“ Das ist die wichtigste Zahl und so vertraut wie die Akku-Ansicht des iPhone. Gerechnet wird mit Energie in Wh statt Watt-Momenten, Grundlage sind die kumulativen Energiezähler des Kernels.
- **Restlaufzeit bei aktueller Last:** „Bei dieser Last noch 2:10, ohne Chrome etwa 3:40.“ Die Gegenrechnung macht aus einer Zahl eine Entscheidung.
- **Display und System dominieren:** Wenn mehr als 60 % außerhalb der Apps anfallen: „Display und System brauchen 14 W, Apps nur 7 W. Helligkeit senken bringt am meisten.“
- **Wach ohne Grund:** „Wach halten ist seit 3 Std. an, der Mac war seit 40 Min. unbenutzt.“ Aktion: ausschalten.
- **Akkuzustand:** Ladezyklen und Kapazität. Nur anzeigen, wenn auffällig, zum Beispiel unter 80 % Kapazität.

**Aufschlüsselung: Energiefluss.** Ein schmales Flussdiagramm in drei Spalten:

```
Netzteil 60 W ─┬─▶ System 21 W ─┬─▶ Apps 7 W ─▶ Claude 5 W · Chrome 1 W · Rest 1 W
               │                └─▶ Display und Rest 14 W
               └─▶ Akku lädt +35 W
```

Im Akkubetrieb steht links „Akku −21 W“. Die Breite der Bänder entspricht den Watt. Damit wird sichtbar, was keine Zahl allein zeigt: wohin der Strom vom Netzteil fließt.

**Daten:**

| Wert | Quelle |
|---|---|
| Systemleistung, Netzteil, Akkuladung | `PowerTelemetryData` aus AppleSmartBattery (`SystemLoad`, `SystemPowerIn`, Akkuleistung) |
| Leistung des Netzteils | `AdapterDetails.Watts` |
| Ladezyklen, Kapazität, Temperatur | Eigenschaften von AppleSmartBattery |
| Energie je App über Stunden | kumulativer Zähler `ri_energy_nj` |

Den Energiezähler kann man selten auslesen und trotzdem exakt rechnen, denn er zählt seit dem Prozessstart.

### 4.2 CPU

**Leitfrage:** Wer rechnet, wie lange schon, und bremst sich der Mac?

**Insights:**

- **Dauerläufer:** „9 Python-Prozesse (gestartet von Claude) laufen seit 25 Min. bei je 85 %.“ Das ist der heutige Fall und der wertvollste Insight: Er erklärt eine Zahl wie 910 %, die sonst verwirrt. Bedingung: ein Prozess länger als 5 Minuten über 80 %. Aktion: Prozesse anzeigen oder beenden.
- **Gedrosselt:** „Der Mac drosselt wegen Wärme (thermischer Zustand: ernst).“ Quelle ist `ProcessInfo.thermalState`. Das erklärt, warum alles langsam wird.
- **Kernart:** „Die Effizienzkerne sind voll, die Super-Kerne frei, es läuft also Hintergrundlast.“ Oder umgekehrt bei rechenintensiver Arbeit.
- **CPU-Zeit seit Start:** „Chrome hat seit dem Start 2 Std. 40 Min. Rechenzeit gebraucht.“ Das ist besser vergleichbar als Momentwerte.

**Aufschlüsselung: Kernraster.** Ein Feld pro Kern, getrennt in 4 Super-Kerne und 6 Effizienzkerne (Werte von diesem Mac). Jedes Feld füllt sich von unten nach Last, darunter steht eine kleine Verlaufslinie der letzten 60 Sekunden. Daneben die GPU-Auslastung als eigenes Feld.

Im Kernraster sieht man auf einen Blick, ob die Last breit verteilt ist (viele Prozesse) oder ein Kern alleine glüht (ein Prozess hängt).

**Prozessbaum in der Tabelle:** Eine App lässt sich bis auf ihre Prozesse aufklappen, also etwa Claude → claude (Claude Code) → 9× python, jeweils mit CPU, Laufzeit und Speicher. Damit ist die Frage „Warum 910 %?“ beantwortet.

**Daten:**

| Wert | Quelle |
|---|---|
| Last je Kern | `host_processor_info(PROCESSOR_CPU_LOAD_INFO)` |
| Kernarten | `hw.perflevel0/1` (Super 4, Effizienz 6) |
| GPU-Auslastung | `IOAccelerator` → `Device Utilization %` |
| Wärmezustand | `ProcessInfo.thermalState` |
| CPU-Zeit je Prozess | `ri_user_time` und `ri_system_time`; liefert der Helfer bereits |
| Prozessbaum | Eltern-PID über `sysctl`; nutzt die Zuordnung schon |

### 4.3 Speicher

**Leitfrage:** Ist der Speicher wirklich knapp, und was würde helfen?

Der wichtigste Gedanke dieser Seite: **Belegte GB sind kein Problem, Speicherdruck schon.** macOS nutzt freien Speicher absichtlich. Die Seite muss beruhigen, wenn alles normal ist, und klar warnen, wenn nicht.

**Insights:**

- **Einordnung:** „24 von 32 GB belegt. Speicherdruck normal, kein Handlungsbedarf.“ Diese Karte steht bei normalem Druck immer da und ist der häufigste und wichtigste Fall.
- **Ruhende Belegung:** „Vibe belegt 1,2 GB und war seit 2 Std. nicht aktiv.“ Bedingung: viel Speicher, CPU nahe 0 und lange nicht im Vordergrund. Aktion: Beenden, mit dem Hinweis „gibt etwa 1,2 GB frei“.
- **Wachstum:** „Chrome wächst seit 2 Std. um etwa 300 MB pro Stunde.“ Das deutet auf ein Speicherleck hin. Bedingung: stetiger Anstieg über mindestens eine Stunde.
- **Auslagerung:** „macOS hat in der letzten Stunde 2 GB auf die SSD ausgelagert.“ Erscheint nur bei echter Auslagerung und erklärt Ruckler.

**Aufschlüsselung: Treemap.** Eine Fläche entspricht dem gesamten Speicher (32 GB). Darin liegen Rechtecke je App in Größe ihres Speichers, unterteilt in ihre Prozesse; Fest zugeteilt, Komprimiert und Frei bekommen eigene Felder. Eine Treemap ist für Teile eines Ganzen mit Hierarchie die passende Form. Sie zeigt sofort, ob eine App den Speicher dominiert oder viele Kleine zusammen.

Unter der Treemap steht das **Speicherdruck-Band**: ein schmaler Verlauf über den Zeitraum, normal einfarbig, bei Warnung orange und bei kritischem Druck rot, wie in der Aktivitätsanzeige.

**Daten:**

| Wert | Quelle |
|---|---|
| Speicher je Prozess | `ri_phys_footprint`; liefert der Helfer bereits |
| Speicherdruck | `kern.memorystatus_vm_pressure_level` |
| Swap | `vm.swapusage` |
| Auslagerungsrate | `pageouts` und `swapouts` aus `vm_statistics64` |
| Zuletzt im Vordergrund | über `NSWorkspace` beobachtet |

## 5. Navigation und Ablauf

**Empfehlung: ein eigenes Fenster, kein zweites Blatt im Menüleisten-Fenster.**

| | Zweites Blatt im Menüleisten-Fenster | Eigenes Fenster (empfohlen) |
|---|---|---|
| Platz | 320 pt breit, Diagramme gedrängt | frei skalierbar, etwa 720 × 560 pt |
| Bleibt offen | schließt beim Klick daneben | bleibt neben der Arbeit stehen |
| Zeitraum aufziehen, überfahren | eng, das Fenster ist klein | genau mit Maus und Trackpad |
| Bekanntes Muster | unüblich bei macOS-Menüleisten-Apps | wie Aktivitätsanzeige und iStat Menus |

**Ablauf:**

1. Im Menüleisten-Fenster wird die große Zahl zusammen mit der Anteilsleiste klickbar. Rechts daneben steht ein leiser Pfeil „Verlauf ›“.
2. Ein Klick öffnet das Fenster direkt auf der gerade gewählten Kennzahl. Wer im Menüleisten-Fenster „Speicher“ gewählt hat, landet auf der Speicherseite (räumliche Kontinuität).
3. Im Fenster stehen die drei Kennzahlen als Segmente in der Symbolleiste, wie im Menüleisten-Fenster und in der Aktivitätsanzeige. Die Tastenkürzel ⌘1, ⌘2 und ⌘3 wechseln die Seite.
4. Insight-Aktionen sind direkt: „Beenden“ fragt bei ungesicherten Änderungen wie gewohnt nach; „Prozesse anzeigen“ klappt die Tabelle an der richtigen Stelle auf.
5. Wird das Fenster geschlossen, endet die 2-Sekunden-Messung. Der Verlauf im Hintergrund läuft weiter (siehe Abschnitt 7).

## 6. Visualisierung im Detail

| Element | Form | Begründung |
|---|---|---|
| Verlauf | gestapelte Fläche, 5 Apps + Rest | Zeit plus Anteil; die Summe ist ablesbar |
| Energiefluss (Leistung) | Flussdiagramm, 3 Spalten | Herkunft und Ziel der Energie, Bänder in Watt-Breite |
| Kernraster (CPU) | 10 Felder in 2 Gruppen + GPU | Verteilung über Kerne, sofort lesbar |
| Treemap (Speicher) | Fläche = 32 GB, Hierarchie App → Prozess | Teil vom Ganzen mit Hierarchie |
| Speicherdruck | Band mit Zustandsfarbe | Zustand über Zeit; Farbe ist hier die Information |
| Tabelle | Wert im Zeitraum + Mini-Verlauf je Zeile | Details auf Nachfrage |

**Farbregel für den Verlauf:** Hier braucht es Kategorienfarben, sonst lassen sich die gestapelten Apps nicht unterscheiden. Genutzt wird eine gedämpfte, farbenblind-sichere Palette mit 5 Tönen. Jede App behält ihre Farbe über alle drei Seiten und in der Tabelle, damit die Zuordnung stabil bleibt. „Rest“ ist grau. Beschriftet wird direkt an der Fläche statt mit Legende, wo der Platz reicht.

**Überfahren:** Eine senkrechte Linie folgt dem Zeiger. Daneben schwebt eine Karte mit Uhrzeit, Summe und den Top-3-Apps zu diesem Moment. Die Karte erscheint sofort und ohne Animation, damit sie dem Zeiger folgt.

**Bewegung:** Neue Messpunkte schieben den Verlauf ohne Animation weiter. Animiert werden nur Wechsel, die der Nutzer auslöst (Seite, Zeitraum), mit einer weichen Feder ohne Überschwingen. Ist „Bewegung reduzieren“ aktiv, wird nur überblendet.

**Zugänglichkeit:**

- Jedes Diagramm hat eine Textbeschreibung („Leistung der letzten Stunde: Mittel 14 W, Spitze 31 W um 14:20, hauptsächlich Claude“).
- Swift Charts liefert die Audiographen von VoiceOver mit.
- Zustände tragen immer auch ein Wort, nicht nur eine Farbe.

## 7. Technische Umsetzung

**Bausteine:**

- **Swift Charts** für Verlauf, Mini-Verläufe und Druckband. Nativ und zugänglich, mit `chartXSelection` für das Überfahren und `chartXSelection(range:)` für das Aufziehen eines Bereichs.
- **Treemap und Energiefluss selbst gebaut**, weil Swift Charts sie nicht kennt. Die Treemap nutzt ein „squarified“-Layout mit etwa 60 Zeilen Code, gezeichnet in einem `Canvas`. Der Energiefluss besteht aus Bändern als `Path` mit Bezier-Kurven.
- **Fenster:** `Window`-Szene in SwiftUI mit `NavigationSplitView` oder Segmenten in der Symbolleiste. Liquid Glass nur auf Symbolleiste und Steuerelementen, die Diagramme liegen auf der Inhaltsfläche.

**Verlaufsspeicher (`HistoryStore`):** Ringpuffer im Arbeitsspeicher mit drei Auflösungen.

| Auflösung | Wann | Inhalt | Kosten |
|---|---|---|---|
| 2 s, 15 Min. | nur bei offenem Fenster | System + Top-Apps | wie heute |
| 1 Min., 24 Std. | immer | Systemwerte (Leistung, CPU, Speicher, Druck) | ohne Helfer, Mikrosekunden |
| 5 Min., 24 Std. | immer | Zählerstände je App (Energie, CPU-Zeit, Speicher) | 1 Helferaufruf ≈ 10 ms alle 5 Min. |

Bei 24 Std. mit 288 Punkten und etwa 40 Apps bleibt das unter 1 MB. Energie und CPU-Zeit sind kumulative Zähler. Die Differenz zweier Stände ergibt den exakten Verbrauch im Intervall, auch wenn selten gemessen wird.

**Insight-Regeln:** Jede Regel ist eine kleine, testbare Funktion (Verlauf → optionales Insight mit Priorität). Für die Regeln gilt:

- Höchstens drei werden gezeigt.
- Eine Regel braucht eine Mindestdauer, damit Spitzen keine Warnung auslösen.
- Eine weggeklickte Karte bleibt für eine Stunde verborgen.

**Kostenbudget:** Im Hintergrund höchstens 0,1 % CPU und höchstens 25 MB Arbeitsspeicher. Jede Phase wird gemessen, bevor die nächste beginnt.

## 8. Reihenfolge der Umsetzung

1. **Grundlage:** `HistoryStore`, Hintergrundmessung, Fenster mit Seitenvorlage und Verlauf für alle drei Kennzahlen.
2. **Leistung:** Akkuanteil je App, Restlaufzeit mit Gegenrechnung, Energiefluss.
3. **CPU:** Dauerläufer-Regel, Prozessbaum, Kernraster, Wärmezustand.
4. **Speicher:** Einordnung, Treemap, Speicherdruck-Band, Regeln für ruhende Belegung und Wachstum.

Jede Phase lässt sich für sich ausliefern. Schon Phase 1 beantwortet „seit wann?“.

## 9. Entscheidungen (2. Dezember 2026)

1. **Eigenes Fenster**, kein zweites Blatt im Menüleisten-Fenster. *Ersetzt am selben Tag durch `Konzept-Integration.md`: Die Details liegen als zweite Ebene im Menüleisten-Fenster; ein eigenes Fenster gibt es nicht mehr.*
2. **Kein Verlauf über Neustarts:** Alles bleibt im Arbeitsspeicher, nichts wird auf die Platte geschrieben.
3. **Zeitraum: 24 Stunden.**
4. **Insights bieten nur normales Beenden an.** „Sofort beenden“ verwirft ungesicherte Arbeit und gehört nicht in einen Vorschlag, der auf einer Faustregel beruht. Es bleibt im Kontextmenü der Liste.

## 10. Umsetzungsdetails Phase 1

- **Ein Messpunkt pro Minute im Hintergrund**, alle 5 Sekunden bei offenem Fenster. Jeder Punkt enthält die Mittelwerte über sein Intervall; Grundlage sind die kumulativen Zähler, ohne Glättung.
- **Punkte älter als 15 Minuten werden auf eine Minute zusammengefasst.** Dabei wird nach Dauer gewichtet gemittelt, damit keine Energie verloren geht.
- **Je Punkt werden die stärksten Apps pro Kennzahl gespeichert, die übrigen gebündelt.** Damit bleiben 24 Stunden unter 1 MB.

## 11. Stand der Umsetzung

**Phase 1 (fertig):** Verlaufsspeicher, Hintergrundmessung, Verlaufsfenster mit Kopf, gestapeltem Verlauf und „Apps im Zeitraum“ für alle drei Kennzahlen.

**Phase 2 (fertig):** Seite „Leistung“ mit Hinweisen und Energiefluss.

- **Hinweise** (`Sources/Insights.swift`) in der Reihenfolge ihrer Priorität:
  1. Wach halten bei Inaktivität: mindestens 1 Std. an, mindestens 30 Min. ohne Eingabe.
  2. Restlaufzeit bei der Last der letzten 10 Minuten, mit Gegenrechnung ohne die stärkste App (wenn sie mindestens 15 % der Last ausmacht).
  3. Akkuanteil der stärksten App im Zeitraum, ab 1 % einer Ladung.
  4. Display und System dominieren: mindestens 70 % der Energie, Systemleistung über 8 W.
  5. Akkuzustand unter 80 % der Nennkapazität.
- **Energieinhalt des Akkus:** aus den Rohwerten in mAh (`BatteryData`) mal Nennspannung (3,85 V je Zelle).
- **Energiefluss:** aus `SystemPowerIn` (Netzteil) und `SystemLoad` (Mac). Die Differenz ist die Akkuladung (positiv) bzw. -entladung (negativ).
- **Gemessene Kosten im Hintergrund:** 0,06 % CPU, 19 MB.

**Phase 3 (fertig):** Seite „CPU“ mit Hinweisen, Kernraster und Prozessbaum.

- **Dauerläufer** (`RunnerTracker` in `Sources/Processes.swift`): Bewertet werden Gruppen gleichnamiger Prozesse einer App, nicht einzelne Prozesse. Bei voller Auslastung bekommen viele gleichartige Prozesse je nur einen Bruchteil eines Kerns. Am 2. Dezember liefen hier 22 Python-Prozesse zu je 44 %, die Regel „ein Prozess über 80 %“ hätte nichts gemeldet.
  - Bedingung: eine Gruppe belegt mindestens 0,8 Kerne, seit mindestens 5 Minuten. Sie gilt erst wieder als ruhig, wenn sie unter 0,5 Kerne fällt.
  - Startwert für „seit“: Hat die Gruppe seit ihrem Start im Schnitt mindestens 0,8 Kerne gebraucht, gilt ihr Start als Beginn. So stimmt die Angabe auch direkt nach einem Neustart von Stromblick.
  - Text: „10 python3.13-Prozesse aus Claude rechnen seit 7 Min. und belegen zusammen 9,4 von 10 Kernen.“ Aktion „Prozesse anzeigen“ klappt die Zeile in der Tabelle auf und scrollt dorthin.
  - Gezählt werden nur rechnende Prozesse (mindestens 2 % eines Kerns); die Tabelle zählt genauso („10 rechnen, je 94 %“).
- **Gedrosselt:** Wärmezustand „ernst“ oder „kritisch“ (`ProcessInfo.thermalState`).
- **Kernart** wurde kein Hinweis, sondern ein Satz unter dem Kernraster: Er deutet die letzten 60 Sekunden („Alle Kerne sind ausgelastet …“, „Ein Kern trägt fast die ganze Last …“, „Vor allem die Effizienzkerne arbeiten …“). So steht die Deutung neben ihrem Beleg.
- **CPU-Zeit seit Start** wurde kein Hinweis; die Laufzeit steht je Prozessgruppe in der Tabelle.
- **Kernraster** (`Sources/Cores.swift`): ein Feld je Kern, gruppiert nach Kernart aus dem Gerätebaum (`cluster-type`), dazu die GPU (`IOAccelerator`, `Device Utilization %`). Jedes Feld zeigt die Last der letzten 60 Sekunden als Fläche. Gemessen wird alle 2 Sekunden, nur solange das Raster sichtbar ist.
- **Prozessbaum:** Jede Zeile in „Apps im Zeitraum“ lässt sich aufklappen, auf allen drei Seiten (die Frage „was steckt dahinter?“ stellt sich überall). Gezeigt werden die Prozesse jetzt, gleichnamige zusammengefasst, mit Herkunft („aus claude“, Shells übersprungen), Laufzeit und Wert. Eigene Prozesse lassen sich per Kontextmenü normal beenden (SIGTERM, mit Rückfrage; vorher wird geprüft, ob die PID noch derselbe Prozess ist).
- **Gemessene Kosten:** im Hintergrund 0,05 % CPU und 18 MB (unverändert, obwohl jetzt je Prozess gemessen wird); Fenster offen auf der CPU-Seite 0,8 % CPU (bei voll ausgelastetem Mac).

**Phase 4 (fertig):** Seite „Speicher“ mit Einordnung, Speicherdruck im Verlauf, Treemap und Regeln.

- **Hinweise** (`MemoryInsights` in `Sources/Insights.swift`):
  1. **Einordnung**, steht immer da. Bei normalem Druck beruhigt sie: „18,6 GB von 32 GB belegt. Speicherdruck normal, kein Handlungsbedarf.“ Bei erhöhtem Druck warnt sie und nennt die zwei größten Apps.
  2. **Auslagerung:** ab 512 MB in der letzten Stunde (Zähler `swapouts`), dazu die Größe der Auslagerungsdatei.
  3. **Ruhende Belegung:** mindestens 512 MB bzw. 2 % des Speichers, seit mindestens 1 Std. nicht im Vordergrund und im Schnitt höchstens 2 % eines Kerns. Aktion: normal beenden. **Erscheint nur, wenn der Speicher knapp war** (erhöhter Druck in der letzten halben Stunde oder Auslagerung). Sonst widerspräche sie der Einordnung „kein Handlungsbedarf“. Den Vordergrund beobachtet Stromblick über `NSWorkspace`. Für eine App, die seit dem Start von Stromblick nie vorn war, heißt es „seit über …“.
  4. **Wachstum:** lineare Regression über 1, 2, 4, 8 oder 24 Std.; der längste Zeitraum mit Bestimmtheitsmaß ≥ 0,8, mindestens 200 MB pro Stunde und mindestens 300 MB insgesamt.
- **Speicherdruck im Verlauf:** Statt eines eigenen Bands sind Zeiten mit erhöhtem Druck orange (kritisch rot) im Verlauf hinterlegt; darunter steht eine Zeile in Worten („Speicherdruck im Zeitraum durchgehend normal“). Grund: Ein getrenntes Band lässt sich nicht exakt an der Zeitachse des Verlaufs ausrichten, und bei normalem Druck bleibt so alles ruhig.
- **Treemap** (`Sources/Memory.swift`, Squarified-Layout): Die Fläche ist der gesamte Speicher. Apps ab 1,5 % mit ihren Prozessgruppen in derselben Farbe wie im Verlauf, „Weitere Apps“, Hintergrunddienste, „Fest zugeteilt“ und „Frei und Cache“.
  - **Komprimiert** ist kein eigenes Feld: Der Speicher je Prozess (`phys_footprint`) enthält seine komprimierten Seiten schon, ein eigenes Feld würde doppelt zählen. Die Menge steht in der Zeile unter der Treemap.
  - Dienste werden nicht unterteilt, weil die Summe aus hunderten kleiner Prozesse besteht.
  - Beim Überfahren zeigt eine Karte Name, Größe, Anteil und den Prozess unter dem Zeiger. Ein Klick klappt die App in der Tabelle auf.
- **Gemessene Kosten:** im Hintergrund 0,06 % CPU und 18 MB (3 Min., Fenster und Menü geschlossen). Eine frühere Messung mit 0,73 % und 37 MB fiel in eine Zeit, in der das Fenster offen war.
