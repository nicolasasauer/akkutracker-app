# Play-Store-Material

Alles in diesem Ordner ist erzeugt, nichts von Hand gepflegt — mit zwei
Ausnahmen: `datenschutz.md` und `data_safety.md` sind von Hand geschrieben,
weil sich eine Datenschutzerklärung nicht sinnvoll generieren lässt. Wer
etwas an den generierten Dateien ändern will, ändert stattdessen das Skript
und lässt es neu laufen.

| Datei | Wofür | Erzeugt von |
|---|---|---|
| `icon_512.png` | App-Symbol im Store, 512×512 | `werkzeuge/store_grafiken.py` |
| `feature_1024x500.png` | Banner über dem Eintrag | `werkzeuge/store_grafiken.py` |
| `screenshots/*.png` | Telefon-Bildschirmfotos, 1080×2400 | Emulator, siehe unten |
| `demo_daten/` | erfundene Ladeprotokolle für die Bildschirmfotos | `werkzeuge/demo_daten.py` |
| `datenschutz.md` | Datenschutzerklärung, Pflicht ab der Standort-Funktion | von Hand |
| `data_safety.md` | Ausfüllhilfe für das Play-Console-Formular „Datensicherheit" | von Hand |

Dasselbe Skript schreibt auch die `mipmap-*/ic_launcher.png` im Android-Projekt.
Das adaptive Icon (Android 8 und neuer) liegt getrennt davon als Vektor unter
`app/android/app/src/main/res/drawable/ic_launcher_foreground.xml` und zeigt
dasselbe Motiv.

## Warum erfundene Daten

Die echten Aufzeichnungen verraten, wann jemand schläft, arbeitet und verreist.
Für einen öffentlichen Store-Eintrag ist das nichts. `demo_daten.py` simuliert
stattdessen 172 Ladevorgänge über ein halbes Jahr mit vier Ladegeräten — mit
Tapering, Drosselung bei Wärme und jahreszeitlicher Starttemperatur, damit die
Diagramme dasselbe zeigen wie mit echten Daten.

Die vier erfundenen Geräte heißen in den Bildschirmfotos „Qi-Pad Nachttisch"
(schnell, heiß), „Powerbank" (langsam, kühl), „Qi-Pad Auto" und „Netzteil 25 W"
(schnell und trotzdem kühl).

## Bildschirmfotos neu aufnehmen

```bash
python werkzeuge/demo_daten.py
adb push store/demo_daten/. /sdcard/Documents/AkkuDemo/
```

Dann im Emulator die Statusleiste beruhigen, damit kein Uhrzeit- und
Empfangs-Wirrwarr im Bild steht:

```bash
adb shell settings put global sysui_demo_allowed 1
adb shell am broadcast -a com.android.systemui.demo -e command enter
adb shell am broadcast -a com.android.systemui.demo -e command clock -e hhmm 0930
adb shell am broadcast -a com.android.systemui.demo -e command notifications -e visible false
```

App installieren, beim ersten Start `Documents/AkkuDemo` auswählen, die vier
Ladegeräte über das Etiketten-Symbol benennen und die Ansichten abfotografieren
(`adb exec-out screencap -p > bild.png`).

## Texte für den Eintrag

**Titel (30 Zeichen)**

    Akku-Ladeauswertung

**Kurzbeschreibung (80 Zeichen)**

    Miss, welches Ladegerät deinen Akku am wenigsten aufheizt.

**Vollständige Beschreibung**

    Wärme ist der größte Faktor dafür, wie schnell ein Akku altert. Welches
    deiner Ladegeräte den Akku am stärksten aufheizt, merkt man im Alltag
    trotzdem nicht — dafür braucht es Messwerte über viele Ladevorgänge.

    Diese App zeichnet bei jedem Laden Temperatur, Ladestrom, Spannung und
    Ladestand auf und wertet sie aus:

    • Temperaturanstieg je Ladegerät im direkten Vergleich
    • Ladestrom über Zeit, Temperatur und Ladestand
    • wann das Handy wegen Wärme drosselt
    • jede einzelne Ladung im Detail, mit dem typischen Verlauf daneben
    • Tabellen mit allen Kennzahlen

    Verglichen wird der Anstieg der Temperatur, nicht ihr absoluter Wert: Im
    Sommer startet der Akku ohnehin wärmer, und dafür kann das Ladegerät
    nichts.

    Kabelloses und kabelgebundenes Laden werden getrennt erfasst. Die
    Aufzeichnung läuft von selbst, sobald du dein Gerät anschließt.

    Deine Daten bleiben deine Daten: Alles landet als einfache CSV-Datei in
    einem Ordner deiner Wahl. Die App sendet nichts ins Internet und braucht
    dafür auch keine Berechtigung. Die Dateien bleiben lesbar, auch wenn du die
    App wieder löschst.

**Vor dem Release mit Standort-Funktion anpassen:** Der letzte Satz oben
("Die App … braucht dafür auch keine Berechtigung") stimmt nicht mehr, sobald
die optionale Ladeort-Aufzeichnung live geht — dann braucht die App die
Standortberechtigung (siehe `datenschutz.md`). Text entsprechend ergänzen,
bevor diese Version hochgeladen wird.
