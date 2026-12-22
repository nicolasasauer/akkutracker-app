package de.nico.akku_auswertung

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/**
 * Prueft die Umrechnung der Rohwerte, die Android ohne Einheit liefert.
 *
 * Die Stromumrechnung hatte einen Fehler, der echte Daten verfaelscht hat:
 * Ein Geraet, das Mikroampere meldet, ergab bei kleinen Stroemen Werte um
 * Faktor 1000 zu gross — aus -6 mA wurden -6 A und damit rund -25 W. Sichtbar
 * wurde das an einem Tablet, das den Ladestand bei 85 % haelt.
 */
class AkkuLeserTest {

    private val milli = 0 // noch kein grosser Betrag gesehen
    private val mikro = 1_500_000 // ein Ladevorgang hat die Einheit verraten

    @Test
    fun `Milliampere-Geraet wie das Galaxy S23`() {
        // Nachgemessen: roh 666 entspricht 0,666 A.
        assertEquals(0.666, AkkuLeser.inAmpere(666, milli), 1e-9)
        assertEquals(-1.425, AkkuLeser.inAmpere(-1425, milli), 1e-9)
    }

    @Test
    fun `Mikroampere-Geraet bei vollem Ladestrom`() {
        assertEquals(1.5, AkkuLeser.inAmpere(1_500_000, mikro), 1e-9)
        assertEquals(-0.85, AkkuLeser.inAmpere(-850_000, mikro), 1e-9)
    }

    @Test
    fun `kleiner Strom auf einem Mikroampere-Geraet`() {
        // Der Fall, der die Daten verfaelscht hat: Frueher kam hier -6 A
        // heraus, weil die Entscheidung am einzelnen Wert haing.
        assertEquals(-0.006, AkkuLeser.inAmpere(-6000, mikro), 1e-9)
        assertEquals(-0.012, AkkuLeser.inAmpere(-12000, mikro), 1e-9)
        assertEquals(0.0, AkkuLeser.inAmpere(0, mikro), 1e-9)
    }

    @Test
    fun `die Schwelle liegt bei fuenfzehn Ampere`() {
        // 15.000 Milliampere waeren 15 A — das liefert kein Akku, also kann
        // die Einheit oberhalb nur Mikroampere sein.
        assertEquals(20.0, AkkuLeser.inAmpere(20_000, AkkuLeser.MIKRO_SCHWELLE), 1e-9)
        assertEquals(
            0.02,
            AkkuLeser.inAmpere(20_000, AkkuLeser.MIKRO_SCHWELLE + 1),
            1e-9,
        )
    }

    @Test
    fun `Spannung wird an ihrem Wertebereich erkannt`() {
        // Anders als beim Strom ist die Spannung nie nahe null, deshalb
        // genuegen hier feste Baender.
        assertEquals(4.072, AkkuLeser.inVolt(4072)!!, 1e-9)
        assertEquals(4.072, AkkuLeser.inVolt(4_072_000)!!, 1e-9)
        assertEquals(4.0, AkkuLeser.inVolt(4)!!, 1e-9)
        assertNull(AkkuLeser.inVolt(0))
        assertNull(AkkuLeser.inVolt(99_999))
    }
}
