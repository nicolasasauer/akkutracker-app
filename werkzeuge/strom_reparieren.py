"""Repariert Stromwerte, die um Faktor 1000 zu gross aufgezeichnet wurden.

**Der Fehler.** Android schreibt fuer `BATTERY_PROPERTY_CURRENT_NOW` keine
Einheit vor. Bis August 2026 entschied die App an der Plausibilitaet des
*einzelnen* Messwerts, ob Milli- oder Mikroampere gemeint sind. Bei kleinen
Stroemen versagt das: Ein Geraet, das Mikroampere meldet und -7000 liefert
(also -7 mA), ergab -7 A.

Sichtbar wird das, wenn ein Akkuschutz den Ladevorgang pausiert und den
Ladestand haelt. Der Strom geht gegen null, und die Aufzeichnung behauptet
starke Entladung — in einem echten Fall -25 W ueber fuenf Stunden, waehrend
der Ladestand unveraendert bei 80 % stand.

**Warum eine Reparatur ueberhaupt geht.** Aus dem fertigen CSV laesst sich der
Rohwert nicht zurueckrechnen: Beide Umrechnungswege runden auf drei
Nachkommastellen. Der physikalische Zusammenhang genuegt aber:

1. Ein Akku liefert keine 5 A Dauerstrom. Werte darueber sind sicher falsch.
2. Diese Werte treten in zusammenhaengenden Abschnitten auf — der Pause. Ist
   ein Abschnitt einmal erkannt, sind **alle** seine Messpunkte betroffen,
   auch die unauffaellig kleinen.
3. Nach der Korrektur muss die Ladungsbilanz aufgehen: Das Integral des
   Stroms ueber die Ladung muss zur Aenderung des Ladestands passen. Diese
   Probe laeuft automatisch; schlaegt sie fehl, wird nichts geschrieben.

**Was das Skript tut.** Die Originale wandern unveraendert in einen
Archivordner, die korrigierten Dateien treten an ihre Stelle. Ohne
`--schreiben` wird nur berichtet.

Aufruf:
    python werkzeuge/strom_reparieren.py <Ordner>
    python werkzeuge/strom_reparieren.py <Ordner> --schreiben
"""

from __future__ import annotations

import argparse
import glob
import os
import shutil
import sys
from datetime import datetime

# Die Windows-Konsole nutzt sonst cp1252 und bricht an Pfeilen ab.
try:
    sys.stdout.reconfigure(encoding="utf-8")
except Exception:
    pass

# Ab hier ist ein Akkustrom sicher unmoeglich. Nicht tiefer ansetzen: In den
# echten Tabletdaten stehen Schnellladestroeme bis 5,84 A. Eine Grenze bei 5 A
# haette sie als Anker genommen und ihren Abschnitt zerstoert.
UNMOEGLICH_A = 6.0

# Groesste Luecke, ueber die hinweg ein Abschnitt noch als zusammenhaengend
# gilt. Im Doze schweigt die Aufzeichnung laenger, deshalb grosszuegig.
MAX_LUECKE_MIN = 45.0

# Nennkapazitaet fuer die Ladungsbilanz. Nur die Groessenordnung zaehlt —
# gesucht ist ein Faktor 1000, kein Prozentwert.
KAPAZITAET_AH = 5.0

# So weit darf die Bilanz nach oben danebenliegen.
BILANZ_TOLERANZ = 4.0

# Und so weit nach unten. Die Gegenrichtung fehlte anfangs und ist genauso
# wichtig: Eine Ueberkorrektur macht das Stromintegral zu klein, nicht zu gross.
BILANZ_UNTERGRENZE = 0.25


def ganzzahlig(wert: float) -> bool:
    """Die eigentliche Signatur eines falsch skalierten Werts.

    Der Treiber liefert ganze Milliampere, also Rohwerte als Vielfache von
    1000 Mikroampere. Ein falsch skalierter Wert entsteht als ``roh / 1000``
    und ist damit immer ganzzahlig; ein richtiger als ``roh / 1000000`` und hat
    Nachkommastellen. So bleiben 0,403 und 5,156 stehen, waehrend -7 faellt.
    """
    return abs(wert - round(wert)) < 1e-9


def zerlege(zeile: str):
    """Zerlegt eine Datenzeile; gibt None bei Marker- und Fremdzeilen."""
    teile = zeile.rstrip("\n").split(";")
    if len(teile) < 5:
        return None
    try:
        zeit = datetime.strptime(teile[0] + " " + teile[1], "%d.%m.%Y %H:%M:%S")
        strom = float(teile[3])
        soc = float(teile[4])
    except ValueError:
        return None
    return zeit, strom, soc, teile


def strom_text(wert: float) -> str:
    """Formatiert wie der Logger: bis zu drei Nachkommastellen, ohne Nullen."""
    text = f"{wert:.3f}".rstrip("0").rstrip(".")
    return text if text not in ("", "-0") else "0"


