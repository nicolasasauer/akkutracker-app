package de.nico.akku_auswertung

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Prueft die Stromreparatur -- gegen einen **echten** Ausschnitt.
 *
 * Der Ausschnitt in `ausschnitt_kaputt.csv` stammt aus einer Aufzeichnung des
 * Tablets und enthaelt genau den Uebergang, an dem sich die
 * Sache entscheidet: Erhaltungsstroeme um 0,4 A, danach eine Pause des
 * Akkuschutzes mit Werten wie -7. Beide stehen im selben Abschnitt, weil der
 * Ladestand die ganze Zeit auf 100 % steht -- und genau daran ist der erste
 * Entwurf gescheitert.
 */
class StromreparaturTest {

    private fun ausschnitt(): String =
        javaClass.classLoader!!.getResourceAsStream("ausschnitt_kaputt.csv")!!
            .use { it.readBytes().toString(Charsets.UTF_8) }

    private fun stromwerte(inhalt: String): List<String> =
        inhalt.split("\n")
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .map { it.split(";")[3] }

    @Test
    fun `die Pausenwerte werden korrigiert, die Erhaltungsstroeme nicht`() {
        val befund = Stromreparatur.pruefen("test.csv", ausschnitt())
        assertTrue("der Ausschnitt ist nachweislich betroffen", befund.betroffen > 0)
        assertTrue("und damit reparierbar", befund.reparierbar)

        val vorher = stromwerte(ausschnitt())
        val nachher = stromwerte(befund.inhalt!!)
        assertEquals("keine Zeile darf verschwinden", vorher.size, nachher.size)

        for ((alt, neu) in vorher.zip(nachher)) {
            val wert = alt.toDouble()
            val istGanz = Math.abs(wert - Math.round(wert)) < 1e-9
            if (wert != 0.0 && istGanz) {
                // Das sind die kaputten: -7 muss zu -0.007 werden.
                assertEquals(wert / 1000, neu.toDouble(), 1e-9)
            } else {
                // Und das die richtigen: 0.403 bleibt 0.403.
                assertEquals(
                    "ein Wert mit Nachkommastellen darf sich nicht aendern",
                    alt,
                    neu,
                )
            }
        }
    }

    @Test
    fun `echte Schnellladestroeme gelten nicht als kaputt`() {
        // Das Tablet laedt mit bis zu 5,84 A. Mit der urspruenglichen Grenze
        // von 5 A waeren diese Zeilen Anker gewesen und ihr Abschnitt haette
        // die halbe Ladung durch 1000 geteilt.
        val zeilen = buildString {
            var soc = 43
            for (i in 0 until 20) {
                append("19.08.2026;17:%02d:13;33,4;5.156;%d;4.031;1\n".format(i + 40, soc))
                if (i % 4 == 3) soc++
            }
        }
        val befund = Stromreparatur.pruefen("schnell.csv", zeilen)
        assertEquals(0, befund.betroffen)
        assertFalse(befund.reparierbar)
    }

    @Test
    fun `ohne die Ganzzahl-Signatur wird nichts angefasst`() {
        // Ein Geraet mit echter Mikroampere-Aufloesung liefert auch bei den
        // kaputten Werten Nachkommastellen. Dann trennt nichts mehr die Faelle,
        // und die Datei muss unberuehrt bleiben.
        val zeilen = buildString {
            for (i in 0 until 20) {
                append("19.08.2026;17:%02d:13;33,4;-7.123;80;4.031;0\n".format(i + 10))
            }
        }
        val befund = Stromreparatur.pruefen("mikro.csv", zeilen)
        assertFalse(befund.reparierbar)
        assertTrue(befund.grund.contains("Signatur"))
    }

    @Test
    fun `die Bilanzprobe faengt eine Ueberkorrektur ab`() {
        // Nachgestellt wird der Fehler des ersten Entwurfs: Eine Ladung, deren
        // Strom nach der Korrektur fast verschwindet, waehrend der Ladestand
        // deutlich steigt. Die Probe muss das zurueckweisen -- und zwar an der
        // Untergrenze, denn das Integral wird hier zu klein, nicht zu gross.
        val zeilen = buildString {
            append("--- Start ---\n")
            var soc = 20
            for (i in 0 until 60) {
                // Durchgehend ganzzahlige Werte bei steigendem Ladestand: Nach
                // der Division bleibt nichts uebrig, was die Ladung erklaert.
                append("19.08.2026;%02d:%02d:00;33,4;7;%d;4.031;0\n".format(
                    10 + i / 60, i % 60, soc,
                ))
                if (i % 2 == 1) soc++
            }
        }
        val befund = Stromreparatur.pruefen("bilanz.csv", zeilen)
        assertFalse("die Datei darf nicht geschrieben werden", befund.reparierbar)
        assertTrue("und der Grund muss die Bilanz nennen", befund.grund.isNotEmpty())
    }

    @Test
    fun `Stromwerte werden wie der Logger formatiert`() {
        assertEquals("-0.007", Stromreparatur.stromText(-0.007))
        assertEquals("0.4", Stromreparatur.stromText(0.4))
        assertEquals("0", Stromreparatur.stromText(0.0))
        assertEquals("5.156", Stromreparatur.stromText(5.156))
    }
}
