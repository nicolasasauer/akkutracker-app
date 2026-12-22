package de.nico.akku_auswertung

import android.content.Context
import android.net.Uri
import android.provider.DocumentsContract
import java.util.Calendar
import java.util.Locale

/**
 * Schreibt die ganze Datenbank als CSV — im Format der bisherigen Dateien.
 *
 * Seit die Messpunkte in SQLite liegen, ist das der Weg zur PC-Auswertung
 * (`auswertung.py`) und die Sicherung fuer den Fall einer Neuinstallation.
 * Das Format kommt aus [CsvSchreiber] und [StandortSchreiber] und ist dort
 * gegen echte Zeilen getestet.
 *
 * Geschrieben wird in einen **neuen Unterordner** `AkkuExport_JJJJ-MM-TT_HHMM`
 * des gewaehlten Ordners. So ueberschreibt ein Export nie etwas — auch nicht
 * die alten Originaldateien, aus denen importiert wurde.
 */
object CsvExport {

    data class Ergebnis(val ordner: String, val dateien: Int, val zeilen: Int)

    /** Was in welche Datei gehoert — ohne Android-Bezug, damit testbar. */
    class Inhalt {
        val dateien = LinkedHashMap<String, StringBuilder>()
        var zeilen = 0
            private set

        fun anhaengen(name: String, zeile: String) {
            dateien.getOrPut(name) { StringBuilder() }.append(zeile).append('\n')
            if (zeile != CsvSchreiber.MARKER) zeilen++
        }

        /**
         * Eine Ladung. Bei einem Monatswechsel bekommt nur die erste Datei die
         * Markerzeile — so wie der Logger es immer gemacht hat; beide Parser
         * setzen die Ladung daran wieder zusammen.
         */
        fun ladung(typ: Int, zeilen: List<String>) {
            var erste = true
            for ((name, gruppe) in CsvSchreiber.gruppiereNachMonat(typ, zeilen)) {
                if (erste) anhaengen(name, CsvSchreiber.MARKER)
                gruppe.forEach { anhaengen(name, it) }
                erste = false
            }
        }
    }

    fun inhalt(context: Context): Inhalt {
        val db = Datenbank.von(context).readableDatabase
        val inhalt = Inhalt()

        val ladungen = db.rawQuery(
            "SELECT id, typ FROM ladung ORDER BY beginn",
            null,
        ).use { c -> buildList { while (c.moveToNext()) add(c.getLong(0) to c.getInt(1)) } }
        for ((id, typ) in ladungen) {
            val zeilen = punkte(db, "ladung_id = ?", arrayOf(id.toString()))
            if (zeilen.isNotEmpty()) inhalt.ladung(typ, zeilen)
        }

        val ruhe = punkte(db, "ladung_id IS NULL", null)
        for ((name, gruppe) in CsvSchreiber.gruppiereNachMonat(ruhe) { m, j -> "Ruhe_${m}_$j.csv" }) {
            gruppe.forEach { inhalt.anhaengen(name, it) }
        }

        db.rawQuery(
            "SELECT zeit, breite, laenge, genauigkeit, typ FROM standort ORDER BY zeit",
            null,
        ).use { c ->
            while (c.moveToNext()) {
                val zeit = c.getLong(0)
                inhalt.anhaengen(
                    StandortSchreiber.dateiname(zeit),
                    StandortSchreiber.zeile(
                        c.getDouble(1),
                        c.getDouble(2),
                        c.getDouble(3).toFloat(),
                        c.getInt(4),
                        zeit,
                    ),
                )
            }
        }
        return inhalt
    }

    private fun punkte(
        db: android.database.sqlite.SQLiteDatabase,
        bedingung: String,
        argumente: Array<String>?,
    ): List<String> = db.rawQuery(
        "SELECT zeit, temp, strom, soc, spannung, bildschirm FROM messpunkt " +
            "WHERE $bedingung ORDER BY zeit, id",
        argumente,
    ).use { c ->
        buildList {
            while (c.moveToNext()) {
                val werte = Akkuwerte(
                    temperaturC = c.getDouble(1),
                    stromA = c.getDouble(2),
                    ladestandProzent = Math.round(c.getDouble(3)).toInt(),
                    spannungV = if (c.isNull(4)) null else c.getDouble(4),
                    verbindung = Verbindung.KEINE,
                    stromRoh = null,
                    spannungRoh = null,
                    bildschirmAn = if (c.isNull(5)) null else c.getInt(5) == 1,
                )
                add(CsvSchreiber.zeile(werte, c.getLong(0)))
            }
        }
    }

    /** Exportiert in einen neuen Unterordner von [baumUri]. */
    fun exportieren(context: Context, baumUri: Uri): Ergebnis {
        val inhalt = inhalt(context)
        val resolver = context.contentResolver
        val wurzelId = DocumentsContract.getTreeDocumentId(baumUri)
        val wurzel = DocumentsContract.buildDocumentUriUsingTree(baumUri, wurzelId)
        val k = Calendar.getInstance()
        val name = String.format(
            Locale.ROOT,
            "AkkuExport_%04d-%02d-%02d_%02d%02d",
            k.get(Calendar.YEAR),
            k.get(Calendar.MONTH) + 1,
            k.get(Calendar.DAY_OF_MONTH),
            k.get(Calendar.HOUR_OF_DAY),
            k.get(Calendar.MINUTE),
        )
        val ordner = DocumentsContract.createDocument(
            resolver,
            wurzel,
            DocumentsContract.Document.MIME_TYPE_DIR,
            name,
        ) ?: error("Ordner $name ließ sich nicht anlegen")

        for ((datei, text) in inhalt.dateien) {
            val uri = DocumentsContract.createDocument(resolver, ordner, "text/csv", datei)
                ?: error("Datei $datei ließ sich nicht anlegen")
            resolver.openOutputStream(uri, "w")?.use {
                it.write(text.toString().toByteArray(Charsets.UTF_8))
            } ?: error("Datei $datei ließ sich nicht schreiben")
        }
        Ereignisse.merken("Export · ${inhalt.dateien.size} Dateien · ${inhalt.zeilen} Zeilen")
        return Ergebnis(name, inhalt.dateien.size, inhalt.zeilen)
    }
}
