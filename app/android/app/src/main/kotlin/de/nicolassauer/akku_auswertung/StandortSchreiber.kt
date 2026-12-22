package de.nico.akku_auswertung

import java.util.Calendar
import java.util.Locale

/**
 * Schreibt den Ladeort in `Standorte_<MM>_<JJJJ>.csv`.
 *
 * Eigenes Praefix wie bei den Leerlaufdaten (siehe [RuheSchreiber]): Die
 * Auswertung sucht nach `ChargingLog_` und uebergeht diese Dateien damit
 * stillschweigend, ohne dass Pipeline oder Golden-Test etwas davon merken.
 *
 * Format: `TT.MM.JJJJ;H:MM:SS;Breite;Laenge;Genauigkeit_m;Ladeart`. Breite,
 * Laenge und Genauigkeit mit Dezimalpunkt — anders als die Temperatur ist das
 * hier ein komplett neues, app-eigenes Feld ohne historisches Altformat, das
 * sich an Strom und Spannung orientiert statt am frueheren Logger.
 *
 * Nimmt bewusst nur Zahlen entgegen, kein `android.location.Location`: So
 * bleibt die Formatierung eine reine Funktion, die sich ohne Android-Bezug im
 * Unittest pruefen laesst — echte `Location`-Objekte liefern im lokalen
 * JUnit-Test ohnehin nur Stubwerte.
 */
object StandortSchreiber {

    /** Eine Datenzeile aus einem Standortfix. */
    fun zeile(
        breite: Double,
        laenge: Double,
        genauigkeitM: Float,
        ladeart: Int,
        zeitMs: Long,
    ): String {
        val k = Calendar.getInstance().apply { timeInMillis = zeitMs }
        val datum = String.format(
            Locale.ROOT,
            "%02d.%02d.%04d",
            k.get(Calendar.DAY_OF_MONTH),
            k.get(Calendar.MONTH) + 1,
            k.get(Calendar.YEAR),
        )
        // Wie in CsvSchreiber: die Stunde ohne fuehrende Null.
        val uhrzeit = String.format(
            Locale.ROOT,
            "%d:%02d:%02d",
            k.get(Calendar.HOUR_OF_DAY),
            k.get(Calendar.MINUTE),
            k.get(Calendar.SECOND),
        )
        // Sechs Nachkommastellen entsprechen rund 11 cm Aufloesung — mehr als
        // genug fuer eine Cluster-Bildung auf Gebaeude-Ebene, und der uebliche
        // Standard fuer die Textdarstellung von GPS-Koordinaten.
        val breiteText = String.format(Locale.ROOT, "%.6f", breite)
        val laengeText = String.format(Locale.ROOT, "%.6f", laenge)
        val genauigkeit = String.format(Locale.ROOT, "%.0f", genauigkeitM)

        return "$datum;$uhrzeit;$breiteText;$laengeText;$genauigkeit;$ladeart"
    }

    /** `Standorte_<MM>_<JJJJ>.csv` */
    fun dateiname(zeitMs: Long): String {
        val k = Calendar.getInstance().apply { timeInMillis = zeitMs }
        return String.format(
            Locale.ROOT,
            "Standorte_%02d_%04d.csv",
            k.get(Calendar.MONTH) + 1,
            k.get(Calendar.YEAR),
        )
    }
}
