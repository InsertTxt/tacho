# Stromblick: Details im Menüleisten-Fenster statt im eigenen Fenster

Stand: 2. Dezember 2026. Dieses Konzept ersetzt Entscheidung 1 aus `Konzept-Detailseiten.md` (Abschnitt 9: „Eigenes Fenster“). Die Inhalte der vier Phasen bleiben, nur ihr Ort ändert sich.

## 1. Problem

Heute führt ein Klick auf die große Zahl im Menüleisten-Fenster in ein zweites Fenster („Verlauf“, 820 × 720 pt). Gewünscht ist, dass die Informationen dort erscheinen, wo die Frage entsteht: im bestehenden Fenster.

Beobachtet ist der Wunsch. Vermutet wird der Grund: Ein zweites Fenster ist ein Kontextwechsel. Es muss verwaltet und geschlossen werden und passt nicht zu einem Werkzeug, das man kurz aus der Menüleiste aufruft.

**Problemsatz:**

> Wer Stromblick nutzt, will im Menüleisten-Fenster verstehen, warum ein Wert hoch ist (seit wann, wodurch, was tun), scheitert aber daran, dass die Antworten in einem zweiten Fenster liegen, weil das Konzept die Details als eigenen Ort angelegt hat (Ebene Navigation und Informationsarchitektur).

**Erfolgskriterium:** Jede der drei Fragen lässt sich im Menüleisten-Fenster mit einem Klick von der Übersicht beantworten. Es gibt kein zweites Fenster mehr, und die Übersicht wird höchstens eine Zeile länger als heute.

**Leitfragen:**

- Eng: Wie könnten wir die Inhalte des Fensters im Menüleisten-Fenster zeigen?
- An der Ursache: Wie könnten wir Details dort zeigen, wo die Frage entsteht, also an der Zahl und an der Zeile?
- Grundsätzlich: Braucht es überhaupt eine „Detailseite“, oder sind es Antworten, die an Elementen der Übersicht hängen?

## 2. Systemkarte

**Ebenen:** Das Symptom liegt in der Navigation (ein Fenster öffnet sich). Die Ursache liegt im Konzept: „Detailseite je Kennzahl“ als eigener Ort mit eigener Breite (904 pt Inhalt).

**Wo sonst führt etwas ins Fenster?**

- der Klick auf die große Zahl
- der Knopf „Verlauf“ im Fuß
- ⌘1 bis ⌘3 im Fenster
- Hinweis-Aktion „Prozesse anzeigen“
- Klick in die Treemap

**Muster, die das Menüleisten-Fenster schon hat:**

- Aufklappen an Ort und Stelle: Hintergrunddienste mit Pfeil, Einstellungen hinter dem Zahnrad.
- Warnzeile unter der Zahl: `ProblemText` bei Speicherdruck.

**Direkt betroffen:**

- `ContentView` (Kopf, Liste, Fuß)
- `DetailView` (wird aufgelöst)
- die `Window`-Szene
- `HistoryStore.detailOpen` (schaltet die 5-Sekunden-Messung)
- `CoreMonitor` (Start und Stopp)
- das Ausblenden von Hinweisen

**Mittelbar betroffen:**

- Höhe des Fensters: auf einem 13-Zoll-MacBook etwa 800 pt nutzbar.
- Breite: 320 pt statt 904 pt; jede Visualisierung muss neu gedacht werden.
- Das Menüleisten-Fenster schließt sich bei jedem Klick daneben. Dauerhaftes Zuschauen geht nicht mehr.
- Rückfragen (Prozesse beenden) erscheinen jetzt im Menüleisten-Fenster.
- Tastatur (Esc, Return) und VoiceOver-Fokus beim Ebenenwechsel.
- Ein Klick auf eine App-Zeile holt heute die App nach vorn und schließt damit das Fenster.

## 3. Lösungsraum

