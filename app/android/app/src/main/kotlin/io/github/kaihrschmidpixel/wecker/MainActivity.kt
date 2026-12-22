package io.github.kaihrschmidpixel.wecker

import android.Manifest
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var kanal: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        ueberSperrbildschirm(Plan(this).klingeltSeit != 0L)
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        ueberSperrbildschirm(Plan(this).klingeltSeit != 0L)
        kanal?.invokeMethod("alarm", null)
    }

    /** Nur beim Klingeln über dem Sperrbildschirm zeigen, sonst käme man ohne PIN an die Einstellungen. */
    private fun ueberSperrbildschirm(an: Boolean) {
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(an)
            setTurnScreenOn(an)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        kanal = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "wecker/geraet").apply {
            setMethodCallHandler { ruf, antwort ->
                when (ruf.method) {
                    "planen" -> {
                        val zeiten = ruf.argument<List<Number>>("zeiten").orEmpty().map { it.toLong() }
                        val p = Plan(this@MainActivity)
                        p.zeiten = zeiten
                        p.klang = ruf.argument<String>("klang") ?: p.klang
                        p.titel = ruf.argument<String>("titel") ?: p.titel
                        Planer.stellen(this@MainActivity)
                        antwort.success(zeiten.size)
                    }
                    "klingeln" -> {
                        val p = Plan(this@MainActivity)
                        ueberSperrbildschirm(true)
                        if (!Klingeldienst.laeuft) {
                            if (p.klingeltSeit == 0L) p.klingeltSeit = System.currentTimeMillis()
                            runCatching { startForegroundService(Intent(this@MainActivity, Klingeldienst::class.java)) }
                        }
                        antwort.success(null)
                    }
                    "ruhe" -> {
                        if (Klingeldienst.laeuft || Plan(this@MainActivity).klingeltSeit != 0L) {
                            Klingeldienst.stoppen(this@MainActivity)
                            ueberSperrbildschirm(false)
                        }
                        antwort.success(null)
                    }
                    "hinweise" -> antwort.success(hinweise())
                    "oeffnen" -> { oeffnen(ruf.argument<String>("id")); antwort.success(null) }
                    else -> antwort.notImplemented()
                }
            }
        }
    }

    private fun hinweise(): List<Map<String, String>> = buildList {
        fun h(id: String, text: String) = add(mapOf("id" to id, "text" to text))
        if (!Planer.darfExakt(this@MainActivity)) h("exakt", "Erlaube Wecker und Erinnerungen, sonst klingelt es zu spät.")
        if (Build.VERSION.SDK_INT >= 34 && !getSystemService(NotificationManager::class.java).canUseFullScreenIntent())
            h("vollbild", "Erlaube Vollbild, damit die Aufgabe auf dem Sperrbildschirm erscheint.")
        if (!getSystemService(NotificationManager::class.java).areNotificationsEnabled()) h("mitteilung", "Erlaube Benachrichtigungen, damit der Alarm sichtbar ist.")
        if (!getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(packageName))
            h("akku", "Nimm den Wecker von der Akku-Optimierung aus, damit er zuverlässig klingelt.")
    }

    private fun oeffnen(id: String?) {
        val paket = Uri.parse("package:$packageName")
        val i = when (id) {
            "exakt" -> Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, paket)
            "vollbild" -> Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, paket)
            "akku" -> Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
            else -> Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
        }
        runCatching { startActivity(i) }
    }
}
