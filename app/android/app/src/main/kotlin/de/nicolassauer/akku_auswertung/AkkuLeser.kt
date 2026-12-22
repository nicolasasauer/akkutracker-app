package de.nico.akku_auswertung

import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.SharedPreferences
import android.os.BatteryManager
import android.os.PowerManager

/** Art der Stromversorgung waehrend einer Ladesession. */
enum class Verbindung {
    KEINE,
    KABELLOS,
    KABEL;

    /** Technischer Schluessel fuer die Uebergabe an die Dart-Seite. */
    val schluessel: String
        get() = when (this) {
            KEINE -> "keine"
            KABELLOS -> "kabellos"
            KABEL -> "kabel"
        }

    /** Fuer die Anzeige in der Benachrichtigung. */
    val anzeige: String
        get() = when (this) {
            KEINE -> "nicht angeschlossen"
            KABELLOS -> "kabellos"
            KABEL -> "Kabel"
        }
}

/**
 * Ein Messwert des Akkus.
 *
 * Neben den umgerechneten Groessen stehen die Rohwerte von Strom und Spannung
 * mit drin: Android schreibt fuer beide keine Einheit vor, und Hersteller
 * melden mal Mikro-, mal Milli-Einheiten. Die Rohwerte erlauben es, die
 * Umrechnung am echten Geraet zu belegen, statt sie zu raten.
 */
data class Akkuwerte(
    val temperaturC: Double?,
    val stromA: Double?,
    val ladestandProzent: Int?,
    val spannungV: Double?,
    val verbindung: Verbindung,
    val stromRoh: Int?,
    val spannungRoh: Int?,
    /**
     * War der Bildschirm zum Zeitpunkt der Messung an?
     *
     * Der beste verfuegbare Hinweis darauf, woher Waerme kommt: bei
     * ausgeschaltetem Bildschirm von der Umgebung oder vom Laden, bei
     * eingeschaltetem vom Gebrauch. `isInteractive()` meint genau genommen
     * "Bildschirm aktiv", nicht "Nutzer schaut hin" — fuer diesen Zweck
     * genuegt das.
     */
    val bildschirmAn: Boolean?,
) {
    /** Sind alle Groessen da, die eine Logzeile braucht? */
    fun vollstaendig(): Boolean =
        temperaturC != null && stromA != null && ladestandProzent != null

    /** Aufgenommene Leistung in Watt, sofern Strom und Spannung vorliegen. */
    val leistungW: Double?
        get() {
            val i = stromA ?: return null
            val u = spannungV ?: return null
            return i * u
        }

    fun alsMap(): Map<String, Any?> = mapOf(
        "temperaturC" to temperaturC,
        "stromA" to stromA,
        "ladestandProzent" to ladestandProzent,
        "spannungV" to spannungV,
        "verbindung" to verbindung.schluessel,
        "stromRoh" to stromRoh,
        "spannungRoh" to spannungRoh,
        "bildschirmAn" to bildschirmAn,
        "leistungW" to leistungW,
    )
}

/**
 * Liest die Akkuwerte aus zwei Quellen zusammen.
 *
 * Temperatur, Ladestand, Spannung und Anschlussart stecken im
 * `ACTION_BATTERY_CHANGED`-Broadcast; der Strom kommt aus dem
 * [BatteryManager]. Das ist keine Doppelung, sondern notwendig: Der
 * BatteryManager kennt keine Spannung, und der Broadcast keinen Strom. Genau
 * daran scheitern Logger, die nur einen der beiden Wege nutzen.
 */
class AkkuLeser(private val context: Context) {

    private val batterieManager: BatteryManager? =
        context.getSystemService(Context.BATTERY_SERVICE) as? BatteryManager

    private val energieManager: PowerManager? =
        context.getSystemService(Context.POWER_SERVICE) as? PowerManager

    private val einstellungen: SharedPreferences =
        context.getSharedPreferences("logging", Context.MODE_PRIVATE)

    /**
     * Groesster je gesehener Betrag des Stromrohwerts.
     *
     * Daran entscheidet sich die Einheit — siehe [inAmpere]. Gemerkt, weil die
     * Entscheidung eine Eigenschaft des Geraets ist und nicht des einzelnen
     * Messwerts.
     */
    private var groessterStromBetrag: Int =
        einstellungen.getInt(SCHLUESSEL_STROM_MAX, 0)

    private fun stromBetragMerken(roh: Int) {
        val betrag = Math.abs(roh)
        // Ein einzelner Ausreisser darf die Einheit nicht festlegen: Jenseits
        // von 10 A ist der Wert in beiden Einheiten unsinnig und sagt nichts.
        if (betrag > UNSINN_SCHWELLE) return
        if (betrag <= groessterStromBetrag) return
        groessterStromBetrag = betrag
        einstellungen.edit().putInt(SCHLUESSEL_STROM_MAX, betrag).apply()
    }

