"""Erzeugt erfundene Akkuprotokolle fuer Bildschirmfotos und zum Pruefen.

Die echten Aufzeichnungen sind persoenliche Daten - wann jemand schlaeft,
arbeitet und verreist, steht in den Zeitstempeln. Fuer den Store-Eintrag
werden deshalb Ladevorgaenge simuliert, die sich genauso verhalten wie echte,
aber niemandem gehoeren.

Der zweite Zweck kam mit der Leerlaufaufzeichnung dazu: Die Auswertungen fuer
Abkuehlkurve, Waermebelastung und Bildschirmeinfluss lassen sich sonst gar
nicht pruefen, solange auf dem Geraet erst ein paar Stunden echter Ruhedaten
liegen. Hier entstehen sie in beliebiger Menge - und mit **bekannten**
Sollwerten, gegen die sich rechnen laesst (siehe `SOLL` am Ende).

Simuliert wird ein durchgehender Zeitstrahl im 30-Sekunden-Takt. Daraus
entstehen zwei Dateireihen, genau wie die App sie schreibt:

  ChargingLog_<Typ>_<MM>_<JJJJ>.csv   waehrend des Ladens, jeder Messpunkt
  Ruhe_<MM>_<JJJJ>.csv                dazwischen, nach derselben Schreibregel
                                      wie RuheSchreiber.kt

Aufruf:  python werkzeuge/demo_daten.py [Zielordner]
Vorgabe: store/demo_daten/
"""

from __future__ import annotations

import math
import random
import sys
from dataclasses import dataclass
from datetime import datetime, timedelta
from pathlib import Path

WURZEL = Path(__file__).resolve().parent.parent

# Nennkapazitaet in Amperestunden - bestimmt, wie schnell der Ladestand steigt.
KAPAZITAET_AH = 3.9

# Takt der Simulation und der Ladeaufzeichnung.
TAKT_S = 30

# Zeitraum: ein halbes Jahr, damit auch jahreszeitliche Unterschiede sichtbar
# werden.
BEGINN = datetime(2025, 11, 3)
TAGE = 182


# --------------------------------------------------------------- Waermemodell

# Abkuehlkonstante des Geraets: Der Abstand zur Umgebung faellt je Minute um
# diesen Anteil. Daraus folgt die thermische Zeitkonstante tau = 1/ABKUEHLUNG,
# hier also rund 12 Minuten — der Wert, den die Auswertung zurueckrechnen soll.
ABKUEHLUNG = 0.085

# Waerme, die der Bildschirm samt Prozessor erzeugt [°C/min].
#
# Zwei Stufen, weil nur die obere die 35-Grad-Marke reisst: Lesen und
# Nachrichten waermen kaum, Navigation, Kamera und Spiele dagegen deutlich.
# Ohne diese Unterscheidung zeigte die Auswertung "bei Gebrauch 0 min" — was
# an echten Geraeten nicht stimmt.
HEIZT_BILDSCHIRM = 0.55
HEIZT_BILDSCHIRM_INTENSIV = 1.45

# Anteil der Nutzungsepisoden, die intensiv sind.
ANTEIL_INTENSIV = 0.22

# Entladestrom [A] bei Bildschirm an bzw. aus.
STROM_BILDSCHIRM_AN = -0.85
STROM_BILDSCHIRM_AUS = -0.06


@dataclass(frozen=True)
class Lader:
    """Ein erfundenes Ladegeraet.

    `strom_max`   Ladestrom bei kaltem Akku und niedrigem Ladestand [A]
    `heizt`       wie stark der Ladevorgang den Akku erwaermt [°C/(min·A)]
    `drossel_ab`  ab welcher Temperatur das Handy den Strom zurueckdreht [°C]
    """

    nummer: int
    strom_max: float
    heizt: float
    drossel_ab: float


