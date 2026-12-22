package de.nico.akku_auswertung

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel

/**
 * Schickt Dienstzustand und Akkuwerte an die Oberflaeche, statt sie dort
 * abfragen zu lassen.
 *
 * Vorher fragte Dart mit drei Timern (1 s, 2 s, 5 s, je nach Seite) ueber den
 * MethodChannel nach — jede Seite fuer sich, mit eigener Kopie des Zustands.
 * Jetzt gibt es einen Strom: Solange jemand zuhoert, kommt jede Sekunde ein
 * Stand, und zusaetzlich sofort, wenn der Dienst etwas meldet (Anstecken,
 * neuer Messpunkt, Ladegeraet gewechselt). Hoert niemand zu — App im
 * Hintergrund —, laeuft hier gar nichts.
 */
object Livestrom : EventChannel.StreamHandler {

    private const val TAKT_MS = 1_000L

    private val haupt = Handler(Looper.getMainLooper())
    private var senke: EventChannel.EventSink? = null
    private var leser: AkkuLeser? = null

    /**
     * Bis zu welcher Nummer der Zuhoerer den Feinpuffer schon hat. Jeder
     * Stand bringt nur die neuen Sekundenwerte mit; ein neuer Zuhoerer (0)
     * bekommt beim ersten Stand den ganzen Puffer.
     */
    private var feinGesendet = 0L
    private var feinLadung: Long? = null

    private val puls = object : Runnable {
        override fun run() {
            senden()
            haupt.postDelayed(this, TAKT_MS)
        }
    }

    fun anbinden(context: Context) {
        if (leser == null) leser = AkkuLeser(context.applicationContext)
    }

    override fun onListen(argumente: Any?, senke: EventChannel.EventSink) {
        this.senke = senke
        feinGesendet = 0L
        feinLadung = null
        haupt.removeCallbacks(puls)
        haupt.post(puls)
    }

    override fun onCancel(argumente: Any?) {
        senke = null
        haupt.removeCallbacks(puls)
    }

    /** Vom Dienst aufgerufen, wenn sich etwas geaendert hat. */
    fun anstossen() {
        if (senke != null) haupt.post { senden() }
    }

    private fun senden() {
        val ziel = senke ?: return
        val werte = leser?.lesen() ?: LoggingService.letzteWerte

        // Neue Ladung: von vorn senden, damit die Oberflaeche ihre Kopie
        // verwirft statt zwei Ladungen aneinanderzuhaengen.
        val ladung = LoggingService.feinLadungId
        if (ladung != feinLadung) {
            feinLadung = ladung
            feinGesendet = 0L
        }
        val auszug = LoggingService.feinpuffer.ab(feinGesendet)
        feinGesendet = auszug.bis

        ziel.success(
            mapOf(
                "zustand" to LoggingService.zustand(),
                "werte" to werte?.alsMap(),
                "fein" to mapOf(
                    "ladung" to ladung,
                    "von" to auszug.von,
                    "bis" to auszug.bis,
                    "werte" to auszug.werte,
                ),
            ),
        )
    }
}
