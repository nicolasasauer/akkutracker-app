# Architektur

Wie dieses Projekt aufgebaut ist und warum es so aufgebaut ist. Gedacht zum
Nachvollziehen und Weiterbauen — die Begründungen stehen bewusst dabei, weil
sich an mehreren Stellen eine naheliegende Lösung als falsch herausgestellt hat.

---

## 1. Überblick

Das Projekt wertet selbst geloggte Ladesessions eines Smartphones aus. Es gibt
**zwei Implementierungen derselben Analyse**:

| | Wo | Wofür |
|---|---|---|
| `auswertung.py` | PC | Tiefenanalyse, erzeugt Grafiken, Berichte, HTML-Dashboard |
| `app/` (Flutter) | Android + Windows | Aufzeichnung (SQLite) und Auswertung unterwegs |

Zwei Implementierungen sind eine Belastung — sie können auseinanderdriften.
Dagegen steht ein **Golden-Test**: Die Dart-Pipeline liest dieselben CSVs und
muss dieselben Kennzahlen liefern wie die zuletzt von Python erzeugte
`session_kennzahlen.csv`. Weicht ein Wert ab, schlägt der Test fehl. Das ist die
zentrale Sicherung dieses Projekts — wer eine Seite ändert, muss die andere
mitziehen.

```
ChargingLog_*.csv ──┬──> auswertung.py ──> Testergebnisse/Auswertung_<Zeit>/
                    │                       ├── 01..09_*.png
                    │                       ├── session_kennzahlen.csv ◄──┐
                    │                       ├── kennzahlen_pro_ladeart.csv│
                    │                       ├── BERICHT.md                │
                    │                       └── dashboard.html            │
                    │                                                     │
                    └──> app/ (Dart) ──> Diagramme, Tabellen              │
                              └── test/pipeline_test.dart ────────────────┘
                                        Golden-Test vergleicht beide
```

---

## 2. Die Daten

### Dateiname

```
ChargingLog_<Ladeart>_<MM>_<JJJJ>.csv     während des Ladens
Ruhe_<MM>_<JJJJ>.csv                       außerhalb von Ladevorgängen
```

Die Ladeart ist eine Nummer, der der Code Namen und Farben zuordnet. Zweistellige
Nummern sind erlaubt (`ChargingLog_10_08_2026.csv`) — der reguläre Ausdruck
`ChargingLog_(\d+)_(\d{2})_(\d{4})\.csv$` trennt korrekt, weil auf die
Ladeart-Gruppe zwingend `_MM_JJJJ` folgen muss.

Die Leerlaufdateien tragen **bewusst einen anderen Präfix**. `istLogdatei()` in
[quelle.dart](app/lib/daten/quelle.dart) und der Dateiglob in `auswertung.py`
suchen nach `ChargingLog_`; die Ruhedateien werden damit stillschweigend
übersprungen. So kam eine zweite Datenreihe dazu, ohne dass Pipeline oder
Golden-Test angefasst werden mussten. Sie tragen keine Ladeart im Namen — es
wird ja gerade nicht geladen — und **keine Markerzeilen**, weil es im Leerlauf
keine Sessions gibt.

### Zeilenformat

```
18.11.2025;18:59:11;34,1;-1.425;14
01.07.2026;1:43:37;36,8;0.871;14;4.009      ← seit 08/2026 mit Spannung
15.08.2026;10:41:05;31,2;0.9;60;3.912;1     ← dazu der Bildschirmzustand
```

| Spalte | Inhalt | Eigenheit |
|---|---|---|
| 1 | Datum `TT.MM.JJJJ` | |
| 2 | Uhrzeit | **Stunde ohne führende Null** (`1:43:37`) |
| 3 | Akkutemperatur °C | **Dezimalkomma** |
| 4 | Akkustrom A | **Dezimalpunkt**, positiv beim Laden |
| 5 | Ladestand % | ganzzahlig |
| 6 | Akkuspannung V | **optional**, Dezimalpunkt |
| 7 | Bildschirm an | **optional**, `1` oder `0` |

Beide Parser akzeptieren **5, 6 oder 7 Spalten**. Die 24 Altdateien bleiben damit
unverändert gültig, neue dürfen mehr mitbringen.

Fehlt eine der beiden neuen Größen, entfällt die Spalte ersatzlos statt einen
Platzhalter zu bekommen — und der Parser liefert dafür `null` statt `false`.
Das ist keine Kosmetik: Würden die Altdateien als „Bildschirm war aus" gelesen,
käme jede Auswertung nach Ursache zum falschen Ergebnis. Die siebte Spalte setzt
außerdem die sechste voraus, sonst wäre nicht erkennbar, welche Größe in Spalte
sechs steht.

Sessions trennt eine Markerzeile:

```
----------------Neue_Ladesession----------------
```

### Zwei Fallstricke, die echte Fehler verursacht haben

**(a) Sessions laufen über Dateigrenzen.** Der Logger legt zum Monatswechsel
eine neue Datei an — **ohne** Markerzeile, wenn gerade eine Session läuft. Eine
Ladung über Mitternacht des Monatsersten steht deshalb zur Hälfte in der alten
und zur Hälfte in der neuen Datei (z. B. 30.06. → 01.07.2026). Wer die Dateien
einzeln parst, zerschneidet solche Sessions.

Folge für den Code: Der Session-Zähler läuft **dateiübergreifend**, und die
Dateien werden nach **(Ladeart, Jahr, Monat)** sortiert verarbeitet — nicht nach
Dateinamen. Alphabetisch stünde `ChargingLog_2_01_2026` vor
`ChargingLog_2_11_2025` und `ChargingLog_10_08_2026` ganz vorne; die
Vormonatsdatei wäre dann nicht der Vorgänger.

