package de.nico.akku_auswertung

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import java.util.Locale

/**
 * Alle Benachrichtigungen des Dienstes.
 *
 * | Meldung                       | Kanal       | Wann                                   |
 * |-------------------------------|-------------|----------------------------------------|
 * | Dauermeldung                  | `logging`   | solange aufgezeichnet wird             |
 * | Zusammenfassung               | `logging`   | beim Abstecken, ab 8 Messpunkten       |
 * | Temperaturwarnung             | `warnung`   | beim Ueberschreiten der Schwelle       |
 * | Nachfrage zum Ladegeraet      | `nachfrage` | beim Anstecken, wenn eingeschaltet     |
 *
 * Getrennte Kanaele, weil die Dauermeldung still bleiben soll und die Warnung
 * auffallen muss — beides laesst sich im System einzeln regeln.
 */
class Meldungen(private val dienst: Service) {

    private val manager =
        dienst.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    /** Wurde fuer die aktuelle Waermephase schon gewarnt? */
    private var warnungAktiv = false

    init {
        kanaeleAnlegen()
    }

    /** Was die Dauermeldung zeigt. */
    data class Stand(
        val laeuft: Boolean,
        val ladung: LoggingService.AktiveLadung?,
        val punkte: Int,
        val ruhePunkte: Int,
        val ruheAn: Boolean,
        val ladenAn: Boolean,
        val werte: Akkuwerte?,
    )

    fun vordergrund(stand: Stand) {
        val meldung = dauermeldung(stand)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            dienst.startForeground(MELDUNG_ID, meldung, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            dienst.startForeground(MELDUNG_ID, meldung)
        }
    }

    fun aktualisieren(stand: Stand) {
        if (stand.laeuft) runCatching { manager.notify(MELDUNG_ID, dauermeldung(stand)) }
    }

