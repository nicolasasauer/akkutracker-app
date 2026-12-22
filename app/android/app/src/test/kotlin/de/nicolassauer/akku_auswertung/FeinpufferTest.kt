package de.nico.akku_auswertung

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class FeinpufferTest {

    private fun fuellen(p: Feinpuffer, n: Int) {
        for (i in 0 until n) p.hinzufuegen(1000L * i, 30.0 + i, 1.0, 50.0, if (i % 2 == 0) 4.0 else null)
    }

    @Test
    fun `liefert ab einer Nummer nur den Rest`() {
        val p = Feinpuffer(10)
        fuellen(p, 4)
        val a = p.ab(2)
        assertEquals(2L, a.von)
        assertEquals(4L, a.bis)
        assertEquals(2, a.anzahl)
        assertEquals(2000.0, a.werte[0], 0.0)
        assertEquals(32.0, a.werte[1], 0.0)
        assertEquals(4.0, a.werte[4], 0.0)
        assertTrue(a.werte[Feinpuffer.FELDER + 4].isNaN())
    }

    @Test
    fun `Ring verdraengt die aeltesten Punkte`() {
        val p = Feinpuffer(5)
        fuellen(p, 12)
        assertEquals(12L, p.gesamt)
        assertEquals(7L, p.aeltester)
        val a = p.ab(0)
        assertEquals(7L, a.von)
        assertEquals(5, a.anzahl)
        // aeltester gehaltener Punkt ist Nummer 7
        assertEquals(7000.0, a.werte[0], 0.0)
        assertEquals(11000.0, a.werte[4 * Feinpuffer.FELDER], 0.0)
    }

    @Test
    fun `nichts Neues ergibt einen leeren Auszug`() {
        val p = Feinpuffer(5)
        fuellen(p, 3)
        assertEquals(0, p.ab(3).anzahl)
        assertEquals(0, p.ab(99).anzahl)
    }

    @Test
    fun `leeren beginnt die Zaehlung neu`() {
        val p = Feinpuffer(5)
        fuellen(p, 3)
        p.leeren()
        assertEquals(0, p.anzahl)
        p.hinzufuegen(5L, 1.0, 1.0, 1.0, null)
        assertEquals(1, p.ab(0).anzahl)
    }
}