**(b) Doppelte Zeitstempel.** In manchen Abschnitten liefen offenbar zwei Logger
parallel (z. B. am 15.12.2025 gegen 19:53), sodass derselbe Zeitstempel zweimal
mit unterschiedlichem Strom auftaucht. Weil die Kennzahlen Messpunkte mit ihrem
Zeitabstand gewichten, bekommt bei Gleichstand ein Punkt das Gewicht 0 und der
andere das volle Intervall — die **Reihenfolge entscheidet über das Ergebnis**.
Deshalb muss stabil sortiert werden (bei gleichem Zeitstempel bleibt die
Reihenfolge aus der Datei). pandas tut das bei mehrspaltigem Sortieren von
selbst, Darts `List.sort` nicht.

---

## 3. Die Analyse-Pipeline

Fünf Schritte, in beiden Implementierungen identisch.

### 3.1 Einlesen

`parse_zeile` / `parseZeile` zerlegt eine Zeile und verwirft unphysikalische
Werte (Temperatur außerhalb −20…80 °C, Strom außerhalb ±10 A, Ladestand
außerhalb 0…100 %, Spannung außerhalb 2…5 V). Ein defekter Wert kostet eine
Zeile, nicht den ganzen Lauf.

### 3.2 Bereinigen

1. **An Messlücken > 10 min teilen.** Das Logging-Intervall beträgt ~30 s; eine
   deutlich größere Lücke heißt, der Logger hat pausiert. Davor und danach sind
   physikalisch getrennte Vorgänge.
2. **Führende Punkte mit Strom ≤ 0 abschneiden.** Der erste Messpunkt einer
   Session zeigt fast immer einen negativen Strom — das ist noch der
   Entladestrom, bevor die Ladeelektronik anspringt. Negative Ströme *mitten* in
   einer Session bleiben erhalten, die sind echtes Verhalten.
3. **Relativzeit** in Minuten seit Sessionstart berechnen.

### 3.3 Kennzahlen je Session

Nur Sessions ab 5 min und 8 Messpunkten gehen ein — kurzes Auflegen oder
Verrutschen erzeugt sonst viele Mini-Sessions, die die Verteilungen verrauschen.

| Kennzahl | Definition und Begründung |
|---|---|
| `delta_t_max` | Maximum minus Starttemperatur. **Aussagekräftiger als die Absoluttemperatur**, weil die Starttemperatur als Näherung für die Umgebungstemperatur wirkt — im Sommer ist `temp_max` sonst automatisch höher. |
| `aufheizrate_C_min` | Steigung einer Ausgleichsgeraden über die ersten 10 min. Ein Fit ist robuster als (T_ende − T_start)/t, weil die Temperatur in 0,1-°C-Stufen quantisiert ist und einzelne Sprünge sonst durchschlagen. |
| `gleichgewicht_temp` | Median des letzten Drittels bei Sessions ab 20 min. Nach der Aufheizphase pendelt sich ein Gleichgewicht aus Wärmeeintrag und -abfuhr ein. |
| `strom_mittel_A` | **Zeitgewichteter** Mittelwert. Ungleichmäßige Logging-Abstände würden sonst verzerren. Der letzte Punkt hat kein Folgeintervall und bekommt das Median-Intervall der Session. |
| `leistung_mittel_W` | Mit Spannung: zeitgewichtetes Mittel von U·I. Ohne: I × 3,85 V. `leistung_gemessen` sagt, was gilt. **Gemischte Sessions bleiben bei der Schätzung** — halb gemessen wäre schlechter als sauber deklariert geschätzt. |
| `leistung_spitze_W` | **95-%-Quantil** der Momentanleistung, nicht das Maximum. Der Ladestrom rauscht von Sample zu Sample; ein einzelner Ausreißer wäre die Decke des Rauschens, nicht die Leistungsfähigkeit des Geräts. |
| `zeit_ueber_40_min` | Aufsummierte Zeit über 40 °C. Maß für die thermische Belastung; erhöhte Temperatur beschleunigt die Alterung von Li-Ion-Zellen. |
| `temp_ende` | Temperatur am Sessionende. Der Abstand zu `temp_max` zeigt, wie viel Wärme beim Abnehmen noch im Gerät steckt. |
| `dauer_unter_80_min`, `dauer_ab_80_min` | Zeit unter- bzw. oberhalb von 80 % Ladestand, zeitgewichtet wie `zeit_ueber_40_min`. |
| `laderate_unter_80_pct_h`, `laderate_ab_80_pct_h` | Ladetempo je Phase. Der Zuwachs wird **über die Phasengrenze** gerechnet (`min(soc_ende, 80) − min(soc_start, 80)`), nicht über die Samples — sonst zählte der Übergangspunkt in beide Phasen. Leer, wenn eine Phase unter zwei Minuten bleibt: Eine Rate daraus wäre geraten. |

### 3.4 Die „mittlere Ladesession"

Alle Sessions werden auf ein gemeinsames Minutenraster gebracht. Die Reihenfolge
ist entscheidend:

1. **Erst** pro Session und Minute mitteln — damit jede Session gleich viel
   Gewicht hat, unabhängig davon, wie dicht sie geloggt hat.
2. **Dann** über die Sessions einer Ladeart Median und Quartile bilden.

Temperatur und Ladestand gehen als Differenz zum Sessionstart ein, sonst
verglichen die Kurven Umgebungstemperaturen statt Ladeverhalten.

**Survivorship-Kürzung:** Eine Minute wird nur gezeigt, solange mindestens 8
Sessions beitragen. Nach 60 min sind sonst nur noch die langen Sessions übrig,
und der Median beschriebe eine kleine, nicht repräsentative Teilmenge.

Für Ladearten **unter** dieser Schwelle (eine gerade erst gekaufte etwa) gibt es
statt einer leeren Fläche die **Einzelverläufe** der vorhandenen Sessions, dünn
gezeichnet. Ohne diesen Rückfall bleibt eine neue Messreihe unsichtbar.

### 3.5 Bins

* **Throttling:** Median-Strom je 1-°C-Temperatur-Bin. Messpunkte ab 90 %
  Ladestand fliegen raus — dort fällt der Strom wegen des normalen Taperings,
  was sonst fälschlich wie thermisches Drosseln aussähe.
* **Ladekurve:** Median-Strom je 2-%-Ladestand-Bin.

