package de.nico.akku_auswertung

import android.content.Context

/**
 * Namen der Ladegeraete und die zuletzt genutzten je Verbindungsart.
 *
 * Die Namen stehen in der Tabelle `ladegeraet` der [Datenbank] — dort pflegt
 * sie die Oberflaeche, und die Benachrichtigung liest dieselben. Frueher
 * wurden sie als JSON aus Dart hierher gespiegelt; zwei Listen waren eine
 * Quelle fuer Abweichungen.
 *
 * Die zuletzt genutzte Ladeart wird **getrennt nach kabellos und Kabel**
 * gemerkt: Beim Anstecken ans Kabel soll nicht die Qi-Ladeart vorgeschlagen
 * werden und umgekehrt.
 */
object Ladearten {

    private const val SCHLUESSEL_ZULETZT = "zuletzt_"

    /** Zwischenspeicher, weil die Dauermeldung den Namen jede Sekunde braucht. */
    @Volatile private var namen: Map<Int, String>? = null

    private fun prefs(context: Context) =
        context.getSharedPreferences(Einstellungen.DATEI, Context.MODE_PRIVATE)

    fun alle(context: Context): List<Pair<Int, String>> =
        Datenbank.von(context).ladegeraete()

    fun name(context: Context, typ: Int): String {
        val karte = namen ?: alle(context).toMap().also { namen = it }
        return karte[typ] ?: "Ladegerät $typ"
    }

    /** Nach jeder Aenderung an der Tabelle aufrufen. */
    fun vergessen() {
        namen = null
    }

    fun benutzt(context: Context, verbindung: Verbindung, typ: Int) {
        if (typ <= 0 || verbindung == Verbindung.KEINE) return
        val liste = zuletzt(context, verbindung).toMutableList()
        liste.remove(typ)
        liste.add(0, typ)
        prefs(context).edit()
            .putString(SCHLUESSEL_ZULETZT + verbindung.schluessel, liste.take(5).joinToString(","))
            .apply()
    }

    fun zuletzt(context: Context, verbindung: Verbindung): List<Int> {
        val roh = prefs(context).getString(SCHLUESSEL_ZULETZT + verbindung.schluessel, null)
            ?: return emptyList()
        return roh.split(",").mapNotNull { it.trim().toIntOrNull() }
    }

    fun vorschlag(context: Context, verbindung: Verbindung): Int? =
        zuletzt(context, verbindung).firstOrNull()
}