- **A Subtraktion:** Das Fenster entfällt ersatzlos. Nur der wichtigste Hinweis erscheint als Zeile in der Übersicht. Verlauf, Aufschlüsselungen und Prozessbaum fallen weg.
- **B Wiederverwendung: Aufklappen an Ort und Stelle.** Das Menüleisten-Fenster bleibt eine Seite. Die Zahl klappt den Verlauf auf, Zeilen klappen ihre Prozesse auf, darunter liegt ein aufklappbarer Abschnitt „Aufschlüsselung“. Alles nutzt das Pfeil-Muster der Hintergrunddienste.
- **C Strukturell: zwei Ebenen in einem Fenster.** Die Übersicht bleibt, wie sie ist. Ein Klick auf die Zahl ersetzt alles darunter durch die Detailebene der Kennzahl, in derselben Breite. Ein zweiter Klick auf die Zahl oder Esc führt zurück. Das entspricht den Modulen im Kontrollzentrum von macOS: Modul anklicken, es füllt das Panel, zurück an derselben Stelle.
- **D Lokale Addition:** Das Menüleisten-Fenster wird auf etwa 560 pt verbreitert, und die Fensterinhalte werden unverändert darunter eingebettet.
- **Nulloption:** Das Fenster bleibt. Das widerspricht dem Wunsch und wird nur als Maßstab geführt.

## 4. Folgenprüfung

| | Ursache gelöst? | Neue Zustände | Betroffene Stellen | Aufgeworfene Fragen | Konventionsbruch | Neue Komponenten | Alterung |
|---|---|---|---|---|---|---|---|
| A | nein, die Antworten fehlen dann ganz | keine | Fenster, Fuß | „Seit wann?“ ist nicht mehr beantwortbar | keiner | keine | schlecht: jeder Verlaufswunsch bringt das Fenster zurück |
| B | ja | viele: Verlauf, Aufschlüsselung und jede Zeile einzeln auf oder zu, in beliebiger Kombination | gesamte Übersicht | Welche Abschnitte sind beim Öffnen auf? Wie lang darf das Fenster werden? | bricht Systemvertrag 2 („eine Zahl dominiert“), sobald mehreres offen ist | wenige | mittel: jede neue Information wird ein weiterer Klappabschnitt |
| C | ja | zwei Ebenen; der Ebenenwechsel muss gestaltet werden (Höhe, Bewegung, Fokus) | Kopf, Fuß, Messrhythmus, Fenster-Szene entfällt | siehe unten, alle beantwortbar | keiner; Muster aus dem Kontrollzentrum | Zurück-Zustand des Kopfs, kompakte Fassungen von Fluss, Kernraster und Treemap | gut: eine neue Kennzahl bekommt eine neue Detailebene nach derselben Vorlage |
| D | teilweise | wenige | gesamtes Fenster | Warum ist das Menüleisten-Fenster so breit, auch in der Übersicht? | Menüleisten-Fenster sind schmal; überdeckt andere Menüleisten-Symbole | keine | schlecht: die Breite wächst mit jedem Inhalt |

**Urteil:** A gibt den Kern der Detailseiten auf, die Frage „seit wann?“. B löst die Ursache, zahlt aber mit vielen Kombinationen offener Abschnitte. Die Übersicht verlöre ihren Charakter „ein Blick, eine Zahl“. D löst die Ursache nur, indem es das Fenster im Menüleisten-Fenster nachbaut, und bricht die Plattformkonvention. C löst die Ursache mit genau einem neuen Zustand (Übersicht oder Detail). Es folgt einem Muster, das macOS-Nutzer*innen aus dem Kontrollzentrum kennen.

**Fragen, die C aufwirft, und ihre Antworten:**

