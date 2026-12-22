package de.nico.akku_auswertung

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.os.Looper
import androidx.core.content.ContextCompat
import com.google.android.gms.location.FusedLocationProviderClient
import com.google.android.gms.location.LocationCallback
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority

/**
 * Liefert den Ladeort waehrend einer Session — sparsam statt in festem Takt.
 *
 * Laeuft ausschliesslich, waehrend [LoggingService] eine Ladesession fuehrt.
 * Das ist kein Zufall, sondern die Voraussetzung dafuer, dass keine
 * ACCESS_BACKGROUND_LOCATION-Berechtigung noetig ist: Ein Dienst mit
 * `foregroundServiceType="location"` gilt als Vordergrundnutzung, solange er
 * laeuft — unabhaengig davon, ob der Bildschirm an ist.
 *
 * "Adaptiv" heisst hier: Statt in festem Takt abzufragen, liefert
 * [FusedLocationProviderClient] einen Fix erst wieder, wenn sich die Position
 * um [SCHWELLE_METER] veraendert hat. Beim Laden am selben Ort — dem
 * Regelfall — entsteht dadurch genau ein Punkt pro Session, nicht einer alle
 * paar Minuten. Der erste Fix kommt trotzdem sofort: Ohne vorherige Position
 * greift der Abstandsfilter nicht.
 */
class Standortleser(private val context: Context) {

    private val client: FusedLocationProviderClient by lazy {
        LocationServices.getFusedLocationProviderClient(context)
    }

    /** Laeuft gerade eine Abfrage? Zum sauberen Abmelden vor einem Neustart. */
    private var laufenderCallback: LocationCallback? = null

    fun berechtigt(): Boolean =
        ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.ACCESS_COARSE_LOCATION,
        ) == PackageManager.PERMISSION_GRANTED ||
            ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.ACCESS_FINE_LOCATION,
            ) == PackageManager.PERMISSION_GRANTED

    /**
     * Startet die Standortabfrage fuer eine laufende Session.
     *
     * Ohne Berechtigung passiert nichts — der Aufrufer muss nicht selbst
     * pruefen, ob das Feature ueberhaupt erlaubt ist.
     *
     * PRIORITY_BALANCED_POWER_ACCURACY statt hoher Genauigkeit: Fuer die
     * spaetere Cluster-Bildung ("Zuhause", "Buero") genuegt Ortungsgenauigkeit
     * auf Netzwerk-/WLAN-Basis, und die kostet deutlich weniger Akku als ein
     * GPS-Fix.
     */
    @SuppressLint("MissingPermission") // berechtigt() prueft das bereits.
    fun updatesStarten(onOrt: (Location) -> Unit, onFehler: (Exception) -> Unit = {}) {
        if (!berechtigt()) return
        updatesStoppen()

        val anfrage = LocationRequest.Builder(INTERVALL_MS)
            .setPriority(Priority.PRIORITY_BALANCED_POWER_ACCURACY)
            .setMinUpdateDistanceMeters(SCHWELLE_METER)
            .build()

        val callback = object : LocationCallback() {
            override fun onLocationResult(ergebnis: LocationResult) {
                ergebnis.lastLocation?.let(onOrt)
            }
        }
        laufenderCallback = callback

        // requestLocationUpdates() selbst wirft nur bei fehlender Berechtigung
        // synchron — alles andere (Standorteinstellungen, Play-Services-Fehler)
        // kommt asynchron ueber den Task zurueck. Ohne Fehlerlistener wuerde
        // ein fehlgeschlagener Request auf ewig unbemerkt bleiben: Der Schalter
        // stuende an, aber es entstuenden nie Zeilen.
        runCatching {
            client.requestLocationUpdates(anfrage, callback, Looper.getMainLooper())
                .addOnFailureListener { onFehler(it) }
        }.onFailure { if (it is Exception) onFehler(it) }
    }

    /** Beendet die Abfrage — beim Sessionende oder wenn der Dienst stoppt. */
    fun updatesStoppen() {
        laufenderCallback?.let { runCatching { client.removeLocationUpdates(it) } }
        laufenderCallback = null
    }

    companion object {
        /**
         * Zielabstand zwischen zwei Abfragen.
         *
         * Bei 30 s Messtakt beim Laden entspricht das rund 14 Messpunkten —
         * mitten im gewuenschten Bereich von 10 bis 20.
         */
        const val INTERVALL_MS = 7 * 60 * 1000L

        /**
         * Erst ab dieser Verschiebung gilt die Position als geaendert.
         *
         * Zu klein, und schon das Rauschen einer netzwerkbasierten Ortung in
         * Gebaeuden loest staendig neue Fixe aus — genau die Dauerabfrage, die
         * vermieden werden soll. Zu gross, und ein echter Ortswechsel (Laden
         * im fahrenden Auto, ein anderes Zimmer in einem groesseren Gebaeude)
         * faellt unter den Tisch. 100 m liegt oberhalb der ueblichen
         * Ungenauigkeit einer Innenraum-Ortung und noch deutlich unterhalb
         * "ein anderer Ort".
         */
        const val SCHWELLE_METER = 100.0f
    }
}
