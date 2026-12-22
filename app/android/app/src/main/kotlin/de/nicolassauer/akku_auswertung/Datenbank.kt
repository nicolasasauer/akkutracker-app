package de.nico.akku_auswertung

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper

/**
 * Die Messdaten der App, in einer SQLite-Datenbank im app-eigenen Bereich.
 *
 * Bis Version 1.0.0+8 standen die Messpunkte als CSV im freigegebenen Ordner.
 * Das hatte drei Nachteile, die sich nicht wegoptimieren liessen:
 *
 *  * Jede Zeile kostete einen Umweg ueber das Storage Access Framework, also
 *    Interprozesskommunikation mit dem Dokumentenanbieter. Deshalb gab es
 *    Journal und Puffer — und mit ihnen die Stellen, an denen Daten verloren
 *    gehen konnten.
 *  * Die Ladeart steckte im **Dateinamen**. Eine Ladung nachtraeglich einem
 *    anderen Ladegeraet zuzuordnen hiess, Zeilen zwischen Dateien zu
 *    verschieben.
 *  * Fuer jede Ansicht musste der ganze Ordner neu gelesen werden.
 *
 * Jetzt schreibt der Dienst jeden Punkt sofort als eine Zeile in diese
 * Datenbank (WAL, ein Insert dauert unter einer Millisekunde und uebersteht
 * einen Absturz), die Oberflaeche liest sie direkt (sqflite, dieselbe Datei),
 * und das Ladegeraet einer Ladung ist ein Feld, das sich aendern laesst.
 *
 * CSV gibt es weiterhin, aber nur noch als Export (siehe [CsvExport]) — im
 * bisherigen Format, damit `auswertung.py` und der Golden-Test unveraendert
 * weiterlaufen.
 *
 * ### Schema
 *
 * Die Dart-Seite liest dieselben Tabellen (`lib/daten/datenbank.dart`); wer
 * hier etwas aendert, muss es dort nachziehen. Das Schema legt **nur diese
 * Klasse** an — Dart oeffnet die Datei erst, nachdem sie ueber den Kanal
 * `datenbankPfad` sichergestellt hat, dass es existiert.
 *
 *  * `ladegeraet(typ, name)` — die Ladearten; `typ` ist die Nummer, die auch
 *    im CSV-Dateinamen steht.
 *  * `ladung(id, typ, beginn, ende, verbindung, importiert)` — eine
 *    Ladesession. `ende` ist `NULL`, solange sie laeuft.
 *  * `messpunkt(id, zeit, ladung_id, temp, strom, soc, spannung, bildschirm,
 *    importiert)` — `ladung_id` ist `NULL` fuer Leerlaufpunkte.
 *  * `standort(id, zeit, breite, laenge, genauigkeit, typ, ladung_id,
 *    importiert)` — Ladeort-Fixe.
 *
 * Zeiten sind Millisekunden seit 1970 (UTC). `importiert = 1` markiert Daten
 * aus dem einmaligen CSV-Import; ein erneuter Import ersetzt genau diese.
 */