1. *Bleibt der Kennzahl-Umschalter in der Detailebene?* Ja, an derselben Stelle. Ein Wechsel dort wechselt die Detailseite; das ist räumliche Kontinuität.
2. *Wie kommt man zurück?* Über dasselbe Element, das hineinführt: die große Zahl. Sie zeigt in der Detailebene links einen Zurück-Pfeil. Esc führt ebenfalls zurück, und erst ein zweites Esc schließt das Fenster. Ein- und Ausgang liegen auf demselben Weg.
3. *Klick auf eine Zeile: App nach vorn oder Prozesse aufklappen?* Die Regel gilt heute schon in der Übersicht und wird für beide Ebenen festgeschrieben: Zeilen mit Pfeil klappen auf, Zeilen ohne Pfeil holen die App nach vorn. In der Detailebene haben App-Zeilen einen Pfeil. „Nach vorn holen“ bleibt im Kontextmenü.
4. *Was passiert mit Wach halten, Einstellungen und Fuß?* Sie gehören zur Übersicht und verschwinden in der Detailebene, wie im Kontrollzentrum.
5. *Was zeigt das Fenster beim nächsten Öffnen?* Immer die Übersicht. Das ist vorhersehbar, und eine geöffnete Detailebene ist nach dem Schließen ohnehin veraltet.
6. *Kann man nicht mehr dauerhaft zuschauen?* Nein, das Menüleisten-Fenster schließt sich beim Klick daneben. Der Verlauf wird aber im Hintergrund aufgezeichnet, deshalb muss niemand zuschauen: Was in den letzten 24 Stunden geschah, steht beim nächsten Öffnen da. Das ist der eigentliche Preis von C (siehe offene Frage 1).
7. *Springt die Höhe beim Ebenenwechsel?* Die Detailebene ist mindestens so hoch wie die Übersicht und höchstens 640 pt. Darunter scrollt der Inhalt, während Umschalter und Zahl stehen bleiben. Der Wechsel wird mit einer Feder ohne Überschwingen animiert (Antwort etwa 0,3 s), bei „Bewegung reduzieren“ nur überblendet.
8. *Wann wird dicht gemessen?* Solange die Detailebene sichtbar ist, statt solange das Fenster offen ist. `HistoryStore.detailOpen` bleibt und bekommt nur einen neuen Auslöser.

**Ausschluss:**

- **Kleine Bildschirme:** Die Detailebene scrollt, die Höhe ist begrenzt.
- **VoiceOver:** Beim Wechsel springt der Fokus auf die Zahl der neuen Ebene, und das Element heißt „Zurück zur Übersicht“.
- **Tastatur:** Return auf der Zahl öffnet die Detailebene, Esc führt zurück.

## 5. Entscheidung und Systemvertrag

Gewählt ist **C, ergänzt um eine Warnzeile in der Übersicht**. Die Warnzeile verallgemeinert das bestehende `ProblemText`-Muster: Hat eine Kennzahl einen Hinweis mit Handlungsbedarf, steht er als eine Zeile unter der Anteilsleiste. Ein Klick darauf öffnet die Detailebene. Die Zeile ist kein zweiter Weg, sondern derselbe Einstieg an einer zweiten Stelle; beide führen in dieselbe Ebene.

**Systemvertrag:**

1. **Ein Ort.** Alles lebt im Menüleisten-Fenster; es gibt kein zweites Fenster. Übersicht und Detail sind zwei Ebenen desselben Fensters.
2. **Der Kopf steht.** Umschalter und große Zahl bleiben auf beiden Ebenen an derselben Stelle. Die Detailebene ersetzt nur, was darunter liegt. Hinein und zurück führt die Zahl selbst (dazu Esc).
3. **Eine Spalte, 320 pt.** Jede Visualisierung wird für diese Breite entworfen, nicht verkleinert.
4. **Pfeil heißt aufklappen.** Zeilen mit Pfeil klappen auf, Zeilen ohne Pfeil holen die App nach vorn, auf beiden Ebenen.
5. **Die Übersicht wächst höchstens um eine Zeile:** die wichtigste Warnung der gewählten Kennzahl. Hinweise ohne Handlungsbedarf erscheinen nur in der Detailebene.
6. **Beim Öffnen zeigt das Fenster immer die Übersicht.**

**Was als „Warnung“ gilt**, legt jede Regel selbst fest:

- Leistung: Restlaufzeit unter 1 Std., Wach halten ohne Nutzung, Akkuzustand.
- CPU: Drosselung wegen Wärme; ein Dauerläufer, sobald er mindestens die Hälfte aller Kerne belegt.
- Speicher: erhöhter Druck, Auslagerung.

Die beruhigende Einordnung „kein Handlungsbedarf“ steht nur in der Detailebene.

## 6. Detailebene in 320 pt

Reihenfolge wie bisher (Vorlage aus `Konzept-Detailseiten.md`), jedes Element neu für die schmale Spalte.

