"""Erzeugt App-Icon und Play-Store-Grafiken aus einer einzigen Beschreibung.

Warum ein Skript und keine gepflegten Bilddateien: Icon, Legacy-PNGs und
Feature-Grafik zeigen dasselbe Motiv in fuenf Groessen und zwei Zuschnitten.
Wird das Motiv einmal angefasst, muessten sonst acht Dateien von Hand
nachgezogen werden - und genau dort schleichen sich Abweichungen ein.

Das Motiv ist dasselbe wie im adaptiven Icon
(app/android/app/src/main/res/drawable/ic_launcher_foreground.xml): ein Akku,
in dem eine Temperaturkurve ansteigt. Die Koordinaten hier folgen derselben
108x108-Zeichenflaeche, damit beide Fassungen deckungsgleich sind.

Aufruf:  python werkzeuge/store_grafiken.py
Ergebnis: die mipmap-PNGs im Android-Projekt und der Ordner store/.
"""

from __future__ import annotations

import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

WURZEL = Path(__file__).resolve().parent.parent
RES = WURZEL / "app" / "android" / "app" / "src" / "main" / "res"
STORE = WURZEL / "store"

# Das Blau aus der Diagrammpalette, wie in values/ic_launcher_background.xml.
BLAU = (42, 120, 214)
BLAU_DUNKEL = (24, 78, 148)
WEISS = (255, 255, 255)

# Alles wird vierfach vergroessert gezeichnet und erst am Ende verkleinert.
# Pillow kann Linien nicht kantengeglaettet zeichnen; das Herunterrechnen
# uebernimmt diese Aufgabe.
UEBERABTASTUNG = 4


# ---------------------------------------------------------------- Grundmotiv


def _linienzug(zeichner: ImageDraw.ImageDraw, punkte, breite: float, farbe):
    """Linienzug mit runden Enden und Ecken.

    Pillow zieht Linien stumpf ab; an den Knicken der Temperaturkurve bliebe
    sonst eine Kerbe stehen. Deshalb wird an jedem Stuetzpunkt zusaetzlich ein
    Kreis gesetzt.
    """
    zeichner.line(punkte, fill=farbe, width=int(round(breite)))
    r = breite / 2
    for x, y in punkte:
        zeichner.ellipse([x - r, y - r, x + r, y + r], fill=farbe)


def _rahmen(zeichner: ImageDraw.ImageDraw, kasten, radius, breite, farbe):
    """Abgerundetes Rechteck als Umriss, mittig auf der Kontur liegend."""
    zeichner.rounded_rectangle(
        kasten, radius=radius, outline=farbe, width=int(round(breite))
    )


def zeichne_motiv(bild: Image.Image, mitte, groesse: float) -> None:
    """Zeichnet Akku und Temperaturkurve zentriert in `groesse` Pixel Breite.

    `groesse` entspricht der vollen 108er-Zeichenflaeche; das Motiv selbst
    fuellt davon etwa die mittleren zwei Drittel.
    """
    zeichner = ImageDraw.Draw(bild)
    e = groesse / 108.0  # Einheit: ein dp der Vektorfassung
    x0 = mitte[0] - groesse / 2
    y0 = mitte[1] - groesse / 2

    def p(vx, vy):
        return (x0 + vx * e, y0 + vy * e)

    strich = 4.5 * e

    # Akkugehaeuse. Die Vektorfassung beschreibt die Mittellinie 25,34..79,74;
    # Pillow zeichnet den Umriss dagegen nach innen. Also wird der Kasten um
    # eine halbe Strichbreite aufgeweitet, damit beide gleich aussehen - und
    # damit der Pluspol das Gehaeuse wieder beruehrt.
    _rahmen(
        zeichner,
        [*p(25 - 2.25, 34 - 2.25), *p(79 + 2.25, 74 + 2.25)],
        radius=7 * e + strich / 2,
        breite=strich,
        farbe=WEISS,
    )

    # Pluspol
    zeichner.rounded_rectangle([*p(79, 46), *p(86, 62)], radius=3 * e, fill=WEISS)

    # Temperaturverlauf: erst steil, dann Plateau
    _linienzug(
        zeichner,
        [p(33, 64), p(41, 64), p(47, 52), p(55, 46), p(64, 44), p(71, 44)],
        breite=strich,
        farbe=WEISS,
    )


def _verlauf(breite: int, hoehe: int, oben, unten) -> Image.Image:
    """Senkrechter Farbverlauf - flaechiges Blau wirkt auf 1024 px stumpf."""
    bild = Image.new("RGB", (breite, hoehe))
    zeichner = ImageDraw.Draw(bild)
    for y in range(hoehe):
        t = y / max(hoehe - 1, 1)
        zeichner.line(
            [(0, y), (breite, y)],
            fill=tuple(int(o + (u - o) * t) for o, u in zip(oben, unten)),
        )
    return bild