def abschnitte_finden(punkte) -> list[tuple[int, int]]:
    """Sucht zusammenhaengende Abschnitte um jeden unmoeglichen Messwert.

    Der unmoegliche Wert dient nur als **Anker**: Er verraet, dass hier in
    Mikroampere gemessen wurde. Betroffen ist der ganze Abschnitt, in dem der
    Ladestand steht — dort liegen auch die unauffaellig kleinen Werte, die
    einzeln nicht zu erkennen waeren.

    Korrigiert wird im Abschnitt trotzdem nur, was ganzzahlig ist. Der erste
    Entwurf tat das nicht und hat dabei richtige Werte zerstoert: Bei 100 %
    Ladestand steht der Abschnitt stundenlang, und dort liegen neben den
    kaputten Pausenwerten die korrekten Erhaltungsstroeme um 0,4 A. Aus 0,403
    wurde 0.
    """
    treffer = []
    i = 0
    while i < len(punkte):
        if abs(punkte[i][1]) < UNMOEGLICH_A or not ganzzahlig(punkte[i][1]):
            i += 1
            continue

        # Vom Anker aus nach beiden Seiten ausdehnen, solange der Ladestand
        # steht und die Aufzeichnung nicht abreisst.
        soc = punkte[i][2]
        von = i
        while von > 0:
            vorher, jetzt = punkte[von - 1], punkte[von]
            if vorher[2] != soc:
                break
            if (jetzt[0] - vorher[0]).total_seconds() / 60 > MAX_LUECKE_MIN:
                break
            von -= 1
        bis = i
        while bis + 1 < len(punkte):
            jetzt, danach = punkte[bis], punkte[bis + 1]
            if danach[2] != soc:
                break
            if (danach[0] - jetzt[0]).total_seconds() / 60 > MAX_LUECKE_MIN:
                break
            bis += 1

        treffer.append((von, bis))
        i = bis + 1

    # Ueberlappende Abschnitte zusammenfassen.
    vereinigt: list[list[int]] = []
    for von, bis in treffer:
        if vereinigt and von <= vereinigt[-1][1] + 1:
            vereinigt[-1][1] = max(vereinigt[-1][1], bis)
        else:
            vereinigt.append([von, bis])
    return [(a, b) for a, b in vereinigt]


def bilanz(punkte, von: int, bis: int) -> tuple[float, float]:
    """Geflossene Ladung laut Strom gegen die Aenderung des Ladestands.

    **Nur ueber eine einzelne Ladung sinnvoll.** Ueber eine ganze Datei
    hinweg steigt und faellt der Ladestand mehrfach; die Differenz zwischen
    erstem und letztem Wert sagt dann nichts.
    """
    geflossen = 0.0
    for k in range(von, bis):
        dt = (punkte[k + 1][0] - punkte[k][0]).total_seconds() / 3600
        if 0 < dt < 1:  # laengere Luecken sagen nichts ueber den Strom aus
            geflossen += punkte[k][1] * dt
    erwartet = (punkte[bis][2] - punkte[von][2]) / 100 * KAPAZITAET_AH
    return geflossen, erwartet


def probe(punkte, grenzen) -> tuple[bool, str]:
    """Prueft je Ladung, ob die Ladungsbilanz nach der Korrektur aufgeht.

    Gesucht ist ein Faktor 1000 — deshalb genuegt eine grobe Probe: Das
    Vorzeichen muss stimmen, und der Betrag darf um das Vielfache daneben
    liegen, aber nicht um Groessenordnungen. Die Nennkapazitaet ist nur
    ueberschlaegig bekannt, ein enger Vergleich waere Scheingenauigkeit.
    """
    schlecht = []
    for von, bis in grenzen:
        if bis - von < 10:
            continue
        geflossen, erwartet = bilanz(punkte, von, bis)
        if abs(erwartet) < 0.2:
            continue  # zu wenig Ladungsaenderung, um etwas zu belegen
        verhaeltnis = abs(geflossen) / abs(erwartet)
        vorzeichen_passt = (geflossen >= 0) == (erwartet >= 0)
        if (not vorzeichen_passt or verhaeltnis > BILANZ_TOLERANZ
                or verhaeltnis < BILANZ_UNTERGRENZE):
            schlecht.append(
                f"{punkte[von][0]:%d.%m. %H:%M}: {geflossen:+.2f} statt "
                f"{erwartet:+.2f} Ah"
            )
    if schlecht:
        return False, "; ".join(schlecht[:3])
    return True, ""


def ladungen_abgrenzen(zeilen, index) -> list[tuple[int, int]]:
    """Zerlegt eine Datei anhand der Markerzeilen in einzelne Ladungen.

    Leerlaufdateien tragen keine Marker — dort ist die ganze Datei ein Strom,
    und die Bilanzprobe entfaellt mangels abgegrenzter Ladung.
    """
    grenzen, start = [], 0
    for k, zeilennr in enumerate(index):
        # Steht vor diesem Messpunkt eine Markerzeile?
        if any(zeilen[n].startswith("---") for n in range(
                index[k - 1] + 1 if k else 0, zeilennr)) and k > start:
            grenzen.append((start, k - 1))
            start = k
    if len(index) - 1 > start:
        grenzen.append((start, len(index) - 1))
    return grenzen