```
┌ Leistung │ CPU │ Speicher ┐     ← bleibt stehen
‹ 26,6 W          Akku 84 %        ← Zahl mit Zurück-Pfeil, bleibt stehen
Ø 18,2 W · Spitze 31 W um 14:20
[15 Min. │ 1 Std. │ 24 Std.]
─────────────── scrollt ab hier ───────────────
Verlauf           gestapelte Fläche, 320 × 140
● Claude ● Chrome ● Übrige        Legende, höchstens 3 Apps + Rest
Hinweise          Karten wie bisher, höchstens 2
Aufschlüsselung   Fluss │ Kerne │ Aufteilung (je Kennzahl eine)
Apps im Zeitraum  Zeilen wie in der Übersicht, mit Pfeil → Prozesse
```

**Verlauf:** Die gestapelte Fläche bleibt. In der schmalen Spalte sind es höchstens drei Apps plus „Übrige“, damit Legende und Flächen lesbar bleiben. Die Farben bleiben je App fest. Die Karte beim Überfahren erscheint über dem Diagramm, nicht daneben.

**Energiefluss:** Er wird um 90° gedreht und läuft von oben nach unten.

- Oben liegt eine Leiste der Quellen (Netzteil, Akku), unten eine Leiste der Verbraucher (bis zu 3 Apps, Weitere, Display und System, Akku lädt).
- Bänder in Wattbreite verbinden beide Leisten.
- Die Beschriftung steht darunter als Liste mit Farbfeld und Watt. Seitliche Beschriftungen wie heute brauchen 380 pt und passen nicht.

**Kernraster:**

- Elf Felder zu je etwa 24 pt in zwei Gruppen plus GPU.
- Prozentwerte stehen nur je Gruppe („Super-Kerne Ø 100 %“); der Einzelwert erscheint beim Überfahren.
- Der deutende Satz bleibt.

**Treemap:** 320 × 200 pt. Beschriftet werden nur Felder, in die der Name passt. Die Karte beim Überfahren trägt den Rest, ein Klick klappt die App in der Liste darunter auf.

**Apps im Zeitraum:**

- Die Zeilen nutzen dieselbe Komponente wie die Übersicht (`MeterRow`), jeweils mit Pfeil.
- Der Wert ist der Zeitraumwert: Wh, Rechenzeit oder Ø Speicher.
- Der Anteil steht in der Hilfe.
- Aufgeklappt zeigen sie die Prozessgruppen eingerückt, wie heute die Dienste unter „Hintergrunddienste“.
- Gezeigt werden höchstens 8 Apps plus Hintergrunddienste.

**Speicherdruck:** Die Zeile in Worten bleibt direkt unter dem Verlauf.

## 7. Was entfällt

- Die `Window`-Szene „Verlauf“, das Fenster mit 820 × 720 pt und seine Symbolleiste.
- Der Knopf „Verlauf“ im Fuß der Übersicht: Zur Detailebene führt nur noch die Zahl (und die Warnzeile).
- Die breiten Layouts: Energiefluss mit seitlichen Beschriftungen, Tabelle mit drei Spalten.

Die Logik bleibt unverändert: `HistoryStore`, alle Hinweisregeln, `ProcessGroups`, `RunnerTracker`, `CoreMonitor`, Treemap-Layout.

## 8. Offene Fragen

1. **Dauerhaftes Zuschauen** (etwa während eines Exports) geht ohne eigenes Fenster nicht mehr. Ich halte das für vertretbar, weil der Verlauf im Hintergrund aufzeichnet. *Entscheidet: du.* Davon hängt ab, ob es später einen Weg zum Abtrennen geben soll; das hätte Vertrag 1 zu brechen.
2. **Animierter Höhenwechsel:** Ob SwiftUI das Menüleisten-Fenster ruckelfrei in der Höhe animiert, muss ein Prototyp zeigen. Wenn nicht, bekommt die Detailebene eine feste Höhe (die der Übersicht, mindestens 520 pt). *Entscheidet: Prototyp.*
3. **Rückfrage beim Beenden von Prozessen:** Erscheint sie als Blatt im Menüleisten-Fenster, darf ein Klick darauf das Fenster nicht schließen. *Entscheidet: Prototyp.* Notfalls wird sie zu einer Bestätigung in der Zeile selbst („Beenden?“ mit zweitem Klick).

## 9. Umsetzung in drei Schritten

