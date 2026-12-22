# -*- coding: utf-8 -*-
"""
Auswertung der Akku-Ladelogging-Daten (ChargingLog_*.csv).

Aufruf:  python auswertung.py

Liest alle ChargingLog_<Typ>_<MM>_<JJJJ>.csv im Skriptverzeichnis ein,
berechnet pro Ladesession Kennzahlen, erzeugt Vergleichsgrafiken und legt
alles in einem neuen, zeitgestempelten Unterordner ab:

    Testergebnisse/Auswertung_<TT>_<MM>_<JJJJ>-<HH>_<MM>/
        01_...png ... 09_...png      Grafiken
        session_kennzahlen.csv       eine Zeile pro Ladesession
        kennzahlen_pro_ladeart.csv   aggregierte Kennzahlen pro Ladeart
        BERICHT.md                   Methodik + Ergebnistabellen

Die Methodik ist ausführlich in BERICHT.md dokumentiert (wird pro Lauf
mit den aktuellen Zahlen erzeugt).
"""

from __future__ import annotations

import glob
import json
import os
import re
import sys
from datetime import datetime, timedelta

import numpy as np
import pandas as pd
import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.dates as mdates

try:
    sys.stdout.reconfigure(encoding="utf-8")
except Exception:
    pass

# ----------------------------------------------------------------------------
# Konfiguration
# ----------------------------------------------------------------------------

BASIS_DIR = os.path.dirname(os.path.abspath(__file__))
ERGEBNIS_BASIS = os.path.join(BASIS_DIR, "Testergebnisse")

TYP_NAMEN = {
    1: "Solar-Powerbank",
    2: "Agouerbe Powerbank",
    3: "Unbekannt (Typ 3)",
    4: "NiCooler v1",
    5: "NiCooler v2",
    6: "ICE-Ladeflaeche",
    # Typ 10 und 11 sind dasselbe Geraet (THREEKEY Qi2 25W mit Luefter), aber in
    # unterschiedlicher Lage: einmal liegt das Pad flach und das Handy darauf,
    # einmal sitzt das Pad oben auf dem darunterliegenden Handy. Getrennt
    # erfasst, weil die Waermeabfuhr davon abhaengt.
    10: "THREEKEY unten",
    11: "THREEKEY oben",
}

# Validierte kategoriale Palette (dataviz-Referenz, Light-Mode),
# feste Zuordnung Ladeart -> Farbe, wird nie umsortiert.
FARBEN = {
    1: "#2a78d6",  # blau
    2: "#1baf7a",  # aqua
    3: "#eda100",  # gelb
    4: "#008300",  # gruen
    5: "#4a3aa7",  # violett
    6: "#e34948",  # rot
    10: "#e87ba4",  # magenta
    11: "#eb6834",  # orange
}
# Unbekannte Ladearten bekommen neutrales Grau. Die acht geprueften Farbslots
# der Palette sind mit den Typen 1-6, 10 und 11 belegt; eine neunte Farbe waere
# geraten. Grau kollidiert garantiert mit keiner vergebenen Farbe und zeigt
# zugleich an, dass die Ladeart noch keine Zuordnung hat.
FARBEN_RESERVE = ["#6b6a65"]

# Dieselben Farbslots, abgestimmt auf dunklen Hintergrund (fuers Dashboard)
FARBEN_DUNKEL = {
    1: "#3987e5",
    2: "#199e70",
    3: "#c98500",
    4: "#008300",
    5: "#9085e9",
    6: "#e66767",
    10: "#d55181",
    11: "#d95926",
}
FARBEN_DUNKEL_RESERVE = ["#9a9890"]

# Chart-Chrome (Light-Surface)
C_SURFACE = "#fcfcfb"
C_GRID = "#e1e0d9"
C_AXIS = "#c3c2b7"
C_INK = "#0b0b0b"
C_INK2 = "#52514e"
C_MUTED = "#898781"

# --- Filter- und Analyseparameter (alle Begruendungen: siehe BERICHT.md) ---
MIN_DAUER_MIN = 5        # Sessions kuerzer als das gehen nicht in die Kennzahlen ein
MIN_SAMPLES = 8          # Mindestanzahl Messpunkte pro Session
GAP_SPLIT_MIN = 10       # Luecke > 10 min => Session wird an der Stelle geteilt
AUFHEIZ_FENSTER_MIN = 10 # Fenster fuer die Aufheizrate (linearer Fit)
PLATEAU_MIN_DAUER = 20   # Gleichgewichtstemp. nur fuer Sessions >= 20 min
TEMP_SCHWELLE = 40.0     # "kritische" Temperatur in °C
MIN_SESSIONS_PRO_BIN = 8 # Medianekurve nur zeigen, solange >= 8 Sessions beitragen
MIN_SAMPLES_PRO_BIN = 30 # Throttling-/Ladekurve: Mindestsamples pro Bin
AKKU_SPANNUNG_V = 3.85   # Naeherung fuer Leistungsschaetzung P = U * I
SOC_TAPER_GRENZE = 90    # Samples mit SoC >= 90 % aus Throttling-Plot ausschliessen
SOC_PHASENGRENZE = 80    # Trennt die schnelle von der langsamen Ladephase
PHASE_MIN_DAUER_MIN = 2  # Kuerzere Phasen ergeben keine belastbare Laderate
LEISTUNG_SPITZE_Q = 0.95 # Quantil statt Maximum: siehe Kommentar unten


# ----------------------------------------------------------------------------
# 1) Einlesen und Bereinigen
# ----------------------------------------------------------------------------

def parse_zeile(zeile: str):
    """Parst eine Datenzeile -> dict oder None.

    Drei Formatstufen sind zulaessig:
      'TT.MM.JJJJ;H:MM:SS;Temp;Strom;SoC'                    (urspruenglich)
      '...;SoC;Spannung'                                     (Akkuspannung in V)
      '...;SoC;Spannung;Bildschirm'                          (1 = an, 0 = aus)

    Alle drei muessen lesbar bleiben: Die bestehenden Dateien aendern sich
    nicht, neue duerfen mehr mitbringen.
    """
    teile = zeile.strip().split(";")
    if not 5 <= len(teile) <= 7:
        return None
    try:
        ts = datetime.strptime(teile[0] + " " + teile[1], "%d.%m.%Y %H:%M:%S")
        temp = float(teile[2].replace(",", "."))
        strom = float(teile[3].replace(",", "."))
        soc = float(teile[4].replace(",", "."))
    except ValueError:
        return None
    # Plausibilitaetsgrenzen: klar unphysikalische Werte verwerfen
    if not (-20 <= temp <= 80) or not (-10 <= strom <= 10) or not (0 <= soc <= 100):
        return None

    spannung = np.nan
    if len(teile) >= 6:
        try:
            spannung = float(teile[5].replace(",", "."))
        except ValueError:
            spannung = np.nan
        # Eine Li-Ion-Zelle liegt zwischen etwa 3,0 und 4,5 V. Ausserhalb davon
        # ist der Wert unbrauchbar — dann lieber keine Spannung als eine
        # falsche, sonst waere die "gemessene" Leistung schlechter als die
        # Schaetzung.
        if not (2.0 <= spannung <= 5.0):
            spannung = np.nan

    # Bildschirmzustand: nur 1 und 0 gelten. Alles andere bleibt NaN statt
    # False zu werden — "unbekannt" und "war aus" duerfen sich nicht
    # vermischen, sonst zaehlten die alten Dateien als lauter Aus-Zustaende.
    bildschirm = np.nan
    if len(teile) >= 7:
        roh = teile[6].strip()
        if roh in ("0", "1"):
            bildschirm = float(roh)

    return {"zeit": ts, "temp": temp, "strom": strom, "soc": soc,
            "spannung": spannung, "bildschirm": bildschirm}


