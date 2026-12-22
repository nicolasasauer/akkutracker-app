package de.nico.akku_auswertung

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Startet die Aufzeichnung wieder — nach einem Geraeteneustart **und nach
 * einem Update dieser App**.
 *
 * Ohne das waere stillschweigend nichts mehr aufgezeichnet worden, und das
 * faellt erst auf, wenn die Messreihe eine Luecke hat. Beim Update kam
 * erschwerend dazu, dass die Schalter in der App den Dienst spiegeln: Stand er
 * still, sahen sie aus, als haette jemand sie ausgeschaltet.
 *
 * Der Dienst kommt nur hoch, wenn er vorher auch lief; wer die Aufzeichnung
 * bewusst beendet hat, bekommt sie nicht ungefragt zurueck.
 */
class NeustartEmpfaenger : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        // MY_PACKAGE_REPLACED kommt nach jedem Update dieser App. Ohne diesen
        // Fall blieb die Aufzeichnung nach einer neuen Version aus, und die
        // Schalter standen wieder auf aus — sie zeigen ja den Dienst.
        val bekannt = intent.action == Intent.ACTION_BOOT_COMPLETED ||
            intent.action == "android.intent.action.QUICKBOOT_POWERON" ||
            intent.action == Intent.ACTION_MY_PACKAGE_REPLACED
        if (!bekannt) return

        if (!Einstellungen(context).gewollt) return
        LoggingService.starten(context)
    }

    companion object {
        const val SCHLUESSEL_GEWOLLT = Einstellungen.GEWOLLT
    }
}
