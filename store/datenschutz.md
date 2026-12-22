# Datenschutzerklärung — Akku-Ladeauswertung

Stand: **[Datum vor Veröffentlichung eintragen]**

Diese Erklärung beschreibt, welche Daten die App „Akku-Ladeauswertung"
verarbeitet und was damit geschieht. Sie ist Voraussetzung für die
Veröffentlichung im Google Play Store, sobald die App Standortdaten
aufzeichnet (ab Version **[Versionsnummer eintragen]**).

## Verantwortlicher

```
[Vor- und Nachname]
[Anschrift]
E-Mail: siehe Entwicklerkontakt im Play-Store-Eintrag
```

*(Als Einzelentwickler ohne Impressumspflicht reicht für eine private,
kostenlose App in der Regel Name und eine erreichbare E-Mail-Adresse. Vor der
Veröffentlichung bitte prüfen, ob das für den eigenen Fall ausreicht — das
hier ist keine Rechtsberatung.)*

## Grundsatz: Die App sendet nichts ins Internet

Die App hat keine Internetberechtigung. Alle Messwerte — Akkutemperatur,
Ladestrom, Spannung, Ladestand, Bildschirmzustand und optional der Ladeort —
werden ausschließlich **lokal auf dem Gerät** verarbeitet und in einer
Datenbank im privaten Speicherbereich der App gespeichert. Es gibt:

- keinen Server, an den Daten übertragen werden,
- kein Nutzerkonto, keine Anmeldung,
- keine Analyse- oder Werbe-Software Dritter,
- keine Weitergabe an Dritte in irgendeiner Form.

Der Entwickler hat zu keinem Zeitpunkt Zugriff auf die aufgezeichneten Daten,
es sei denn, der Nutzer schickt sie ihm ausdrücklich selbst (z. B. als
Anhang bei einer Fehlermeldung).

## Welche Daten werden erfasst

### Akkudaten (immer, wenn die Aufzeichnung eingeschaltet ist)

Temperatur, Ladestrom, Spannung, Ladestand und Bildschirmzustand des Geräts,
jeweils mit Zeitstempel. Zweck: Auswertung, wie stark sich der Akku beim Laden
erwärmt.

### Standortdaten (nur, wenn „Ladeort aufzeichnen" ausdrücklich eingeschaltet wird)

Standardmäßig **aus**. Wird die Funktion eingeschaltet, fragt die App einmalig
die Standortberechtigung des Systems ab ("Nur bei App-Nutzung erlauben").

- Die Position wird **ausschließlich während eines laufenden Ladevorgangs**
  ermittelt — nie im Hintergrund, nie unabhängig vom Laden. Die App verlangt
  bewusst **keine** Berechtigung für Standortzugriff "immer" (kein
  `ACCESS_BACKGROUND_LOCATION`).
- Innerhalb einer Ladung wird die Position höchstens alle paar Minuten neu
  abgefragt, und nur dann, wenn sich die Position spürbar geändert hat.
- Gespeichert werden Breitengrad, Längengrad, die vom Betriebssystem gemeldete
  Genauigkeit in Metern sowie das verwendete Ladegerät — wie die Akkudaten
  ausschließlich lokal in der Datenbank der App, nie übertragen.
- Zweck: Ladeorte wie „Zuhause" oder „Büro" wiederzuerkennen, um sie später
  mit Umgebungsfaktoren (z. B. Wetter) vergleichen zu können.

## Berechtigungen im Einzelnen

| Berechtigung | Wofür |
|---|---|
| Benachrichtigungen | Dauerhafte Anzeige, dass die Aufzeichnung läuft (Android verlangt das für einen Vordergrunddienst) |
| Standort (grob/genau) | Nur für die optionale Ladeort-Aufzeichnung, siehe oben |
| Nach Neustart automatisch starten | Damit die Aufzeichnung einen Geräteneustart übersteht |
| Ausnahme von der Akku-Optimierung | Damit Android die Aufzeichnung nicht mitten in einer Ladung beendet |
| Zugriff auf einen selbst gewählten Ordner (Storage Access Framework) | Nur auf Anforderung: zum Exportieren als CSV-Dateien und zum Importieren früherer CSV-Dateien — kein Zugriff auf andere Dateien des Geräts |

## Speicherort, Zugriff und Löschung

Alle Daten liegen in einer Datenbank im privaten Speicherbereich der App, auf
den andere Apps keinen Zugriff haben. Einzelne Ladungen lassen sich in der App
löschen. **Eine Deinstallation der App oder „Daten löschen" in den
Android-Einstellungen entfernt alle Daten vollständig.**

Auf Wunsch exportiert die App alle Daten als CSV-Dateien in einen vom Nutzer
gewählten Ordner. Diese Dateien gehören dann dem Nutzer: Sie bleiben auch nach
einer Deinstallation erhalten, bis er sie selbst löscht. Liegt der gewählte
Ordner in einem mit einem Cloud-Dienst synchronisierten Speicher, landen die
Dateien entsprechend dort — das ist eine Entscheidung des Nutzers über seinen
eigenen Speicherort, keine Datenübertragung durch die App.

## Rechte der betroffenen Person

Da die App keine Daten an den Entwickler oder Dritte überträgt, laufen
Auskunfts-, Berichtigungs- und Löschrechte in der Praxis über den direkten
Zugriff auf die eigenen Daten in der App (Export, Löschen) — dafür ist keine
Anfrage an den Entwickler
nötig. Bei Fragen zur Verarbeitung ist der Entwickler über die oben genannte
E-Mail-Adresse erreichbar.

## Änderungen dieser Erklärung

Erweitert die App künftig ihre Datenverarbeitung (z. B. um eine
Wetter-Integration mit Abfrage bei einem externen Anbieter), wird diese
Erklärung vor der entsprechenden Veröffentlichung aktualisiert und das Datum
oben angepasst.
