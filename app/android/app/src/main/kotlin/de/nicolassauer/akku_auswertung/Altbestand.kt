package de.nico.akku_auswertung

import android.content.Context
import org.json.JSONObject
import java.io.File
import java.util.Calendar

/**
 * Uebernimmt, was die CSV-Version der App im app-eigenen Bereich
 * hinterlassen konnte, einmalig in die [Datenbank]:
 *
 *  * `session_journal.txt` — eine Ladung, die beim Abraeumen des Dienstes
 *    noch nicht in den Ordner geschrieben war,
 *  * `ruhe_puffer.txt` — Leerlaufpunkte, die noch nicht gespuelt waren,
 *  * die Ladegeraet-Namen, die als JSON in den Einstellungen standen.
 *
 * Was schon im Ordner liegt, holt der CSV-Import in der Oberflaeche.
 */
object Altbestand {

    private const val SCHLUESSEL_NAMEN = "namen"

    fun uebernehmen(context: Context) {
        val db = Datenbank.von(context)
        val einstellungen = Einstellungen(context)
        namenUebernehmen(context, db)

        val journal = File(context.filesDir, "session_journal.txt")
        val punkte = lesen(journal)
        if (punkte.isNotEmpty()) {
            val typ = einstellungen.ladeart.takeIf { it > 0 } ?: 1
            val id = db.ladungBeginnen(typ, punkte.first().zeitMs, "unbekannt")
            punkte.forEach { db.punkt(id, it.zeitMs, it.temp, it.strom, it.soc, it.spannung, it.bildschirm) }
            db.ladungBeenden(id, punkte.last().zeitMs)
            Ereignisse.merken("Altes Journal übernommen · ${punkte.size} Punkte")
        }
        if (journal.exists()) journal.delete()

        val puffer = File(context.filesDir, "ruhe_puffer.txt")
        val ruhe = lesen(puffer)
        ruhe.forEach { db.punkt(null, it.zeitMs, it.temp, it.strom, it.soc, it.spannung, it.bildschirm) }
        if (ruhe.isNotEmpty()) Ereignisse.merken("Alter Leerlaufpuffer übernommen · ${ruhe.size} Punkte")
        if (puffer.exists()) puffer.delete()
    }

    private fun namenUebernehmen(context: Context, db: Datenbank) {
        val prefs = context.getSharedPreferences(Einstellungen.DATEI, Context.MODE_PRIVATE)
        val json = prefs.getString(SCHLUESSEL_NAMEN, null) ?: return
        if (db.ladegeraete().isEmpty()) {
            runCatching {
                val o = JSONObject(json)
                for (k in o.keys()) {
                    val typ = k.toIntOrNull() ?: continue
                    val name = o.optString(k)
                    if (typ > 0 && name.isNotBlank()) db.ladegeraetSetzen(typ, name)
                }
            }
            Ladearten.vergessen()
        }
        prefs.edit().remove(SCHLUESSEL_NAMEN).apply()
    }

    private fun lesen(datei: File): List<Zeile> {
        if (!datei.exists()) return emptyList()
        return runCatching { datei.readLines() }.getOrDefault(emptyList())
            .mapNotNull { zeile(it) }
            .sortedBy { it.zeitMs }
    }

    data class Zeile(
        val zeitMs: Long,
        val temp: Double,
        val strom: Double,
        val soc: Double,
        val spannung: Double?,
        val bildschirm: Boolean?,
    )

    /**
     * Liest eine Zeile im Format von [CsvSchreiber.zeile] zurueck:
     * `TT.MM.JJJJ;H:MM:SS;34,1;-1.425;14[;4.009[;1]]`.
     */
    fun zeile(text: String): Zeile? {
        val teile = text.trim().split(';')
        if (teile.size < 5) return null
        val datum = teile[0].split('.').mapNotNull { it.toIntOrNull() }
        val uhr = teile[1].split(':').mapNotNull { it.toIntOrNull() }
        if (datum.size != 3 || uhr.size != 3) return null
        val k = Calendar.getInstance().apply {
            clear()
            set(datum[2], datum[1] - 1, datum[0], uhr[0], uhr[1], uhr[2])
        }
        return Zeile(
            zeitMs = k.timeInMillis,
            temp = teile[2].replace(',', '.').toDoubleOrNull() ?: return null,
            strom = teile[3].toDoubleOrNull() ?: return null,
            soc = teile[4].toDoubleOrNull() ?: return null,
            spannung = teile.getOrNull(5)?.toDoubleOrNull(),
            bildschirm = teile.getOrNull(6)?.let { it == "1" },
        )
    }
}
