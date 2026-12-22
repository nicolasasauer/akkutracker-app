package de.nico.akku_auswertung

import kotlin.math.abs

/**
 * Zeichnet die Akkutemperatur auch dann auf, wenn gerade nicht geladen wird.
 *
 * Warum ueberhaupt: Waerme laesst den Akku altern, aber geladen wird nur zwei
 * bis vier Stunden am Tag. Die uebrige Waerme — Navigation im Auto, Sonne,
 * Spiele — fehlt in den ChargingLog-Dateien vollstaendig. Erst mit dieser Reihe
 * deckt "Zeit ueber 40 Grad" einen ganzen Tag ab, und erst mit ihr laesst sich
 * die Abkuehlkurve nach dem Abstecken auswerten.
 *
 * Die Zeilen landen in `Ruhe_<MM>_<JJJJ>.csv`. Der andere Praefix ist Absicht:
 * Die vorhandene Auswertung sucht nach `ChargingLog_` und uebergeht diese
 * Dateien, ohne dass an Pipeline oder Golden-Test etwas geaendert werden muss.
 */
object RuheSchreiber {

    /** Ruhiger Verlauf: erst ab dieser Aenderung wird geschrieben. */
    const val SCHWELLE_C = 0.5

    /** Ruhiger Verlauf: spaetestens nach dieser Zeit ein Lebenszeichen. */
    const val HOECHSTABSTAND_MS = 5 * 60 * 1000L

    /** Bewegter Verlauf: verschaerfte Schwelle. */
    const val SCHWELLE_BEWEGT_C = 0.2

    /** Bewegter Verlauf: verschaerfter Hoechstabstand. */
    const val HOECHSTABSTAND_BEWEGT_MS = 60 * 1000L

    /** Ab diesem Anstieg gilt der Verlauf als bewegt (Grad je Minute). */
    const val GRADIENT_BEWEGT_C_MIN = 0.2

    /**
     * Untergrenze zwischen zwei Zeilen.
     *
     * `ACTION_BATTERY_CHANGED` kann in Schueben kommen — ohne diese Sperre
     * entstuenden bei einem schnellen Temperatursprung Dutzende Zeilen in
     * wenigen Sekunden.
     */
    const val SPERRE_MS = 20 * 1000L

    /**
     * Der Zustand, den die Entscheidung braucht: die zuletzt **geschriebene**
     * Zeile und die davor. Zwei Punkte, weil sich nur aus ihnen ein Gradient
     * ergibt.
     */
    data class Stand(
        val letzteMs: Long,
        val letzteC: Double,
        val vorletzteMs: Long? = null,
        val vorletzteC: Double? = null,
    ) {
        /** Temperaturaenderung je Minute zwischen den letzten beiden Punkten. */
        fun gradientCProMin(): Double {
            val vorMs = vorletzteMs ?: return 0.0
            val vorC = vorletzteC ?: return 0.0
            val minuten = (letzteMs - vorMs) / 60_000.0
            if (minuten <= 0) return 0.0
            return abs(letzteC - vorC) / minuten
        }

        /** Nimmt einen neu geschriebenen Punkt auf. */
        fun mit(zeitMs: Long, temperaturC: Double) = Stand(
            letzteMs = zeitMs,
            letzteC = temperaturC,
            vorletzteMs = letzteMs,
            vorletzteC = letzteC,
        )
    }

    /**
     * Soll dieser Messwert geschrieben werden?
     *
     * Bewusst eine reine Funktion ohne Android-Bezug: Nur so laesst sich die
     * Regel im Unittest durchspielen, statt sie auf einem Geraet zu erraten.
     *
     * Die Regel in Worten: Ist der Verlauf ruhig, genuegt alle fuenf Minuten
     * ein Punkt — oder frueher, wenn sich die Temperatur um mindestens ein
     * halbes Grad geaendert hat. Steigt oder faellt sie schneller als 0,2 Grad
     * je Minute, wird enger geschrieben, bis es sich wieder beruhigt. Das
     * Nachsehen kostet nichts (der Broadcast kommt ohnehin), also kostet diese
     * Verfeinerung nur Zeilen in der Datei.
     */
    fun schreiben(stand: Stand?, zeitMs: Long, temperaturC: Double): Boolean {
        // Der erste Punkt nach dem Start wird immer geschrieben.
        if (stand == null) return true

        val abstand = zeitMs - stand.letzteMs
        // Rueckwaerts laufende Uhr (Zeitzone, Nutzer stellt die Zeit): lieber
        // schreiben als den Punkt verlieren.
        if (abstand < 0) return true
        if (abstand < SPERRE_MS) return false

        val bewegt = stand.gradientCProMin() >= GRADIENT_BEWEGT_C_MIN
        val schwelle = if (bewegt) SCHWELLE_BEWEGT_C else SCHWELLE_C
        val hoechstabstand = if (bewegt) HOECHSTABSTAND_BEWEGT_MS else HOECHSTABSTAND_MS

        if (abs(temperaturC - stand.letzteC) >= schwelle) return true
        return abstand >= hoechstabstand
    }
}
