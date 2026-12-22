package de.nico.akku_auswertung

import android.Manifest
import android.annotation.SuppressLint
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Bruecke zur Dart-Seite.
 *
 *  * `…/logging` (MethodChannel): Befehle — Dienst starten, Einstellungen
 *    setzen, Ladegeraete pflegen, Export. Gegenstueck: `lib/logging/dienst.dart`.
 *  * `…/live` (EventChannel): Zustand und Akkuwerte als Strom, siehe
 *    [Livestrom].
 *
 * Gelesen werden die Messdaten nicht hier, sondern direkt aus der Datenbank
 * (sqflite). `datenbankPfad` stellt nur sicher, dass sie angelegt ist.
 */
class MainActivity : FlutterActivity() {

    private val kanalName = "de.nico.akku_auswertung/logging"
    private val liveName = "de.nico.akku_auswertung/live"
    private val anfrageBenachrichtigung = 4711
    private val anfrageStandort = 4712

    private var offeneAnfrage: MethodChannel.Result? = null
    private var offeneStandortAnfrage: MethodChannel.Result? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        Livestrom.anbinden(applicationContext)
        EventChannel(engine.dartExecutor.binaryMessenger, liveName).setStreamHandler(Livestrom)
        MethodChannel(engine.dartExecutor.binaryMessenger, kanalName)
            .setMethodCallHandler { aufruf, antwort -> behandeln(aufruf, antwort) }
    }

    private fun behandeln(aufruf: MethodCall, antwort: MethodChannel.Result) {
        val kontext = applicationContext
        when (aufruf.method) {
            "datenbankPfad" -> hintergrund(antwort) {
                Datenbank.von(kontext).writableDatabase.path
            }

            "zustand" -> antwort.success(LoggingService.zustand())

            "einstellungen" -> antwort.success(Einstellungen(kontext).alsMap())

            "einstellungSetzen" -> {
                val schluessel = aufruf.argument<String>("schluessel")
                if (schluessel == Einstellungen.LADEART) {
                    LoggingService.ladeartSetzen(kontext, aufruf.argument<Int>("wert") ?: 0)
                } else if (schluessel != null) {
                    Einstellungen(kontext).setzen(schluessel, aufruf.argument<Any>("wert"))
                    LoggingService.einstellungenGeaendert()
                }
                antwort.success(null)
            }

            "starten" -> {
                if (benachrichtigungErlaubt()) {
                    LoggingService.starten(kontext)
                    antwort.success(true)
                } else {
                    antwort.success(false)
                }
            }

            "stoppen" -> {
                LoggingService.stoppen(kontext)
                antwort.success(null)
            }

            "ladungTypSetzen" -> {
                val id = aufruf.argument<Number>("id")?.toLong()
                val typ = aufruf.argument<Int>("typ") ?: 0
                if (id != null) LoggingService.ladungTypSetzen(kontext, id, typ)
                antwort.success(null)
            }

            "ladungLoeschen" -> {
                val id = aufruf.argument<Number>("id")?.toLong()
                if (id != null && LoggingService.aktiveLadung?.id != id) {
                    Datenbank.von(kontext).ladungLoeschen(id)
                    antwort.success(true)
                } else {
                    antwort.success(false)
                }
            }

            "ladegeraetSetzen" -> {
                val typ = aufruf.argument<Int>("typ") ?: 0
                val name = aufruf.argument<String>("name")?.trim().orEmpty()
                if (typ > 0 && name.isNotEmpty()) {
                    Datenbank.von(kontext).ladegeraetSetzen(typ, name)
                    Ladearten.vergessen()
                    LoggingService.einstellungenGeaendert()
                }
                antwort.success(null)
            }

            "ladegeraetEntfernen" -> {
                val ok = Datenbank.von(kontext).ladegeraetEntfernen(aufruf.argument<Int>("typ") ?: 0)
                Ladearten.vergessen()
                antwort.success(ok)
            }

            "exportieren" -> {
                val ordner = aufruf.argument<String>("ordner")
                if (ordner == null) {
                    antwort.success(mapOf("fehler" to "Kein Ordner gewählt"))
                } else {
                    hintergrund(antwort) {
                        runCatching { CsvExport.exportieren(kontext, Uri.parse(ordner)) }
                            .fold(
                                { mapOf("ordner" to it.ordner, "dateien" to it.dateien, "zeilen" to it.zeilen) },
                                { mapOf("fehler" to (it.message ?: it.toString())) },
                            )
                    }
                }
            }

            "standortStatus" -> antwort.success(standortErlaubt())
            "standortBerechtigungAnfordern" -> standortAnfragen(antwort)
            "diagnose" -> antwort.success(diagnose())
            "ereignisse" -> antwort.success(Ereignisse.alle())

            "stromReparieren" -> {
                val ordner = aufruf.argument<String>("ordner")
                if (ordner == null) {
                    antwort.success(mapOf("fehler" to "Kein Ordner gewählt."))
                } else {
                    hintergrund(antwort) {
                        val uri = Uri.parse(ordner)
                        val ergebnis = if (aufruf.argument<Boolean>("zurueck") == true) {
                            Reparaturlauf.zuruecknehmen(kontext, uri)
                        } else {
                            Reparaturlauf.lauf(kontext, uri, aufruf.argument<Boolean>("schreiben") ?: false)
                        }
                        mapOf(
                            "dateien" to ergebnis.zeilen,
                            "betroffen" to ergebnis.betroffen,
                            "geschrieben" to ergebnis.geschrieben,
                        )
                    }
                }
            }

            "akkuOptimierungAus" -> antwort.success(akkuOptimierungAus())
            "akkuOptimierungAnfragen" -> {
                akkuOptimierungAnfragen()
                antwort.success(null)
            }
            "appEinstellungen" -> {
                startActivity(
                    Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")),
                )
                antwort.success(null)
            }
            "benachrichtigungAnfragen" -> anfragen(antwort)

            else -> antwort.notImplemented()
        }
    }

    /** Fuehrt [arbeit] abseits des Hauptthreads aus und antwortet danach dort. */
    private fun hintergrund(antwort: MethodChannel.Result, arbeit: () -> Any?) {
        Thread {
            val ergebnis = runCatching(arbeit)
            runOnUiThread {
                ergebnis.fold(
                    { antwort.success(it) },
                    { antwort.error("fehler", it.message, null) },
                )
            }
        }.start()
    }

    private fun diagnose(): Map<String, Any?> {
        val paket = runCatching { packageManager.getPackageInfo(packageName, 0) }.getOrNull()
        val prefs = getSharedPreferences(Einstellungen.DATEI, MODE_PRIVATE)
        val stromMax = prefs.getInt("strom_max_roh", 0)
        return mapOf(
            "paket" to packageName,
            "versionName" to (paket?.versionName ?: "?"),
            "versionCode" to (paket?.longVersionCode ?: -1L),
            "hersteller" to Build.MANUFACTURER,
            "modell" to Build.MODEL,
            "android" to Build.VERSION.RELEASE,
            "sdk" to Build.VERSION.SDK_INT,
            "akkuoptimierungAus" to akkuOptimierungAus(),
            "stromMaxRoh" to stromMax,
            "stromEinheit" to
                if (stromMax > AkkuLeser.MIKRO_SCHWELLE) "Mikroampere"
                else "Milliampere (noch nicht bestätigt)",
            "einstellungen" to prefs.all.mapValues { it.value?.toString() },
        )
    }

    private fun akkuOptimierungAus(): Boolean {
        val energie = getSystemService(PowerManager::class.java) ?: return true
        return energie.isIgnoringBatteryOptimizations(packageName)
    }

    @SuppressLint("BatteryLife")
    private fun akkuOptimierungAnfragen() {
        startActivity(
            Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName")),
        )
    }

    private fun benachrichtigungErlaubt(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
        return checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun anfragen(antwort: MethodChannel.Result) {
        if (benachrichtigungErlaubt()) {
            antwort.success(true)
            return
        }
        offeneAnfrage = antwort
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), anfrageBenachrichtigung)
    }

    private fun standortErlaubt(): Boolean =
        checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED ||
            checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED

    private fun standortAnfragen(antwort: MethodChannel.Result) {
        if (standortErlaubt()) {
            antwort.success(true)
            return
        }
        offeneStandortAnfrage = antwort
        requestPermissions(
            arrayOf(Manifest.permission.ACCESS_COARSE_LOCATION, Manifest.permission.ACCESS_FINE_LOCATION),
            anfrageStandort,
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        when (requestCode) {
            anfrageBenachrichtigung -> {
                offeneAnfrage?.success(
                    grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED,
                )
                offeneAnfrage = null
            }
            anfrageStandort -> {
                offeneStandortAnfrage?.success(grantResults.any { it == PackageManager.PERMISSION_GRANTED })
                offeneStandortAnfrage = null
            }
        }
    }
}