Beide zeigen nur Bins mit mindestens 30 Messpunkten.

---

## 4. Statistische Feinheiten

Drei Stellen, an denen Dart im Standard anders rechnet als NumPy/pandas. Ohne
Angleichung weicht die App von der Referenz ab.

**Quantile mit linearer Interpolation.** `numpy.percentile` und
`pandas.quantile` interpolieren zwischen den Nachbarwerten:
`pos = q·(n−1)`, dann linear zwischen `a[⌊pos⌋]` und `a[⌈pos⌉]`.

**Runden zur geraden Zahl.** NumPy rundet bei exakt `.5` zur geraden Zahl
(34,5 → 34; 35,5 → 36), Darts `round()` von der Null weg. Die Temperaturen liegen
in 0,1-°C-Schritten vor, exakte `.5`-Werte treten also regelmäßig auf und würden
in den falschen Temperatur-Bin fallen.

**Stabile Sortierung.** Siehe Fallstrick (b) oben.

Alle drei stehen in `app/lib/analyse/statistik.dart` und sind mit eigenen Tests
abgesichert.

---

## 5. Die App

### Schichten

```
lib/
  analyse/     Reine Berechnung, kein Flutter-Import — im Test ohne UI lauffähig
    konstanten.dart    Filter- und Analyseparameter, 1:1 aus auswertung.py
    statistik.dart     Median, Quantile, Ausgleichsgerade, Rundung
    parser.dart        CSV -> Sessions (inkl. dateiübergreifender Zähler)
    pipeline.dart      Bereinigung, Kennzahlen je Session
    aggregation.dart   Median-Kurven, Einzelverläufe, Bins, Aggregate
    kapazitaet.dart    Geschätzte Kapazität aus der Ladungsbilanz
    verbrauch.dart     Verbrauch beim Entladen, Bildschirm an/aus
    auswerten.dart     bestandAusDateien (CSV), auswertenBestand (Orchestrator)
    live_ladung.dart   Kennzahlen aus Sekundenwerten (Energie, Raten, Restzeit)

  model/       Datentypen (Messpunkt, Session, Kennzahlen, Ladeart)
    bestand.dart       Alle Messdaten, egal ob aus Datenbank oder CSV

  daten/       Woher die Daten kommen
    datenbank.dart     sqflite: Bestand lesen, CSV-Import
    lader.dart         CSV-Ordner (Android: Import/Export, Desktop: Quelle)
    quelle*.dart       SAF (Android) bzw. Dateisystem (Desktop)

  logging/dienst.dart  Kanal zum Dienst: Befehle + Livestrom

  zustand/app_daten.dart
    AppDaten           Bestand, Auswertung, Ladegeräte, Zeitraum, Filter
    LiveDaten          Dienstzustand, Akkuwerte, Einstellungen (Stream)
    AppScope           stellt beides im Widget-Baum bereit

  ui/
    hauptseite.dart       Untere Navigation: Jetzt, Verlauf, Auswertung, Ladungen
    jetzt_seite.dart      Livewerte, Ladegerät-Chips, Einrichtung, Import-Hinweis
    ladedashboard_seite.dart  Laufende Ladung im Sekundentakt: Kennzahlen,
                              Temperatur, Leistung, Ladestand
    verlauf_seite.dart    Ein Tag: Temperatur und Ladestand, auch im Leerlauf
    auswertung_seite.dart Fazit + Bereiche Laden / Wärme / Akku / Orte
    ladungen_seite.dart   Liste, Langdruck bucht um oder löscht, CSV-Export
    einstellungen_seite.dart  Aufzeichnung, Ladegeräte, Meldungen,
                              Akku (Nennkapazität), Darstellung, Daten, Zuverlässigkeit
    gestaltung.dart       Theme (Material 3, Inter, Akzentfarbe), Flaechen
    bausteine.dart        StatKarte, Abschnitt, Farbpunkt, ladungOeffnen()
    diagramme/            Linien, Streu, Boxplot, Tagesdiagramm, Streu-3D
```

Die Analyse-Schicht importiert **kein Flutter**. Dadurch läuft sie in reinen
Dart-Tests, und die Trennung erzwingt, dass keine Darstellungslogik in die
Berechnung rutscht.

Der Zustand liegt in zwei `ChangeNotifier`n statt in einem StatefulWidget, das
alles durchreicht. Getrennt, weil die Livewerte jede Sekunde wechseln: Hinge
alles an einem Notifier, zöge jede Seite jede Sekunde neu.

### Datenfluss

```
LoggingService.kt ──Insert──> akku.db (SQLite, app-privat)
       │                          │
       │ Livestrom (EventChannel) │ sqflite, lesend (+ CSV-Import)
       v                          v
   LiveDaten              AppDaten.aktualisieren()
   (1 s, nur im              ├─ db.stand() gleich? -> nichts tun
    Vordergrund)             ├─ db.laden() -> Bestand
       │ Ladung zu Ende ────>└─ compute(auswertenBestand, bestand.ab(zeitraum))
       v                            -> Ergebnis -> Auswertung
   Jetzt-Seite            Bestand -> Verlauf, Ladungen
```

Auf dem Desktop gibt es weder Dienst noch Datenbank; dort entsteht der Bestand
mit `bestandAusDateien` aus dem Projektordner. Ab dem Bestand ist der Weg
derselbe.

### SAF nur noch für Import und Export

Der Dienst schreibt nicht mehr in einen freigegebenen Ordner. Das Storage
Access Framework bleibt für zwei Dinge: alte CSVs importieren und die
Datenbank exportieren. Dafür braucht es weiterhin keine deklarierte
Berechtigung — der Nutzer wählt den Ordner im Systemdialog.
`MANAGE_EXTERNAL_STORAGE` bekäme eine Auswertungs-App im Play Store ohnehin
nicht.

### Gestaltung

Angelehnt an den Auto Tracker: flaches Material 3, Schrift Inter (eingebettet,
die App hat keine Internet-Berechtigung), Karten mit Radius 20 auf
`surfaceContainerLow` ohne Schatten, Buttons 52 px hoch. Hell, Dunkel oder
System und eine von fünf Akzentfarben sind in den Einstellungen wählbar.

