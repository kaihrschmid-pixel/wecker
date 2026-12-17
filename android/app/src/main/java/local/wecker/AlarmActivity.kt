package local.wecker

import android.app.KeyguardManager
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions
import java.net.HttpURLConnection
import java.net.URL
import java.text.DateFormat
import java.util.Date
import kotlin.concurrent.thread

/** Vollbild auf dem Sperrbildschirm. Zurück-Taste tut nichts; aus geht es nur per Scan. */
class AlarmActivity : ComponentActivity() {
    private lateinit var info: TextView

    private val scan = registerForActivityResult(ScanContract()) { r -> r.contents?.let { check(it.trim()) } }

    override fun onCreate(b: Bundle?) {
        super.onCreate(b)
        if (Build.VERSION.SDK_INT >= 27) { setShowWhenLocked(true); setTurnScreenOn(true) }
        @Suppress("DEPRECATION")
        window.addFlags(
            WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON or WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
        )
        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) { override fun handleOnBackPressed() {} })

        val clock = TextView(this).apply {
            text = DateFormat.getTimeInstance(DateFormat.SHORT).format(Date())
            textSize = 72f; setTextColor(Color.BLACK); gravity = Gravity.CENTER
        }
        info = TextView(this).apply {
            text = "Guten Morgen! Geh zum QR-Code in der Küche (Mac, Tablet oder Ausdruck) und scanne ihn."
            textSize = 20f; setTextColor(Color.BLACK); gravity = Gravity.CENTER; setPadding(48, 32, 48, 48)
        }
        val btn = Button(this).apply {
            text = "QR-Code scannen"; textSize = 22f
            setOnClickListener {
                // Die Kamera läuft nicht über dem Sperrbildschirm: erst entsperren lassen
                val km = getSystemService(KeyguardManager::class.java)
                if (km.isKeyguardLocked) {
                    km.requestDismissKeyguard(this@AlarmActivity, object : KeyguardManager.KeyguardDismissCallback() {
                        override fun onDismissSucceeded() = startScan()
                    })
                } else startScan()
            }
        }
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER
            setBackgroundColor(Color.rgb(0xff, 0xd3, 0x5c))
            addView(clock); addView(info); addView(btn)
        })
    }

    private fun startScan() = scan.launch(
        ScanOptions().setDesiredBarcodeFormats(ScanOptions.QR_CODE).setBeepEnabled(false)
            .setOrientationLocked(false).setPrompt("Code der Weckstation oder den Ausdruck scannen")
    )

    override fun onResume() {
        super.onResume()
        if (Settings(this).ringingSince == 0L) finish() // schon aus
    }

    /** Ausdruck: eigener Geheimcode. Weckstation: deren Link aufrufen, damit Mac/Tablet auch verstummen. */
    private fun check(code: String) {
        val s = Settings(this)
        when {
            code == s.paperCode -> done("Ausdruck gescannt")
            Regex("^https?://[^/\\s]+/aus/[0-9a-f]{16,}$").matches(code) -> {
                info.text = "Prüfe den Code bei der Weckstation …"
                thread {
                    val ok = try {
                        (URL(code).openConnection() as HttpURLConnection).run {
                            connectTimeout = 5000; readTimeout = 5000
                            val c = responseCode; disconnect(); c == 200
                        }
                    } catch (e: Exception) { false }
                    runOnUiThread {
                        if (ok) done("Weckstation gescannt")
                        else info.text = "Die Weckstation kennt diesen Code nicht oder ist nicht erreichbar. Gleiches WLAN? Sonst den Ausdruck scannen."
                    }
                }
            }
            else -> Toast.makeText(this, "Das ist nicht der richtige Code.", Toast.LENGTH_LONG).show()
        }
    }

    private fun done(why: String) {
        AlarmService.stop(this)
        Toast.makeText(this, "Guten Morgen! ☀️ ($why)", Toast.LENGTH_LONG).show()
        finish()
    }
}
