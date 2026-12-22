package de.nico.akku_auswertung

import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Repariert Stromwerte, die um den Faktor 1000 zu gross aufgezeichnet wurden.
 *
 * Die Ursache lag in der Einheitenerkennung: Android gibt den Akkustrom je
 * nach Geraet in Milli- oder Mikroampere zurueck, ohne die Einheit zu nennen.
 * Frueher wurde sie **je Messwert** aus dem Betrag geraten. Das geht gut,
 * solange viel Strom fliesst -- aber genau dann nicht mehr, wenn der
 * Akkuschutz das Laden pausiert: Ein Mikroampere-Geraet meldet dann etwa
 * -3.480, und die Regel las daraus -3,48 A statt -0,00348 A. In der Auswertung
 * standen daraufhin Entladungen von -25 W mitten in einer Ladung.
 *
 * Behoben ist das seit der Umstellung auf eine geraeteweite Erkennung. Die
 * bereits geschriebenen Dateien bleiben aber falsch, und darum geht es hier.
 *
 * ### Warum sich das ueberhaupt zurueckrechnen laesst
 *
 * Weil die falschen Werte eine Signatur tragen. Ein Akku liefert keine 5 A
 * Dauerstrom -- wo ein solcher Wert steht, wurde in Mikroampere gemessen. Der
 * Anker verraet aber mehr als sich selbst: Betroffen ist der ganze Abschnitt,
 * in dem der Ladestand steht, und dort liegen auch die unauffaellig kleinen
 * Werte, die einzeln niemand als falsch erkennen wuerde.
 *
 * Gegengeprueft wird mit der Ladungsbilanz: Das Integral des Stroms ueber eine
 * Ladung muss zur Aenderung des Ladestands passen. Geht sie nach der Korrektur
 * nicht auf, wird die Datei nicht angefasst.
 */
object Stromreparatur {

    /**
     * Ab hier ist ein Akkustrom sicher unmoeglich.
     *
     * Nicht tiefer ansetzen: Das Tablet laedt nachweislich mit bis zu 5,84 A.
     * Eine Grenze bei 5 A haette echte Schnellladestroeme als kaputt markiert
     * und zerstoert.
     */
    const val UNMOEGLICH_A = 6.0

    /** Groesste Luecke, ueber die ein Abschnitt noch zusammenhaengt. */
    const val MAX_LUECKE_MIN = 45.0

    /** Nennkapazitaet fuer die Bilanz -- nur die Groessenordnung zaehlt. */
    const val KAPAZITAET_AH = 5.0

    /**
     * So weit darf die Bilanz nach oben danebenliegen.
     *
     * Die Nennkapazitaet ist nur ueberschlaegig bekannt, deshalb grosszuegig.
     */
    const val BILANZ_TOLERANZ = 4.0

    /**
     * Und so weit nach unten.
     *
     * Die Gegenrichtung ist genauso wichtig und fehlte anfangs: Eine
     * Ueberkorrektur macht das Stromintegral zu **klein**, nicht zu gross.
     * Genau so faellt auf, wenn zu viele Werte durch 1000 geteilt wurden.
     */
    const val BILANZ_UNTERGRENZE = 0.25

    /** Der Ordner, in den die Originale wandern. */
    const val ARCHIV = "Archiv_vor_Stromreparatur"

    private val FORMAT = SimpleDateFormat("dd.MM.yyyy HH:mm:ss", Locale.GERMANY)

    private data class Punkt(
        val zeitMs: Long,
        val strom: Double,
        val soc: Double,
        val teile: List<String>,
        /** Zeilennummer in der Datei. */
        val zeile: Int,
    )

    /** Was eine Pruefung ueber eine Datei ergeben hat. */
    data class Befund(
        val name: String,
        /** Zahl der Messpunkte, deren Wert falsch ist. */
        val betroffen: Int,
        val abschnitte: Int,
        /** Der korrigierte Dateiinhalt, oder null wenn nichts zu tun ist. */
        val inhalt: String?,
        /** Warum nicht korrigiert wird -- leer, wenn alles in Ordnung ist. */
        val grund: String,
    ) {
        val reparierbar: Boolean get() = inhalt != null
    }

    private fun zerlege(zeile: String, nr: Int): Punkt? {
        val teile = zeile.trimEnd().split(";")
        if (teile.size < 5) return null
        val zeit = runCatching { FORMAT.parse(teile[0] + " " + teile[1]) }
            .getOrNull() ?: return null
        val strom = teile[3].trim().replace(",", ".").toDoubleOrNull() ?: return null
        val soc = teile[4].trim().replace(",", ".").toDoubleOrNull() ?: return null
        return Punkt(zeit.time, strom, soc, teile, nr)
    }

