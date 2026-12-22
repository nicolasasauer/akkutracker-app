package de.nico.akku_auswertung

import java.util.Calendar
import java.util.Locale

/**
 * Schreibt Messpunkte im Format der bestehenden ChargingLog-Dateien.
 *
 * Die Formatierung bildet bewusst die Eigenheiten des bisher genutzten Loggers
 * nach — die Auswertung am PC und die App lesen dieses Format seit Monaten, und
 * die vorhandenen Dateien sollen sich nicht von den neuen unterscheiden:
 *
 *  * Datum `TT.MM.JJJJ`, Uhrzeit mit **Stunde ohne fuehrende Null** (`1:43:37`)
 *  * Temperatur mit **Dezimalkomma**, eine Nachkommastelle
 *  * Strom mit **Dezimalpunkt**, bis zu drei Nachkommastellen **ohne
 *    angehaengte Nullen** (`0.8`, nicht `0.800`)
 *  * Ladestand ganzzahlig
 *  * Spannung als sechste Spalte — die ist neu, deshalb dort feste drei
 *    Nachkommastellen
 *  * Bildschirmzustand als siebte Spalte, `1` oder `0`
 *
 * Beide Parser akzeptieren fuenf, sechs und sieben Spalten. Fehlt eine der
 * beiden neuen Groessen, entfaellt die Spalte ersatzlos — ein Platzhalter
 * waere schlimmer, weil "unbekannt" und "war aus" sich nicht vermischen
 * duerfen.
 */
object CsvSchreiber {

    const val MARKER = "----------------Neue_Ladesession----------------"

    /** Eine Datenzeile aus einem Messwert. */
    fun zeile(werte: Akkuwerte, zeitMs: Long): String {
        val k = Calendar.getInstance().apply { timeInMillis = zeitMs }
        val datum = String.format(
            Locale.ROOT,
            "%02d.%02d.%04d",
            k.get(Calendar.DAY_OF_MONTH),
            k.get(Calendar.MONTH) + 1,
            k.get(Calendar.YEAR),
        )
        // Die Stunde bewusst ohne fuehrende Null — so schreibt es der bisherige
        // Logger, und die Parser erwarten es entsprechend.
        val uhrzeit = String.format(
            Locale.ROOT,
            "%d:%02d:%02d",
            k.get(Calendar.HOUR_OF_DAY),
            k.get(Calendar.MINUTE),
            k.get(Calendar.SECOND),
        )

        val temperatur = String.format(Locale.ROOT, "%.1f", werte.temperaturC)
            .replace('.', ',')
        val strom = ohneNullen(werte.stromA ?: 0.0)
        val ladestand = werte.ladestandProzent ?: 0

        val spannung = werte.spannungV
            ?.let { ";" + String.format(Locale.ROOT, "%.3f", it) }
            ?: ""

        // Die siebte Spalte setzt die sechste voraus — ohne Spannung liesse
        // sich sonst nicht erkennen, welche Groesse in der sechsten steht.
        val bildschirm = when {
            werte.spannungV == null -> ""
            werte.bildschirmAn == null -> ""
            werte.bildschirmAn -> ";1"
            else -> ";0"
        }

        return "$datum;$uhrzeit;$temperatur;$strom;$ladestand$spannung$bildschirm"
    }

    /**
     * Formatiert mit bis zu drei Nachkommastellen und schneidet angehaengte
     * Nullen ab: 0,8 wird zu `0.8`, nicht zu `0.800`.
     */
    fun ohneNullen(wert: Double): String {
        var text = String.format(Locale.ROOT, "%.3f", wert)
        if (text.contains('.')) {
            text = text.trimEnd('0').trimEnd('.')
        }
        return if (text == "-0") "0" else text
    }

    /** `ChargingLog_<Typ>_<MM>_<JJJJ>.csv` */
    fun dateiname(typ: Int, zeitMs: Long): String {
        val k = Calendar.getInstance().apply { timeInMillis = zeitMs }
        return String.format(
            Locale.ROOT,
            "ChargingLog_%d_%02d_%04d.csv",
            typ,
            k.get(Calendar.MONTH) + 1,
            k.get(Calendar.YEAR),
        )
    }

    /**
     * `Ruhe_<MM>_<JJJJ>.csv` — die Aufzeichnung ausserhalb von Ladevorgaengen.
     *
     * Bewusst ein anderer Praefix: Die Auswertung sucht nach `ChargingLog_`
     * und uebergeht diese Dateien damit stillschweigend. So kommen die
     * Leerlaufdaten dazu, ohne dass Pipeline oder Golden-Test etwas davon
     * merken. Keine Ladeart im Namen — es wird ja gerade nicht geladen.
     */
    fun ruheDateiname(zeitMs: Long): String {
        val k = Calendar.getInstance().apply { timeInMillis = zeitMs }
        return String.format(
            Locale.ROOT,
            "Ruhe_%02d_%04d.csv",
            k.get(Calendar.MONTH) + 1,
            k.get(Calendar.YEAR),
        )
    }

    /**
     * Ordnet die Zeilen einer Session ihren Zieldateien zu.
     *
     * Laeuft die Session ueber einen Monatswechsel, wandern die Zeilen in zwei
     * Dateien. Zurueck kommen (Dateiname, Zeilen)-Paare in der Reihenfolge der
     * Session — die Reihenfolge entscheidet, welche Datei die Markerzeile
     * bekommt.
     */
    fun gruppiereNachMonat(
        typ: Int,
        zeilen: List<String>,
    ): List<Pair<String, List<String>>> =
        gruppiereNachMonat(zeilen) { monat, jahr -> "ChargingLog_${typ}_${monat}_$jahr.csv" }

    /**
     * Dasselbe fuer beliebige Namensmuster — die Leerlaufdateien heissen
     * anders, teilen sich aber die Monatslogik.
     */
    fun gruppiereNachMonat(
        zeilen: List<String>,
        name: (monat: String, jahr: String) -> String,
    ): List<Pair<String, List<String>>> {
        val gruppen = LinkedHashMap<String, MutableList<String>>()
        for (zeile in zeilen) {
            // Datum steht am Zeilenanfang: TT.MM.JJJJ
            val teile = zeile.substringBefore(';').split('.')
            if (teile.size != 3) continue
            gruppen.getOrPut(name(teile[1], teile[2])) { mutableListOf() }.add(zeile)
        }
        return gruppen.map { it.key to it.value.toList() }
    }
}