1. **Ebenen:** Übersicht und Detail im Menüleisten-Fenster, Zahl als Ein- und Ausgang, Esc, Fokus, Höhe und Bewegung; Fenster-Szene und Fuß-Knopf entfernen. Den Inhalt von `DetailView` in Abschnitte zerlegen: Kopf, Verlauf, Hinweise, Apps im Zeitraum.
2. **Schmale Visualisierungen:** Verlauf, senkrechter Energiefluss, kompaktes Kernraster, Treemap; Prozessgruppen in `MeterRow`.
3. **Warnzeile und Prüfung:**
   - Die Warnzeile verallgemeinert `ProblemText`.
   - Drei Abläufe werden von Anfang bis Ende durchgespielt: Erstnutzung (noch kein Verlauf), Alltag (CPU hoch → Warnzeile → Dauerläufer → Prozesse → beenden) und kleiner Bildschirm.
   - Außerdem werden VoiceOver und die Kosten geprüft.

**Woran sich zeigt, ob es trägt:** Nach einer Woche Nutzung soll keine der drei Fragen mehr das Gefühl „dafür muss ich woanders hin“ auslösen, und die Übersicht soll im Normalfall genauso kurz sein wie heute.

## 10. Stand der Umsetzung (2. Dezember 2026)

Umgesetzt sind alle drei Schritte; installiert in `/Applications`.

- **Ebenen:**
  - `ContentView` hat den Zustand `detail`. Die große Zahl schaltet um und zeigt in der Detailebene den Zurück-Pfeil. Esc führt zurück, ⌘1 bis ⌘3 wechseln die Kennzahl.
  - Beim Schließen des Menüleisten-Fensters springt es auf die Übersicht zurück.
  - Die `Window`-Szene und der Fuß-Knopf „Verlauf“ sind entfernt.
- **Detailebene** (`DetailPanel` in `Sources/Details.swift`):
  - Ø und Spitze sowie der Zeitraum bleiben stehen, darunter scrollt der Rest. Die Höhe ist höchstens 600 pt bzw. Bildschirmhöhe minus 330 pt.
  - Der Verlauf zeigt höchstens 3 Apps; es erscheinen höchstens 2 Hinweise.
  - Die Liste zeigt 8 Apps plus Hintergrunddienste, jeweils mit Pfeil zu den Prozessgruppen (zweizeilig, 6 Gruppen).
- **Schmale Visualisierungen:**
  - Energiefluss senkrecht: Quellenleiste oben, Verbraucherleiste unten, Beschriftung als Liste.
  - Kernraster mit Prozent je Gruppe, Einzelwert als Hilfe.
  - Treemap mit 200 pt Höhe.
- **Warnzeile:** Hinweise haben die Stufen `info`, `warning` und `critical` sowie eine Kurzfassung (`headline`). Die Übersicht zeigt die wichtigste Warnung der Kennzahl als eine Zeile. Ein Klick öffnet die Detailebene; bei Dauerläufern ist die betroffene App dort aufgeklappt.
- **Noch nicht im echten Menüleisten-Fenster geprüft** (nur im Prüfstand):
  - der animierte Höhenwechsel (offene Frage 2)
  - die Rückfrage beim Beenden von Prozessen (offene Frage 3)
  - Esc

## 11. Audit der Detailebene (2. Dezember 2026)

Anlass: Rückmeldung „Der Balken rechts versperrt die Sicht.“ Geprüft wurden alle drei Seiten in voller Länge, jeweils am Ziel „auf einen Blick: ist etwas los, und warum?“.