Farbe hat eine Aufgabe: Jedes Ladegerät behält seine feste Farbe aus
`model/ladeart.dart` (dieselbe Palette wie die PC-Auswertung), Bernstein
steht für Wärme. Die Akzentfarbe trägt nur Bedienelemente und den Livestatus.
`Flaechen` leitet die Farben der selbst gezeichneten Diagramme aus dem
Farbschema ab, damit sie zu jeder Akzentfarbe und in beiden Modi passen.

### Umgang mit dem Akku

`analyse/nutzung.dart` legt Leerlauf und Ladungen zu einem Zeitstrahl zusammen.
Ladungen sind lückenlos erfasst, der Leerlauf nicht — ohne Gegenmaßnahme wäre
die Ladezeit überall übergewichtet:

* Lücken im Leerlauf bis drei Stunden werden überbrückt, der Ladestand linear.
* Der **Umschlag** rechnet über Kalendertage, nicht über erfasste Zeit. Pausen
  über drei Tage gelten als ausgeschaltete Aufzeichnung und zählen nicht mit.
* Ein Auf- oder Abstieg endet erst bei einer Gegenbewegung von drei
  Prozentpunkten, sonst zählte das Zittern der Anzeige als Ladung.

Niedriger Ladestand wird gezeigt, aber nicht bewertet: Kalendarisch schadet er
nicht. Der „größte Hebel" ist der Faktor mit der schlechtesten Einordnung;
eine Gewichtung der Faktoren gegeneinander wäre nicht belegt.

### Kapazität und SOH

`analyse/kapazitaet.dart` integriert den Strom je Ladung vom ersten bis zum
letzten Prozentsprung der Anzeige und rechnet auf 100 % hoch. Es zählen nur
lückenlose Abschnitte (höchstens 3 min zwischen zwei Punkten) ab 30
Prozentpunkten Hub. Ausgewiesen wird der Median der letzten 20 Ladungen im
gewählten Zeitraum, frühestens ab fünf; der Verlauf zeigt Monatsmedian und
Quartile.

Strom und Ladestand stammen beide aus der Fuel Gauge. Der **Absolutwert** ist
deshalb unsicher, der **Verlauf** belastbarer — außer das Gerät kalibriert
seine Anzeige neu. Höherer Ladestrom ergibt etwas höhere Werte.

Den SOH gibt es nur, wenn der Nutzer die Nennkapazität eingetragen hat. Sie
liegt in den Flutter-Preferences, weil der Dienst sie nicht braucht.

### Verbrauch

`analyse/verbrauch.dart` zählt, um wie viele Prozentpunkte der Ladestand je
Stunde fällt, getrennt nach Bildschirm an und aus. Bewusst **nicht** über den
Strom: Zum Ablesen muss das Gerät wach sein, der Tiefschlaf wäre nie zu sehen.
Watt entstehen erst über die geschätzte Kapazität.

Damit der Wechsel genau zugeordnet ist, schreibt der Dienst im Leerlauf bei
jedem `ACTION_SCREEN_ON`/`_OFF` einen Punkt. Lücken bis drei Stunden zählen als
„Bildschirm aus": Wäre das Gerät wach, fiele alle fünf Minuten ein Punkt.

### Diagramme

