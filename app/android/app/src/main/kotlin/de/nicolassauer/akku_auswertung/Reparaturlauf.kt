package de.nico.akku_auswertung

import android.content.ContentResolver
import android.content.Context
import android.net.Uri
import android.provider.DocumentsContract

/**
 * Fuehrt die Stromreparatur ueber den freigegebenen Ordner aus.
 *
 * Getrennt von [Stromreparatur], weil dort die Rechnung steht und hier der
 * Umgang mit den Dateien. Nur so laesst sich der heikle Teil ohne Geraet
 * durchpruefen.
 *
 * ### Es geht nichts verloren
 *
 * Das ist die Bedingung, unter der so ein Eingriff ueberhaupt vertretbar ist.
 * Jede Datei wird **erst** unveraendert nach `Archiv_vor_Stromreparatur/`
 * kopiert; schlaegt das fehl, bleibt das Original stehen und die Datei wird
 * uebersprungen. Erst wenn die Kopie liegt, wird ueberschrieben. Wer das
 * Ergebnis nicht mag, kopiert die Dateien aus dem Archiv zurueck.
 *
 * Zusaetzlich haelt die Bilanzprobe in [Stromreparatur.pruefen] Dateien
 * zurueck, bei denen die Korrektur die Ladungsbilanz nicht verbessert -- lieber
 * ein Befund ohne Reparatur als eine Datei, die hinterher anders falsch ist.
 */
object Reparaturlauf {

    /**
     * Holt die Originale aus dem Archiv zurueck.
     *
     * Das Gegenstueck zu [lauf], und es gehoert zwingend dazu: Ein Eingriff in
     * gemessene Daten ist nur vertretbar, wenn er sich zuruecknehmen laesst.
     * Ohne diesen Weg muesste man die Dateien am Rechner von Hand kopieren --
     * genau das, was der Entwicklerbereich ersparen soll.
     *
     * Das Archiv bleibt danach stehen. Es kostet nichts, und wer zweimal
     * zurueckholt, hat immer noch die Originale.
     */
    fun zuruecknehmen(context: Context, ordnerUri: Uri): Ergebnis {
        val resolver = context.contentResolver
        val archiv = vorhandenerArchivOrdner(resolver, ordnerUri)
            ?: return Ergebnis(
                listOf(mapOf("name" to "", "zustand" to "Kein Archiv vorhanden.")),
                0,
                0,
            )

        val ziele = dateien(resolver, ordnerUri).toMap()
        val zeilen = mutableListOf<Map<String, Any?>>()
        var zurueck = 0

        for ((name, quelle) in dateienIn(resolver, ordnerUri, archiv)) {
            if (!name.lowercase().endsWith(".csv")) continue
            val inhalt = runCatching {
                resolver.openInputStream(quelle)?.use {
                    it.readBytes().toString(Charsets.UTF_8)
                }
            }.getOrNull()
            val ziel = ziele[name]

            val zustand = when {
                inhalt == null -> "Archivdatei nicht lesbar"
                ziel == null -> "im Ordner nicht mehr vorhanden"
                !ueberschreiben(resolver, ziel, inhalt) -> "Schreiben fehlgeschlagen"
                else -> {
                    zurueck++
                    Ereignisse.merken("Stromreparatur zurueckgenommen: $name")
                    "zurückgeholt"
                }
            }
            zeilen.add(mapOf("name" to name, "zustand" to zustand))
        }
        return Ergebnis(zeilen, 0, zurueck)
    }

    /** Ergebnis eines Laufs, aufbereitet fuer die Anzeige. */
    data class Ergebnis(
        val zeilen: List<Map<String, Any?>>,
        val betroffen: Int,
        val geschrieben: Int,
    )

    /**
     * Prueft alle CSV-Dateien im Ordner; mit [schreiben] repariert es sie auch.
     */
    fun lauf(context: Context, ordnerUri: Uri, schreiben: Boolean): Ergebnis {
        val resolver = context.contentResolver
        val zeilen = mutableListOf<Map<String, Any?>>()
        var betroffen = 0
        var geschrieben = 0

        for ((name, uri) in dateien(resolver, ordnerUri)) {
            if (!name.lowercase().endsWith(".csv")) continue
            val inhalt = runCatching {
                resolver.openInputStream(uri)?.use { it.readBytes().toString(Charsets.UTF_8) }
            }.getOrNull() ?: continue

            val befund = Stromreparatur.pruefen(name, inhalt)
            if (befund.betroffen == 0) continue
            betroffen += befund.betroffen

            var zustand = when {
                !befund.reparierbar -> "Bilanzprobe schlägt fehl"
                !schreiben -> "wäre reparierbar"
                else -> "repariert"
            }

            if (schreiben && befund.reparierbar) {
                // Reihenfolge ist hier alles: erst sichern, dann ueberschreiben.
                if (!archivieren(context, ordnerUri, name, inhalt)) {
                    zustand = "Archivieren fehlgeschlagen, nicht angefasst"
                } else if (!ueberschreiben(resolver, uri, befund.inhalt!!)) {
                    zustand = "Schreiben fehlgeschlagen, Original im Archiv"
                } else {
                    geschrieben++
                    Ereignisse.merken(
                        "Strom repariert: $name, ${befund.betroffen} Punkte",
                    )
                }
            }

            zeilen.add(
                mapOf(
                    "name" to name,
                    "betroffen" to befund.betroffen,
                    "abschnitte" to befund.abschnitte,
                    "zustand" to zustand,
                    "grund" to befund.grund,
                ),
            )
        }
        return Ergebnis(zeilen, betroffen, geschrieben)
    }