| Befund | Änderung |
|---|---|
| Die Bildlaufleiste liegt über dem Inhalt. | Sie liegt jetzt im rechten Fensterrand (14 pt), der Inhalt behält seine Kante. |
| „Speicherdruck normal“ stand dreimal auf der Speicherseite (Zeile oben, Zeile unter dem Verlauf, Karte). | Es steht nur noch einmal, unter dem Verlauf: „durchgehend normal, kein Handlungsbedarf“. Die Karte „Einordnung“ erscheint nur, wenn der Druck erhöht ist oder war. |
| Die y-Achse war beliebig: 40 GB bei 32 GB Speicher, 40 % bei 18 % Last. | CPU reicht immer bis 100 %, Speicher bis zum eingebauten Speicher, Leistung bis zur Spitze plus 15 %. Halbe Höhe heißt jetzt überall „halb voll“. |
| Die Legende brach um und schnitt Namen ab („MenuBarAg“, „Simulat“). | Eigene Legende in zwei Spalten; lange Namen werden in der Mitte gekürzt. |
| Der Energiefluss hatte mit einer Quelle (Normalfall) keine Bänder; graue Teile waren auf Glas unsichtbar. | Neu als „Wohin die Energie geht“: Satz zur Quelle, eine Anteilsleiste, Liste mit Prozent und Watt. Die Grautöne passen sich hell und dunkel an. |
| Die Restlaufzeit schlug „Claude beenden“ vor, während in Claude gearbeitet wird. | Für die App im Vordergrund gibt es keine Beenden-Aktion mehr; die Gegenrechnung bleibt. |
| Ein Zeilenumbruch trennte „Ø“ vom Wert. | Nach „Ø“ steht ein geschütztes Leerzeichen. |
| „Werte von jetzt“ stand unter den Prozessen, nach Zeilen mit Zeitraumwerten. | Darüber steht jetzt „Prozesse jetzt“. |
| Das größte Feld der Treemap war unbeschriftet, weil der Name nicht passte. | Namen werden gekürzt („SimulatorTramp…“), der Wert steht darunter oder daneben. |
| Die Karte beim Überfahren wurde oben abgeschnitten. | Sie bleibt innerhalb des Diagramms. |

## 12. Vierte Kennzahl: Netzwerk (2. Dezember 2026)

Netzwerk folgt derselben Vorlage wie die anderen drei Kennzahlen. Der Systemvertrag bleibt unverändert; der Umschalter hat vier Segmente, ⌘4 kommt automatisch dazu.

- **Messung:**
  - Je Prozess liefert `nettop -P -L 1 -t external` die Bytes empfangen und gesendet, ohne Root-Rechte und auch für Systemdienste. Gezählt wird nur Verkehr nach außen, also ohne Verkehr innerhalb des Macs.
  - Raten entstehen aus der Differenz zweier Zählerstände. Sinkt ein Zähler, weil eine Verbindung geschlossen wurde, zählt das Intervall als 0.
  - Die Summe für den Mac kommt aus den 64-Bit-Zählern der Schnittstellen (`NET_RT_IFLIST2`), nur `en*` und `pdp_ip*`. VPN-Tunnel und `lo0` zählen nicht, sonst wäre Verkehr doppelt.
- **Kosten:** Ein `nettop`-Aufruf kostet etwa 10 ms, und zwar im eigenen Prozess, nicht in Stromblick.
  - Im Hintergrund: einer pro Minute (≈ 0,02 % CPU).
  - Bei offenem Menüleisten-Fenster: alle 2 s, wenn Netzwerk gewählt ist, sonst alle 10 s.
  - In der Detailebene: alle 5 s.
- **Übersicht:**
  - Große Zahl: Datenrate in KB/s oder MB/s (dezimal, wie bei Netzwerken üblich).
  - Anteilsleiste: Empfangen und Gesendet.
  - Liste: Rate je App; im Tooltip stehen beide Richtungen.
- **Detailebene:**
  - Verlauf mit y-Achse in runden 1-2-5-Stufen.
  - Hinweis „viel Datenverkehr“: ab 500 MB je App in der letzten Stunde, mit Richtung („empfangen“, „gesendet“ oder „übertragen“).
  - Aufschlüsselung „Empfangen und gesendet“: je App links die empfangene, rechts die gesendete Menge, mit gemeinsamem Maßstab. So sieht man sofort, wer herunter- und wer hochlädt.
  - Liste „Daten im Zeitraum“ mit Prozessen (Rate jetzt).
- **Gemessene Kosten** (Prüfstand, je 60 s, unabhängig von der Nutzung):

  | Fall | CPU von Stromblick | dazu nettop |
  |---|---|---|
  | Hintergrund | 0,05 % | ≈ 0,02 % |
  | Menüleisten-Fenster, Übersicht | ≈ 1 % | 0,1 % (Netzwerk gewählt: 0,5 %) |
  | Detailebene | 1,0 bis 1,3 % | ≈ 0,2 % |

  Eine Messung der installierten App mit 4,8 % fiel in eine Zeit, in der das Menüleisten-Fenster offen war.

## 13. Fehler-Audit (2. Dezember 2026)

