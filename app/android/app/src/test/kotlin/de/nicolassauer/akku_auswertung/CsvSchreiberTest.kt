package de.nico.akku_auswertung

import org.junit.Assert.assertEquals
import org.junit.Test
import java.util.Calendar

/**
 * Prueft, dass der Schreiber exakt das Format der bestehenden Dateien erzeugt.
 *
 * Die Erwartungswerte sind **echte Zeilen aus den vorhandenen ChargingLog-
 * Dateien**. Weicht der Schreiber davon ab, kann die Auswertung die selbst
 * geschriebenen Dateien nicht mehr wie die alten lesen — und das faellt sonst
 * erst Wochen spaeter bei der Auswertung auf.
 */
class CsvSchreiberTest {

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

    private fun werte(
        temperatur: Double,
        strom: Double,
        ladestand: Int,
        spannung: Double? = null,
        bildschirm: Boolean? = null,
    ) = Akkuwerte(
        temperaturC = temperatur,
        stromA = strom,
        ladestandProzent = ladestand,
        spannungV = spannung,
        verbindung = Verbindung.KABELLOS,
        stromRoh = null,
        spannungRoh = null,
        bildschirmAn = bildschirm,
    )

    @Test
    fun `erzeugt eine Zeile wie im bestehenden Format`() {
        // Original aus ChargingLog_1_11_2025.csv
        assertEquals(
            "18.11.2025;18:59:11;34,1;-1.425;14",
            CsvSchreiber.zeile(
                werte(34.1, -1.425, 14),
                zeitpunkt(2025, 11, 18, 18, 59, 11),
            ),
        )
    }

    @Test
    fun `schreibt die Stunde ohne fuehrende Null`() {
        // Original aus ChargingLog_5_07_2026.csv — dort steht "1:43:37"
        assertEquals(
            "01.07.2026;1:43:37;36,8;0.871;14",
            CsvSchreiber.zeile(
                werte(36.8, 0.871, 14),
                zeitpunkt(2026, 7, 1, 1, 43, 37),
            ),
        )
    }

    @Test
    fun `haengt keine ueberfluessigen Nullen an den Strom`() {
        // Original aus ChargingLog_1_11_2025.csv: "0.8", nicht "0.800"
        assertEquals(
            "18.11.2025;19:02:44;33,6;0.8;15",
            CsvSchreiber.zeile(
                werte(33.6, 0.8, 15),
                zeitpunkt(2025, 11, 18, 19, 2, 44),
            ),
        )
        // Original aus ChargingLog_2_06_2026.csv: "-0.05"
        assertEquals(
            "30.06.2026;23:59:48;42,4;-0.05;21",
            CsvSchreiber.zeile(
                werte(42.4, -0.05, 21),
                zeitpunkt(2026, 6, 30, 23, 59, 48),
            ),
        )
    }

    @Test
    fun `haengt die Spannung als sechste Spalte an`() {
        assertEquals(
            "14.08.2026;1:22:03;40,5;0.885;71;4.072",
            CsvSchreiber.zeile(
                werte(40.5, 0.885, 71, spannung = 4.072),
                zeitpunkt(2026, 8, 14, 1, 22, 3),
            ),
        )
    }

    @Test
    fun `haengt den Bildschirmzustand als siebte Spalte an`() {
        assertEquals(
            "14.08.2026;1:22:03;40,5;0.885;71;4.072;1",
            CsvSchreiber.zeile(
                werte(40.5, 0.885, 71, spannung = 4.072, bildschirm = true),
                zeitpunkt(2026, 8, 14, 1, 22, 3),
            ),
        )
        assertEquals(
            "14.08.2026;1:22:33;40,5;0.885;71;4.072;0",
            CsvSchreiber.zeile(
                werte(40.5, 0.885, 71, spannung = 4.072, bildschirm = false),
                zeitpunkt(2026, 8, 14, 1, 22, 33),
            ),
        )
    }

    @Test
    fun `laesst die siebte Spalte weg wenn die sechste fehlt`() {
        // Ohne Spannung waere nicht erkennbar, welche Groesse in der sechsten
        // Spalte steht — dann lieber gar keine siebte.
        assertEquals(
            "14.08.2026;1:22:03;40,5;0.885;71",
            CsvSchreiber.zeile(
                werte(40.5, 0.885, 71, bildschirm = true),
                zeitpunkt(2026, 8, 14, 1, 22, 3),
            ),
        )
    }

    @Test
    fun `kuerzt Zahlen korrekt`() {
        assertEquals("0.8", CsvSchreiber.ohneNullen(0.8))
        assertEquals("1.36", CsvSchreiber.ohneNullen(1.36))
        assertEquals("0.975", CsvSchreiber.ohneNullen(0.975))
        assertEquals("-1.425", CsvSchreiber.ohneNullen(-1.425))
        assertEquals("-0.05", CsvSchreiber.ohneNullen(-0.05))
        assertEquals("1", CsvSchreiber.ohneNullen(1.0))
        assertEquals("0", CsvSchreiber.ohneNullen(0.0))
    }

    @Test
    fun `teilt eine Session am Monatswechsel auf zwei Dateien`() {
        // Der Fall, der in den Bestandsdaten mehrfach vorkommt: Die Ladung
        // laeuft ueber Mitternacht des Monatsersten.
        val zeilen = listOf(
            "30.06.2026;23:59:18;42,4;0.867;21",
            "30.06.2026;23:59:48;42,4;-0.05;21",
            "01.07.2026;0:00:18;43,1;0.657;21",
            "01.07.2026;0:00:49;43,5;0.433;21",
        )
        val gruppen = CsvSchreiber.gruppiereNachMonat(2, zeilen)

        assertEquals(2, gruppen.size)
        assertEquals("ChargingLog_2_06_2026.csv", gruppen[0].first)
        assertEquals(2, gruppen[0].second.size)
        assertEquals("ChargingLog_2_07_2026.csv", gruppen[1].first)
        assertEquals(2, gruppen[1].second.size)
    }

    @Test
    fun `bildet den Dateinamen inklusive zweistelliger Ladeart`() {
        assertEquals(
            "ChargingLog_10_08_2026.csv",
            CsvSchreiber.dateiname(10, zeitpunkt(2026, 8, 14, 1, 0, 0)),
        )
        assertEquals(
            "ChargingLog_2_11_2025.csv",
            CsvSchreiber.dateiname(2, zeitpunkt(2025, 11, 3, 9, 0, 0)),
        )
    }

    @Test
    fun `bildet den Namen der Leerlaufdatei ohne Ladeart`() {
        assertEquals(
            "Ruhe_08_2026.csv",
            CsvSchreiber.ruheDateiname(zeitpunkt(2026, 8, 14, 1, 0, 0)),
        )
    }

    @Test
    fun `teilt auch Leerlaufzeilen am Monatswechsel auf`() {
        val zeilen = listOf(
            "31.08.2026;23:58:00;28,4;-0.31;77;3.9;0",
            "01.09.2026;0:03:00;28,1;-0.29;77;3.9;0",
        )
        val gruppen = CsvSchreiber.gruppiereNachMonat(zeilen) { monat, jahr ->
            "Ruhe_${monat}_$jahr.csv"
        }

        assertEquals(2, gruppen.size)
        assertEquals("Ruhe_08_2026.csv", gruppen[0].first)
        assertEquals("Ruhe_09_2026.csv", gruppen[1].first)
    }
}