def lade_rohdaten() -> pd.DataFrame:
    """Liest alle ChargingLog-CSVs ein. Rueckgabe: ein Sample pro Zeile mit Session-ID."""
    muster = re.compile(r"ChargingLog_(\d+)_(\d{2})_(\d{4})\.csv$")
    zeilen = []
    session_id = 0
    roh_dateien = glob.glob(os.path.join(BASIS_DIR, "ChargingLog_*.csv"))
    if not roh_dateien:
        sys.exit("Keine ChargingLog_*.csv im Verzeichnis gefunden.")

    # Nach (Ladeart, Jahr, Monat) sortieren, nicht nach Dateiname.
    # Wichtig, weil eine Ladesession ueber einen Monatswechsel hinweg in zwei
    # Dateien steht (der Logger schreibt dann keine Markerzeile) und nur
    # zusammenfindet, wenn die Vormonatsdatei direkt davor verarbeitet wird.
    # Alphabetisch stuende z. B. "ChargingLog_2_01_2026" vor
    # "ChargingLog_2_11_2025" und "ChargingLog_10_08_2026" ganz vorne — beides
    # waere die falsche Nachbarschaft.
    dateien = []
    for pfad in roh_dateien:
        m = muster.search(os.path.basename(pfad))
        if not m:
            print(f"  Uebersprungen (Namensschema unbekannt): {os.path.basename(pfad)}")
            continue
        dateien.append((int(m.group(1)), int(m.group(3)), int(m.group(2)), pfad))
    dateien.sort()

    for typ, _jahr, _monat, pfad in dateien:
        with open(pfad, encoding="utf-8-sig", errors="replace") as fh:
            for zeile in fh:
                if zeile.startswith("---"):        # Marker "Neue_Ladesession"
                    session_id += 1
                    continue
                d = parse_zeile(zeile)
                if d is None:
                    continue
                d["typ"] = typ
                d["session"] = session_id
                d["datei"] = os.path.basename(pfad)
                zeilen.append(d)

    df = pd.DataFrame(zeilen)
    df = df.sort_values(["session", "zeit"]).reset_index(drop=True)
    return df


def bereinige_sessions(df: pd.DataFrame) -> pd.DataFrame:
    """Session-Bereinigung:
    1. Sessions an Messluecken > GAP_SPLIT_MIN teilen (Logger-Aussetzer).
    2. Fuehrende Samples mit Strom <= 0 entfernen (Entladestrom vor Ladebeginn).
    3. Relativzeit 't_min' (Minuten seit Sessionstart) berechnen.
    """
    # 1) An grossen Luecken teilen
    dt = df.groupby("session")["zeit"].diff().dt.total_seconds()
    neuer_block = (dt > GAP_SPLIT_MIN * 60) | dt.isna()
    df["session"] = neuer_block.cumsum()

    # 2) Fuehrende nicht-positive Stroeme je Session strippen
    def strip_kopf(g: pd.DataFrame) -> pd.DataFrame:
        pos = np.flatnonzero(g["strom"].to_numpy() > 0)
        if len(pos) == 0:
            return g.iloc[0:0]
        return g.iloc[pos[0]:]

    df = (
        df.groupby("session", group_keys=False)[df.columns]
        .apply(strip_kopf)
        .reset_index(drop=True)
    )

    # 3) Relativzeit
    df["t_min"] = (
        df["zeit"] - df.groupby("session")["zeit"].transform("min")
    ).dt.total_seconds() / 60.0
    return df


# ----------------------------------------------------------------------------
# 2) Kennzahlen pro Session
# ----------------------------------------------------------------------------

