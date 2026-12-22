package de.nico.akku_auswertung

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Prueft die Regel, nach der im Leerlauf geschrieben wird.
 *
 * Das ist die einzige Stelle, an der sich das Verhalten pruefen laesst, ohne
 * einen Tag lang ein Geraet zu beobachten: Die Regel entscheidet, ob nachts
 * eine Handvoll Zeilen entsteht oder tausend — und ob ein Aufheizen im Auto
 * ueberhaupt erfasst wird.
 */
class RuheSchreiberTest {

    private val minute = 60_000L

    /**
     * Spielt einen Temperaturverlauf durch und gibt zurueck, welche Punkte
     * geschrieben worden waeren.
     *
     * [temperatur] bekommt die verstrichene Zeit in Minuten und liefert die
     * Temperatur — so lassen sich Verlaeufe beschreiben statt Listen zu tippen.
     */
    private fun durchspielen(
        dauerMin: Int,
        taktS: Int = 30,
        temperatur: (Double) -> Double,
    ): List<Pair<Double, Double>> {
        val geschrieben = mutableListOf<Pair<Double, Double>>()
        var stand: RuheSchreiber.Stand? = null
        var zeitMs = 0L
        val schrittMs = taktS * 1000L

        while (zeitMs <= dauerMin * minute) {
            val minuten = zeitMs / 60_000.0
            val t = temperatur(minuten)
            if (RuheSchreiber.schreiben(stand, zeitMs, t)) {
                geschrieben.add(minuten to t)
                stand = stand?.mit(zeitMs, t) ?: RuheSchreiber.Stand(zeitMs, t)
            }
            zeitMs += schrittMs
        }
        return geschrieben
    }

    @Test
    fun `ruhige Nacht ergibt einen Punkt je fuenf Minuten`() {
        // Acht Stunden auf dem Nachttisch, minimales Rauschen.
        val punkte = durchspielen(dauerMin = 480) { min ->
            24.0 + 0.1 * kotlin.math.sin(min / 7.0)
        }
        // 480 Minuten / 5 = 96, plus der erste Punkt.
        assertEquals(97, punkte.size)
        // Ohne die Regel waeren es bei 30-Sekunden-Takt 961 Zeilen gewesen.
        assertTrue(punkte.size < 100)
    }

    @Test
    fun `schnelles Aufheizen wird dicht erfasst`() {
        // Navigation im Auto: 1 Grad je Minute ueber 15 Minuten.
        val punkte = durchspielen(dauerMin = 15) { min -> 25.0 + 1.0 * min }

        // Bei 1 Grad/min und 30-Sekunden-Takt liegt jeder Messwert 0,5 Grad
        // ueber dem letzten — die verschaerfte Schwelle von 0,2 Grad greift,
        // begrenzt nur noch durch die 20-Sekunden-Sperre.
        assertTrue("zu wenige Punkte: ${punkte.size}", punkte.size >= 25)
        // Die Temperatur zwischen zwei Punkten darf nie um mehr als ein Grad
        // springen, sonst ginge der Verlauf verloren.
        punkte.zipWithNext { a, b ->
            assertTrue("Sprung von ${b.second - a.second} Grad", b.second - a.second <= 1.0)
        }
    }

    @Test
    fun `haelt die Sperre von zwanzig Sekunden ein`() {
        // Sprung um 10 Grad bei jeder Messung, alle 5 Sekunden gemessen.
        val punkte = durchspielen(dauerMin = 2, taktS = 5) { min -> 25.0 + 10.0 * min }
        punkte.zipWithNext { a, b ->
            val abstandS = (b.first - a.first) * 60
            assertTrue("Abstand nur $abstandS s", abstandS >= 19.9)
        }
    }

    @Test
    fun `kleine Aenderung loest im ruhigen Verlauf nichts aus`() {
        val stand = RuheSchreiber.Stand(letzteMs = 0, letzteC = 25.0)
        // 0,4 Grad nach einer Minute: unter der Schwelle von 0,5 und unter dem
        // Hoechstabstand von fuenf Minuten.
        assertFalse(RuheSchreiber.schreiben(stand, minute, 25.4))
        // 0,5 Grad genau: die Schwelle ist erreicht.
        assertTrue(RuheSchreiber.schreiben(stand, minute, 25.5))
        // Unveraendert, aber fuenf Minuten her: Lebenszeichen.
        assertTrue(RuheSchreiber.schreiben(stand, 5 * minute, 25.0))
    }

    @Test
    fun `verschaerft die Regel erst nach zwei Punkten`() {
        // Ein einzelner Punkt ergibt keinen Gradienten — dann gilt die ruhige
        // Regel, sonst wuerde jeder Start unnoetig dicht schreiben.
        val einzeln = RuheSchreiber.Stand(letzteMs = 0, letzteC = 25.0)
        assertEquals(0.0, einzeln.gradientCProMin(), 1e-9)
        assertFalse(RuheSchreiber.schreiben(einzeln, minute, 25.3))

        // Mit einem Vorgaenger, der 1 Grad je Minute ergibt, greift die
        // verschaerfte Schwelle von 0,2 Grad.
        val bewegt = einzeln.mit(minute, 26.0)
        assertEquals(1.0, bewegt.gradientCProMin(), 1e-9)
        assertTrue(RuheSchreiber.schreiben(bewegt, 2 * minute, 26.3))
    }

    @Test
    fun `der erste Punkt wird immer geschrieben`() {
        assertTrue(RuheSchreiber.schreiben(null, 0, 25.0))
    }

    @Test
    fun `eine rueckwaerts laufende Uhr verliert keinen Punkt`() {
        // Zeitumstellung oder der Nutzer stellt die Uhr: Der Abstand wird
        // negativ. Dann lieber schreiben als den Punkt stillschweigend
        // wegzuwerfen — sonst risse die Reihe bis zur naechsten Aenderung ab.
        val stand = RuheSchreiber.Stand(letzteMs = 10 * minute, letzteC = 25.0)
        assertTrue(RuheSchreiber.schreiben(stand, 9 * minute, 25.0))
    }
}