    /**
     * Listet die Dateien im freigegebenen Ordner selbst.
     */
    private fun dateien(
        resolver: ContentResolver,
        baumUri: Uri,
    ): List<Pair<String, Uri>> =
        kinder(resolver, baumUri, DocumentsContract.getTreeDocumentId(baumUri))

    /**
     * Listet die Dateien in einem **Unterordner** des Baums.
     *
     * Getrennt von [dateien], und daran haengt mehr, als es aussieht: Der
     * erste Entwurf hat auch fuer den Archivordner `getTreeDocumentId`
     * benutzt. Das liefert aber immer die Wurzel des Baums, nicht den
     * uebergebenen Ordner -- die Pruefung "liegt die Datei schon im Archiv?"
     * sah damit den Hauptordner, fand die Datei dort natuerlich, uebersprang
     * das Archivieren und gab trotzdem Erfolg zurueck. Das Original wurde
     * ueberschrieben, ohne dass eine Sicherung existierte.
     */
    private fun dateienIn(
        resolver: ContentResolver,
        baumUri: Uri,
        ordnerUri: Uri,
    ): List<Pair<String, Uri>> =
        kinder(resolver, baumUri, DocumentsContract.getDocumentId(ordnerUri))

    private fun kinder(
        resolver: ContentResolver,
        baumUri: Uri,
        elternId: String,
    ): List<Pair<String, Uri>> {
        val kinder = DocumentsContract.buildChildDocumentsUriUsingTree(baumUri, elternId)
        val aus = mutableListOf<Pair<String, Uri>>()
        runCatching {
            resolver.query(
                kinder,
                arrayOf(
                    DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                ),
                null,
                null,
                null,
            )?.use { zeiger ->
                while (zeiger.moveToNext()) {
                    aus.add(
                        zeiger.getString(1) to DocumentsContract.buildDocumentUriUsingTree(
                            baumUri,
                            zeiger.getString(0),
                        ),
                    )
                }
            }
        }
        return aus.sortedBy { it.first }
    }

    /**
     * Legt das Original als Kopie im Archivordner ab.
     *
     * Kopieren statt verschieben: Ein Verschieben ueber SAF ist nicht bei
     * jedem Anbieter moeglich, und die Datei muss ohnehin am Platz bleiben --
     * die Aufzeichnung schreibt weiter hinein.
     */
    private fun archivieren(
        context: Context,
        ordnerUri: Uri,
        name: String,
        inhalt: String,
    ): Boolean {
        val resolver = context.contentResolver
        val archiv = archivOrdner(resolver, ordnerUri) ?: return false
        // Eine schon vorhandene Archivdatei bleibt, wie sie ist: Sie ist das
        // aelteste Original. Ein zweiter Lauf darf sie nicht durch die bereits
        // reparierte Fassung ersetzen.
        if (dateienIn(resolver, ordnerUri, archiv).any { it.first == name }) return true

        return runCatching {
            val ziel = DocumentsContract.createDocument(
                resolver,
                archiv,
                "text/csv",
                name,
            ) ?: return false
            resolver.openOutputStream(ziel, "wt")?.use {
                it.write(inhalt.toByteArray(Charsets.UTF_8))
            } ?: return false
            true
        }.getOrDefault(false)
    }

    /** Sucht den Archivordner, ohne ihn anzulegen. */
    private fun vorhandenerArchivOrdner(
        resolver: ContentResolver,
        ordnerUri: Uri,
    ): Uri? {
        val ordnerId = DocumentsContract.getTreeDocumentId(ordnerUri)
        val kinder = DocumentsContract.buildChildDocumentsUriUsingTree(ordnerUri, ordnerId)
        runCatching {
            resolver.query(
                kinder,
                arrayOf(
                    DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                    DocumentsContract.Document.COLUMN_MIME_TYPE,
                ),
                null,
                null,
                null,
            )?.use { zeiger ->
                while (zeiger.moveToNext()) {
                    val istOrdner =
                        zeiger.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR
                    if (istOrdner && zeiger.getString(1) == Stromreparatur.ARCHIV) {
                        return DocumentsContract.buildDocumentUriUsingTree(
                            ordnerUri,
                            zeiger.getString(0),
                        )
                    }
                }
            }
        }
        return null
    }

    private fun archivOrdner(resolver: ContentResolver, ordnerUri: Uri): Uri? {
        vorhandenerArchivOrdner(resolver, ordnerUri)?.let { return it }
        val ordnerId = DocumentsContract.getTreeDocumentId(ordnerUri)
        val elternUri = DocumentsContract.buildDocumentUriUsingTree(ordnerUri, ordnerId)
        return runCatching {
            DocumentsContract.createDocument(
                resolver,
                elternUri,
                DocumentsContract.Document.MIME_TYPE_DIR,
                Stromreparatur.ARCHIV,
            )
        }.getOrNull()
    }

    private fun ueberschreiben(
        resolver: ContentResolver,
        uri: Uri,
        inhalt: String,
    ): Boolean = runCatching {
        // "wt" kuerzt die Datei vorher -- ohne das blieben Reste der
        // laengeren alten Fassung stehen.
        resolver.openOutputStream(uri, "wt")?.use {
            it.write(inhalt.toByteArray(Charsets.UTF_8))
        } ?: return false
        true
    }.getOrDefault(false)
}