Alle Linien- und Streudiagramme teilen sich `ui/achsen.dart`: Rasterabstände
fallen auf runde Zahlen (Faktoren 1, 2, 5, 10 — **bewusst ohne 2,5**, das
ergäbe Achsen wie „3, 5, 8" mit scheinbar ungleichen Abständen), und
Randbeschriftungen werden unterdrückt, wenn sie nicht auf dem Raster liegen.

**Der Messcursor ersetzt den Tooltip.** Auf einem Touchscreen liegt ein
schwebender Tooltip unter dem Finger. Stattdessen wandert beim Ziehen eine
senkrechte Linie durch das Diagramm, und die Werte stehen in einer festen
Leiste darüber. Das gilt auch für das Tagesdiagramm im Verlauf.

**Zoom über eigene Gesten.** Sobald in `fl_chart` eine Skalierungsachse gesetzt
ist, legt es einen `InteractiveViewer` über das Diagramm, dessen Gestenerkennung
das Ziehen für sich beansprucht — der Messcursor bekäme es nie zu sehen. Verlauf
und einzelne Ladung nutzen deshalb `ZoomGesten` (`ui/zeitachse.dart`): zwei
Finger zoomen, gezoomt ziehen verschiebt, antippen setzt den Zeiger. Ausschnitt
(`model/ausschnitt.dart`) und Zeiger liegen in einer `Zeitachse`, die sich alle
Diagramme der Seite teilen. Auswertung, Kapazität und Ladedashboard haben keine
Zeitachse und damit bewusst keinen Zoom.

Boxplots sind selbst gezeichnet (`CustomPainter`), weil `fl_chart` keine kennt.
Das **3D-Streudiagramm** (`streu_3d.dart`) stammt unverändert aus dem Auto
Tracker: Strom, Temperatur und Ladestand je Messpunkt, Farbe = Ladegerät. Es
ist für Tausende Punkte gebaut; die Auswertung dünnt deshalb gleichmäßig auf
rund 4000 aus.

---

## 6. Logging in der App

### Aufbau

```
android/.../kotlin/de/nicolassauer/akku_auswertung/
  LoggingService.kt     Vordergrunddienst: Antrieb, Ladungen, Leerlauf
  Datenbank.kt          SQLite-Schema und Schreibzugriffe
  Einstellungen.kt      Alle Einstellungen der Aufzeichnung, einzige Quelle
  Meldungen.kt          Dauermeldung, Zusammenfassung, Warnung, Nachfrage
  Livestrom.kt          EventChannel: Zustand, Akkuwerte, neue Sekundenwerte
  Feinpuffer.kt         Sekundenwerte der laufenden Ladung, nur im RAM
  AkkuLeser.kt          Messwerte aus Broadcast + BatteryManager
  RuheSchreiber.kt      Schreibregel für den Leerlauf (reine Funktion)
  Ladearten.kt          Namen aus der Datenbank, zuletzt genutzte je Art
  CsvSchreiber.kt       Zeilenformat (für den Export)
  StandortSchreiber.kt  Zeilenformat der Ladeorte (für den Export)
  CsvExport.kt          Datenbank -> CSV in neuen Unterordner
  Altbestand.kt         Einmalig: Journal, Puffer und Namen der CSV-Zeit
  NeustartEmpfaenger.kt Dienst nach Neustart/Update wieder hochfahren
  MainActivity.kt       MethodChannel + EventChannel
```

### Datenbank

Seit 1.1.0 liegen alle Messpunkte in `akku.db` im app-eigenen Bereich. Das
Schema legt nur `Datenbank.kt` an; Dart öffnet die Datei erst, nachdem der
Kanal `datenbankPfad` das sichergestellt hat.

| Tabelle | Inhalt |
|---|---|
| `ladegeraet(typ, name)` | Ladegeräte; `typ` ist die Nummer aus den CSV-Dateinamen |
| `ladung(id, typ, beginn, ende, verbindung, importiert)` | eine Ladesession; `ende` ist `NULL`, solange sie läuft |
| `messpunkt(id, zeit, ladung_id, temp, strom, soc, spannung, bildschirm, importiert)` | `ladung_id` ist `NULL` im Leerlauf |
| `standort(id, zeit, breite, laenge, genauigkeit, typ, ladung_id, importiert)` | Ladeort-Fixe |

Zeiten in Millisekunden seit 1970. WAL-Modus, weil zwei Verbindungen auf die
Datei zugreifen (Dienst schreibt, sqflite liest).

### Ablauf einer Ladung

1. Der Dienst läuft dauerhaft und lauscht auf An- und Abstecken.
2. Beim Anstecken legt er eine Zeile in `ladung` an; vorbelegt wird das
   **zuletzt für genau diese Verbindungsart** genutzte Ladegerät — eine
   ausdrückliche Wahl gewinnt immer.
3. Alle 30 s wandert ein Messpunkt als Insert in `messpunkt`. Das übersteht
   einen Absturz; ein Journal braucht es nicht mehr.
4. Beim Abstecken bekommt die Ladung ihr `ende`. Wurde der Dienst mitten in
   einer Ladung abgeräumt, schließt `offeneLadungenSchliessen()` sie beim
   nächsten Start mit dem Zeitpunkt des letzten Punkts.

Das Ladegerät lässt sich **jederzeit** ändern: auf „Jetzt" per Chip, in der
Benachrichtigung per Schnellaktion, und für vergangene Ladungen per Langdruck
in der Liste. Mit CSV hieß das, Zeilen zwischen Dateien zu verschieben; jetzt
ist es ein Feld.

### Meldungen an den Nutzer

Vier Benachrichtigungen in drei Kanälen (`Meldungen.kt`):

| Meldung | Kanal | Wann |
|---|---|---|
| Dauermeldung des Dienstes | `logging`, IMPORTANCE_LOW | durchgehend, solange aufgezeichnet wird |
| Zusammenfassung nach dem Laden | `logging` | beim Abstecken, nur ab 8 Messpunkten |
| Temperaturwarnung | `warnung`, IMPORTANCE_DEFAULT | beim Überschreiten der Schwelle, Hysterese 2 °C |
| Nachfrage zum Ladegerät | `nachfrage` | beim Anstecken, wenn eingeschaltet und ab zwei Ladegeräten |

Getrennte Kanäle, weil das eine still bleiben soll und das andere auffallen
muss — beides lässt sich im System einzeln regeln.

### Zustand an die Oberfläche

Früher fragte Dart mit drei Timern (1 s, 2 s, 5 s, je nach Seite) über den
MethodChannel nach. Jetzt schickt `Livestrom.kt` Zustand und Akkuwerte über
einen EventChannel: jede Sekunde, solange jemand zuhört, und sofort, wenn der
Dienst etwas meldet. Im Hintergrund kündigt die App das Abo, dann läuft dort
nichts.

Die Dauermeldung hängt an einem eigenen Puls (1 s), der **nur anzeigt** und
ausschließlich bei eingeschaltetem Bildschirm läuft; neu gezeichnet wird nur,
wenn sich sichtbar etwas geändert hat.

### Ladedashboard: Sekundenwerte nur im Arbeitsspeicher

Gespeichert wird beim Laden weiterhin alle 30 s — das reicht für die
Auswertung und hält die Datenbank klein. Für die Ansicht der laufenden Ladung
ist das zu grob: Nach dem Anstecken stünde minutenlang keine Kurve da.

Deshalb tastet der Dienst während einer Ladung zusätzlich **jede Sekunde** ab
und legt den Punkt in `Feinpuffer.kt` ab — einen Ring im Arbeitsspeicher
(sechs Stunden, rund 860 KB), der beim nächsten Anstecken geleert wird. In die
Datenbank geht davon nichts. Das kostet praktisch nichts: Das Gerät hängt am
Strom, und Doze greift beim Laden nicht.

Jeder Punkt trägt eine fortlaufende Nummer. Der Livestrom merkt sich, bis
wohin der Zuhörer schon versorgt ist, und schickt mit jedem Stand nur die
neuen Punkte (gepackt als `Float64List`); ein neuer Zuhörer bekommt einmal den
ganzen Puffer. So steht beim Öffnen sofort der ganze bisherige Verlauf da.

Stirbt der Prozess, ist der Puffer weg. Das Dashboard füllt dann mit den
30-Sekunden-Punkten aus der Datenbank auf, was vor dem Puffer liegt.

Die Kennzahlen (`analyse/live_ladung.dart`) sind bewusst von der Pipeline
getrennt, damit der Golden-Test unberührt bleibt:

* **Energie** als Integral über U·I; ohne gemessene Spannung mit 3,85 V
  geschätzt und so gekennzeichnet. Lücken über zwei Minuten werden nicht
  überbrückt.
* **Aufheizrate** als Ausgleichsgerade über die letzten fünf Minuten — die
  Temperatur kommt in 0,1-°C-Stufen, eine Differenz würde eine einzelne Stufe
  vervielfachen.
* **Laderate** zwischen zwei Wechseln des (ganzzahligen) Ladestands, nicht ab
  Fensteranfang; daraus die **Restzeit** bis 80 % und grob bis voll.
* **Vergleich** mit der typischen Kurve des Ladegeräts zur selben Minute.
* Für die Diagramme wird auf höchstens 600 Punkte gemittelt, nicht jeder n-te
  Punkt genommen — bei 1 Hz rauscht der Strom stark.

### Einstellungen an einer Stelle

`Einstellungen.kt` ist die einzige Quelle für alles, was die Aufzeichnung
betrifft. Dart liest (`einstellungen`) und schreibt (`einstellungSetzen`) über
den Kanal. Vorher lagen die Werte doppelt — in den Flutter-Preferences und in
denen des Dienstes, dazu als Kopie in statischen Feldern. Nur Thema und
Akzentfarbe bleiben in Dart, weil der Dienst sie nie braucht.

### Aufzeichnung im Leerlauf

Wärme lässt den Akku altern, geladen wird aber nur zwei bis vier Stunden am
Tag. Der Rest — Navigation im Auto, Sonne, Spiele — fehlte in den Daten. Seit
08/2026 zeichnet der Dienst auf Wunsch auch dazwischen auf, seit 1.1.0 ist es
im Tab „Verlauf" auch zu sehen.

| Zustand | Antrieb | Warum |
|---|---|---|
| Laden | Handler alle 30 s | Der Ladestrom kommt aus dem `BatteryManager`, an dem kein Ereignis hängt — er muss gepollt werden. |
| Leerlauf | `ACTION_BATTERY_CHANGED`, dazu ein Puls alle 5 min und jeder Bildschirmwechsel | Diesen Broadcast sendet Android ohnehin; die CPU ist dann schon wach. Der Puls ist die Untergrenze. |

**Die Schreibregel** steht als reine Funktion in `RuheSchreiber.schreiben()`:

* im ruhigen Verlauf ab 0,5 °C Änderung, spätestens nach 5 min
* verschärft auf 0,2 °C und 60 s, sobald die letzten beiden Punkte mindestens
  0,2 °C/min ergeben
* nie öfter als alle 20 s (Broadcasts können in Schüben kommen)

Aus dem Broadcast wird nur die **Temperatur** gelesen; erst wenn die Regel
„schreiben" sagt, holt der Dienst Strom, Spannung und Bildschirmzustand. Der
Puffer und das 15-Minuten-Spülen der CSV-Zeit entfallen: Ein Insert ist
billig, und den teuren Weg über SAF gibt es im Dienst nicht mehr.

**Nach dem Abstecken** wird der Stand zurückgesetzt, damit sofort ein Punkt
fällt: Dort beginnt die Abkühlkurve.

Was bleibt: Im Doze unterdrückt Android auch Broadcasts, nachts entstehen also
Lücken. Die zeitgewichteten Mittelwerte kommen damit zurecht (Abschnitt 4).

### Messwerte aus zwei Quellen

| Größe | Quelle | Einheit auf dem Galaxy S23 |
|---|---|---|
| Temperatur | `ACTION_BATTERY_CHANGED` → `EXTRA_TEMPERATURE` | Zehntelgrad |
| Ladestand | `EXTRA_LEVEL` / `EXTRA_SCALE` | % |
| Spannung | `EXTRA_VOLTAGE` | Millivolt |
| Strom | `BatteryManager.BATTERY_PROPERTY_CURRENT_NOW` | **Milliampere**, positiv beim Laden |
| Verbindungsart | `EXTRA_PLUGGED` | kabellos / Kabel |

Der `BatteryManager` kennt **keine Spannung**, der Broadcast **keinen Strom**.
Android schreibt für Strom und Spannung **keine Einheit** vor; die Einheit
wird geräteweit aus dem größten gesehenen Betrag erkannt (`AkkuLeser.kt`).

### Fallstrick: SAF liefert zwei URI-Formen

Der Ordnerwähler gibt eine Dokument-URI (`…/tree/<id>/document/<id>`) zurück,
`persistedPermissions()` dagegen die Baum-URI (`…/tree/<id>`). Ein direkter
Stringvergleich findet nie eine Übereinstimmung — deshalb `safBaumUri()` in
`quelle_saf.dart`. Relevant für Import, Export und die Stromreparatur.

### Warum der Dienst so gebaut ist

* **Typ `specialUse`, nicht `dataSync`:** Letzterer darf seit API 35 nur noch
  sechs Stunden pro Tag laufen.
* **Dauerhaft laufend statt Start beim Anstecken:** Android blockiert das
  Starten eines Vordergrunddienstes aus dem Hintergrund.
* **Ausnahme von der Akkuoptimierung** ist nötig, sonst räumt Android den
  Dienst irgendwann ab. Auf One UI kommt „Apps im Ruhemodus" dazu.
* **Datenbankzugriffe auf dem Hauptthread:** Ein Insert in eine WAL-Datenbank
  dauert unter einer Millisekunde. Export und Kanalbefehle mit Dateizugriff
  laufen dagegen auf einem eigenen Thread (`MainActivity.hintergrund`).

---

## 7. Von CSV zu SQLite

Bis 1.0.0+8 stand an dieser Stelle die Begründung, warum CSV reicht: Die
Rohdaten werden einmal geschrieben und am Stück gelesen. Drei Dinge haben das
gekippt:

* **Das Ladegerät steckte im Dateinamen.** Eine Ladung nachträglich
  umzubuchen hieß, Zeilen zwischen Dateien zu verschieben — in der Praxis ging
  es nicht.
* **Jeder Punkt kostete einen SAF-Aufruf.** Deshalb gab es Journal und Puffer,
  und mit ihnen Stellen, an denen Daten verloren gehen konnten (das Journal
  wurde gelöscht, auch wenn das Schreiben fehlgeschlagen war).
* **Neue Ansichten brauchen Abfragen.** Ein Tag im Verlauf, die laufende
  Ladung — mit CSV hieß das, den ganzen Ordner zu lesen.

Die CSV bleibt als **Austauschformat**: Der Export schreibt exakt das bisherige
Format, sodass `auswertung.py` und der Golden-Test unverändert weiterlaufen. Er
legt einen neuen Unterordner `AkkuExport_<Datum>` an und überschreibt nie
etwas.

**Import.** Beim ersten Start nach dem Update bietet „Jetzt" an, die CSVs aus
dem bisherigen Ordner zu übernehmen. Zwei Regeln verhindern Dubletten: Ein
erneuter Import ersetzt den vorigen (`importiert = 1`), und übernommen wird
nur, was **vor** dem ersten von der App selbst aufgezeichneten Punkt liegt —
ein zurückimportierter Export verdoppelt nichts.

**Preis:** Die Daten liegen app-privat. Wird die App deinstalliert, sind sie
weg. Die App sagt das an zwei Stellen (Ladungen, Einstellungen) und legt den
Export nahe.

---

## 8. Tests

```
app/test/pipeline_test.dart
  Neue Ladearten 10 und 11     Zweistellige Nummern, Farben, Monatswechsel,
                               Einzelverläufe bei dünner Datenlage
  Akkuspannung                 5 und 6 Spalten, gemessene vs. geschätzte
                               Leistung, unplausible Werte
  Statistik-Bausteine          Quantile, Rundung zur geraden Zahl, Steigung
  Golden-Test                  Alle 727 Sessions gegen die Python-Referenz
app/test/bestand_test.dart     Tagesauswahl, Zeitraumfilter, Ladungs-Kennung
                               übersteht das Bereinigen, Reihenfolge wie aus
                               der Datenbank ändert keine Kennzahl
app/test/kapazitaet_test.dart  Kapazitätsschätzung, Karte, Eingabedialog
app/test/verbrauch_test.dart   Verbrauchsrechnung und Karte
app/test/nutzung_test.dart     Umschlag, Entladungen, Lücken, Monate, Hebel
app/test/widget_test.dart      Rauchtest: vier Tabs, Einstellungen, Thema

app/android/app/src/test/kotlin/…
  CsvSchreiberTest             Zeilenformat gegen echte Zeilen
  AltbestandUndExportTest      Altzeilen zurücklesen, Marker im Export
  RuheSchreiberTest, StandortSchreiberTest, StromreparaturTest, AkkuLeserTest
```

In GitHub Actions (`.github/workflows/android.yml`) laufen bei jedem Push die
Python-Referenz, `flutter analyze`, `flutter test` und die Kotlin-Tests. Von
Hand gestartet oder bei einem Tag `v*` entstehen zusätzlich ein signiertes
App Bundle und eine APK (Secrets `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`,
`KEY_ALIAS`, optional `KEY_PASSWORD`).

Der Golden-Test sucht selbstständig den **neuesten** Ordner unter
`Testergebnisse/` und liest `session_kennzahlen.csv` **über die Spaltennamen**,
nicht über feste Positionen — sonst bricht er, sobald die Python-Seite eine
Spalte ergänzt.

Ändert sich etwas an der Analyse, ist die Reihenfolge:
`python auswertung.py` ausführen, dann `flutter test`.

---

## 9. Entwickeln

```bash
python auswertung.py          # PC-Auswertung, erzeugt neuen Testergebnisse-Ordner
cd app && flutter test        # alle Tests inklusive Golden-Test
cd app && flutter run         # auf angeschlossenem Android-Gerät
cd app && flutter run -d windows   # Desktop, liest den Projektordner direkt
```

Der Windows-Build braucht den **Entwicklermodus** (Symlink-Unterstützung);
Android-Builds nicht.

`app/tool/dump_sessions.dart` gibt alle gültigen Sessions als Textliste aus —
nützlich, um bei einer Abweichung Python und Dart Zeile für Zeile zu vergleichen.
Damit wurden die beiden oben beschriebenen Fallstricke gefunden.

---

## 10. Neue Ladeart eintragen

An **drei** Stellen je Implementierung:

* `auswertung.py`: `TYP_NAMEN`, `FARBEN`, `FARBEN_DUNKEL`
* `app/lib/model/ladeart.dart`: `standardNamen`, `_farbenHell`, `_farbenDunkel`

Die geprüfte Palette hat acht Farbslots; belegt sind 1–6, 10 und 11. Eine neunte
Ladeart braucht eine bewusst gewählte Farbe — die Reserveliste ist nur ein
Notnagel für unbekannte Nummern. Zusätzlich lassen sich Namen in der App
überschreiben (Etikett-Symbol oder Langdruck auf einen Filter-Chip).

---

## 11. Standortverfolgung (Phase 1)

Erste Stufe einer größeren Erweiterung (Standort → Karte → Wetter →
saisonale Filter). Diese Phase zeichnet auf, **wo** geladen wird, und fasst
wiederkehrende Ladeorte zu benennbaren Orten zusammen — als Grundlage für die
spätere Heatmap und den Wetterabgleich, nicht als eigenständiges
Tracking-Feature.

### Die zentrale Entscheidung: an die Ladesession gebunden, nicht dauerhaft

Der Ladeort wird **ausschließlich während einer laufenden Ladesession**
erfasst — beginnend mit `sessionBeginnen()`, endend mit `sessionBeenden()` in
`LoggingService.kt`. Das ist keine Sparmaßnahme, sondern die Voraussetzung
dafür, ganz ohne `ACCESS_BACKGROUND_LOCATION` auszukommen: Ein Dienst mit
`foregroundServiceType="location"` gilt für die Standortberechtigung als
Vordergrundnutzung, solange er läuft — unabhängig davon, ob der Bildschirm an
ist. Ohne diese Bindung bräuchte jede kontinuierliche Standorterfassung die
Hintergrund-Berechtigung samt Googles gesonderter Prüfung dafür in der Play
Console, mit echtem Ablehnungsrisiko für eine App, deren Kernfunktion nicht
Standortverfolgung ist.

Die App bleibt damit bei `ACCESS_COARSE_LOCATION`/`ACCESS_FINE_LOCATION` ohne
Zusatz — deutlich einfacher zu rechtfertigen, und ein Systemdialog weniger für
den Nutzer.

### "Adaptiv" heißt zwei verschiedene Dinge, an zwei verschiedenen Stellen

**Beim Erfassen** (`Standortleser.kt`): Statt in festem Takt zu pollen,
registriert `FusedLocationProviderClient` eine `LocationRequest` mit
`setMinUpdateDistanceMeters(100 m)` — ein neuer Fix kommt erst, wenn sich die
Position spürbar geändert hat, nicht nach einer festen Zeit. Bei einer Ladung
am immer gleichen Ort (der Regelfall) entsteht dadurch ein Fix pro Session,
nicht einer alle paar Minuten. Der erste Fix kommt trotzdem sofort — ohne
vorherige Position greift der Abstandsfilter nicht.

**Beim Auswerten** (`analyse/standort_clustering.dart`): Fixe werden zu Orten
geclustert, wobei der Radius, ab dem ein neuer Fix noch zu einem bestehenden
Ort gehört, mit der Anzahl bereits gesammelter Fixe an diesem Ort **schrumpft**
(`radiusFuerAnzahl`, `∝ 1/√n`, Start 150 m, Untergrenze 20 m). Ein einzelner
Fix trägt viel GPS-/WLAN-Rauschen und braucht einen großzügigen Radius, damit
dieselbe Ladestelle bei der nächsten Ladung nicht fälschlich einen zweiten Ort
eröffnet; mit mehr Fixen wird die Lage sicherer, und die Grenze zum nächsten
echten Ort darf enger gezogen werden. Kein `GeofencingClient`, keine
Android-Geofences — die Bildung passiert rein rechnerisch über alle
aufgezeichneten Fixe, wie der Rest der Analyse-Schicht, und bleibt dadurch ohne
Flutter- oder Android-Bezug unit-testbar.

Verarbeitet wird chronologisch, ein Fix geht an den nächstgelegenen Ort, dessen
*aktueller* Radius ihn noch einschließt. Fällt ein später Fix durch den
inzwischen geschrumpften Radius, entsteht bewusst ein zweiter Ort in
unmittelbarer Nähe, statt dass der Algorithmus stillschweigend zusammenlegt —
Zusammenführen ist eine Sache des Umbenennens, keine automatische Entscheidung.

### Speicherung und Exportformat

Seit 1.1.0 stehen die Fixe in der Tabelle `standort` der Datenbank, mit der
Ladung, zu der sie gehören. Der CSV-Export schreibt sie wie bisher in
`Standorte_<MM>_<JJJJ>.csv` — eigenes Präfix wie bei
`Ruhe_`, aus demselben Grund: Die Ladeauswertung sucht nach `ChargingLog_` und
übergeht diese Dateien stillschweigend, ohne dass Pipeline oder Golden-Test
etwas davon merken. Format:

```
TT.MM.JJJJ;H:MM:SS;Breite;Laenge;Genauigkeit_m;Ladeart
```

Anders als Temperatur (Dezimalkomma, historisches Altformat) folgen Breite,
Laenge und Genauigkeit demselben Dezimalpunkt-Muster wie Strom und Spannung —
alles neue, app-eigene Felder ohne Rücksicht auf einen fremden Vorgänger-Logger.
Das Zeilenformat steht in `StandortSchreiber.kt`.

### Aufbau

```
android/.../kotlin/de/nicolassauer/akku_auswertung/
  Standortleser.kt        FusedLocationProviderClient, Abstandsfilter
  StandortSchreiber.kt    Zeilenformat für den Export
  Datenbank.kt            Tabelle standort
lib/model/
  standort.dart           Standortpunkt (Zeit, Breite, Länge, Genauigkeit, Typ)
lib/analyse/
  standort.dart           Dateierkennung + Parser
  standort_clustering.dart  Ladeort, radiusFuerAnzahl, ladeorte()
lib/ui/
  orte_seite.dart         Liste der Orte, Umbenennen (Bereich „Orte" der Auswertung)
```

Namen, die der Nutzer einem Ort gibt, hängen an `Ladeort.schluessel` — Breite
und Länge des Schwerpunkts, auf drei Nachkommastellen gerundet (~111 m). Eine
feste Orts-ID wie die Ladeart-Nummer gibt es nicht: Orte entstehen bei jedem
Auswertungslauf frisch aus allen Fixen, und der Schwerpunkt wandert mit jedem
neuen Fix ein Stück. Die Rundung ist gröber als diese Wanderung, aber immer
noch deutlich feiner als der Mindestabstand zweier verschiedener Orte — der
Schlüssel bleibt über die Wanderung hinweg stabil, ohne dass zwei echte Orte
je denselben bekommen.

### Opt-in

Standardmäßig aus. Der Schalter „Ladeort" in den Einstellungen
(`einstellungen_seite.dart`) fragt beim Einschalten zuerst die
Standortberechtigung an; wird sie verweigert, bleibt er aus. Er wirkt nur
während einer Ladung — ohne Ladung gibt es nichts, dem sich ein Ort zuordnen
ließe.

### Tests

`StandortSchreiberTest.kt` prüft Formatierung und Dateiname wie
`CsvSchreiberTest.kt`. Die Dart-Seite hat drei Gruppen in `pipeline_test.dart`:
Dateierkennung und Parser ("Einlesen der Ladeort-Fixe"), die
Cluster-Bildung samt Radius-Verengung ("Ladeort-Cluster mit adaptivem
Radius"), und die Verdrahtung in `auswerten()`. `StandortSchreiber.zeile()`
nimmt bewusst nur Zahlen entgegen, kein `android.location.Location` — echte
`Location`-Objekte liefern im lokalen JUnit-Test ohne Robolectric nur
Stubwerte, eine reine Funktion mit Primitiven bleibt dagegen ohne Weiteres
testbar.