# Vier Geraete mit klar unterschiedlichem Charakter, damit die Diagramme etwas
# zu zeigen haben: schnell und heiss, langsam und kuehl, und zweimal dazwischen.
LADER = [
    Lader(nummer=1, strom_max=1.60, heizt=1.05, drossel_ab=40.0),
    Lader(nummer=2, strom_max=0.92, heizt=0.42, drossel_ab=43.0),
    Lader(nummer=3, strom_max=1.28, heizt=0.72, drossel_ab=41.5),
    Lader(nummer=4, strom_max=1.70, heizt=0.58, drossel_ab=42.5),
]


def _umgebung(zeitpunkt: datetime) -> float:
    """Umgebungstemperatur mit Jahres- und Tagesgang.

    Der Tagesgang ist wichtig: Ohne ihn saehe die Auswertung nachts dieselbe
    Umgebung wie mittags, und die Abkuehlkurven waeren unrealistisch gleich.
    """
    tag = zeitpunkt.timetuple().tm_yday
    stunde = zeitpunkt.hour + zeitpunkt.minute / 60
    jahr = 23.0 + 3.2 * math.sin(2 * math.pi * (tag - 110) / 365)
    tagesgang = 1.8 * math.sin(2 * math.pi * (stunde - 9) / 24)
    return jahr + tagesgang


def _tapering(soc: float) -> float:
    """Anteil des Maximalstroms in Abhaengigkeit vom Ladestand.

    Bis 78 % laedt der Akku mit vollem Strom, danach faellt er linear ab -
    die uebliche CC/CV-Kennlinie, stark vereinfacht.
    """
    if soc <= 78:
        return 1.0
    return max(0.12, 1.0 - (soc - 78) / 26)


def _drosselung(temperatur: float, grenze: float) -> float:
    """Anteil des Stroms, den das Handy bei dieser Temperatur noch zulaesst."""
    if temperatur <= grenze:
        return 1.0
    return max(0.25, 1.0 - (temperatur - grenze) * 0.16)


# ------------------------------------------------------------- Formatierung


def _zahl_komma(wert: float, stellen: int) -> str:
    return f"{wert:.{stellen}f}".replace(".", ",")


def _strom_text(wert: float) -> str:
    """Bis zu drei Nachkommastellen, ohne angehaengte Nullen - wie der Logger."""
    text = f"{wert:.3f}".rstrip("0").rstrip(".")
    return text if text not in ("", "-0") else "0"


def zeile(
    zeit: datetime,
    temperatur: float,
    strom: float,
    soc: int,
    spannung: float,
    bildschirm: bool,
) -> str:
    """Eine Messzeile im Format des Loggers, mit allen sieben Spalten."""
    return ";".join(
        [
            zeit.strftime("%d.%m.%Y"),
            f"{zeit.hour}:{zeit:%M:%S}",  # Stunde ohne fuehrende Null
            _zahl_komma(temperatur, 1),
            _strom_text(strom),
            str(soc),
            f"{spannung:.3f}",
            "1" if bildschirm else "0",
        ]
    )


# ------------------------------------------------------- Regel der Ruhereihe


