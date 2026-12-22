package de.nico.akku_auswertung

import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.os.Bundle

/**
 * Die vollstaendige Ladegeraeteliste als Dialog, aufgerufen aus der
 * Benachrichtigung beim Start einer Ladung.
 *
 * Warum eine eigene Activity und nicht zwei weitere Knoepfe an der Meldung:
 * Neben "Passt" und "Beenden" ist Platz fuer genau eine weitere Aktion, und
 * wer fuenf Ladegeraete aufzeichnet, braucht fuenf Eintraege. Der Dialog legt
 * sich ohne sichtbaren Wechsel ueber das, was gerade auf dem Schirm ist — die
 * App wird dafuer nicht geoeffnet.
 */
class LadeartWahlActivity : Activity() {

    override fun onCreate(zustand: Bundle?) {
        super.onCreate(zustand)

        // Die Meldung hat ihren Zweck erfuellt, sobald jemand sie antippt.
        // Sie bleibt sonst stehen, waehrend der Dialog davor liegt.
        runCatching {
            (getSystemService(NOTIFICATION_SERVICE) as android.app.NotificationManager)
                .cancel(Meldungen.MELDUNG_NACHFRAGE_ID)
        }

        val eintraege = Ladearten.alle(this)
        if (eintraege.isEmpty()) {
            finish()
            return
        }

        val aktuell = LoggingService.aktiveLadung?.typ ?: Einstellungen(this).ladeart
        val namen = eintraege.map { it.second }.toTypedArray()
        val vorauswahl = eintraege.indexOfFirst { it.first == aktuell }

        AlertDialog.Builder(this)
            .setTitle("Womit wird geladen?")
            .setSingleChoiceItems(namen, vorauswahl) { dialog, gewaehlt ->
                dialog.dismiss()
                startService(
                    Intent(this, LoggingService::class.java)
                        .setAction(LoggingService.AKTION_LADEART)
                        .putExtra(
                            LoggingService.EXTRA_LADEART,
                            eintraege[gewaehlt].first,
                        ),
                )
                finish()
            }
            .setNegativeButton("Abbrechen") { _, _ -> finish() }
            .setOnCancelListener { finish() }
            .show()
    }
}
