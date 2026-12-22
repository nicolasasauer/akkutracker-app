package de.nico.akku_auswertung

import org.junit.Assert.assertEquals
import org.junit.Test
import java.util.Calendar

/**
 * Prueft Formatierung und Dateinamen des Ladeorts.
 *
 * Wie bei [CsvSchreiberTest]: Die Zeile muss zum Rest des Dateiformats passen
 * (Datum, Stunde ohne fuehrende Null), auch wenn Breite/Laenge/Genauigkeit
 * neue, app-eigene Felder ohne historisches Vorbild sind.
 */
class StandortSchreiberTest {

    private fun zeitpunkt(
        jahr: Int,
        monat: Int,
        tag: Int,
        stunde: Int,
        minute: Int,
        sekunde: Int,
    ): Long = Calendar.getInstance().apply {
        clear()
        set(jahr, monat - 1, tag, stunde, minute, sekunde)
    }.timeInMillis

    @Test
    fun `erzeugt eine Zeile mit Breite, Laenge, Genauigkeit und Ladeart`() {
        assertEquals(
            "18.11.2025;18:59:11;52.520008;13.404954;18;1",
            StandortSchreiber.zeile(
                breite = 52.520008,
                laenge = 13.404954,
                genauigkeitM = 18.0f,
                ladeart = 1,
                zeitMs = zeitpunkt(2025, 11, 18, 18, 59, 11),
            ),
        )
    }

    @Test
    fun `schreibt die Stunde ohne fuehrende Null`() {
        assertEquals(
            "01.07.2026;1:43:37;48.100000;11.600000;42;4",
            StandortSchreiber.zeile(
                breite = 48.1,
                laenge = 11.6,
                genauigkeitM = 42.0f,
                ladeart = 4,
                zeitMs = zeitpunkt(2026, 7, 1, 1, 43, 37),
            ),
        )
    }

    @Test
    fun `rundet die Genauigkeit auf ganze Meter`() {
        assertEquals(
            "14.08.2026;1:22:03;0.000000;0.000000;7;10",
            StandortSchreiber.zeile(
                breite = 0.0,
                laenge = 0.0,
                genauigkeitM = 7.4f,
                ladeart = 10,
                zeitMs = zeitpunkt(2026, 8, 14, 1, 22, 3),
            ),
        )
    }

    @Test
    fun `bildet den Dateinamen ohne Ladeart`() {
        assertEquals(
            "Standorte_08_2026.csv",
            StandortSchreiber.dateiname(zeitpunkt(2026, 8, 14, 1, 0, 0)),
        )
        assertEquals(
            "Standorte_11_2025.csv",
            StandortSchreiber.dateiname(zeitpunkt(2025, 11, 3, 9, 0, 0)),
        )
    }
}