    fun lesen(): Akkuwerte {
        // Ein null-Empfaenger liefert den zuletzt gesendeten (sticky) Broadcast,
        // ohne dass dauerhaft einer registriert bleiben muss.
        val zustand: Intent? = context.registerReceiver(
            null,
            IntentFilter(Intent.ACTION_BATTERY_CHANGED),
        )

        val temperatur = zustand
            ?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, FEHLT)
            ?.takeIf { it != FEHLT }
            ?.let { it / 10.0 }

        val spannungRoh = zustand
            ?.getIntExtra(BatteryManager.EXTRA_VOLTAGE, FEHLT)
            ?.takeIf { it != FEHLT && it > 0 }

        val ladestand = zustand?.let { intent ->
            val stand = intent.getIntExtra(BatteryManager.EXTRA_LEVEL, FEHLT)
            val skala = intent.getIntExtra(BatteryManager.EXTRA_SCALE, FEHLT)
            if (stand == FEHLT || skala <= 0) null
            else Math.round(stand * 100.0 / skala).toInt()
        }

        val angeschlossen = zustand?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0
        val verbindung = when {
            angeschlossen == 0 -> Verbindung.KEINE
            angeschlossen and BatteryManager.BATTERY_PLUGGED_WIRELESS != 0 -> Verbindung.KABELLOS
            else -> Verbindung.KABEL
        }

        val stromRoh = batterieManager
            ?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CURRENT_NOW)
            ?.takeIf { it != Int.MIN_VALUE && it != FEHLT }

        stromRoh?.let { stromBetragMerken(it) }

        return Akkuwerte(
            temperaturC = temperatur,
            stromA = stromRoh?.let { inAmpere(it, groessterStromBetrag) },
            ladestandProzent = ladestand,
            spannungV = spannungRoh?.let { inVolt(it) },
            verbindung = verbindung,
            stromRoh = stromRoh,
            spannungRoh = spannungRoh,
            bildschirmAn = energieManager?.isInteractive,
        )
    }

    companion object {
        private const val FEHLT = Int.MIN_VALUE
        private const val SCHLUESSEL_STROM_MAX = "strom_max_roh"

        /** Ab diesem Rohbetrag kann die Einheit nur Mikroampere sein. */
        const val MIKRO_SCHWELLE = 15_000

        /**
         * Darueber ist der Rohwert in beiden Einheiten unsinnig.
         *
         * 10.000.000 waeren 10 A in Mikroampere — mehr liefert kein Akku. Ein
         * solcher Wert darf die Einheitenerkennung nicht beeinflussen.
         */
        const val UNSINN_SCHWELLE = 10_000_000

        /**
         * Rechnet den Rohwert in Ampere um.
         *
         * Android schreibt keine Einheit vor: Das Galaxy S23 meldet
         * Milliampere (nachgemessen: roh 666 bei 0,666 A), andere Geraete
         * Mikroampere.
         *
         * **Die Entscheidung faellt je Geraet, nicht je Messwert.** Frueher
         * entschied die Plausibilitaet des einzelnen Werts — und lag bei
         * kleinen Stroemen um Faktor 1000 daneben: Ein Mikroampere-Geraet, das
         * -6000 meldet (also -6 mA), ergab -6 A und damit etwa -25 W. Genau das
         * passiert, wenn ein Tablet den Ladestand bei 85 % haelt und der Strom
         * gegen null geht.
         *
         * [groessterBetrag] ist der groesste je gesehene Rohbetrag. Ueberschreitet
         * er [MIKRO_SCHWELLE], kann die Einheit nur Mikroampere sein — 15.000
         * Milliampere waeren 15 A, das liefert kein Akku. Ist er kleiner, ist
         * die Einheit Milliampere.
         *
         * Die Einheit ist eine Eigenschaft des Geraetetreibers und aendert sich
         * zur Laufzeit nicht. Sie steht auch sofort fest und nicht erst nach
         * einem Ladevorgang: Schon im Leerlauf zieht ein Geraet einige hundert
         * Milliampere, auf einem Mikroampere-Geraet also Rohwerte weit
         * jenseits der Schwelle. In den Messdaten eines Tablets lagen 99 %
         * aller Leerlaufpunkte darueber.
         */
        fun inAmpere(roh: Int, groessterBetrag: Int): Double =
            if (groessterBetrag > MIKRO_SCHWELLE) roh / 1_000_000.0
            else roh / 1000.0

        /**
         * Rechnet den Rohwert in Volt um.
         *
         * Ueblich sind Millivolt (etwa 4123); einige Geraete melden Mikrovolt.
         * Eine Li-Ion-Zelle liegt bei rund 3 bis 4,5 V — daraus laesst sich die
         * Groessenordnung eindeutig bestimmen. Passt keine, ist der Wert
         * unbrauchbar und wird verworfen, damit keine falsche Spannung in die
         * Dateien wandert.
         */
        fun inVolt(roh: Int): Double? = when {
            roh in 2_000..5_000 -> roh / 1000.0
            roh in 2_000_000..5_000_000 -> roh / 1_000_000.0
            roh in 2..5 -> roh.toDouble()
            else -> null
        }
    }
}