class Ruheregel:
    """Bildet `RuheSchreiber.schreiben()` nach.

    Die erzeugten Dateien sollen genauso ungleichmaessig getaktet sein wie die
    echten - sonst prueft die Auswertung an Daten, die es so nie gibt.
    """

    SCHWELLE = 0.5
    SCHWELLE_BEWEGT = 0.2
    HOECHSTABSTAND_S = 300
    HOECHSTABSTAND_BEWEGT_S = 60
    GRADIENT_BEWEGT = 0.2
    SPERRE_S = 20

    def __init__(self) -> None:
        self.zuruecksetzen()

    def zuruecksetzen(self) -> None:
        self._letzte: tuple[datetime, float] | None = None
        self._vorletzte: tuple[datetime, float] | None = None

    def _gradient(self) -> float:
        if self._letzte is None or self._vorletzte is None:
            return 0.0
        minuten = (self._letzte[0] - self._vorletzte[0]).total_seconds() / 60
        if minuten <= 0:
            return 0.0
        return abs(self._letzte[1] - self._vorletzte[1]) / minuten

    def schreiben(self, zeit: datetime, temperatur: float) -> bool:
        if self._letzte is None:
            return True
        abstand = (zeit - self._letzte[0]).total_seconds()
        if abstand < self.SPERRE_S:
            return False

        bewegt = self._gradient() >= self.GRADIENT_BEWEGT
        schwelle = self.SCHWELLE_BEWEGT if bewegt else self.SCHWELLE
        hoechst = (
            self.HOECHSTABSTAND_BEWEGT_S if bewegt else self.HOECHSTABSTAND_S
        )
        if abs(temperatur - self._letzte[1]) >= schwelle:
            return True
        return abstand >= hoechst

    def vermerken(self, zeit: datetime, temperatur: float) -> None:
        self._vorletzte = self._letzte
        self._letzte = (zeit, temperatur)


# ------------------------------------------------------------- Die Simulation


def simuliere(zufall: random.Random):
    """Laeuft den Zeitstrahl ab und liefert (dateiname, zeile)-Paare.

    Ein einziger durchgehender Lauf statt getrennter Ladevorgaenge: Nur so
    haengen Abkuehlkurve, Vorlauftemperatur und Ladung ueberhaupt zusammen.
    """
    ausgabe: list[tuple[str, str]] = []
    regel = Ruheregel()

    zeit = BEGINN
    ende = BEGINN + timedelta(days=TAGE)
    temperatur = _umgebung(zeit)
    soc = 70.0

    laedt: Lader | None = None
    session_offen = False
    bildschirm_bis = zeit
    bildschirm_an = False
    bildschirm_intensiv = False
    naechste_nutzung = zeit + timedelta(minutes=zufall.randint(20, 180))

    while zeit < ende:
        umgebung = _umgebung(zeit)

        # -- Bildschirmnutzung: Episoden statt Zufall je Schritt, sonst
        #    entstuenden keine zusammenhaengenden Waermephasen.
        if bildschirm_an and zeit >= bildschirm_bis:
            bildschirm_an = False
            # Nachts laenger Ruhe als tagsueber.
            pause = 240 if zeit.hour < 7 else zufall.randint(15, 150)
            naechste_nutzung = zeit + timedelta(minutes=pause)
        elif not bildschirm_an and zeit >= naechste_nutzung:
            if 7 <= zeit.hour < 23:
                bildschirm_an = True
                bildschirm_intensiv = zufall.random() < ANTEIL_INTENSIV
                # Intensive Nutzung dauert laenger — sonst reicht die Zeit
                # nicht, um den Akku merklich aufzuheizen.
                bildschirm_bis = zeit + timedelta(
                    minutes=zufall.randint(20, 70)
                    if bildschirm_intensiv
                    else zufall.randint(3, 25)
                )
            else:
                naechste_nutzung = zeit + timedelta(minutes=60)

        # -- Laden beginnen und beenden
        if laedt is None:
            zeit_zum_laden = zeit.hour in (7, 12, 14, 19, 21, 22)
            if soc < 35 or (soc < 60 and zeit_zum_laden and zufall.random() < 0.02):
                laedt = zufall.choice(LADER)
                session_offen = False
        elif soc >= zufall.choice([86, 91, 96, 100, 100]):
            laedt = None
            # Nach dem Abstecken beginnt die Abkuehlkurve — genau wie in der
            # App faellt dort sofort ein Punkt.
            regel.zuruecksetzen()

        # -- Strom- und Waermebilanz
        #
        # Wichtig: Geloggt wird der **Akkustrom**, nicht was das Ladegeraet
        # liefert. Was das Geraet selbst verbraucht, geht davon ab — bei
        # eingeschaltetem Bildschirm so viel, dass der Akkustrom an einem
        # schwachen Pad negativ werden kann. Genau diese negativen Werte stehen
        # auch in den echten Aufzeichnungen am Sessionanfang.
        verbrauch = (
            -(STROM_BILDSCHIRM_AN if bildschirm_an else STROM_BILDSCHIRM_AUS)
        ) * zufall.uniform(0.9, 1.1)

        if laedt is not None:
            anteil = _tapering(soc) * _drosselung(temperatur, laedt.drossel_ab)
            brutto = laedt.strom_max * anteil * zufall.uniform(0.94, 1.06)
            strom = brutto - verbrauch
            # Geheizt wird von dem, was durch das Pad geht, nicht vom Rest.
            heizen = laedt.heizt * brutto
        else:
            strom = -verbrauch
            heizen = 0.0

        if bildschirm_an:
            heizen += (
                HEIZT_BILDSCHIRM_INTENSIV
                if bildschirm_intensiv
                else HEIZT_BILDSCHIRM
            )

        kuehlen = ABKUEHLUNG * (temperatur - umgebung)
        temperatur += (heizen - kuehlen) * (TAKT_S / 60)
        temperatur += zufall.uniform(-0.05, 0.05)

        soc += strom * (TAKT_S / 3600) / KAPAZITAET_AH * 100
        soc = min(100.0, max(3.0, soc))
        spannung = 3.62 + 0.0055 * soc

        # -- Ausgeben
        gerundet = round(temperatur, 1)
        if laedt is not None:
            name = f"ChargingLog_{laedt.nummer}_{zeit:%m_%Y}.csv"
            if not session_offen:
                ausgabe.append(
                    (name, "----------------Neue_Ladesession----------------")
                )
                session_offen = True
            ausgabe.append(
                (
                    name,
                    zeile(zeit, gerundet, strom, int(soc), spannung, bildschirm_an),
                )
            )
        elif regel.schreiben(zeit, gerundet):
            regel.vermerken(zeit, gerundet)
            ausgabe.append(
                (
                    f"Ruhe_{zeit:%m_%Y}.csv",
                    zeile(zeit, gerundet, strom, int(soc), spannung, bildschirm_an),
                )
            )

        zeit += timedelta(seconds=TAKT_S + zufall.randint(-1, 1))

    return ausgabe


