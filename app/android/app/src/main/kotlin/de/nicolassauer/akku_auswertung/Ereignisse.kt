package de.nico.akku_auswertung

import java.util.ArrayDeque
import java.util.Calendar
import java.util.Locale

/**
 * Ringpuffer der letzten Dienstereignisse — nur im Speicher.
 *
 * Bewusst keine Logdatei mit Rotation: Das waere Aufwand fuer einen Fall, der
 * noch nicht eingetreten ist. Was hier steht, dient dem Verstehen eines
 * Problems, das gerade auftritt — Sessionstart, Schreibvorgaenge, verworfene
 * Messpunkte samt Grund. Nach einem Neustart des Dienstes ist der Puffer leer,
 * und das ist in Ordnung: Danach ist das Problem ohnehin neu zu reproduzieren.
 *
 * Der Puffer laeuft immer mit, nicht nur im Entwicklermodus. Er kostet ein paar
 * Kilobyte, und ein Fehler kuendigt sich nicht an — waere er nur nach dem
 * Einschalten aktiv, faehlte genau die Vorgeschichte.
 */
object Ereignisse {

    /** Mehr braucht es nicht, um eine Ladung samt Vorlauf zu ueberblicken. */
    private const val GROESSE = 400

    private val puffer = ArrayDeque<String>(GROESSE)

    @Synchronized
    fun merken(text: String) {
        if (puffer.size >= GROESSE) puffer.removeFirst()
        puffer.addLast("${zeitstempel()}  $text")
    }

    @Synchronized
    fun alle(): List<String> = puffer.toList()

    @Synchronized
    fun leeren() = puffer.clear()

    private fun zeitstempel(): String {
        val k = Calendar.getInstance()
        return String.format(
            Locale.ROOT,
            "%02d.%02d. %02d:%02d:%02d",
            k.get(Calendar.DAY_OF_MONTH),
            k.get(Calendar.MONTH) + 1,
            k.get(Calendar.HOUR_OF_DAY),
            k.get(Calendar.MINUTE),
            k.get(Calendar.SECOND),
        )
    }
}