def session_kennzahlen(df: pd.DataFrame) -> pd.DataFrame:
    """Berechnet pro (bereinigter) Session eine Kennzahlenzeile.
    Es gehen nur Sessions >= MIN_DAUER_MIN und >= MIN_SAMPLES ein."""
    rows = []
    for sid, g in df.groupby("session"):
        dauer = g["t_min"].iloc[-1]
        if dauer < MIN_DAUER_MIN or len(g) < MIN_SAMPLES:
            continue

        t = g["t_min"].to_numpy()
        temp = g["temp"].to_numpy()
        strom = g["strom"].to_numpy()
        soc = g["soc"].to_numpy()

        # Zeitgewichte: Intervall bis zum naechsten Sample (letztes = Median-Intervall)
        dt_s = np.diff(g["zeit"].to_numpy()).astype("timedelta64[s]").astype(float)
        dt_s = np.append(dt_s, np.median(dt_s) if len(dt_s) else 30.0)

        # Aufheizrate: linearer Fit ueber die ersten AUFHEIZ_FENSTER_MIN Minuten
        maske = t <= AUFHEIZ_FENSTER_MIN
        aufheizrate = np.nan
        if dauer >= AUFHEIZ_FENSTER_MIN and maske.sum() >= 5:
            aufheizrate = np.polyfit(t[maske], temp[maske], 1)[0]

        # Gleichgewichtstemperatur: Median des letzten Drittels langer Sessions
        gleichgewicht = np.nan
        if dauer >= PLATEAU_MIN_DAUER:
            gleichgewicht = float(np.median(temp[t >= dauer * 2 / 3]))

        # Leistung nur dann als Messung ausweisen, wenn wirklich jeder Punkt der
        # Session eine Spannung hat. Eine halb gemessene, halb geschaetzte
        # Groesse waere schlechter als eine sauber deklarierte Schaetzung — und
        # Sessions koennen ueber eine Dateigrenze laufen, also auch ueber einen
        # Formatwechsel hinweg.
        spannung = g["spannung"].to_numpy()
        gemessen = bool(not np.isnan(spannung).any())
        strom_mittel = float(np.average(strom, weights=dt_s))
        if gemessen:
            spannung_mittel = float(np.average(spannung, weights=dt_s))
            leistung_mittel = float(np.average(spannung * strom, weights=dt_s))
        else:
            spannung_mittel = np.nan
            leistung_mittel = strom_mittel * AKKU_SPANNUNG_V

        # Momentanleistung je Sample - dieselbe Quelle wie leistung_mittel_W.
        leistung = (spannung * strom) if gemessen else (strom * AKKU_SPANNUNG_V)
        # Bewusst das 95-%-Quantil und nicht das Maximum: Der Ladestrom rauscht
        # von Sample zu Sample, und ein einzelner Ausreisser waere die Decke des
        # Rauschens, nicht die Leistungsfaehigkeit des Geraets.
        leistung_spitze = float(np.quantile(leistung, LEISTUNG_SPITZE_Q))

        # Die beiden Ladephasen. Unter 80 % laedt der Akku mit vollem Strom,
        # darueber regelt das Handy ab - genau der Unterschied, den man beim
        # Vergleich zweier Ladegeraete sehen will.
        unter = soc < SOC_PHASENGRENZE
        dauer_unter = float(dt_s[unter].sum() / 60.0)
        dauer_ab = float(dt_s[~unter].sum() / 60.0)
        # Zugewinn je Phase ueber die Phasengrenze gerechnet, nicht ueber die
        # Samples: So zaehlt der Uebergangs-Sample nicht doppelt.
        zuwachs_unter = min(soc[-1], SOC_PHASENGRENZE) - min(soc[0], SOC_PHASENGRENZE)
        zuwachs_ab = max(soc[-1], SOC_PHASENGRENZE) - max(soc[0], SOC_PHASENGRENZE)

        def rate(zuwachs, dauer_phase):
            if dauer_phase < PHASE_MIN_DAUER_MIN or zuwachs <= 0:
                return np.nan
            return zuwachs / dauer_phase * 60

        idx_tmax = int(np.argmax(temp))
        rows.append({
            "session": sid,
            "typ": g["typ"].iloc[0],
            "start": g["zeit"].iloc[0],
            "dauer_min": dauer,
            "n_samples": len(g),
            "soc_start": soc[0],
            "soc_ende": soc[-1],
            "delta_soc": soc[-1] - soc[0],
            "laderate_pct_h": (soc[-1] - soc[0]) / dauer * 60,
            "strom_mittel_A": strom_mittel,
            "spannung_mittel_V": spannung_mittel,
            "leistung_mittel_W": leistung_mittel,
            "leistung_gemessen": gemessen,
            "leistung_spitze_W": leistung_spitze,
            "temp_start": temp[0],
            "temp_ende": temp[-1],
            "temp_max": float(temp.max()),
            "delta_t_max": float(temp.max() - temp[0]),
            "zeit_bis_tmax_min": float(t[idx_tmax]),
            "aufheizrate_C_min": aufheizrate,
            "gleichgewicht_temp": gleichgewicht,
            "delta_t_gleichgewicht": gleichgewicht - temp[0] if not np.isnan(gleichgewicht) else np.nan,
            "zeit_ueber_40_min": float(dt_s[temp > TEMP_SCHWELLE].sum() / 60.0),
            "dauer_unter_80_min": dauer_unter,
            "dauer_ab_80_min": dauer_ab,
            "laderate_unter_80_pct_h": rate(zuwachs_unter, dauer_unter),
            "laderate_ab_80_pct_h": rate(zuwachs_ab, dauer_ab),
        })
    return pd.DataFrame(rows)


# ----------------------------------------------------------------------------
# 3) Resampling: "durchschnittliche Ladesession" pro Ladeart
# ----------------------------------------------------------------------------

def mittlere_session(df: pd.DataFrame, gueltige_sessions: set) -> pd.DataFrame:
    """Bringt alle gueltigen Sessions auf ein gemeinsames 1-Minuten-Raster
    (Minuten seit Sessionstart) und aggregiert pro Ladeart und Minute:
    Median, 25%- und 75%-Quartil von Delta-T, Strom und Delta-SoC sowie die
    Anzahl beitragender Sessions."""
    d = df[df["session"].isin(gueltige_sessions)].copy()
    d["minute"] = d["t_min"].astype(int)
    d["delta_t"] = d["temp"] - d.groupby("session")["temp"].transform("first")
    d["delta_soc"] = d["soc"] - d.groupby("session")["soc"].transform("first")

    # Erst pro Session+Minute mitteln (gleiches Gewicht je Session) ...
    je_session = (
        d.groupby(["typ", "session", "minute"])[["delta_t", "strom", "delta_soc"]]
        .mean()
        .reset_index()
    )
    # ... dann ueber Sessions aggregieren
    agg = (
        je_session.groupby(["typ", "minute"])[["delta_t", "strom", "delta_soc"]]
        .agg(["median", lambda x: x.quantile(0.25), lambda x: x.quantile(0.75), "count"])
    )
    agg.columns = [f"{var}_{stat}" for var, stat in
                   ((v, s) for v in ["delta_t", "strom", "delta_soc"]
                    for s in ["med", "q25", "q75", "n"])]
    return agg.reset_index()


# ----------------------------------------------------------------------------
# 4) Plots
# ----------------------------------------------------------------------------

def style_einrichten():
    plt.rcParams.update({
        "figure.facecolor": C_SURFACE,
        "axes.facecolor": C_SURFACE,
        "savefig.facecolor": C_SURFACE,
        "font.family": ["Segoe UI", "DejaVu Sans", "sans-serif"],
        "text.color": C_INK,
        "axes.labelcolor": C_INK2,
        "axes.titlecolor": C_INK,
        "axes.edgecolor": C_AXIS,
        "axes.linewidth": 0.8,
        "axes.grid": True,
        "grid.color": C_GRID,
        "grid.linewidth": 0.6,
        "xtick.color": C_MUTED,
        "ytick.color": C_MUTED,
        "axes.spines.top": False,
        "axes.spines.right": False,
        "legend.frameon": False,
        "figure.dpi": 150,
    })


def typ_label(typ: int, kz: pd.DataFrame) -> str:
    n = (kz["typ"] == typ).sum()
    return f"{TYP_NAMEN.get(typ, f'Typ {typ}')} (n={n})"


def farbe(typ: int) -> str:
    if typ in FARBEN:
        return FARBEN[typ]
    return FARBEN_RESERVE[(typ - 7) % len(FARBEN_RESERVE)]


def farbe_dunkel(typ: int) -> str:
    if typ in FARBEN_DUNKEL:
        return FARBEN_DUNKEL[typ]
    return FARBEN_DUNKEL_RESERVE[(typ - 7) % len(FARBEN_DUNKEL_RESERVE)]