def main() -> None:
    ziel = Path(sys.argv[1]) if len(sys.argv) > 1 else WURZEL / "store" / "demo_daten"
    ziel.mkdir(parents=True, exist_ok=True)
    for alt in ziel.glob("*.csv"):
        alt.unlink()

    zufall = random.Random(20260814)  # feste Saat: gleiche Bilder bei jedem Lauf
    dateien: dict[str, list[str]] = {}
    for name, text in simuliere(zufall):
        dateien.setdefault(name, []).append(text)

    for name, zeilen in sorted(dateien.items()):
        (ziel / name).write_text("\n".join(zeilen) + "\n", encoding="utf-8")

    ladungen = sum(
        1
        for zeilen in dateien.values()
        for z in zeilen
        if "Neue_Ladesession" in z
    )
    ruhe = sum(len(z) for n, z in dateien.items() if n.startswith("Ruhe_"))
    print(
        f"{len(dateien)} Dateien: {ladungen} Ladevorgaenge, "
        f"{ruhe} Ruhepunkte in {ziel}"
    )
    print(f"Sollwert der Zeitkonstante: tau = {1 / ABKUEHLUNG:.1f} min")


# Bekannte Sollwerte des Modells — daran laesst sich pruefen, ob die
# Auswertung richtig zurueckrechnet.
SOLL = {
    "tau_min": 1 / ABKUEHLUNG,
    "heizt_bildschirm_c_min": HEIZT_BILDSCHIRM,
}


if __name__ == "__main__":
    main()