class Datenbank private constructor(context: Context) :
    SQLiteOpenHelper(context.applicationContext, NAME, null, VERSION) {

    init {
        // Zwei Verbindungen auf dieselbe Datei: diese hier (Dienst) und die
        // von sqflite (Oberflaeche). Mit WAL blockieren Lesende die
        // Schreibenden nicht.
        setWriteAheadLoggingEnabled(true)
    }

    override fun onConfigure(db: SQLiteDatabase) {
        db.setForeignKeyConstraintsEnabled(true)
    }

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            """CREATE TABLE ladegeraet(
                typ INTEGER PRIMARY KEY,
                name TEXT NOT NULL)""",
        )
        db.execSQL(
            """CREATE TABLE ladung(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                typ INTEGER NOT NULL,
                beginn INTEGER NOT NULL,
                ende INTEGER,
                verbindung TEXT,
                importiert INTEGER NOT NULL DEFAULT 0)""",
        )
        db.execSQL("CREATE INDEX ladung_beginn ON ladung(beginn)")
        db.execSQL(
            """CREATE TABLE messpunkt(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                zeit INTEGER NOT NULL,
                ladung_id INTEGER REFERENCES ladung(id) ON DELETE CASCADE,
                temp REAL NOT NULL,
                strom REAL NOT NULL,
                soc REAL NOT NULL,
                spannung REAL,
                bildschirm INTEGER,
                importiert INTEGER NOT NULL DEFAULT 0)""",
        )
        db.execSQL("CREATE INDEX messpunkt_ladung ON messpunkt(ladung_id, zeit)")
        db.execSQL("CREATE INDEX messpunkt_zeit ON messpunkt(zeit)")
        db.execSQL(
            """CREATE TABLE standort(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                zeit INTEGER NOT NULL,
                breite REAL NOT NULL,
                laenge REAL NOT NULL,
                genauigkeit REAL NOT NULL,
                typ INTEGER NOT NULL,
                ladung_id INTEGER REFERENCES ladung(id) ON DELETE SET NULL,
                importiert INTEGER NOT NULL DEFAULT 0)""",
        )
    }

    override fun onUpgrade(db: SQLiteDatabase, alt: Int, neu: Int) {
        // Version 1 ist die erste. Kuenftige Migrationen gehoeren hierher,
        // Schritt fuer Schritt ab [alt] — nie Tabellen verwerfen.
    }

    // -- Ladegeraete --------------------------------------------------------

    fun ladegeraete(): List<Pair<Int, String>> =
        readableDatabase.rawQuery("SELECT typ, name FROM ladegeraet ORDER BY typ", null)
            .use { c ->
                buildList { while (c.moveToNext()) add(c.getInt(0) to c.getString(1)) }
            }

    fun ladegeraetSetzen(typ: Int, name: String) {
        writableDatabase.insertWithOnConflict(
            "ladegeraet",
            null,
            ContentValues().apply {
                put("typ", typ)
                put("name", name)
            },
            SQLiteDatabase.CONFLICT_REPLACE,
        )
    }

    /** Entfernt ein Ladegeraet — nur, wenn keine Ladung mehr darauf zeigt. */
    fun ladegeraetEntfernen(typ: Int): Boolean {
        val benutzt = writableDatabase
            .rawQuery("SELECT 1 FROM ladung WHERE typ = ? LIMIT 1", arrayOf(typ.toString()))
            .use { it.moveToFirst() }
        if (benutzt) return false
        writableDatabase.delete("ladegeraet", "typ = ?", arrayOf(typ.toString()))
        return true
    }

    // -- Ladungen -----------------------------------------------------------

    fun ladungBeginnen(typ: Int, beginnMs: Long, verbindung: String): Long =
        writableDatabase.insert(
            "ladung",
            null,
            ContentValues().apply {
                put("typ", typ)
                put("beginn", beginnMs)
                put("verbindung", verbindung)
            },
        )

    fun ladungBeenden(id: Long, endeMs: Long) {
        writableDatabase.update(
            "ladung",
            ContentValues().apply { put("ende", endeMs) },
            "id = ?",
            arrayOf(id.toString()),
        )
    }

    /**
     * Ordnet eine Ladung einem anderen Ladegeraet zu.
     *
     * Mit CSV hiess das, Zeilen zwischen Dateien zu verschieben; hier ist es
     * ein Feld. Die Ladeort-Fixe der Ladung ziehen mit.
     */
    fun ladungTypSetzen(id: Long, typ: Int) {
        val db = writableDatabase
        db.beginTransaction()
        try {
            val werte = ContentValues().apply { put("typ", typ) }
            db.update("ladung", werte, "id = ?", arrayOf(id.toString()))
            db.update("standort", werte, "ladung_id = ?", arrayOf(id.toString()))
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    fun ladungLoeschen(id: Long) {
        writableDatabase.delete("ladung", "id = ?", arrayOf(id.toString()))
    }

    /**
     * Schliesst Ladungen, die noch als laufend markiert sind.
     *
     * Das passiert, wenn der Dienst mitten in einer Ladung abgeraeumt wurde.
     * Die Messpunkte stehen ja schon in der Datenbank — es fehlt nur das Ende,
     * und das ist der letzte Punkt. Eine Ladung ganz ohne Punkte wird
     * verworfen.
     */
    fun offeneLadungenSchliessen(): Int {
        val db = writableDatabase
        val offen = db.rawQuery("SELECT id, beginn FROM ladung WHERE ende IS NULL", null)
            .use { c -> buildList { while (c.moveToNext()) add(c.getLong(0) to c.getLong(1)) } }
        for ((id, beginn) in offen) {
            val letzter = db.rawQuery(
                "SELECT MAX(zeit) FROM messpunkt WHERE ladung_id = ?",
                arrayOf(id.toString()),
            ).use { c -> if (c.moveToFirst() && !c.isNull(0)) c.getLong(0) else null }
            if (letzter == null) ladungLoeschen(id) else ladungBeenden(id, maxOf(letzter, beginn))
        }
        return offen.size
    }

    // -- Messpunkte ---------------------------------------------------------

    /** Schreibt einen Messpunkt. [ladungId] ist `null` im Leerlauf. */
    fun punkt(ladungId: Long?, zeitMs: Long, werte: Akkuwerte) {
        val temp = werte.temperaturC ?: return
        val strom = werte.stromA ?: return
        val soc = werte.ladestandProzent ?: return
        punkt(ladungId, zeitMs, temp, strom, soc.toDouble(), werte.spannungV, werte.bildschirmAn)
    }

    fun punkt(
        ladungId: Long?,
        zeitMs: Long,
        temp: Double,
        strom: Double,
        soc: Double,
        spannung: Double?,
        bildschirm: Boolean?,
        db: SQLiteDatabase = writableDatabase,
    ) {
        db.insert(
            "messpunkt",
            null,
            ContentValues().apply {
                put("zeit", zeitMs)
                if (ladungId != null) put("ladung_id", ladungId) else putNull("ladung_id")
                put("temp", temp)
                put("strom", strom)
                put("soc", soc)
                if (spannung != null) put("spannung", spannung) else putNull("spannung")
                if (bildschirm != null) put("bildschirm", if (bildschirm) 1 else 0)
                else putNull("bildschirm")
            },
        )
    }

    // -- Ladeorte -----------------------------------------------------------

    fun standort(
        zeitMs: Long,
        breite: Double,
        laenge: Double,
        genauigkeitM: Float,
        typ: Int,
        ladungId: Long?,
    ) {
        writableDatabase.insert(
            "standort",
            null,
            ContentValues().apply {
                put("zeit", zeitMs)
                put("breite", breite)
                put("laenge", laenge)
                put("genauigkeit", genauigkeitM.toDouble())
                put("typ", typ)
                if (ladungId != null) put("ladung_id", ladungId) else putNull("ladung_id")
            },
        )
    }

    companion object {
        const val NAME = "akku.db"
        const val VERSION = 1

        @Volatile private var instanz: Datenbank? = null

        fun von(context: Context): Datenbank =
            instanz ?: synchronized(this) {
                instanz ?: Datenbank(context).also { instanz = it }
            }
    }
}
