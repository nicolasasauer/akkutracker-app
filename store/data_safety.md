# Play-Console: Data-Safety-Formular

Ausfüllhilfe für **App-Inhalte → Datensicherheit** in der Play Console, Stand
der Standort-Funktion (Phase 1). Play ändert Formulierungen und Reihenfolge
im Formular gelegentlich — die Struktur unten folgt dem Stand, der beim
Schreiben dieser Datei aktuell war; im Zweifel entscheidet, was die Console
tatsächlich anzeigt.

## Vorab-Fragen

| Frage | Antwort |
|---|---|
| Erhebt oder überträgt Ihre App Nutzerdaten? | **Ja** (Standort, siehe unten) |
| Übermittelt die App Nutzerdaten verschlüsselt? | Zutreffend nur für **übertragene** Daten — bei uns wird nichts übertragen. Falls die Console eine Antwort verlangt: **Ja**, oder „Nicht zutreffend, keine Übertragung" wählen, falls die Option existiert. |
| Bietet die App einen Weg, die Löschung der Daten zu beantragen? | **Ja** — die Daten liegen nur in der App-Datenbank auf dem Gerät; Löschen einzelner Ladungen in der App, „Daten löschen" in den Android-Einstellungen oder Deinstallation entfernt sie vollständig. Kein Konto, keine serverseitige Kopie. |

## Datentyp: Standort

Play unterscheidet **Ungefährer Standort** und **Genauer Standort**. Da die
App `ACCESS_COARSE_LOCATION` **und** `ACCESS_FINE_LOCATION` deklariert und
dem Nutzer beide zur Wahl stellt (Systemdialog „Precise"/„Approximate"),
beide ankreuzen:

| Feld | Antwort |
|---|---|
| Wird dieser Datentyp erhoben? | **Ja** |
| Wird dieser Datentyp weitergegeben? | **Nein** |
| Ist die Erhebung optional oder verpflichtend? | **Optional** — Schalter „Ladeort aufzeichnen", standardmäßig aus |
| Zweck(e) | **App-Funktionalität** (einzige zutreffende Kategorie — keine Werbung, keine Analyse, keine Personalisierung durch den Entwickler) |

Falls die Console nach dem *Warum* fragt (Freitext oder Begründung für die
Berechtigung): Der Ladeort wird ausschließlich während eines laufenden
Ladevorgangs erfasst, um wiederkehrende Ladeorte zu erkennen und später mit
Umgebungsfaktoren (Wetter) abzugleichen — nicht für Tracking, Werbung oder
Standortverlauf im Hintergrund.

## Andere Datentypen

Die App fragt keine weiteren der von Play vordefinierten Kategorien ab
(Kontakte, Fotos, Nachrichten, Finanzdaten, Gesundheit, Geräte-IDs, App-
Aktivität, Web-Verlauf, …). Die aufgezeichneten Akkuwerte (Temperatur, Strom,
Spannung, Ladestand, Bildschirmzustand) fallen in keine der Play-Kategorien —
sie sind kein personenbezogenes Datum im Sinne des Formulars und bleiben
ohnehin ausschließlich lokal. Nach aktuellem Kenntnisstand müssen sie deshalb
nicht separat deklariert werden; das lohnt sich aber, direkt in der Console
gegenzuprüfen, falls sich die Kategorienliste seit Verfassen dieser Datei
geändert hat.

## Datenschutzerklärung verlinken

Play verlangt zusätzlich eine öffentlich erreichbare URL zur
Datenschutzerklärung (Text liegt in `store/datenschutz.md`, muss noch
gehostet werden — siehe dort für offene Punkte). Diese URL kommt in:

- **App-Inhalte → Datenschutzerklärung** (Pflichtfeld)
- Store-Eintrag, falls dort zusätzlich ein Link angezeigt werden soll

## Nicht Teil dieses Formulars

Die separate Google-Prüfung für **Hintergrund-Standort**
(`ACCESS_BACKGROUND_LOCATION`) entfällt komplett — die App deklariert diese
Berechtigung bewusst nicht (siehe `ARCHITEKTUR.md`, Abschnitt 11). Ohne sie
gibt es kein zusätzliches Rechtfertigungsformular und keine gesonderte
manuelle Prüfung durch Google für diesen Teil.