Alle Quelldateien wurden vollständig gelesen (rund 4.900 Zeilen). Elf Fehler sind behoben.

| Nr. | Schwere | Fehler | Behebung |
|---|---|---|---|
| 1 | kritisch | „Beenden“ und „Sofort beenden“ gab es auch für Systemdienste mit Oberfläche (loginwindow, Dock, WindowManager, Kontrollzentrum). loginwindow sofort zu beenden meldet den Nutzer ab; ungesicherte Arbeit geht verloren. Auch Hinweise konnten „loginwindow beenden“ vorschlagen. | `NSRunningApplication.offersQuit`: Beenden nur für normale Apps und für Menüleisten-Apps anderer Hersteller, nie für loginwindow. Gilt für Zeile, Kontextmenü, VoiceOver-Aktion und Hinweise. |
| 2 | hoch | Ein hängendes Hilfsprogramm (Helfer oder `nettop`) hätte das Menüleisten-Fenster eingefroren, weil auf dem Main-Thread ohne Zeitlimit gelesen wurde. | Zeitlimit von 2 s (`poll`); danach wird das Programm beendet und die Messung übersprungen. |
| 3 | hoch | Der Hinweis „Wach halten ohne Nutzung“ konnte nie erscheinen: Wer das Fenster öffnet, hat den Mac gerade berührt, die Zeit ohne Eingabe ist dann 0. | Der Verlauf merkt sich die letzte lange Pause (ab 10 Min.) für 15 Minuten. Text: „wurde zuletzt 42 Min. lang nicht benutzt“. |
| 4 | mittel | Als „App im Vordergrund“ galt Stromblick selbst, sobald das Menüleisten-Fenster offen war. Dadurch kam der Vorschlag zurück, die App zu beenden, in der gerade gearbeitet wird; ruhende Apps wurden falsch bewertet. | Das eigene Fenster zählt nicht als Vordergrund-App. |
| 5 | mittel | Ein kurzer Ruhezustand (unter 5 Min.) zählte als Zeit unter Last: Die Dauer kam von der Wanduhr, die Zähler stehen im Ruhezustand aber still. Energie und Rechenzeit wurden dann zu hoch ausgewiesen. | Die Dauer eines Messpunkts kommt aus der Betriebszeit ohne Ruhezustand. |
| 6 | mittel | Nach einem langen Ruhezustand lief „rechnet seit …“ bei Dauerläufern weiter, als hätten sie durchgerechnet. | Nach einer Messlücke über 5 Min. wird die Verfolgung neu aufgesetzt. |
| 7 | mittel | Bei „Netzwerk“ ohne Datenverkehr stand dauerhaft „Messe …“ mit Ladeanzeige. | Nach der ersten Messung steht dort „Gerade kein Datenverkehr.“ |
| 8 | niedrig | Herkunft eines Prozesses konnte „aus PID 4711“ lauten, wenn der Elternprozess schon beendet war. | Beendete Vorfahren ergeben keine Herkunftsangabe. |
| 9 | niedrig | Der Sprung von der Warnzeile zur aufgeklappten App konnte ins Leere gehen, weil die Liste beim Öffnen noch nicht vermessen war. | Die Zeile wird sofort aufgeklappt, gesprungen wird 0,4 s später. |
| 10 | niedrig | Der Verlauf schnitt Spitzen ab, wenn die Apps zusammen kurz über der Summe des Macs lagen (unterschiedliche Messzeitpunkte, vor allem bei Netzwerk). | Die y-Achse berücksichtigt die gestapelte Summe. |
| 11 | niedrig | Der Akkuanteil nannte „in der letzten Stunde“ bei 1,5 Std. und „in den letzten 24 Stunden“ bei 5 Std. Aufzeichnung. | Nur bei rund 1 Std. bzw. ab 23,5 Std. stehen diese Worte, sonst „seit 14:05 Uhr“. |

**Geprüft und in Ordnung:**

- Besitz- und Hash-Prüfung des Root-Helfers vor jedem Aufruf im Verlauf.
- PID-Wiederverwendung vor dem Beenden von Prozessen (Startzeit und Nutzer werden frisch geprüft).
- Treemap-Layout bei leeren Flächen.
- Zählerüberläufe: 32-Bit-Kernticks, 64-Bit-Schnittstellenzähler, sinkende `nettop`-Zähler.
- Zusammenfassen alter Messpunkte, nach Dauer gewichtet.