def icon(kante: int, radius_anteil: float | None) -> Image.Image:
    """Quadratisches Icon.

    `radius_anteil` rundet die Ecken - noetig fuer die Alt-PNGs, die Android
    vor Version 8 unveraendert anzeigt. Fuer den Play Store bleibt die Flaeche
    quadratisch, dort schneidet Google selbst zu.
    """
    gross = kante * UEBERABTASTUNG
    flaeche = _verlauf(gross, gross, BLAU, BLAU_DUNKEL)

    if radius_anteil is None:
        bild = flaeche.convert("RGBA")
    else:
        maske = Image.new("L", (gross, gross), 0)
        ImageDraw.Draw(maske).rounded_rectangle(
            [0, 0, gross - 1, gross - 1],
            radius=int(gross * radius_anteil),
            fill=255,
        )
        bild = Image.new("RGBA", (gross, gross), (0, 0, 0, 0))
        bild.paste(flaeche, (0, 0), maske)

    # Das Motiv fuellt in der 108er-Flaeche nur 63 Einheiten Breite. Ohne
    # Nachskalieren stuende es verloren in einer grossen Kachel; der Faktor
    # bringt es auf rund drei Viertel der Kantenlaenge.
    zeichne_motiv(bild, (gross / 2, gross / 2), gross * 1.26)
    return bild.resize((kante, kante), Image.LANCZOS)


# ------------------------------------------------------------ Feature-Grafik


def _schrift(groesse: int) -> ImageFont.FreeTypeFont:
    """Eine Schrift, die auf Windows sicher vorhanden ist."""
    for name in ("segoeuisemibold.ttf", "segoeui.ttf", "arialbd.ttf", "arial.ttf"):
        pfad = Path("C:/Windows/Fonts") / name
        if pfad.exists():
            return ImageFont.truetype(str(pfad), groesse)
    return ImageFont.load_default(groesse)


def feature_grafik() -> Image.Image:
    """1024x500, das Banner ueber dem Store-Eintrag.

    Google blendet darueber je nach Ansicht Text ein und beschneidet die
    Raender, deshalb steht alles Wesentliche in der Mitte und nichts am Rand.
    """
    b, h = 1024, 500
    gross_b, gross_h = b * 2, h * 2
    bild = _verlauf(gross_b, gross_h, BLAU, BLAU_DUNKEL).convert("RGBA")

    # Angedeutete Temperaturkurven im Hintergrund - sie erzaehlen, worum es
    # geht, ohne mit dem Motiv zu konkurrieren.
    schleier = Image.new("RGBA", (gross_b, gross_h), (0, 0, 0, 0))
    zeichner = ImageDraw.Draw(schleier)
    for versatz, deckung in ((0, 46), (120, 30), (240, 20)):
        punkte = [
            (
                x,
                gross_h * 0.78
                - versatz
                - gross_h * 0.30 * (1 - math.exp(-x / (gross_b * 0.22))),
            )
            for x in range(0, gross_b + 1, 8)
        ]
        zeichner.line(punkte, fill=(255, 255, 255, deckung), width=9)
    bild = Image.alpha_composite(bild, schleier)

    zeichne_motiv(bild, (gross_b * 0.20, gross_h * 0.5), gross_h * 1.05)

    zeichner = ImageDraw.Draw(bild)
    zeichner.text(
        (gross_b * 0.38, gross_h * 0.5 - 60),
        "Akku-Auswertung",
        font=_schrift(84),
        fill=WEISS,
        anchor="lm",
    )
    zeichner.text(
        (gross_b * 0.38, gross_h * 0.5 + 46),
        "Welches Ladegerät heizt deinen Akku auf?",
        font=_schrift(46),
        fill=(226, 238, 252),
        anchor="lm",
    )
    return bild.resize((b, h), Image.LANCZOS).convert("RGB")


# ------------------------------------------------------------------- Ausgabe

# Kantenlaengen der Alt-Icons je Bildschirmdichte, wie von Android erwartet.
DICHTEN = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}


def main() -> None:
    STORE.mkdir(exist_ok=True)

    for dichte, kante in DICHTEN.items():
        ziel = RES / f"mipmap-{dichte}" / "ic_launcher.png"
        ziel.parent.mkdir(parents=True, exist_ok=True)
        icon(kante, radius_anteil=0.22).save(ziel)
        print(f"  {ziel.relative_to(WURZEL)}")

    # Play Store: genau 512x512, 32 Bit, ohne eigene Rundung.
    icon(512, radius_anteil=None).convert("RGB").save(STORE / "icon_512.png")
    print(f"  {(STORE / 'icon_512.png').relative_to(WURZEL)}")

    feature_grafik().save(STORE / "feature_1024x500.png")
    print(f"  {(STORE / 'feature_1024x500.png').relative_to(WURZEL)}")


if __name__ == "__main__":
    main()