def datei_pruefen(pfad: str):
    """Findet die betroffenen Abschnitte einer Datei."""
    zeilen = open(pfad, encoding="utf-8").read().splitlines()
    punkte, index = [], []
    for nr, zeile in enumerate(zeilen):
        zerlegt = zerlege(zeile)
        if zerlegt is None:
            continue
        punkte.append(zerlegt)
        index.append(nr)

    if not punkte:
        return zeilen, [], punkte, index
    return zeilen, abschnitte_finden(punkte), punkte, index


def main() -> None:
    zerleger = argparse.ArgumentParser(description=__doc__)
    zerleger.add_argument("ordner", help="Ordner mit den CSV-Dateien")
    zerleger.add_argument(
        "--schreiben",
        action="store_true",
        help="Originale ins Archiv verschieben und korrigierte Dateien schreiben",
    )
    args = zerleger.parse_args()

    dateien = sorted(glob.glob(os.path.join(args.ordner, "*.csv")))
    if not dateien:
        print("Keine CSV-Dateien gefunden.")
        return

    archiv = os.path.join(args.ordner, "Archiv_vor_Stromreparatur")
    gesamt_punkte = 0

    for pfad in dateien:
        zeilen, abschnitte, punkte, index = datei_pruefen(pfad)
        name = os.path.basename(pfad)
        # Traegt die Datei grosse Werte **mit** Nachkommastellen, liefert der
        # Treiber echte Mikroampere-Aufloesung. Dann trennt die Ganzzahligkeit
        # die Faelle nicht mehr, und ohne sicheres Merkmal wird nichts angefasst.
        unsicher = sum(
            1 for _, strom, _, _ in punkte
            if abs(strom) >= UNMOEGLICH_A and not ganzzahlig(strom)
        )
        if unsicher:
            print(f"{name:30} Signatur passt nicht ({unsicher} große Werte "
                  "mit Nachkommastellen) → nicht angefasst")
            continue
        if not abschnitte:
            print(f"{name:30} unauffällig")
            continue

        korrigiert = list(punkte)
        betroffen = 0
        for von, bis in abschnitte:
            for k in range(von, bis + 1):
                zeit, strom, soc, teile = korrigiert[k]
                if strom == 0 or not ganzzahlig(strom):
                    continue
                korrigiert[k] = (zeit, strom / 1000, soc, teile)
                betroffen += 1
        if not betroffen:
            print(f"{name:30} unauffällig")
            continue
        gesamt_punkte += betroffen

        # Ohne Markerzeilen gibt es keine abgegrenzte Ladung — und ohne die
        # keine Ladungsbilanz. Das betrifft die Leerlaufreihe. Dort traegt
        # allein die Ankerregel: Ein Akku liefert keine 5 A, und der Abschnitt
        # endet, sobald sich der Ladestand bewegt.
        hat_marker = any(z.startswith("---") for z in zeilen)
        if hat_marker:
            grenzen = ladungen_abgrenzen(zeilen, index)
            vorher_ok, vorher_grund = probe(punkte, grenzen)
            gut, grund = probe(korrigiert, grenzen)
        else:
            vorher_ok, vorher_grund = True, ""
            gut, grund = True, ""

        befund = (
            f"Bilanz vorher {'ok' if vorher_ok else 'falsch'}, "
            f"nachher {'ok' if gut else 'falsch'}"
            if hat_marker
            else "keine Ladungsgrenzen, Bilanzprobe entfällt"
        )
        print(
            f"{name:30} {betroffen:>5} Punkte in {len(abschnitte)} "
            f"Abschnitten · {befund}"
        )
        if hat_marker and not vorher_ok:
            print(f"   vorher: {vorher_grund}")
        if not gut:
            print(f"   nachher: {grund}")
            print("   → Datei wird nicht angefasst.")
            continue

        if not args.schreiben:
            continue

        os.makedirs(archiv, exist_ok=True)
        shutil.copy2(pfad, os.path.join(archiv, name))

        for k, (_, strom, _, teile) in enumerate(korrigiert):
            if strom != punkte[k][1]:
                neu = list(teile)
                neu[3] = strom_text(strom)
                zeilen[index[k]] = ";".join(neu)
        with open(pfad, "w", encoding="utf-8") as datei:
            datei.write("\n".join(zeilen) + "\n")
        print(f"   → geschrieben, Original in {os.path.basename(archiv)}/")

    if gesamt_punkte and not args.schreiben:
        print(f"\n{gesamt_punkte} Messpunkte wären betroffen. "
              "Mit --schreiben tatsächlich korrigieren.")


if __name__ == "__main__":
    main()