**Bekannt, nicht geändert:**

- Ohne Root-Helfer sieht Stromblick nur eigene Prozesse; Netzwerk von Systemdiensten landet dann in „Übrige“.
- Der Verlauf speichert je Punkt nur die stärksten Apps; sehr kleine Apps zählen im Abschnitt „Wohin die Energie geht“ zu „Display und System“.
- Im echten Menüleisten-Fenster ungeprüft: Esc, der animierte Höhenwechsel und die Rückfrage beim Beenden von Prozessen.

**Nachtrag zum Fehler-Audit:** Die Karten beim Überfahren (Treemap, Verlauf) hatten einen Materialhintergrund (`.regularMaterial`). Ein Material im Liquid-Glass-Menüleisten-Fenster ließ das ganze Fenster durchlässiger zeichnen: Inhalte anderer Fenster schienen durch, und die Trennstriche der Segmente verrutschten. Die Karten haben jetzt einen deckenden Grund (`hoverCardBackground`). Im echten Menüleisten-Fenster bestätigt.

## 14. Neuer Name: Tacho (2. Dezember 2026)

„Stromblick“ und der Blitz sagten nur „Strom“; die App zeigt aber vier Kennzahlen. Neuer Name: **Tacho**. Ein Messinstrument, das zeigt, wie stark der Mac gerade arbeitet.

- **Menüleiste:** SF Symbol `gauge.with.dots.needle.33percent` als Vorlage. Bei „Wach halten“ oder „Zugeklappt weiterlaufen“ sitzt oben rechts ein freigestellter Punkt; beide Zustände sind gleich groß.
- **Programmsymbol:** `Icon/Tacho.icon` (Icon Composer, Liquid Glass): weißer Tacho als Glasebene auf tiefblauem Verlauf. `build.sh` übersetzt es mit `actool` in `Assets.car` und `Tacho.icns`.
- **Bundle:** `local.tacho`, App `/Applications/Tacho.app`. Beim ersten Start werden Kennzahl, Menüleisten-Anzeige und Dauer von „Wach halten“ aus `local.stromblick` übernommen.
- **Helfer:** neuer Ort `/Library/PrivilegedHelperTools/local.tacho.helper`. Beim Installieren entfernt dieselbe Passwortabfrage den Helfer am alten Ort.
- Der Projektordner heißt weiterhin `Stromblick`; die Konzept-Dokumente beschreiben die Entstehung unter dem alten Namen.

## 15. Sprachen: Englisch, Deutsch (2. Dezember 2026)

- **Englisch ist Standard**, Deutsch erscheint bei deutschem System. Die App meldet beide Sprachen bei macOS an (Entwicklungssprache Englisch, `en.lproj` und `de.lproj`). Systemtexte wie „Abbrechen“ oder „Cancel“ passen deshalb zur gewählten Sprache. In den Systemeinstellungen lässt sich die Sprache auch nur für Tacho festlegen (Allgemein › Sprache & Region › Apps).
- **Texte stehen im Code nebeneinander:** `tr("Deutsch", "English")` (`Sources/Localization.swift`). Jede Sprache baut ihre Sätze mit eigener Wortstellung; das ist bei den Hinweisen wichtig, weil sie aus Werten zusammengesetzt sind.
- **Zahlen, Uhrzeiten und Datumsangaben** folgen dem Regionalformat, nicht der Sprache (englische Oberfläche mit deutscher Region: „16,5 W“).
- **Prozent:** `percentSign`, deutsch „42 %“, englisch „42%“.
- **Begriffe** wie in der englischen Aktivitätsanzeige: Power, CPU, Memory, Network, Memory pressure, Wired, Compressed, Swap. Für die App: Keep Awake, Run with Lid Closed, Background Services, Insights.
- **„Hintergrunddienste“ ist zugleich Zeilenschlüssel** (Aufklappen, Sprung aus Hinweisen und Treemap). Alle Stellen nutzen dasselbe `tr(...)`, damit das in beiden Sprachen passt.
- Prüfstand: `TACHO_LANGUAGE=en` oder `de` erzwingt eine Sprache ohne App-Bundle.
