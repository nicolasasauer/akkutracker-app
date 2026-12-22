package de.nico.akku_auswertung

import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.location.Location
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper

/**
 * Vordergrunddienst, der Ladungen und den Leerlauf aufzeichnet.
 *
 * ### Aufgaben
 *
 *  * **Antrieb:** Beim Laden misst ein Takt alle 30 s, weil der Ladestrom aus
 *    dem `BatteryManager` gepollt werden muss. Im Leerlauf treibt
 *    `ACTION_BATTERY_CHANGED` (den Android ohnehin sendet), dazu ein Puls
 *    alle 5 min als Untergrenze. Ob ein Leerlaufpunkt geschrieben wird,
 *    entscheidet [RuheSchreiber.schreiben].
 *  * **Speichern:** Jeder Punkt geht sofort als Zeile in die [Datenbank].
 *    Journal und Puffer der CSV-Zeit sind damit ueberfluessig — ein Insert
 *    ueberlebt einen Absturz, und eine nach einem Abraeumen offene Ladung
 *    schliesst [Datenbank.offeneLadungenSchliessen] beim naechsten Start.
 *  * **Melden:** Benachrichtigungen baut [Meldungen], an die Oberflaeche geht
 *    alles ueber [Livestrom].
 *
 * Einstellungen liest der Dienst bei Bedarf aus [Einstellungen] — es gibt
 * keine Kopie mehr, die veralten koennte.
 *
 * ### Warum der Dienst so gebaut ist
 *
 *  * Typ `specialUse`, nicht `dataSync`: Letzterer darf seit API 35 nur noch
 *    sechs Stunden pro Tag laufen.
 *  * Dauerhaft laufend statt Start beim Anstecken: Android blockiert das
 *    Starten eines Vordergrunddienstes aus dem Hintergrund.
 *  * Datenbankzugriffe laufen auf dem Hauptthread. Ein einzelner Insert in
 *    eine WAL-Datenbank dauert unter einer Millisekunde; der teure Teil der
 *    CSV-Zeit war der Weg ueber das Storage Access Framework, und den gibt es
 *    hier nicht mehr.
 */
class LoggingService : Service() {

    private val leser by lazy { AkkuLeser(applicationContext) }
    private val standortleser by lazy { Standortleser(applicationContext) }
    private val db by lazy { Datenbank.von(this) }
    private val einstellungen by lazy { Einstellungen(this) }
    private lateinit var meldungen: Meldungen
    private val takt = Handler(Looper.getMainLooper())
    private val eckdaten = Eckdaten()

    /** Zuletzt geschriebener Leerlaufpunkt — Grundlage der Schreibregel. */
    private var ruheStand: RuheSchreiber.Stand? = null

    /** Zuletzt gesehener Anschlusszustand, um Aenderungen im Broadcast zu erkennen. */
    private var zuletztAngeschlossen: Boolean? = null

    /** Kennung der zuletzt gezeichneten Dauermeldung. */
    private var letzteAnzeige: String? = null

