package de.nico.akku_auswertung

import android.content.Context
import android.content.SharedPreferences

/**
 * Alle Einstellungen der Aufzeichnung — an genau einer Stelle.
 *
 * Frueher lagen sie doppelt: in den `SharedPreferences` von Flutter und in
 * denen des Dienstes, dazu als Kopie in statischen Feldern. Die Oberflaeche
 * schickte Aenderungen per Intent hinterher, und wer welchen Stand hatte,
 * hing davon ab, wer zuletzt gestartet war.
 *
 * Jetzt gilt nur noch diese Datei. Der Dienst liest bei Bedarf hier, die
 * Oberflaeche liest und schreibt ueber den Kanal (`einstellungen`,
 * `einstellungSetzen`). Nur Darstellungsfragen (Thema, Akzentfarbe) bleiben
 * auf der Dart-Seite, weil der Dienst sie nie braucht.
 */
class Einstellungen(context: Context) {

    private val prefs: SharedPreferences =
        context.applicationContext.getSharedPreferences(DATEI, Context.MODE_PRIVATE)

    /** Ladevorgaenge aufzeichnen. */
    var laden: Boolean
        get() = prefs.getBoolean(LADEN, true)
        set(wert) = prefs.edit().putBoolean(LADEN, wert).apply()

    /** Auch ausserhalb von Ladevorgaengen aufzeichnen. */
    var ruhe: Boolean
        get() = prefs.getBoolean(RUHE, true)
        set(wert) = prefs.edit().putBoolean(RUHE, wert).apply()

    /**
     * Ladeort waehrend einer Ladung aufzeichnen. Standardmaessig aus — ein
     * Feature, das eine Standortberechtigung braucht, soll niemanden ungefragt
     * betreffen.
     */
    var standort: Boolean
        get() = prefs.getBoolean(STANDORT, false)
        set(wert) = prefs.edit().putBoolean(STANDORT, wert).apply()

    var warnung: Boolean
        get() = prefs.getBoolean(WARNUNG, false)
        set(wert) = prefs.edit().putBoolean(WARNUNG, wert).apply()

    var warnschwelleC: Double
        get() = prefs.getFloat(WARNSCHWELLE, WARNSCHWELLE_VORGABE).toDouble()
        set(wert) = prefs.edit().putFloat(WARNSCHWELLE, wert.toFloat()).apply()

    /** Kurzbericht nach dem Abstecken. */
    var abschluss: Boolean
        get() = prefs.getBoolean(ABSCHLUSS, true)
        set(wert) = prefs.edit().putBoolean(ABSCHLUSS, wert).apply()

    /** Beim Anstecken nach dem Ladegeraet fragen. */
    var nachfrage: Boolean
        get() = prefs.getBoolean(NACHFRAGE, false)
        set(wert) = prefs.edit().putBoolean(NACHFRAGE, wert).apply()

    /** Zuletzt gewaehltes Ladegeraet. */
    var ladeart: Int
        get() = prefs.getInt(LADEART, 0)
        set(wert) = prefs.edit().putInt(LADEART, wert).apply()

    /**
     * Wurde die Ladeart ausdruecklich gewaehlt? Dann gewinnt sie beim
     * naechsten Anstecken gegen den Vorschlag je Verbindungsart.
     */
    var manuell: Boolean
        get() = prefs.getBoolean(MANUELL, false)
        set(wert) = prefs.edit().putBoolean(MANUELL, wert).apply()

    var manuellZeitMs: Long
        get() = prefs.getLong(MANUELL_ZEIT, 0L)
        set(wert) = prefs.edit().putLong(MANUELL_ZEIT, wert).apply()

    /** Soll aufgezeichnet werden? Daran haengt der Neustart nach dem Booten. */
    var gewollt: Boolean
        get() = prefs.getBoolean(GEWOLLT, false)
        set(wert) = prefs.edit().putBoolean(GEWOLLT, wert).apply()

    /** Ausdruecklich gewaehltes Ladegeraet merken. */
    fun ladeartWaehlen(typ: Int) {
        prefs.edit()
            .putInt(LADEART, typ)
            .putBoolean(MANUELL, true)
            .putLong(MANUELL_ZEIT, System.currentTimeMillis())
            .apply()
    }

    /** Fuer die Oberflaeche. */
    fun alsMap(): Map<String, Any> = mapOf(
        LADEN to laden,
        RUHE to ruhe,
        STANDORT to standort,
        WARNUNG to warnung,
        WARNSCHWELLE to warnschwelleC,
        ABSCHLUSS to abschluss,
        NACHFRAGE to nachfrage,
        LADEART to ladeart,
    )

    /**
     * Setzt einen Wert aus der Oberflaeche. Unbekannte Schluessel werden
     * ignoriert, statt beliebige Werte in die Datei zu schreiben.
     */
    fun setzen(schluessel: String, wert: Any?) {
        when (schluessel) {
            LADEN -> laden = wert as? Boolean ?: return
            RUHE -> ruhe = wert as? Boolean ?: return
            STANDORT -> standort = wert as? Boolean ?: return
            WARNUNG -> warnung = wert as? Boolean ?: return
            WARNSCHWELLE -> warnschwelleC = (wert as? Number)?.toDouble() ?: return
            ABSCHLUSS -> abschluss = wert as? Boolean ?: return
            NACHFRAGE -> nachfrage = wert as? Boolean ?: return
            LADEART -> ladeartWaehlen((wert as? Number)?.toInt() ?: return)
        }
    }

    companion object {
        const val DATEI = "logging"
        const val LADEN = "laden"
        const val RUHE = "ruhe"
        const val STANDORT = "standort"
        const val WARNUNG = "warnung"
        const val WARNSCHWELLE = "warnschwelle"
        const val ABSCHLUSS = "abschluss"
        const val NACHFRAGE = "nachfrage"
        const val LADEART = "ladeart"
        private const val MANUELL = "ladeart_manuell"
        private const val MANUELL_ZEIT = "ladeart_manuell_zeit"
        const val GEWOLLT = "aufzeichnung_gewollt"
        const val WARNSCHWELLE_VORGABE = 40.0f
    }
}
