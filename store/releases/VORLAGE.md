# Release <Versionsname>+<Build>

Zum manuellen Hochladen in der Google Play Console. Bauen, Signieren und
Hochladen macht Nicolas selbst — dieser Eintrag liefert nur die Texte zum
Reinkopieren.

## Längengrenzen der Play Console

| Feld | Grenze | Anmerkung |
|---|---|---|
| Release-Name | **50 Zeichen** | wird abgelehnt, sobald länger |
| Versionshinweise | **500 Zeichen** je Sprache | Zeilenumbrüche zählen mit |

Beides vor dem Eintragen nachzählen — die Console sagt nur „zu lang", ohne
die erlaubte Länge zu nennen. Zielmarke für die Hinweise: **unter 480
Zeichen**, damit eine spätere Ergänzung nicht sofort anstößt.

```bash
python werkzeuge/release_pruefen.py store/releases/<datei>.md
```

## Vor dem Bauen

```bash
cd app
flutter build appbundle --release
```

Der Keystore wird **nur für den Build hineinkopiert und danach wieder
entfernt** — er liegt bewusst nicht dauerhaft im Projektordner. Dass
`flutter build apk --release` sonst mit „Keystore file not found" abbricht,
ist deshalb der Normalzustand und kein Fehler.

## Release-Name

```
<kurzer, sprechender Name — max. 50 Zeichen>
```

## Versionshinweise

```
<Play-Store-taugliche Stichpunkte, deutsch, nutzerorientiert —
keine internen oder technischen Details, max. 500 Zeichen>
```

## Änderungen seit <letzter Version> (technischer Bezug, nicht für den Store)

- `<hash>` <Commit-Betreff>