    /** Formatiert wie der Logger: bis zu drei Nachkommastellen, ohne Nullen. */
    fun stromText(wert: Double): String {
        var text = String.format(Locale.ROOT, "%.3f", wert)
        if (text.contains(".")) {
            text = text.trimEnd('0')
            if (text.endsWith(".")) text = text.dropLast(1)
        }
        return if (text.isEmpty() || text == "-0") "0" else text
    }

    /**
     * Ist der Wert eine ganze Zahl? Das ist die eigentliche Signatur.
     *
     * Der Treiber liefert ganze Milliampere, also Rohwerte, die Vielfache von
     * 1000 Mikroampere sind. Ein falsch skalierter Wert entsteht als
     * `roh / 1000` und ist damit **immer** ganzzahlig; ein richtiger entsteht
     * als `roh / 1000000` und hat drei Nachkommastellen. Deshalb bleiben 0,403
     * und 5,156 unangetastet, waehrend -7 korrigiert wird.
     */
    private fun ganzzahlig(wert: Double): Boolean =
        Math.abs(wert - Math.round(wert)) < 1e-9

    /**
     * Sucht zusammenhaengende Abschnitte um jeden unmoeglichen Messwert.
     *
     * Der unmoegliche Wert ist nur der Anker. Ausgedehnt wird, solange der
     * Ladestand steht und die Aufzeichnung nicht abreisst -- denn beides
     * zusammen heisst: derselbe Zustand, also dieselbe Einheit.
     *
     * Innerhalb des Abschnitts wird trotzdem nicht alles angefasst, sondern
     * nur, was [ganzzahlig] ist. Der erste Entwurf tat das nicht und hat dabei
     * richtige Werte zerstoert: Ein Ladestand von 100 % steht stundenlang, und
     * in diesem Abschnitt liegen neben den kaputten Pausenwerten auch die
     * korrekten Erhaltungsstroeme um 0,4 A. Aus 0,403 wurde 0.
     */
    private fun abschnitte(punkte: List<Punkt>): List<IntRange> {
        val treffer = mutableListOf<IntRange>()
        var i = 0
        while (i < punkte.size) {
            if (Math.abs(punkte[i].strom) < UNMOEGLICH_A ||
                !ganzzahlig(punkte[i].strom)
            ) {
                i++
                continue
            }
            val soc = punkte[i].soc
            var von = i
            while (von > 0) {
                val vorher = punkte[von - 1]
                if (vorher.soc != soc) break
                if (luecke(vorher, punkte[von]) > MAX_LUECKE_MIN) break
                von--
            }
            var bis = i
            while (bis + 1 < punkte.size) {
                val danach = punkte[bis + 1]
                if (danach.soc != soc) break
                if (luecke(punkte[bis], danach) > MAX_LUECKE_MIN) break
                bis++
            }
            treffer.add(von..bis)
            i = bis + 1
        }

        val vereinigt = mutableListOf<IntArray>()
        for (bereich in treffer) {
            val letzter = vereinigt.lastOrNull()
            if (letzter != null && bereich.first <= letzter[1] + 1) {
                letzter[1] = maxOf(letzter[1], bereich.last)
            } else {
                vereinigt.add(intArrayOf(bereich.first, bereich.last))
            }
        }
        return vereinigt.map { it[0]..it[1] }
    }

    private fun luecke(a: Punkt, b: Punkt): Double =
        (b.zeitMs - a.zeitMs) / 60000.0

    /**
     * Prueft je Ladung, ob die Ladungsbilanz aufgeht.
     *
     * Gesucht ist ein Faktor 1000 -- deshalb genuegt eine grobe Probe: Das
     * Vorzeichen muss stimmen, und der Betrag darf um ein Vielfaches daneben
     * liegen, aber nicht um Groessenordnungen. Die Nennkapazitaet ist nur
     * ueberschlaegig bekannt, ein enger Vergleich waere Scheingenauigkeit.
     */
    private fun probe(punkte: List<Punkt>, ladungen: List<IntRange>): String {
        val schlecht = mutableListOf<String>()
        for (ladung in ladungen) {
            if (ladung.last - ladung.first < 10) continue
            var geflossen = 0.0
            for (k in ladung.first until ladung.last) {
                val dt = (punkte[k + 1].zeitMs - punkte[k].zeitMs) / 3600000.0
                // Laengere Luecken sagen nichts ueber den Strom dazwischen aus.
                if (dt > 0 && dt < 1) geflossen += punkte[k].strom * dt
            }
            val erwartet =
                (punkte[ladung.last].soc - punkte[ladung.first].soc) / 100 * KAPAZITAET_AH
            if (Math.abs(erwartet) < 0.2) continue
            val verhaeltnis = Math.abs(geflossen) / Math.abs(erwartet)
            val vorzeichenPasst = (geflossen >= 0) == (erwartet >= 0)
            if (!vorzeichenPasst ||
                verhaeltnis > BILANZ_TOLERANZ ||
                verhaeltnis < BILANZ_UNTERGRENZE
            ) {
                val wann = Date(punkte[ladung.first].zeitMs)
                schlecht.add(
                    String.format(
                        Locale.GERMANY,
                        "%td.%tm. %tR: %+.2f statt %+.2f Ah",
                        wann, wann, wann, geflossen, erwartet,
                    ),
                )
            }
        }
        return schlecht.take(2).joinToString("; ")
    }

