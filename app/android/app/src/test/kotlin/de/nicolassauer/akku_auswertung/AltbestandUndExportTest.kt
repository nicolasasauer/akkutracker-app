package de.nico.akku_auswertung

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.util.Calendar

/**
 * Prueft die beiden Uebergaenge zwischen CSV und Datenbank, die ohne Geraet
 * pruefbar sind: das Zuruecklesen alter Zeilen ([Altbestand.zeile]) und den
 * Aufbau der Exportdateien ([CsvExport.Inhalt]).
 */
class AltbestandUndExportTest {

    private fun zeit(j: Int, m: Int, t: Int, h: Int, min: Int, s: Int): Long =
        Calendar.getInstance().apply {
            clear()
            set(j, m - 1, t, h, min, s)
        }.timeInMillis

    private fun werte(temp: Double, strom: Double, soc: Int, spannung: Double? = null, an: Boolean? = null) =
        Akkuwerte(temp, strom, soc, spannung, Verbindung.KABEL, null, null, an)

    @Test
    fun `liest eine Zeile im Altformat`() {
        val z = Altbestand.zeile("18.11.2025;18:59:11;34,1;-1.425;14")!!
        assertEquals(zeit(2025, 11, 18, 18, 59, 11), z.zeitMs)
        assertEquals(34.1, z.temp, 1e-9)
        assertEquals(-1.425, z.strom, 1e-9)
        assertEquals(14.0, z.soc, 1e-9)
        assertNull(z.spannung)
        assertNull(z.bildschirm)
    }

    @Test
    fun `Rundlauf ueber CsvSchreiber`() {
        val zeitMs = zeit(2026, 8, 15, 1, 41, 5)
        val zeile = CsvSchreiber.zeile(werte(31.2, 0.9, 60, 3.912, true), zeitMs)
        val z = Altbestand.zeile(zeile)!!
        assertEquals(zeitMs, z.zeitMs)
        assertEquals(31.2, z.temp, 1e-9)
        assertEquals(3.912, z.spannung!!, 1e-9)
        assertEquals(true, z.bildschirm)
        assertEquals(zeile, CsvSchreiber.zeile(werte(z.temp, z.strom, z.soc.toInt(), z.spannung, z.bildschirm), z.zeitMs))
    }

    @Test
    fun `verwirft kaputte Zeilen`() {
        assertNull(Altbestand.zeile(CsvSchreiber.MARKER))
        assertNull(Altbestand.zeile("18.11.2025;18:59:11;abc;-1.425;14"))
        assertNull(Altbestand.zeile(""))
    }

    @Test
    fun `Export setzt den Marker nur in die erste Monatsdatei`() {
        val inhalt = CsvExport.Inhalt()
        inhalt.ladung(
            2,
            listOf(
                CsvSchreiber.zeile(werte(30.0, 1.0, 50), zeit(2026, 6, 30, 23, 59, 30)),
                CsvSchreiber.zeile(werte(30.5, 1.0, 51), zeit(2026, 7, 1, 0, 0, 0)),
            ),
        )
        val juni = inhalt.dateien["ChargingLog_2_06_2026.csv"].toString().lines()
        val juli = inhalt.dateien["ChargingLog_2_07_2026.csv"].toString().lines()
        assertEquals(CsvSchreiber.MARKER, juni[0])
        assertEquals("01.07.2026;0:00:00;30,5;1;51", juli[0])
        assertEquals(2, inhalt.zeilen)
    }

    @Test
    fun `zwei Ladungen im selben Monat landen nacheinander in einer Datei`() {
        val inhalt = CsvExport.Inhalt()
        inhalt.ladung(1, listOf(CsvSchreiber.zeile(werte(30.0, 1.0, 50), zeit(2026, 7, 2, 8, 0, 0))))
        inhalt.ladung(1, listOf(CsvSchreiber.zeile(werte(31.0, 1.0, 60), zeit(2026, 7, 3, 8, 0, 0))))
        val zeilen = inhalt.dateien["ChargingLog_1_07_2026.csv"].toString().trim().lines()
        assertEquals(listOf(CsvSchreiber.MARKER, zeilen[1], CsvSchreiber.MARKER, zeilen[3]), zeilen)
        assertEquals(1, inhalt.dateien.size)
    }
}