def throttling_bins(df: pd.DataFrame, gueltige: set) -> pd.DataFrame:
    """Median-Strom pro 1-°C-Temperatur-Bin und Ladeart (SoC-Taper ausgeschlossen)."""
    d = df[df["session"].isin(gueltige) & (df["soc"] < SOC_TAPER_GRENZE)].copy()
    d["temp_bin"] = d["temp"].round(0)
    g = d.groupby(["typ", "temp_bin"])["strom"].agg(["median", "count"]).reset_index()
    return g[g["count"] >= MIN_SAMPLES_PRO_BIN]


def ladekurve_bins(df: pd.DataFrame, gueltige: set) -> pd.DataFrame:
    """Median-Strom pro 2-%-SoC-Bin und Ladeart."""
    d = df[df["session"].isin(gueltige)].copy()
    d["soc_bin"] = (d["soc"] // 2) * 2
    g = d.groupby(["typ", "soc_bin"])["strom"].agg(["median", "count"]).reset_index()
    return g[g["count"] >= MIN_SAMPLES_PRO_BIN]


def plot_medianekurven(ms: pd.DataFrame, kz: pd.DataFrame, var: str, ylabel: str,
                       titel: str, pfad: str, x_max: int = 120):
    fig, ax = plt.subplots(figsize=(9, 5.5))
    for typ in sorted(ms["typ"].unique()):
        g = ms[(ms["typ"] == typ) & (ms[f"{var}_n"] >= MIN_SESSIONS_PRO_BIN)
               & (ms["minute"] <= x_max)]
        if g.empty:
            continue
        ax.plot(g["minute"], g[f"{var}_med"], color=farbe(typ), lw=2,
                label=typ_label(typ, kz))
    ax.set_xlabel("Zeit seit Sessionstart [min]")
    ax.set_ylabel(ylabel)
    ax.set_title(titel, loc="left", fontsize=12, pad=12)
    ax.legend(fontsize=9)
    ax.set_xlim(0, x_max)
    fig.tight_layout()
    fig.savefig(pfad)
    plt.close(fig)


def plot_smallmultiples_deltaT(ms: pd.DataFrame, kz: pd.DataFrame,
                               df: pd.DataFrame, gueltige: set, pfad: str,
                               x_max: int = 120):
    typen = sorted(ms["typ"].unique())
    ncols, nrows = 3, int(np.ceil(len(typen) / 3))
    fig, axes = plt.subplots(nrows, ncols, figsize=(12, 3.6 * nrows),
                             sharex=True, sharey=True)
    axes = np.atleast_1d(axes).ravel()
    for i, typ in enumerate(typen):
        ax = axes[i]
        g = ms[(ms["typ"] == typ) & (ms["delta_t_n"] >= MIN_SESSIONS_PRO_BIN)
               & (ms["minute"] <= x_max)]
        if not g.empty:
            ax.fill_between(g["minute"], g["delta_t_q25"], g["delta_t_q75"],
                            color=farbe(typ), alpha=0.18, linewidth=0)
            ax.plot(g["minute"], g["delta_t_med"], color=farbe(typ), lw=2)
        else:
            # Zu wenige Sessions fuer einen Median: Einzelverlaeufe zeigen
            d = df[(df["typ"] == typ) & df["session"].isin(gueltige)
                   & (df["t_min"] <= x_max)]
            for _, s in d.groupby("session"):
                ax.plot(s["t_min"], s["temp"] - s["temp"].iloc[0],
                        color=farbe(typ), lw=1.2, alpha=0.7)
            if not d.empty:
                ax.text(0.97, 0.06, "Einzel-Sessions\n(zu wenige fuer Median)",
                        transform=ax.transAxes, ha="right", va="bottom",
                        fontsize=8, color=C_MUTED)
        ax.set_title(typ_label(typ, kz), fontsize=10, loc="left")
        ax.axhline(0, color=C_AXIS, lw=0.8)
    for ax in axes[len(typen):]:
        ax.set_visible(False)
    for ax in axes[:len(typen)]:
        ax.set_xlabel("Zeit seit Start [min]")
    axes[0].set_ylabel("ΔT seit Start [°C]")
    if len(typen) > 3:
        axes[3].set_ylabel("ΔT seit Start [°C]")
    fig.suptitle("Temperaturanstieg je Ladeart — Median und Quartilband (25–75 %)",
                 x=0.02, ha="left", fontsize=12)
    fig.tight_layout(rect=(0, 0, 1, 0.96))
    fig.savefig(pfad)
    plt.close(fig)


def plot_boxplots(kz: pd.DataFrame, pfad: str):
    metriken = [
        ("delta_t_max", "ΔT max [°C]", "Maximaler Temperaturanstieg"),
        ("aufheizrate_C_min", "Aufheizrate [°C/min]",
         f"Aufheizrate (erste {AUFHEIZ_FENSTER_MIN} min)"),
        ("laderate_pct_h", "Laderate [%/h]", "Effektive Laderate"),
        ("zeit_ueber_40_min", "Zeit > 40 °C [min]",
         "Zeit oberhalb 40 °C pro Session"),
    ]
    typen = sorted(kz["typ"].unique())
    fig, axes = plt.subplots(2, 2, figsize=(11, 8))
    for ax, (spalte, ylabel, titel) in zip(axes.ravel(), metriken):
        daten, farben, labels = [], [], []
        for typ in typen:
            werte = kz.loc[kz["typ"] == typ, spalte].dropna()
            if len(werte) < 3:
                continue
            daten.append(werte)
            farben.append(farbe(typ))
            labels.append(f"{TYP_NAMEN.get(typ, f'Typ {typ}')}\n(n={len(werte)})")
        bp = ax.boxplot(daten, tick_labels=labels, patch_artist=True,
                        showfliers=False, widths=0.55,
                        medianprops=dict(color=C_INK, lw=1.5))
        ax.tick_params(axis="x", rotation=20)
        for lbl in ax.get_xticklabels():
            lbl.set_ha("right")
        for patch, f in zip(bp["boxes"], farben):
            patch.set_facecolor(f)
            patch.set_alpha(0.35)
            patch.set_edgecolor(f)
        for element in ["whiskers", "caps"]:
            for line in bp[element]:
                line.set_color(C_MUTED)
        ax.set_ylabel(ylabel)
        ax.set_title(titel, loc="left", fontsize=11)
        ax.tick_params(axis="x", labelsize=7.5)
    fig.suptitle("Kennzahlen pro Ladeart (Ausreisser ausgeblendet)",
                 x=0.02, ha="left", fontsize=12)
    fig.tight_layout(rect=(0, 0, 1, 0.96))
    fig.savefig(pfad)
    plt.close(fig)


def plot_throttling(bins: pd.DataFrame, kz: pd.DataFrame, pfad: str):
    fig, ax = plt.subplots(figsize=(9, 5.5))
    for typ in sorted(bins["typ"].unique()):
        g = bins[bins["typ"] == typ]
        ax.plot(g["temp_bin"], g["median"], color=farbe(typ), lw=2, marker="o",
                markersize=3.5, label=typ_label(typ, kz))
    ax.axhline(0, color=C_AXIS, lw=0.8)
    ax.set_xlabel("Akkutemperatur [°C]")
    ax.set_ylabel("Median-Ladestrom [A]")
    ax.set_title(f"Thermisches Throttling: Ladestrom vs. Akkutemperatur\n"
                 f"(nur Samples mit SoC < {SOC_TAPER_GRENZE} %, "
                 f"Bins mit ≥ {MIN_SAMPLES_PRO_BIN} Samples)",
                 loc="left", fontsize=11, pad=12)
    ax.legend(fontsize=9)
    fig.tight_layout()
    fig.savefig(pfad)
    plt.close(fig)


def plot_ladekurve(bins: pd.DataFrame, kz: pd.DataFrame, pfad: str):
    fig, ax = plt.subplots(figsize=(9, 5.5))
    for typ in sorted(bins["typ"].unique()):
        g = bins[bins["typ"] == typ]
        ax.plot(g["soc_bin"], g["median"], color=farbe(typ), lw=2,
                label=typ_label(typ, kz))
    ax.axhline(0, color=C_AXIS, lw=0.8)
    ax.set_xlabel("Akkuladestand [%]")
    ax.set_ylabel("Median-Ladestrom [A]")
    ax.set_title("Ladekurve: Ladestrom vs. Ladestand", loc="left",
                 fontsize=12, pad=12)
    ax.legend(fontsize=9)
    ax.set_xlim(0, 100)
    fig.tight_layout()
    fig.savefig(pfad)
    plt.close(fig)


def plot_heatmap(kz: pd.DataFrame, pfad: str):
    d = kz.copy()
    d["stunde"] = d["start"].dt.hour
    d["monat"] = d["start"].dt.to_period("M").astype(str)
    monate = sorted(d["monat"].unique())
    matrix = np.zeros((24, len(monate)))
    for (monat, stunde), n in d.groupby(["monat", "stunde"]).size().items():
        matrix[stunde, monate.index(monat)] = n
    # Sequentielle Blau-Rampe (Referenzpalette, hell -> dunkel)
    from matplotlib.colors import LinearSegmentedColormap
    cmap = LinearSegmentedColormap.from_list(
        "blau", [C_SURFACE, "#cde2fb", "#86b6ef", "#3987e5", "#1c5cab", "#0d366b"])
    fig, ax = plt.subplots(figsize=(9, 6))
    im = ax.imshow(matrix, aspect="auto", origin="lower", cmap=cmap)
    ax.set_xticks(range(len(monate)), monate, rotation=45, ha="right", fontsize=8)
    ax.set_yticks(range(0, 24, 2))
    ax.set_xlabel("Monat")
    ax.set_ylabel("Startstunde der Session")
    ax.set_title("Wann wurde geladen? Sessions pro Monat und Tagesstunde",
                 loc="left", fontsize=12, pad=12)
    ax.grid(False)
    cb = fig.colorbar(im, ax=ax, shrink=0.8)
    cb.set_label("Anzahl Sessions", color=C_INK2)
    cb.outline.set_visible(False)
    fig.tight_layout()
    fig.savefig(pfad)
    plt.close(fig)


def plot_zeitreihe(kz: pd.DataFrame, pfad: str):
    fig, ax = plt.subplots(figsize=(11, 5.5))
    for typ in sorted(kz["typ"].unique()):
        g = kz[kz["typ"] == typ]
        ax.scatter(g["start"], g["delta_t_max"], s=14, color=farbe(typ),
                   alpha=0.65, edgecolors="none", label=typ_label(typ, kz))
    ax.set_xlabel("Datum")
    ax.set_ylabel("ΔT max pro Session [°C]")
    ax.set_title("Temperaturanstieg aller Sessions im Zeitverlauf",
                 loc="left", fontsize=12, pad=12)
    ax.legend(fontsize=9, markerscale=1.6)
    ax.xaxis.set_major_formatter(mdates.DateFormatter("%m/%Y"))
    fig.tight_layout()
    fig.savefig(pfad)
    plt.close(fig)


# ----------------------------------------------------------------------------
# 5) Bericht (Markdown)
# ----------------------------------------------------------------------------

def md_tabelle(df: pd.DataFrame) -> str:
    kopf = "| " + " | ".join(df.columns) + " |"
    trenn = "|" + "|".join(["---"] * len(df.columns)) + "|"
    zeilen = ["| " + " | ".join(str(v) for v in zeile) + " |"
              for zeile in df.itertuples(index=False)]
    return "\n".join([kopf, trenn] + zeilen)


def aggregiere(kz: pd.DataFrame) -> pd.DataFrame:
    agg = (
        kz.groupby("typ")
        .agg(
            sessions=("session", "count"),
            dauer_median_min=("dauer_min", "median"),
            strom_median_A=("strom_mittel_A", "median"),
            leistung_median_W=("leistung_mittel_W", "median"),
            laderate_median_pct_h=("laderate_pct_h", "median"),
            temp_start_median=("temp_start", "median"),
            temp_max_median=("temp_max", "median"),
            delta_t_max_median=("delta_t_max", "median"),
            aufheizrate_median=("aufheizrate_C_min", "median"),
            gleichgewicht_median=("gleichgewicht_temp", "median"),
            zeit_ueber_40_median_min=("zeit_ueber_40_min", "median"),
        )
        .round(2)
        .reset_index()
    )
    agg.insert(1, "ladeart", agg["typ"].map(lambda t: TYP_NAMEN.get(t, f"Typ {t}")))
    return agg


def schreibe_bericht(pfad: str, df_roh_n: int, df: pd.DataFrame,
                     kz: pd.DataFrame, verworfen: int, agg: pd.DataFrame):
    agg_pfad = os.path.join(pfad, "kennzahlen_pro_ladeart.csv")
    agg.to_csv(agg_pfad, sep=";", index=False, decimal=",")

    anteil_ueber40 = (
        kz.assign(ueber40=kz["zeit_ueber_40_min"] > 0)
        .groupby("typ")["ueber40"].mean().mul(100).round(1)
    )

    zeilen_uebersicht = []
    for typ in sorted(df["typ"].unique()):
        d_typ = df[df["typ"] == typ]
        k_typ = kz[kz["typ"] == typ]
        zeilen_uebersicht.append({
            "Typ": typ,
            "Ladeart": TYP_NAMEN.get(typ, f"Typ {typ}"),
            "Sessions (gueltig)": len(k_typ),
            "Samples": len(d_typ),
            "Zeitraum": f"{d_typ['zeit'].min().date()} bis {d_typ['zeit'].max().date()}",
            "Anteil Sessions > 40 °C": f"{anteil_ueber40.get(typ, 0)} %",
        })

    text = f"""# Auswertung der Akku-Ladelogging-Daten

Erzeugt am {datetime.now().strftime('%d.%m.%Y um %H:%M')} Uhr mit `auswertung.py`.

## 1. Datengrundlage

Eingelesen wurden alle `ChargingLog_<Typ>_<MM>_<JJJJ>.csv` im Projektordner.
Jede Datei enthaelt Messzeilen im Format
`Datum;Uhrzeit;Akkutemperatur [°C];Akkustrom [A];Ladestand [%]`
(Temperatur mit Dezimalkomma, Strom mit Dezimalpunkt — beim Einlesen wird
beides vereinheitlicht). Ladesessions sind durch eine Markerzeile
`----------------Neue_Ladesession----------------` getrennt.

* Messpunkte gesamt (roh): **{df_roh_n}**
* Messpunkte nach Bereinigung: **{len(df)}**
* Gueltige Sessions (>= {MIN_DAUER_MIN} min, >= {MIN_SAMPLES} Samples): **{len(kz)}**
* Verworfene Kurz-Sessions: **{verworfen}**

{md_tabelle(pd.DataFrame(zeilen_uebersicht))}

Der Akkustrom ist positiv beim Laden. Eine Ladespannung wird nicht geloggt;
die Leistung wird daher nur grob geschaetzt als P = I x {AKKU_SPANNUNG_V} V
(typische mittlere Zellspannung eines Li-Ion-Akkus). Diese Schaetzung ignoriert,
dass die Zellspannung mit dem Ladestand von ca. 3,6 V auf ca. 4,4 V steigt —
fuer Vergleiche zwischen Ladearten ist das unkritisch, als Absolutwert mit
Vorsicht zu geniessen.

## 2. Datenbereinigung — was und warum

1. **Fuehrende Samples mit Strom <= 0 werden entfernt.** Der jeweils erste
   Messpunkt einer Session zeigt fast immer einen negativen Strom (z. B.
   -1,4 A): Das ist noch der Entladestrom des laufenden Betriebs, bevor die
   Ladeelektronik angesprungen ist. Er gehoert nicht zur Ladesession und
   wuerde Mittelwerte und den Temperatur-Startpunkt verfaelschen.
   Negative Stroeme *mitten* in einer Session bleiben dagegen erhalten —
   sie sind echtes Verhalten (das Handy zieht kurzzeitig mehr, als der Lader
   liefert, oder das Laden pausiert thermisch bedingt).
2. **Sessions werden an Messluecken > {GAP_SPLIT_MIN} min geteilt.** Das
   Logging-Intervall betraegt ca. 30 s. Eine deutlich groessere Luecke
   bedeutet, dass der Logger pausiert hat (Handy abgenommen, App beendet).
   Die Teile davor/danach sind physikalisch getrennte Vorgaenge und werden
   als eigene Sessions behandelt.
3. **Kurz-Sessions (< {MIN_DAUER_MIN} min oder < {MIN_SAMPLES} Samples) werden
   verworfen.** Kurzes Auflegen/Verrutschen erzeugt viele Mini-Sessions ohne
   thermische Aussagekraft, die Verteilungen und Mediane verrauschen wuerden.
4. **Plausibilitaetsfilter:** Zeilen mit unphysikalischen Werten
   (Temperatur ausserhalb -20...80 °C, Strom ausserhalb +-10 A, Ladestand
   ausserhalb 0...100 %) oder nicht parsebarem Zeitstempel werden verworfen.

## 3. Kennzahlen pro Session — Definitionen

Alle Kennzahlen stehen einzeln in `session_kennzahlen.csv`, die Aggregation
(Median pro Ladeart) in `kennzahlen_pro_ladeart.csv`.

| Kennzahl | Definition |
|---|---|
| `dauer_min` | Zeit vom ersten bis zum letzten gueltigen Sample |
| `delta_soc`, `laderate_pct_h` | geladene Prozentpunkte; auf 1 h hochgerechnete Rate |
| `strom_mittel_A` | zeitgewichteter Mittelwert des Akkustroms (Samples werden mit ihrem Zeitintervall gewichtet, damit ungleichmaessige Logging-Abstaende nicht verzerren) |
| `leistung_mittel_W` | `strom_mittel_A` x {AKKU_SPANNUNG_V} V (Schaetzung, s. o.) |
| `temp_start`, `temp_max`, `delta_t_max` | Starttemperatur; Maximum; Anstieg ueber Start. **`delta_t_max` statt `temp_max` vergleichen!** Die Starttemperatur wirkt als Proxy fuer die Umgebungstemperatur — im Sommer ist `temp_max` automatisch hoeher, ohne dass der Lader etwas dafuer kann. |
| `aufheizrate_C_min` | Steigung eines linearen Fits der Temperatur ueber die ersten {AUFHEIZ_FENSTER_MIN} min (nur Sessions >= {AUFHEIZ_FENSTER_MIN} min). Ein Fit ist robuster als (T_ende - T_start)/t, weil die Temperatur in 0,1-°C-Stufen quantisiert ist und einzelne Spruenge sonst stark durchschlagen. |
| `gleichgewicht_temp` | Median der Temperatur im letzten Drittel der Session (nur Sessions >= {PLATEAU_MIN_DAUER} min). Idee: Nach der Aufheizphase pendelt sich ein Gleichgewicht aus Waermeeintrag und -abfuhr ein; der Median des letzten Drittels schaetzt dieses Plateau robust. |
| `delta_t_gleichgewicht` | Plateau minus Starttemperatur — die fairste Einzelzahl fuer den Vergleich der Kuehlleistung. |
| `zeit_ueber_40_min` | aufsummierte Zeit mit Akkutemperatur > {TEMP_SCHWELLE} °C. Erhoehte Temperatur beschleunigt die Kalenderalterung von Li-Ion-Zellen deutlich; diese Zahl macht die thermische Belastung pro Session greifbar. |

## 4. Die "durchschnittliche Ladesession" (Median-Kurven)

Fuer die Kurven in Grafik 01–03 werden alle gueltigen Sessions auf ein
gemeinsames Raster gebracht:

1. Jedes Sample bekommt seine Relativzeit *Minuten seit Sessionstart* und
   wird einem 1-Minuten-Bin zugeordnet.
2. **Zuerst** wird pro Session und Minute gemittelt (damit jede Session
   gleich viel Gewicht hat, egal wie dicht sie geloggt hat), **dann** wird
   ueber die Sessions einer Ladeart Median und Quartilband (25–75 %)
   gebildet.
3. Temperatur und Ladestand gehen als Differenz zum Sessionstart ein
   (ΔT, ΔSoC) — sonst vergleicht man Umgebungstemperaturen und
   Start-Ladestaende statt des Ladeverhaltens.
4. Der **Median** (statt Mittelwert) wird verwendet, damit einzelne
   Ausreisser-Sessions die Kurve nicht verziehen; das Quartilband zeigt, wie
   reproduzierbar das Verhalten ist.
5. **Survivorship-Kuerzung:** Eine Minute wird nur gezeigt, solange noch
   >= {MIN_SESSIONS_PRO_BIN} Sessions beitragen. Hintergrund: Nach z. B.
   60 min sind nur noch die langen Sessions "uebrig" — der Median wuerde
   dort nur noch eine kleine, nicht repraesentative Teilmenge beschreiben
   (Survivorship-Bias). Deshalb enden die Kurven unterschiedlich frueh.

## 5. Grafiken

| Datei | Inhalt |
|---|---|
| `01_mittlere_session_deltaT.png` | Median-Temperaturanstieg ueber der Sessionzeit, alle Ladearten in einem Bild — der Kernvergleich. |
| `02_mittlere_session_deltaT_einzeln.png` | Dasselbe als Einzelpanels mit Quartilband — zeigt die Streuung, die im Vergleichsbild fehlen muss. |
| `03_mittlere_session_strom.png` | Median-Ladestrom ueber der Sessionzeit. |
| `04_mittlere_session_soc.png` | Median-Ladefortschritt (ΔSoC) ueber der Sessionzeit. |
| `05_kennzahlen_boxplots.png` | Verteilungen von ΔT max, Aufheizrate, Laderate und Zeit > 40 °C pro Ladeart. |
| `06_throttling_strom_vs_temp.png` | Median-Strom pro 1-°C-Temperatur-Bin. Faellt der Strom oberhalb einer Schwelle ab, drosselt das Handy thermisch. Samples mit SoC >= {SOC_TAPER_GRENZE} % sind ausgeschlossen, weil dort der Strom wegen des normalen Lade-Taperings faellt und das faelschlich wie Throttling aussaehe. |
| `07_ladekurve_strom_vs_soc.png` | Median-Strom pro 2-%-Ladestand-Bin — zeigt, ab welchem Ladestand das Tapering einsetzt. |
| `08_nutzung_heatmap.png` | Anzahl Sessions nach Monat und Startstunde. |
| `09_zeitreihe_deltaT.png` | ΔT max jeder Session im Kalenderverlauf, gefaerbt nach Ladeart — macht Saisoneffekte und Geraetewechsel sichtbar. |
| `dashboard.html` | Interaktive Version der wichtigsten Grafiken (im Browser oeffnen, laeuft komplett offline): Ladearten per Klick ein-/ausblenden, Tooltips mit exakten Werten, Quartilband zuschaltbar, Kennzahlen- und Session-Tabelle. |

In allen Grafiken hat jede Ladeart eine feste Farbe (validierte, auch fuer
Farbfehlsichtigkeit geeignete Palette); Bins/Kurvenpunkte mit zu wenig Daten
werden unterdrueckt statt verrauscht gezeigt.

## 6. Ergebnis: Kennzahlen pro Ladeart (Mediane)

{md_tabelle(agg)}

## 7. Grenzen der Auswertung — beim Interpretieren beachten

* **Saison-Confounder:** Die Ladearten wurden in unterschiedlichen
  Jahreszeiten benutzt (z. B. NiCooler v2 nur April–Juli). Absolute
  Temperaturen sind daher nicht fair vergleichbar; ΔT-Groessen reduzieren
  das Problem, beseitigen es aber nicht vollstaendig (auch die Waermeabfuhr
  haengt von der Umgebungstemperatur ab). Fuer harte Vergleiche am besten
  Zeitraeume mit Ueberlappung heranziehen (z. B. NiCooler v1 vs. v2 im
  April/Mai).
* **Keine Spannungsmessung:** "Leistung" ist nur eine Schaetzung ueber eine
  feste Zellspannung.
* **Sensorlage unbekannt:** Die geloggte Akkutemperatur ist die des
  handyinternen Sensors — sie zeigt nicht zwingend die heisseste Stelle der
  Zelle und reagiert traege.
* **SoC-Quantisierung:** Der Ladestand liegt nur ganzzahlig vor; Laderaten
  kurzer Sessions sind entsprechend grob.
* **Kleine Stichproben:** Typ 6 (ICE) hat nur eine Handvoll kurzer
  Sessions — die Werte sind Anekdote, keine Statistik. Auch Typ 1 ist mit
  ~20 Sessions duenn besetzt.
* **Ungleiche Nutzungsprofile:** Start-Ladestand, Sessiondauer und
  Hintergrundlast des Handys unterscheiden sich zwischen den Ladearten;
  die Boxplots zeigen deshalb Verteilungen statt einzelner Zahlen.

## 8. Reproduzieren

Neue Monats-CSVs einfach in den Projektordner legen (gleiches Namensschema
`ChargingLog_<Typ>_<MM>_<JJJJ>.csv`) und erneut `python auswertung.py`
ausfuehren — es entsteht ein neuer Ordner `Testergebnisse/Auswertung_...`,
bestehende Auswertungen bleiben unveraendert. Neue Ladeart-Nummern werden
automatisch mit erkannt; ihre Klarnamen koennen oben in `auswertung.py`
im Dictionary `TYP_NAMEN` ergaenzt werden.
"""
    with open(os.path.join(pfad, "BERICHT.md"), "w", encoding="utf-8") as fh:
        fh.write(text)


# ----------------------------------------------------------------------------
# 6) Interaktives Dashboard (eigenstaendige HTML-Datei)
# ----------------------------------------------------------------------------

def _r(x, dez=2):
    """Rundet und macht NaN JSON-tauglich (None)."""
    if x is None or (isinstance(x, float) and np.isnan(x)):
        return None
    return round(float(x), dez)


def schreibe_dashboard(pfad: str, ms: pd.DataFrame, kz: pd.DataFrame,
                       thr: pd.DataFrame, lade: pd.DataFrame,
                       agg: pd.DataFrame):
    """Injiziert die aufbereiteten Daten in dashboard_template.html und legt
    dashboard.html im Ergebnisordner ab. Die Datei ist eigenstaendig (keine
    externen Bibliotheken) und funktioniert offline im Browser."""
    template_pfad = os.path.join(BASIS_DIR, "dashboard_template.html")
    if not os.path.exists(template_pfad):
        print("  Hinweis: dashboard_template.html fehlt — Dashboard uebersprungen.")
        return
    with open(template_pfad, encoding="utf-8") as fh:
        template = fh.read()

    typen = [{
        "typ": int(t),
        "name": TYP_NAMEN.get(t, f"Typ {t}"),
        "n": int((kz["typ"] == t).sum()),
        "farbe_hell": farbe(t),
        "farbe_dunkel": farbe_dunkel(t),
    } for t in sorted(kz["typ"].unique())]

    kurven = []
    for t in sorted(ms["typ"].unique()):
        g = ms[(ms["typ"] == t) & (ms["delta_t_n"] >= MIN_SESSIONS_PRO_BIN)]
        if g.empty:
            continue
        kurven.append({
            "typ": int(t), "name": TYP_NAMEN.get(t, f"Typ {t}"),
            "min": g["minute"].astype(int).tolist(),
            "dt": [_r(v) for v in g["delta_t_med"]],
            "dt_q25": [_r(v) for v in g["delta_t_q25"]],
            "dt_q75": [_r(v) for v in g["delta_t_q75"]],
            "strom": [_r(v, 3) for v in g["strom_med"]],
            "soc": [_r(v, 1) for v in g["delta_soc_med"]],
        })

    throttling = [{
        "typ": int(t), "name": TYP_NAMEN.get(t, f"Typ {t}"),
        "temp": g["temp_bin"].tolist(),
        "strom": [_r(v, 3) for v in g["median"]],
    } for t, g in thr.groupby("typ")]

    ladekurve = [{
        "typ": int(t), "name": TYP_NAMEN.get(t, f"Typ {t}"),
        "soc": g["soc_bin"].astype(int).tolist(),
        "strom": [_r(v, 3) for v in g["median"]],
    } for t, g in lade.groupby("typ")]

    sessions = [{
        "typ": int(z.typ),
        "start_ms": int(z.start.timestamp() * 1000),
        "dauer_min": _r(z.dauer_min, 1),
        "soc_start": int(z.soc_start), "soc_ende": int(z.soc_ende),
        "dt_max": _r(z.delta_t_max, 1),
        "strom": _r(z.strom_mittel_A, 3),
        "laderate": _r(z.laderate_pct_h, 1),
        "min_ueber40": _r(z.zeit_ueber_40_min, 1),
    } for z in kz.sort_values("start").itertuples()]

    agg_js = [{
        "typ": int(z.typ), "sessions": int(z.sessions),
        "dauer": _r(z.dauer_median_min), "strom": _r(z.strom_median_A),
        "leistung": _r(z.leistung_median_W),
        "laderate": _r(z.laderate_median_pct_h),
        "t_start": _r(z.temp_start_median), "t_max": _r(z.temp_max_median),
        "dt_max": _r(z.delta_t_max_median),
        "aufheiz": _r(z.aufheizrate_median),
        "plateau": _r(z.gleichgewicht_median),
        "ueber40": _r(z.zeit_ueber_40_median_min),
    } for z in agg.itertuples()]

    daten = {
        "typen": typen, "kurven": kurven, "throttling": throttling,
        "ladekurve": ladekurve, "sessions": sessions, "agg": agg_js,
    }
    html = (template
            .replace("__DATEN_JSON__", json.dumps(daten, ensure_ascii=False, separators=(",", ":")))
            .replace("__ERZEUGT__", datetime.now().strftime("%d.%m.%Y um %H:%M"))
            .replace("__MIN_N__", str(MIN_SESSIONS_PRO_BIN))
            .replace("__SOC_GRENZE__", str(SOC_TAPER_GRENZE)))
    with open(os.path.join(pfad, "dashboard.html"), "w", encoding="utf-8") as fh:
        fh.write(html)


# ----------------------------------------------------------------------------
# Hauptprogramm
# ----------------------------------------------------------------------------

def main():
    print("Lese Rohdaten ...")
    df_roh = lade_rohdaten()
    n_roh = len(df_roh)
    print(f"  {n_roh} Messpunkte eingelesen.")

    print("Bereinige Sessions ...")
    df = bereinige_sessions(df_roh)

    print("Berechne Kennzahlen ...")
    kz = session_kennzahlen(df)
    n_sessions_gesamt = df["session"].nunique()
    verworfen = n_sessions_gesamt - len(kz)
    print(f"  {len(kz)} gueltige Sessions ({verworfen} Kurz-Sessions verworfen).")

    gueltige = set(kz["session"])
    print("Resample auf gemeinsames Zeitraster ...")
    ms = mittlere_session(df, gueltige)

    # Ergebnisordner anlegen
    stempel = datetime.now().strftime("%d_%m_%Y-%H_%M")
    out = os.path.join(ERGEBNIS_BASIS, f"Auswertung_{stempel}")
    os.makedirs(out, exist_ok=True)
    print(f"Ergebnisordner: {out}")

    style_einrichten()

    print("Erzeuge Grafiken ...")
    plot_medianekurven(ms, kz, "delta_t", "ΔT seit Sessionstart [°C]",
                       "Mittlere Ladesession: Temperaturanstieg (Median)",
                       os.path.join(out, "01_mittlere_session_deltaT.png"))
    plot_smallmultiples_deltaT(ms, kz, df, gueltige,
                       os.path.join(out, "02_mittlere_session_deltaT_einzeln.png"))
    plot_medianekurven(ms, kz, "strom", "Ladestrom [A]",
                       "Mittlere Ladesession: Ladestrom (Median)",
                       os.path.join(out, "03_mittlere_session_strom.png"))
    plot_medianekurven(ms, kz, "delta_soc", "ΔSoC seit Sessionstart [%-Punkte]",
                       "Mittlere Ladesession: Ladefortschritt (Median)",
                       os.path.join(out, "04_mittlere_session_soc.png"))
    plot_boxplots(kz, os.path.join(out, "05_kennzahlen_boxplots.png"))
    thr = throttling_bins(df, gueltige)
    lade = ladekurve_bins(df, gueltige)
    plot_throttling(thr, kz, os.path.join(out, "06_throttling_strom_vs_temp.png"))
    plot_ladekurve(lade, kz, os.path.join(out, "07_ladekurve_strom_vs_soc.png"))
    plot_heatmap(kz, os.path.join(out, "08_nutzung_heatmap.png"))
    plot_zeitreihe(kz, os.path.join(out, "09_zeitreihe_deltaT.png"))

    print("Schreibe Kennzahlen-CSVs, Bericht und Dashboard ...")
    kz_out = kz.copy()
    kz_out.insert(2, "ladeart", kz_out["typ"].map(lambda t: TYP_NAMEN.get(t, f"Typ {t}")))
    kz_out = kz_out.round(3)
    kz_out.to_csv(os.path.join(out, "session_kennzahlen.csv"),
                  sep=";", index=False, decimal=",")
    agg = aggregiere(kz)
    schreibe_bericht(out, n_roh, df, kz, verworfen, agg)
    schreibe_dashboard(out, ms, kz, thr, lade, agg)

    print("Fertig.")


if __name__ == "__main__":
    main()
