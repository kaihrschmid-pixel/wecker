package local.wecker

import android.app.KeyguardManager
import android.graphics.Color
import android.graphics.Typeface
import android.os.Build
import android.os.Bundle
import android.text.InputType
import android.view.ActionMode
import android.view.Gravity
import android.view.Menu
import android.view.MenuItem
import android.view.View
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.text.DateFormat
import java.util.Date
import kotlin.concurrent.thread

/**
 * Vollbild auf dem Sperrbildschirm. Zurück-Taste tut nichts.
 * Aus geht es je nach Einstellung per Scan, per abgetipptem Spruch oder mit beidem.
 */
class AlarmActivity : ComponentActivity() {
    private lateinit var s: Settings
    private lateinit var info: TextView
    private lateinit var btn: Button
    private lateinit var spruchView: TextView
    private lateinit var eingabe: EditText
    private lateinit var fehler: TextView
    private lateinit var fertig: Button

    /** Gesetzt, wenn die Weckstation selbst einen Spruch verlangt: dann prüft sie die Eingabe. */
    private var stationUrl: String? = null
    private var spruch = ""
    private var gescannt = false

    private val scan = registerForActivityResult(ScanContract()) { r -> r.contents?.let { check(it.trim()) } }

    override fun onCreate(b: Bundle?) {
        super.onCreate(b)
        s = Settings(this)
        if (Build.VERSION.SDK_INT >= 27) { setShowWhenLocked(true); setTurnScreenOn(true) }
        @Suppress("DEPRECATION")
        window.addFlags(
            WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON or WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
        )
        window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) { override fun handleOnBackPressed() {} })
        val dp = resources.displayMetrics.density

        val clock = TextView(this).apply {
            text = DateFormat.getTimeInstance(DateFormat.SHORT).format(Date())
            textSize = 72f; setTextColor(Color.BLACK); gravity = Gravity.CENTER
        }
        info = TextView(this).apply {
            textSize = 20f; setTextColor(Color.BLACK); gravity = Gravity.CENTER; setPadding(48, 32, 48, 48)
        }
        btn = Button(this).apply {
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
        // Spruch: nicht markierbar, also nicht kopierbar
        spruchView = TextView(this).apply {
            textSize = 24f; setTextColor(Color.BLACK); typeface = Typeface.DEFAULT_BOLD; gravity = Gravity.CENTER
            setTextIsSelectable(false); setPadding(48, 0, 48, (16 * dp).toInt())
        }
        eingabe = EditText(this).apply {
            textSize = 20f; setTextColor(Color.BLACK); hint = "Hier abtippen"; minLines = 3; gravity = Gravity.TOP or Gravity.START
            setBackgroundColor(Color.WHITE); setPadding((14 * dp).toInt(), (12 * dp).toInt(), (14 * dp).toInt(), (12 * dp).toInt())
            // keine Vorschläge und Autokorrektur, kein Einfügen
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS or InputType.TYPE_TEXT_FLAG_MULTI_LINE
            imeOptions = EditorInfo.IME_ACTION_DONE
            setHorizontallyScrolling(false); maxLines = 6
            isLongClickable = false
            val noMenu = object : ActionMode.Callback {
                override fun onCreateActionMode(m: ActionMode?, menu: Menu?) = false
                override fun onPrepareActionMode(m: ActionMode?, menu: Menu?) = false
                override fun onActionItemClicked(m: ActionMode?, item: MenuItem?) = false
                override fun onDestroyActionMode(m: ActionMode?) {}
            }
            customSelectionActionModeCallback = noMenu
            customInsertionActionModeCallback = noMenu
            setOnEditorActionListener { _, id, _ -> if (id == EditorInfo.IME_ACTION_DONE) { pruefen(); true } else false }
        }
        fehler = TextView(this).apply {
            textSize = 17f; setTextColor(Color.rgb(0xa0, 0x1d, 0x10)); typeface = Typeface.DEFAULT_BOLD; gravity = Gravity.CENTER
            setPadding(48, (8 * dp).toInt(), 48, (8 * dp).toInt())
        }
        fertig = Button(this).apply { text = "Fertig"; textSize = 22f; setOnClickListener { pruefen() } }

        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER
            setPadding((20 * dp).toInt(), (24 * dp).toInt(), (20 * dp).toInt(), (24 * dp).toInt())
            addView(clock); addView(info); addView(btn); addView(spruchView); addView(eingabe); addView(fehler); addView(fertig)
        }
        setContentView(ScrollView(this).apply {
            isFillViewport = true; setBackgroundColor(Color.rgb(0xff, 0xd3, 0x5c)); addView(box)
        })

        if (s.aufgabe == "text") zeigeSpruch(s.spruch(this), null) else zeigeScan()
    }

    private fun zeigeScan() {
        info.text = "Guten Morgen! Geh zum QR-Code in der Küche (Mac, Tablet oder Ausdruck) und scanne ihn." +
            if (s.aufgabe == "beide") " Danach tippst du noch einen Spruch ab." else ""
        btn.visibility = View.VISIBLE
        listOf(spruchView, eingabe, fehler, fertig).forEach { it.visibility = View.GONE }
    }

    /** Spruch anzeigen. [station]: Link der Weckstation, die selbst prüft; null = hier auf dem Handy prüfen. */
    private fun zeigeSpruch(text: String, station: String?) {
        spruch = text; stationUrl = station
        info.text = if (gescannt) "Gescannt! Jetzt tippe diesen Satz genau ab:" else "Guten Morgen! Tippe diesen Satz genau ab:"
        spruchView.text = text
        btn.visibility = View.GONE
        listOf(spruchView, eingabe, fehler, fertig).forEach { it.visibility = View.VISIBLE }
        eingabe.setText(""); fehler.text = ""
        eingabe.requestFocus()
        eingabe.postDelayed({ getSystemService(InputMethodManager::class.java).showSoftInput(eingabe, 0) }, 300)
    }

    private fun pruefen() {
        val t = eingabe.text.toString()
        val st = stationUrl
        if (st == null) {
            if (Spruch.ok(spruch, t)) done("Spruch abgetippt") else fehler.text = Spruch.fehler(spruch, t)
            return
        }
        fehler.text = "Prüfe bei der Weckstation …"
        thread {
            val r = frage(st + "?json=1&t=" + URLEncoder.encode(t, "UTF-8"))
            runOnUiThread {
                when {
                    r == null -> fehler.text = "Die Weckstation ist nicht erreichbar. Gleiches WLAN?"
                    r.optBoolean("ok") -> nachStation()
                    else -> fehler.text = r.optString("fehler").ifEmpty { Spruch.fehler(spruch, t) }
                }
            }
        }
    }

    private fun startScan() = scan.launch(
        ScanOptions().setDesiredBarcodeFormats(ScanOptions.QR_CODE).setBeepEnabled(false)
            .setOrientationLocked(false).setPrompt("Code der Weckstation oder den Ausdruck scannen")
    )

    override fun onResume() {
        super.onResume()
        if (Settings(this).ringingSince == 0L) finish() // schon aus
    }

    /** Ruft den Link der Weckstation auf. Antwort als JSON, oder null, wenn sie nicht erreichbar ist oder den Code nicht kennt. */
    private fun frage(url: String): JSONObject? = try {
        (URL(url).openConnection() as HttpURLConnection).run {
            connectTimeout = 5000; readTimeout = 5000
            val c = responseCode
            val body = if (c == 200) inputStream.bufferedReader().readText() else ""
            disconnect()
            when {
                c != 200 -> null
                else -> runCatching { JSONObject(body) }.getOrElse { JSONObject().put("ok", true) } // ältere Station ohne JSON
            }
        }
    } catch (e: Exception) { null }

    /** Station ist aus. Wenn auf dem Handy "beide" eingestellt ist, kommt noch der eigene Spruch. */
    private fun nachStation() {
        if (s.aufgabe == "beide" && stationUrl == null) zeigeSpruch(s.spruch(this), null) else done("Weckstation gescannt")
    }

    /** Ausdruck: eigener Geheimcode. Weckstation: deren Link aufrufen, damit Mac/Tablet auch verstummen. */
    private fun check(code: String) {
        when {
            code == s.paperCode -> {
                gescannt = true
                if (s.aufgabe == "beide") zeigeSpruch(s.spruch(this), null) else done("Ausdruck gescannt")
            }
            Regex("^https?://[^/\\s]+/aus/[0-9a-f]{16,}$").matches(code) -> {
                info.text = "Prüfe den Code bei der Weckstation …"
                thread {
                    val r = frage("$code?json=1")
                    runOnUiThread {
                        gescannt = r != null
                        when {
                            r == null -> info.text = "Die Weckstation kennt diesen Code nicht oder ist nicht erreichbar. Gleiches WLAN? Sonst den Ausdruck scannen."
                            r.optBoolean("ok") -> nachStation()
                            // Station will selbst einen Spruch: den hier abtippen, sie prüft ihn
                            else -> zeigeSpruch(r.optString("spruch"), code)
                        }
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