    private fun dauermeldung(stand: Stand): Notification {
        val ladung = stand.ladung
        val titel = if (ladung == null) {
            when {
                stand.ruheAn -> {
                    val wort = if (stand.ruhePunkte == 1) "Punkt" else "Punkte"
                    "Zeichnet auf · ${stand.ruhePunkte} $wort im Leerlauf"
                }
                stand.ladenAn -> "Wartet auf Ladevorgang"
                else -> "Aufzeichnung pausiert"
            }
        } else {
            val minuten = (System.currentTimeMillis() - ladung.beginnMs) / 60000
            val wort = if (stand.punkte == 1) "Punkt" else "Punkte"
            "${Ladearten.name(dienst, ladung.typ)} · $minuten min · ${stand.punkte} $wort"
        }

        val werte = stand.werte
        val text = buildList {
            werte?.temperaturC?.let { add(zahl(it, 1) + " °C") }
            val leistung = werte?.leistungW
            if (leistung != null) add(zahl(leistung, 1) + " W")
            else werte?.stromA?.let { add(zahl(it, 3) + " A") }
            ladung?.let { add(it.verbindung.anzeige) }
        }.joinToString(" · ")

        val bauer = Notification.Builder(dienst, KANAL_ID)
            .setContentTitle(titel)
            .setContentText(text.ifEmpty { "Akkuwerte werden gelesen" })
            .setSmallIcon(R.drawable.ic_stat_akku)
            .setContentIntent(appOeffnen())
            .setOngoing(true)
            .setOnlyAlertOnce(true)

        // Schnellwechsel: die zwei zuletzt genutzten anderen Ladegeraete
        // dieser Verbindungsart. Ein Tipp benennt die ganze Ladung um.
        if (ladung != null) {
            Ladearten.zuletzt(dienst, ladung.verbindung)
                .filter { it != ladung.typ }
                .take(2)
                .forEach { typ ->
                    val wechsel = PendingIntent.getService(
                        dienst,
                        100 + typ,
                        Intent(dienst, LoggingService::class.java)
                            .setAction(LoggingService.AKTION_LADEART)
                            .putExtra(LoggingService.EXTRA_LADEART, typ),
                        PendingIntent.FLAG_IMMUTABLE,
                    )
                    bauer.addAction(
                        Notification.Action.Builder(null, Ladearten.name(dienst, typ), wechsel).build(),
                    )
                }
        }

        val stoppen = PendingIntent.getService(
            dienst,
            1,
            Intent(dienst, LoggingService::class.java).setAction(LoggingService.AKTION_STOPP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        bauer.addAction(Notification.Action.Builder(null, "Stoppen", stoppen).build())
        return bauer.build()
    }

    /** Kurzbericht nach dem Abstecken. */
    fun zusammenfassung(typ: Int, dauerMin: Long, eckdaten: Eckdaten) {
        val teile = mutableListOf<String>()
        val von = eckdaten.socStart
        val bis = eckdaten.socEnde
        if (von != null && bis != null) teile.add("$von → $bis %")
        teile.add("$dauerMin min")
        eckdaten.tempMax?.let { teile.add("max " + zahl(it, 1) + " °C") }
        eckdaten.leistungMittel()?.let { teile.add("Ø " + zahl(it, 1) + " W") }

        val meldung = Notification.Builder(dienst, KANAL_ID)
            .setContentTitle("Ladung beendet · ${Ladearten.name(dienst, typ)}")
            .setContentText(teile.joinToString(" · "))
            .setSmallIcon(R.drawable.ic_stat_akku)
            .setContentIntent(appOeffnen())
            .setAutoCancel(true)
            .build()
        runCatching { manager.notify(MELDUNG_ABSCHLUSS_ID, meldung) }
    }

    /**
     * Warnt beim Ueberschreiten der Schwelle — mit einer Hysterese von zwei
     * Grad, sonst kaeme an der Schwelle eine Meldung nach der anderen.
     */
    fun warnungPruefen(temperaturC: Double?, an: Boolean, schwelle: Double, ladeTyp: Int?) {
        if (temperaturC == null) return
        if (!an || schwelle <= 0) {
            warnungAktiv = false
            return
        }
        if (!warnungAktiv && temperaturC >= schwelle) {
            warnungAktiv = true
            val text = if (ladeTyp != null) {
                "Beim Laden mit ${Ladearten.name(dienst, ladeTyp)}. " +
                    "Hülle abnehmen oder später weiterladen hilft."
            } else {
                "Ohne Ladevorgang. Direkte Sonne oder starke Nutzung?"
            }
            Ereignisse.merken("Temperaturwarnung bei ${zahl(temperaturC, 1)} °C")
            val meldung = Notification.Builder(dienst, KANAL_WARNUNG_ID)
                .setContentTitle("Akku bei ${zahl(temperaturC, 1)} °C")
                .setContentText(text)
                .setStyle(Notification.BigTextStyle().bigText(text))
                .setSmallIcon(R.drawable.ic_stat_akku)
                .setContentIntent(appOeffnen())
                .setAutoCancel(true)
                .build()
            runCatching { manager.notify(MELDUNG_WARNUNG_ID, meldung) }
        } else if (warnungAktiv && temperaturC < schwelle - HYSTERESE_C) {
            warnungAktiv = false
        }
    }

    /**
     * Fragt beim Start einer Ladung, ob das vorgeschlagene Ladegeraet stimmt.
     * Wer das Kabel wechselt, denkt nicht an die App — und die ganze Ladung
     * landete sonst unter dem falschen Geraet.
     */
    fun nachfrage(typ: Int) {
        val passt = PendingIntent.getService(
            dienst,
            2,
            Intent(dienst, LoggingService::class.java).setAction(LoggingService.AKTION_NACHFRAGE_WEG),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val aendern = PendingIntent.getActivity(
            dienst,
            3,
            Intent(dienst, LadeartWahlActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val meldung = Notification.Builder(dienst, KANAL_NACHFRAGE_ID)
            .setContentTitle("Lädt mit ${Ladearten.name(dienst, typ)}")
            .setContentText("Stimmt das? Sonst jetzt ändern.")
            .setSmallIcon(R.drawable.ic_stat_akku)
            .setContentIntent(aendern)
            .setAutoCancel(true)
            .addAction(Notification.Action.Builder(null, "Passt", passt).build())
            .addAction(Notification.Action.Builder(null, "Ändern…", aendern).build())
            .build()
        Ereignisse.merken("Nachfrage zur Ladeart gestellt")
        runCatching { manager.notify(MELDUNG_NACHFRAGE_ID, meldung) }
    }

    fun nachfrageWeg() {
        runCatching { manager.cancel(MELDUNG_NACHFRAGE_ID) }
    }

    private fun appOeffnen(): PendingIntent = PendingIntent.getActivity(
        dienst,
        0,
        Intent(dienst, MainActivity::class.java),
        PendingIntent.FLAG_IMMUTABLE,
    )

    private fun kanaeleAnlegen() {
        manager.createNotificationChannel(
            NotificationChannel(KANAL_ID, "Akku-Logging", NotificationManager.IMPORTANCE_LOW).apply {
                description = "Zeigt an, dass die Aufzeichnung läuft."
                setShowBadge(false)
            },
        )
        manager.createNotificationChannel(
            NotificationChannel(
                KANAL_WARNUNG_ID,
                "Temperaturwarnung",
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply {
                description = "Meldet, wenn der Akku die eingestellte Schwelle überschreitet."
            },
        )
        manager.createNotificationChannel(
            NotificationChannel(
                KANAL_NACHFRAGE_ID,
                "Nachfrage beim Anstecken",
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply {
                description = "Fragt beim Start einer Ladung nach dem Ladegerät."
                setShowBadge(false)
            },
        )
    }

    companion object {
        private const val KANAL_ID = "logging"
        private const val KANAL_WARNUNG_ID = "warnung"
        private const val KANAL_NACHFRAGE_ID = "nachfrage"
        const val MELDUNG_ID = 1
        private const val MELDUNG_ABSCHLUSS_ID = 2
        private const val MELDUNG_WARNUNG_ID = 3
        const val MELDUNG_NACHFRAGE_ID = 4
        private const val HYSTERESE_C = 2.0

        fun zahl(wert: Double, stellen: Int): String =
            String.format(Locale.GERMANY, "%.${stellen}f", wert)
    }
}

/**
 * Eckdaten der laufenden Ladung fuer die Zusammenfassung — mitgefuehrt,
 * statt am Ende aus der Datenbank zurueckgelesen.
 */
class Eckdaten {
    var socStart: Int? = null
        private set
    var socEnde: Int? = null
        private set
    var tempMax: Double? = null
        private set
    private var leistungSumme = 0.0
    private var leistungAnzahl = 0

    fun mit(werte: Akkuwerte) {
        werte.ladestandProzent?.let {
            if (socStart == null) socStart = it
            socEnde = it
        }
        werte.temperaturC?.let { if (it > (tempMax ?: Double.NEGATIVE_INFINITY)) tempMax = it }
        werte.leistungW?.let {
            leistungSumme += it
            leistungAnzahl++
        }
    }

    fun leistungMittel(): Double? =
        if (leistungAnzahl > 0) leistungSumme / leistungAnzahl else null

    fun zuruecksetzen() {
        socStart = null
        socEnde = null
        tempMax = null
        leistungSumme = 0.0
        leistungAnzahl = 0
    }
}