    private val stromEmpfaenger = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            // Sofort reagieren — sonst faengt eine Ladung bis zu 30 s zu spaet an.
            messen()
        }
    }

    /** Antrieb im Leerlauf: Die Temperatur steht im Broadcast, Ablesen ist kostenlos. */
    private val akkuEmpfaenger = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent == null || !laeuft) return
            val angeschlossen = intent.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) != 0
            if (zuletztAngeschlossen != angeschlossen) {
                messen()
                return
            }
            val zehntel = intent.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, Int.MIN_VALUE)
                .takeIf { it != Int.MIN_VALUE } ?: return
            warnungPruefen(zehntel / 10.0)
            ruheTakt(zehntel / 10.0)
        }
    }

    private val messschleife = Runnable { messen() }
    private val ruhePuls = Runnable { messen() }

    /**
     * Sekundentakt fuer das Ladedashboard, nur waehrend einer Ladung. Fuellt
     * [feinpuffer] im Arbeitsspeicher; in die Datenbank geht weiterhin nur
     * alle 30 s ein Punkt. Kostet praktisch nichts: Das Geraet haengt am
     * Strom, und Doze greift beim Laden ohnehin nicht.
     */
    private val feinTakt = object : Runnable {
        override fun run() {
            if (aktiveLadung == null) return
            val werte = leser.lesen()
            val temp = werte.temperaturC
            val strom = werte.stromA
            val soc = werte.ladestandProzent
            if (temp != null && strom != null && soc != null) {
                feinpuffer.hinzufuegen(
                    System.currentTimeMillis(),
                    temp,
                    strom,
                    soc.toDouble(),
                    werte.spannungV,
                )
            }
            takt.postDelayed(this, FEIN_INTERVALL_MS)
        }
    }

    /**
     * Haelt die Dauermeldung frisch, solange der Bildschirm an ist. Zeigt nur
     * an, schreibt nichts.
     */
    private val anzeigePuls = object : Runnable {
        override fun run() {
            letzteWerte = leser.lesen()
            meldungAktualisieren()
            takt.postDelayed(this, ANZEIGE_INTERVALL_MS)
        }
    }

    private val bildschirmEmpfaenger = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            when (intent?.action) {
                Intent.ACTION_SCREEN_ON -> {
                    bildschirmwechselMerken(true)
                    anzeigepulsAnpassen(true)
                }
                Intent.ACTION_SCREEN_OFF -> {
                    bildschirmwechselMerken(false)
                    anzeigepulsAnpassen(false)
                }
            }
        }
    }

    private fun anzeigepulsAnpassen(bildschirmAn: Boolean) {
        takt.removeCallbacks(anzeigePuls)
        if (laeuft && bildschirmAn) takt.post(anzeigePuls)
    }

    override fun onCreate() {
        super.onCreate()
        instanz = this
        meldungen = Meldungen(this)
        registrieren(
            stromEmpfaenger,
            IntentFilter().apply {
                addAction(Intent.ACTION_POWER_CONNECTED)
                addAction(Intent.ACTION_POWER_DISCONNECTED)
            },
        )
        registrieren(akkuEmpfaenger, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        registrieren(
            bildschirmEmpfaenger,
            IntentFilter().apply {
                addAction(Intent.ACTION_SCREEN_ON)
                addAction(Intent.ACTION_SCREEN_OFF)
            },
        )
    }

    private fun registrieren(empfaenger: BroadcastReceiver, filter: IntentFilter) {
        // Ab Android 13 Pflichtangabe; hier kommen nur Systemmeldungen an.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(empfaenger, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(empfaenger, filter)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            AKTION_STOPP -> {
                beenden()
                return START_NOT_STICKY
            }
            // Knoepfe an Meldungen starten den Dienst ueber startService. Lief
            // er vorher nicht, soll ihn ein Knopf auch nicht zum Leben erwecken.
            AKTION_NACHFRAGE_WEG, AKTION_LADEART -> {
                meldungen.nachfrageWeg()
                if (intent.action == AKTION_LADEART) {
                    ladeartWechseln(intent.getIntExtra(EXTRA_LADEART, 0))
                }
                if (!laeuft) {
                    stopSelf()
                    return START_NOT_STICKY
                }
                return START_STICKY
            }
        }
        return regulaererStart()
    }

    private fun regulaererStart(): Int {
        meldungen.vordergrund(stand())
        if (!laeuft) {
            // Nur beim echten Start, nicht wenn die Oberflaeche den laufenden
            // Dienst erneut anstoesst — sonst wuerde die laufende Ladung
            // geschlossen.
            Altbestand.uebernehmen(this)
            val geschlossen = db.offeneLadungenSchliessen()
            if (geschlossen > 0) Ereignisse.merken("$geschlossen offene Ladung(en) geschlossen")
        }
        einstellungen.gewollt = true
        laeuft = true
        Ereignisse.merken(
            "Dienst gestartet · laden=${einstellungen.laden} ruhe=${einstellungen.ruhe}",
        )
        takt.removeCallbacks(messschleife)
        takt.removeCallbacks(ruhePuls)
        takt.post(messschleife)
        anzeigepulsAnpassen(true)
        Livestrom.anstossen()
        // START_STICKY: Wird der Dienst abgeraeumt, soll er wieder hochkommen.
        return START_STICKY
    }

    override fun onDestroy() {
        takt.removeCallbacks(messschleife)
        takt.removeCallbacks(ruhePuls)
        takt.removeCallbacks(anzeigePuls)
        takt.removeCallbacks(feinTakt)
        if (aktiveLadung != null) ladungBeenden(melden = false)
        runCatching { unregisterReceiver(stromEmpfaenger) }
        runCatching { unregisterReceiver(akkuEmpfaenger) }
        runCatching { unregisterReceiver(bildschirmEmpfaenger) }
        laeuft = false
        if (instanz === this) instanz = null
        Livestrom.anstossen()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    // -- Messen -------------------------------------------------------------

    private fun messen() {
        val werte = leser.lesen()
        letzteWerte = werte
        zuletztAngeschlossen = werte.verbindung != Verbindung.KEINE

        // Am Strom, aber Ladungen sollen nicht aufgezeichnet werden: wie
        // Leerlauf behandeln.
        val alsLeerlauf = werte.verbindung == Verbindung.KEINE || !einstellungen.laden

        if (alsLeerlauf) {
            if (aktiveLadung != null) {
                ladungBeenden(melden = true)
                // Nach dem Abstecken beginnt die Abkuehlkurve — der erste
                // Leerlaufpunkt soll sofort fallen.
                ruheStand = null
            }
            ruheTakt(werte.temperaturC, werte)
        } else {
            if (aktiveLadung == null) {
                ruheStand = null
                ladungBeginnen(werte.verbindung)
            }
            val ladung = aktiveLadung
            // Eine Zeile ohne Temperatur oder Strom waere wertlos.
            if (ladung != null && werte.vollstaendig()) {
                runCatching { db.punkt(ladung.id, System.currentTimeMillis(), werte) }
                    .onFailure { fehler("Messpunkt nicht gespeichert: ${it.message}") }
                    .onSuccess { aktuellePunkte++ }
                eckdaten.mit(werte)
            }
        }

        warnungPruefen(werte.temperaturC)
        taktAnpassen(if (alsLeerlauf) Verbindung.KEINE else werte.verbindung)
        meldungAktualisieren()
        Livestrom.anstossen()
    }

    private fun warnungPruefen(temperaturC: Double?) {
        meldungen.warnungPruefen(
            temperaturC,
            einstellungen.warnung,
            einstellungen.warnschwelleC,
            aktiveLadung?.typ,
        )
    }

    private fun taktAnpassen(verbindung: Verbindung) {
        takt.removeCallbacks(messschleife)
        takt.removeCallbacks(ruhePuls)
        if (!laeuft) return
        if (verbindung == Verbindung.KEINE) {
            takt.postDelayed(ruhePuls, RuheSchreiber.HOECHSTABSTAND_MS)
        } else {
            takt.postDelayed(messschleife, INTERVALL_MS)
        }
    }

    // -- Leerlauf -----------------------------------------------------------

    /**
     * Ein Messwert ausserhalb eines Ladevorgangs. Strom und Spannung werden
     * erst gelesen, wenn die Regel tatsaechlich "schreiben" sagt.
     */
    private fun ruheTakt(temperaturC: Double?, vorhandeneWerte: Akkuwerte? = null) {
        if (!laeuft || !einstellungen.ruhe || aktiveLadung != null) return
        if (temperaturC == null) return

        val jetzt = System.currentTimeMillis()
        if (!RuheSchreiber.schreiben(ruheStand, jetzt, temperaturC)) return

        val werte = vorhandeneWerte ?: leser.lesen()
        // Zwischen Broadcast und Auslesen kann angesteckt worden sein.
        if (werte.verbindung != Verbindung.KEINE) {
            if (vorhandeneWerte == null) messen()
            return
        }
        if (!werte.vollstaendig()) return

        letzteWerte = werte
        runCatching { db.punkt(null, jetzt, werte) }
            .onFailure { fehler("Leerlaufpunkt nicht gespeichert: ${it.message}") }
            .onSuccess { ruhePunkte++ }
        ruheStand = ruheStand?.mit(jetzt, temperaturC) ?: RuheSchreiber.Stand(jetzt, temperaturC)

        if (vorhandeneWerte == null) {
            meldungAktualisieren()
            Livestrom.anstossen()
        }
    }

    /**
     * Haelt im Leerlauf fest, wann der Bildschirm an- oder ausging.
     *
     * Ohne diesen Punkt waere der Wechsel nur auf fuenf Minuten genau bekannt,
     * und der Verbrauch liesse sich nicht auf Bildschirm an und aus aufteilen.
     *
     * [ruheStand] bleibt dabei unberuehrt: Zwei Wechsel in wenigen Sekunden
     * ergaeben sonst einen steilen Temperaturgradienten, und [RuheSchreiber]
     * wuerde grundlos enger schreiben.
     */
    private fun bildschirmwechselMerken(an: Boolean) {
        if (!laeuft || !einstellungen.ruhe || aktiveLadung != null) return
        // Der Zustand kommt aus dem Ereignis: Bei schnellem An und Aus waere
        // der abgelesene schon der naechste.
        val werte = leser.lesen().copy(bildschirmAn = an)
        if (werte.verbindung != Verbindung.KEINE || !werte.vollstaendig()) return
        runCatching { db.punkt(null, System.currentTimeMillis(), werte) }
            .onFailure { fehler("Bildschirmwechsel nicht gespeichert: ${it.message}") }
            .onSuccess { ruhePunkte++ }
    }

    // -- Ladungen -----------------------------------------------------------

    private fun ladungBeginnen(verbindung: Verbindung) {
        // Vorbelegung: das zuletzt fuer genau diese Verbindungsart genutzte
        // Ladegeraet. Eine ausdrueckliche Wahl gewinnt aber immer.
        val manuell = einstellungen.manuell
        var typ = einstellungen.ladeart
        if (!manuell) {
            Ladearten.vorschlag(this, verbindung)?.let {
                typ = it
                einstellungen.ladeart = it
            }
        }
        if (typ <= 0) typ = standardLadegeraet()

        val jetzt = System.currentTimeMillis()
        val id = runCatching { db.ladungBeginnen(typ, jetzt, verbindung.schluessel) }
            .getOrElse {
                fehler("Ladung nicht angelegt: ${it.message}")
                return
            }
        Ladearten.benutzt(this, verbindung, typ)
        aktiveLadung = AktiveLadung(id, jetzt, verbindung, typ)
        aktuellePunkte = 0
        // Der Puffer gehoert zur jeweils letzten Ladung: erst beim naechsten
        // Anstecken leeren, damit das Dashboard nach dem Abstecken die eben
        // beendete Ladung noch zeigt.
        feinpuffer.leeren()
        feinLadungId = id
        takt.removeCallbacks(feinTakt)
        takt.post(feinTakt)
        eckdaten.zuruecksetzen()
        Ereignisse.merken(
            "Ladung beginnt · ${verbindung.schluessel} · Ladegerät $typ" +
                if (manuell) " (manuell)" else "",
        )

        if (einstellungen.nachfrage && !(manuell && frischGewaehlt()) &&
            Ladearten.alle(this).size >= 2
        ) {
            meldungen.nachfrage(typ)
        }
        // Nur waehrend der Ladung — deshalb reicht die Vordergrund-Berechtigung.
        if (einstellungen.standort) {
            standortleser.updatesStarten(
                onOrt = { ort -> standortEmpfangen(ort) },
                onFehler = { Ereignisse.merken("Standortabfrage fehlgeschlagen: ${it.message}") },
            )
        }
    }

    /** Ohne angelegtes Ladegeraet landet die Ladung unter Nummer 1. */
    private fun standardLadegeraet(): Int {
        val alle = Ladearten.alle(this)
        if (alle.isNotEmpty()) return alle.first().first
        db.ladegeraetSetzen(1, "Ladegerät 1")
        Ladearten.vergessen()
        return 1
    }

    /**
     * Der Zeitstempel kommt vom Fix selbst: Der erste Fix ist oft die zuletzt
     * bekannte Position aus dem Cache und kann eine Stunde alt sein.
     */
    private fun standortEmpfangen(ort: Location) {
        val ladung = aktiveLadung
        runCatching {
            db.standort(ort.time, ort.latitude, ort.longitude, ort.accuracy, ladung?.typ ?: 0, ladung?.id)
        }.onSuccess { Ereignisse.merken("Ladeort gespeichert") }
            .onFailure { Ereignisse.merken("Ladeort nicht gespeichert: ${it.message}") }
    }

    private fun ladungBeenden(melden: Boolean) {
        takt.removeCallbacks(feinTakt)
        standortleser.updatesStoppen()
        meldungen.nachfrageWeg()
        val ladung = aktiveLadung ?: return
        val jetzt = System.currentTimeMillis()
        runCatching {
            if (aktuellePunkte == 0) db.ladungLoeschen(ladung.id) else db.ladungBeenden(ladung.id, jetzt)
        }.onFailure { fehler("Ladung nicht abgeschlossen: ${it.message}") }
        letzteSessionPunkte = aktuellePunkte
        Ereignisse.merken("Ladung endet · $aktuellePunkte Punkte")
        if (melden && einstellungen.abschluss && aktuellePunkte >= MIN_PUNKTE_MELDUNG) {
            meldungen.zusammenfassung(ladung.typ, (jetzt - ladung.beginnMs) / 60000, eckdaten)
        }
        aktiveLadung = null
        aktuellePunkte = 0
        eckdaten.zuruecksetzen()
        // Die ausdrueckliche Wahl galt fuer diese Ladung.
        einstellungen.manuell = false
    }

    /**
     * Wechselt das Ladegeraet. Waehrend einer Ladung wird die ganze Ladung
     * umgebucht — in der Datenbank ist das ein Feld.
     */
    private fun ladeartWechseln(typ: Int) {
        if (typ <= 0) return
        einstellungen.ladeartWaehlen(typ)
        aktiveLadung?.let { ladung ->
            runCatching { db.ladungTypSetzen(ladung.id, typ) }
            aktiveLadung = ladung.copy(typ = typ)
            Ladearten.benutzt(this, ladung.verbindung, typ)
        }
        Ereignisse.merken("Ladegerät auf $typ gesetzt")
        letzteAnzeige = null
        meldungAktualisieren()
        Livestrom.anstossen()
    }

    private fun frischGewaehlt(): Boolean {
        val wann = einstellungen.manuellZeitMs
        return wann > 0 && System.currentTimeMillis() - wann <= WAHL_FRISCH_MS
    }

    private fun fehler(text: String) {
        letzterFehler = text
        Ereignisse.merken(text)
    }

    // -- Anzeige ------------------------------------------------------------

    private fun stand() = Meldungen.Stand(
        laeuft = laeuft,
        ladung = aktiveLadung,
        punkte = aktuellePunkte,
        ruhePunkte = ruhePunkte,
        ruheAn = einstellungen.ruhe,
        ladenAn = einstellungen.laden,
        werte = letzteWerte,
    )

    /** Zeichnet die Dauermeldung nur neu, wenn sich sichtbar etwas geaendert hat. */
    private fun meldungAktualisieren() {
        val werte = letzteWerte
        val kennung = listOf(
            werte?.temperaturC?.let { Math.round(it * 10) },
            werte?.leistungW?.let { Math.round(it * 10) },
            werte?.stromA?.let { Math.round(it * 1000) },
            werte?.verbindung,
            aktiveLadung,
            aktuellePunkte,
            ruhePunkte,
            (System.currentTimeMillis() / 60000),
        ).joinToString("|")
        if (kennung == letzteAnzeige) return
        letzteAnzeige = kennung
        meldungen.aktualisieren(stand())
    }

    private fun beenden() {
        einstellungen.gewollt = false
        Ereignisse.merken("Dienst gestoppt")
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    data class AktiveLadung(
        val id: Long,
        val beginnMs: Long,
        val verbindung: Verbindung,
        val typ: Int,
    )

    companion object {
        const val AKTION_STOPP = "de.nico.akku_auswertung.STOPP"
        const val AKTION_LADEART = "de.nico.akku_auswertung.LADEART"
        const val AKTION_NACHFRAGE_WEG = "de.nico.akku_auswertung.NACHFRAGE_WEG"
        const val EXTRA_LADEART = "ladeart"

        private const val INTERVALL_MS = 30_000L
        private const val ANZEIGE_INTERVALL_MS = 1_000L
        private const val FEIN_INTERVALL_MS = 1_000L

        /** Sekundenwerte der laufenden (oder zuletzt beendeten) Ladung. */
        val feinpuffer = Feinpuffer()

        /** Zu welcher Ladung [feinpuffer] gehoert. */
        @Volatile var feinLadungId: Long? = null
            private set
        private const val MIN_PUNKTE_MELDUNG = 8

        /** Wie lange eine ausdrueckliche Wahl als "gerade eben" gilt. */
        private const val WAHL_FRISCH_MS = 5 * 60 * 1000L

        @Volatile private var instanz: LoggingService? = null

        // Zustand fuer die Oberflaeche. Nur der Dienst schreibt.
        @Volatile var laeuft = false
            private set
        @Volatile var aktiveLadung: AktiveLadung? = null
            private set
        @Volatile var letzteWerte: Akkuwerte? = null
            private set
        @Volatile var aktuellePunkte = 0
            private set
        @Volatile var letzteSessionPunkte = 0
            private set
        @Volatile var ruhePunkte = 0
            private set
        @Volatile var letzterFehler: String? = null
            private set

        fun zustand(): Map<String, Any?> {
            val ladung = aktiveLadung
            return mapOf(
                "laeuft" to laeuft,
                "sessionAktiv" to (ladung != null),
                "sessionId" to ladung?.id,
                "sessionBeginnMs" to ladung?.beginnMs,
                "sessionVerbindung" to ladung?.verbindung?.schluessel,
                "ladeart" to ladung?.typ,
                "aktuellePunkte" to aktuellePunkte,
                "letzteSessionPunkte" to letzteSessionPunkte,
                "ruhePunkte" to ruhePunkte,
                "feinLadungId" to feinLadungId,
                "letzterFehler" to letzterFehler,
            )
        }

        fun starten(context: Context) {
            context.startForegroundService(Intent(context, LoggingService::class.java))
        }

        fun stoppen(context: Context) {
            context.startService(Intent(context, LoggingService::class.java).setAction(AKTION_STOPP))
        }

        /** Ladegeraet waehlen — waehrend einer Ladung bucht das die Ladung um. */
        fun ladeartSetzen(context: Context, typ: Int) {
            if (typ <= 0) return
            val dienst = instanz
            if (dienst != null && laeuft) {
                dienst.ladeartWechseln(typ)
            } else {
                Einstellungen(context).ladeartWaehlen(typ)
            }
        }

        /** Ordnet eine (auch vergangene) Ladung einem anderen Ladegeraet zu. */
        fun ladungTypSetzen(context: Context, id: Long, typ: Int) {
            if (typ <= 0) return
            if (aktiveLadung?.id == id) {
                ladeartSetzen(context, typ)
            } else {
                Datenbank.von(context).ladungTypSetzen(id, typ)
            }
        }

        /** Aenderungen an Einstellungen sofort in der Meldung sichtbar machen. */
        fun einstellungenGeaendert() {
            instanz?.let {
                it.letzteAnzeige = null
                // Neu messen: Wurde etwa "Ladungen aufzeichnen" abgeschaltet,
                // endet die laufende Ladung sofort und nicht erst beim
                // naechsten Takt.
                if (laeuft) it.messen() else it.meldungAktualisieren()
            }
            Livestrom.anstossen()
        }
    }
}
