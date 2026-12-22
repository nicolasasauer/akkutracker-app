"""Prueft eine Release-Datei gegen die Laengengrenzen der Play Console.

Die Console meldet nur "zu lang", ohne die erlaubte Laenge zu nennen — das
kostete beim Release 1.0.0+3 mehrere Anlaeufe, bei denen zeilenweise geloescht
werden musste. Dieses Skript nimmt die Grenzen vorweg.

Aufruf:  python werkzeuge/release_pruefen.py store/releases/1.0.0+3.md
         python werkzeuge/release_pruefen.py          (prueft alle)
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

WURZEL = Path(__file__).resolve().parent.parent
RELEASES = WURZEL / "store" / "releases"

# Von Google dokumentierte Obergrenzen.
GRENZE_NAME = 50
GRENZE_HINWEISE = 500

# Ab hier wird gewarnt, damit eine spaetere Ergaenzung nicht sofort anstoesst.
PUFFER_HINWEISE = 480


def bloecke(text: str) -> dict[str, str]:
    """Liest die Codebloecke unter den Ueberschriften 'Release-Name' und
    'Versionshinweise' heraus."""
    gefunden: dict[str, str] = {}
    muster = re.compile(
        r"^##\s*(Release-Name|Versionshinweise).*?\n+```\n(.*?)\n```",
        re.MULTILINE | re.DOTALL,
    )
    for treffer in muster.finditer(text):
        gefunden[treffer.group(1)] = treffer.group(2)
    return gefunden


def pruefe(pfad: Path) -> bool:
    inhalt = pfad.read_text(encoding="utf-8")
    teile = bloecke(inhalt)
    ok = True

    print(f"\n{pfad.name}")
    for feld, grenze, puffer in (
        ("Release-Name", GRENZE_NAME, GRENZE_NAME),
        ("Versionshinweise", GRENZE_HINWEISE, PUFFER_HINWEISE),
    ):
        text = teile.get(feld)
        if text is None:
            print(f"  {feld}: Abschnitt fehlt")
            ok = False
            continue

        laenge = len(text)
        if laenge > grenze:
            zeichen = "ZU LANG"
            ok = False
        elif laenge > puffer:
            zeichen = "knapp"
        else:
            zeichen = "ok"
        print(f"  {feld}: {laenge}/{grenze} Zeichen — {zeichen}")

    return ok


def main() -> None:
    if len(sys.argv) > 1:
        dateien = [Path(a) for a in sys.argv[1:]]
    else:
        dateien = sorted(
            p for p in RELEASES.glob("*.md") if p.name != "VORLAGE.md"
        )

    if not dateien:
        print("Keine Release-Dateien gefunden.")
        return

    alleOk = all(pruefe(p) for p in dateien)
    sys.exit(0 if alleOk else 1)


if __name__ == "__main__":
    main()