    /**
     * Zerlegt eine Datei anhand der Markerzeilen in einzelne Ladungen.
     *
     * Leerlaufdateien tragen keine Marker -- dort ist die ganze Datei ein
     * Strom, und die Bilanzprobe entfaellt mangels abgegrenzter Ladung.
     */
    private fun ladungen(zeilen: List<String>, punkte: List<Punkt>): List<IntRange> {
        val grenzen = mutableListOf<IntRange>()
        var start = 0
        for (k in punkte.indices) {
            val vonZeile = if (k == 0) 0 else punkte[k - 1].zeile + 1
            val markerDavor = (vonZeile until punkte[k].zeile)
                .any { zeilen[it].startsWith("---") }
            if (markerDavor && k > start) {
                grenzen.add(start..(k - 1))
                start = k
            }
        }
        if (punkte.size - 1 > start) grenzen.add(start..(punkte.size - 1))
        return grenzen
    }

    /**
     * Prueft eine Datei und liefert bei Bedarf den korrigierten Inhalt.
     *
     * Reine Funktion ueber Text -- absichtlich ohne Android-Bezug, damit sich
     * genau der heikle Teil im Test durchrechnen laesst, statt auf einem
     * Geraet zu raten.
     */
    fun pruefen(name: String, inhalt: String): Befund {
        val zeilen = inhalt.split("\n").map { it.trimEnd() }
        val punkte = zeilen.mapIndexedNotNull { nr, z -> zerlege(z, nr) }
        if (punkte.isEmpty()) return Befund(name, 0, 0, null, "")

        // Signaturpruefung. Traegt die Datei grosse Werte, die **nicht**
        // ganzzahlig sind, liefert der Treiber echte Mikroampere-Aufloesung.
        // Dann trennt die Ganzzahligkeit die Faelle nicht mehr, und ohne ein
        // sicheres Merkmal wird nichts angefasst.
        val grosseNichtGanze = punkte.count {
            Math.abs(it.strom) >= UNMOEGLICH_A && !ganzzahlig(it.strom)
        }
        if (grosseNichtGanze > 0) {
            return Befund(
                name, 0, 0, null,
                "Signatur passt nicht ($grosseNichtGanze große Werte mit " +
                    "Nachkommastellen)",
            )
        }

        val bereiche = abschnitte(punkte)
        if (bereiche.isEmpty()) return Befund(name, 0, 0, null, "")

        val korrigiert = punkte.toMutableList()
        var betroffen = 0
        for (bereich in bereiche) {
            for (k in bereich) {
                if (korrigiert[k].strom == 0.0) continue
                if (!ganzzahlig(korrigiert[k].strom)) continue
                korrigiert[k] = korrigiert[k].copy(strom = korrigiert[k].strom / 1000)
                betroffen++
            }
        }
        if (betroffen == 0) return Befund(name, 0, 0, null, "")

        // Ohne Markerzeilen gibt es keine abgegrenzte Ladung -- und ohne die
        // keine Ladungsbilanz. Dort traegt allein die Ankerregel: Ein Akku
        // liefert keine 5 A, und der Abschnitt endet, sobald sich der
        // Ladestand bewegt.
        if (zeilen.any { it.startsWith("---") }) {
            val grund = probe(korrigiert, ladungen(zeilen, punkte))
            if (grund.isNotEmpty()) {
                return Befund(name, betroffen, bereiche.size, null, grund)
            }
        }

        val neu = zeilen.toMutableList()
        for (k in punkte.indices) {
            if (korrigiert[k].strom == punkte[k].strom) continue
            val teile = punkte[k].teile.toMutableList()
            teile[3] = stromText(korrigiert[k].strom)
            neu[punkte[k].zeile] = teile.joinToString(";")
        }
        return Befund(name, betroffen, bereiche.size, neu.joinToString("\n"), "")
    }
}
