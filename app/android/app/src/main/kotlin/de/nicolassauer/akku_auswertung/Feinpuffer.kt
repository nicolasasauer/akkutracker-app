package de.nico.akku_auswertung

/**
 * Messwerte der laufenden Ladung im Sekundentakt — nur im Arbeitsspeicher.
 *
 * Gespeichert wird weiterhin alle 30 s (siehe [LoggingService]); das reicht
 * fuer die Auswertung und haelt die Datenbank klein. Fuer das Ladedashboard
 * ist das zu grob: Nach dem Anstecken stuende minutenlang keine Kurve da, und
 * kurze Spruenge im Strom fielen durch. Deshalb sammelt der Dienst waehrend
 * einer Ladung jede Sekunde einen Punkt hier hinein. Beim naechsten Anstecken
 * wird geleert; stirbt der Prozess, ist der Puffer weg — die 30-s-Punkte in
 * der Datenbank bleiben, und das Dashboard faellt auf sie zurueck.
 *
 * Ein Ring fester Groesse: Sechs Stunden zu je fuenf Zahlen sind rund 860 KB.
 * Laeuft eine Ladung laenger, fallen die aeltesten Sekunden heraus.
 *
 * Jeder Punkt bekommt eine fortlaufende Nummer ([gesamt] zaehlt alle je
 * hinzugefuegten). Wer schon bis Nummer n gelesen hat, fragt mit [ab] nur den
 * Rest ab — so wandert pro Sekunde ein Punkt zur Oberflaeche, nicht der ganze
 * Puffer.
 *
 * Ohne Android-Bezug, damit sich das Verhalten im Unittest pruefen laesst.
 */
class Feinpuffer(val kapazitaet: Int = 6 * 3600) {

    private val zeit = LongArray(kapazitaet)
    private val temp = DoubleArray(kapazitaet)
    private val strom = DoubleArray(kapazitaet)
    private val soc = DoubleArray(kapazitaet)
    private val spannung = DoubleArray(kapazitaet)

    /** Anzahl aller je hinzugefuegten Punkte, zugleich die naechste Nummer. */
    @get:Synchronized
    var gesamt = 0L
        private set

    /** Nummer des aeltesten noch gehaltenen Punkts. */
    val aeltester: Long
        @Synchronized get() = maxOf(0L, gesamt - kapazitaet)

    val anzahl: Int
        @Synchronized get() = (gesamt - aeltester).toInt()

    @Synchronized
    fun hinzufuegen(zeitMs: Long, tempC: Double, stromA: Double, socProzent: Double, spannungV: Double?) {
        val i = (gesamt % kapazitaet).toInt()
        zeit[i] = zeitMs
        temp[i] = tempC
        strom[i] = stromA
        soc[i] = socProzent
        spannung[i] = spannungV ?: Double.NaN
        gesamt++
    }

    @Synchronized
    fun leeren() {
        gesamt = 0
    }

    /**
     * Alle Punkte ab Nummer [nummer] (einschliesslich), aelteste zuerst.
     *
     * Liegt [nummer] vor dem aeltesten gehaltenen Punkt, beginnt der Auszug
     * dort; [Auszug.von] sagt, wo. Die Werte stehen je Punkt hintereinander:
     * Zeit (ms), Temperatur, Strom, Ladestand, Spannung (NaN = unbekannt).
     */
    @Synchronized
    fun ab(nummer: Long): Auszug {
        val von = nummer.coerceIn(aeltester, gesamt)
        val n = (gesamt - von).toInt()
        val werte = DoubleArray(n * FELDER)
        for (k in 0 until n) {
            val i = ((von + k) % kapazitaet).toInt()
            werte[k * FELDER] = zeit[i].toDouble()
            werte[k * FELDER + 1] = temp[i]
            werte[k * FELDER + 2] = strom[i]
            werte[k * FELDER + 3] = soc[i]
            werte[k * FELDER + 4] = spannung[i]
        }
        return Auszug(von, gesamt, werte)
    }

    /** Punkte [von] bis ausschliesslich [bis], gepackt wie bei [ab]. */
    class Auszug(val von: Long, val bis: Long, val werte: DoubleArray) {
        val anzahl: Int get() = werte.size / FELDER
    }

    companion object {
        const val FELDER = 5
    }
}
