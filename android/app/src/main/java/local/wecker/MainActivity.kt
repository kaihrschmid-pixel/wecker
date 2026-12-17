package local.wecker

import android.Manifest
import android.app.AlertDialog
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings as SysSettings
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.CheckBox
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.RadioButton
import android.widget.RadioGroup
import android.widget.ScrollView
import android.widget.Switch
import android.widget.TextView
import android.widget.TimePicker
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts
import com.google.zxing.BarcodeFormat
import com.journeyapps.barcodescanner.BarcodeEncoder
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class MainActivity : ComponentActivity() {
    private lateinit var s: Settings
    private lateinit var status: TextView
    private lateinit var hints: LinearLayout
    private val askPerms = registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { refresh() }

    override fun onCreate(b: Bundle?) {
        super.onCreate(b)
        s = Settings(this)
        val dp = resources.displayMetrics.density
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; setPadding((20 * dp).toInt(), (24 * dp).toInt(), (20 * dp).toInt(), (24 * dp).toInt())
        }
        fun label(t: String, size: Float = 16f) = TextView(this).apply { text = t; textSize = size; setTextColor(Color.DKGRAY); setPadding(0, (12 * dp).toInt(), 0, (4 * dp).toInt()) }

        root.addView(label("Wecker", 28f).apply { setTextColor(Color.BLACK) })
        status = label("", 18f).apply { setTextColor(Color.BLACK) }
        root.addView(status)

        val on = Switch(this).apply { text = "Wecker an"; textSize = 18f; isChecked = s.enabled }
        root.addView(on)

        val time = TimePicker(this).apply {
            setIs24HourView(true); hour = s.hour; minute = s.minute
        }
        root.addView(time)

        root.addView(label("Wochentage"))
        val names = listOf("Mo", "Di", "Mi", "Do", "Fr", "Sa", "So")
        val boxes = names.mapIndexed { i, n -> CheckBox(this).apply { text = n; isChecked = (i + 1) in s.days } }
        root.addView(LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; boxes.forEach { addView(it) } })

        root.addView(label("Ausschalten durch"))
        val modes = listOf("qr" to "QR-Code scannen", "text" to "Spruch abtippen", "beide" to "Scannen und dann Spruch abtippen")
        val radios = modes.map { (k, t) -> RadioButton(this).apply { text = t; id = View.generateViewId(); tag = k } }
        val group = RadioGroup(this).apply { radios.forEach { addView(it) } }
        group.check(radios.first { it.tag == s.aufgabe }.id)
        root.addView(group)

        fun button(t: String, f: () -> Unit) = Button(this).apply { text = t; setOnClickListener { f() } }.also { root.addView(it) }

        button("Speichern") {
            s.enabled = on.isChecked; s.hour = time.hour; s.minute = time.minute
            s.days = boxes.mapIndexedNotNull { i, c -> if (c.isChecked) i + 1 else null }.toSet()
            s.aufgabe = radios.first { it.id == group.checkedRadioButtonId }.tag as String
            Scheduler.schedule(this); refresh()
            Toast.makeText(this, "Gespeichert", Toast.LENGTH_SHORT).show()
        }
        button("Probe-Alarm") {
            s.ringingSince = System.currentTimeMillis()
            startForegroundService(Intent(this, AlarmService::class.java))
            startActivity(Intent(this, AlarmActivity::class.java))
        }
        button("Ausdruck-Code zeigen") { showPaperCode() }

        root.addView(label("Scannen geht mit dem QR-Code der Weckstation (Mac, PC oder Tablet in der Küche) " +
            "oder mit deinem Ausdruck. Für den Ausdruck den Code oben anzeigen, Screenshot machen, drucken und dort aufhängen, " +
            "wo du morgens hinmusst. Beim Spruch musst du einen motivierenden Satz genau abtippen; " +
            "verlangt die Weckstation selbst einen Spruch, tippst du deren Satz ab."))

        hints = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        root.addView(hints)
        setContentView(ScrollView(this).apply { setBackgroundColor(Color.WHITE); addView(root) })

        val need = mutableListOf(Manifest.permission.CAMERA)
        if (Build.VERSION.SDK_INT >= 33) need += Manifest.permission.POST_NOTIFICATIONS
        val missing = need.filter { checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
        if (missing.isNotEmpty()) askPerms.launch(missing.toTypedArray())
    }

    override fun onResume() {
        super.onResume()
        if (s.ringingSince != 0L) startActivity(Intent(this, AlarmActivity::class.java)) // klingelt noch: kein Schummeln über die Einstellungen
        refresh()
    }

    private fun refresh() {
        val t = Scheduler.next(s)
        status.text = if (t == null) "Kein Alarm geplant" else
            "Nächster Alarm: " + SimpleDateFormat("EEEE, HH:mm", Locale.GERMAN).format(Date(t))
        hints.removeAllViews()
        fun hint(text: String, action: Intent) = hints.addView(Button(this).apply {
            this.text = text; setTextColor(Color.rgb(0xb0, 0x30, 0x20)); gravity = Gravity.START
            setOnClickListener { runCatching { startActivity(action) } }
        })
        val pkg = Uri.parse("package:$packageName")
        if (!Scheduler.canExact(this))
            hint("⚠ Exakte Alarme erlauben", Intent(SysSettings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, pkg))
        if (Build.VERSION.SDK_INT >= 34 && !getSystemService(NotificationManager::class.java).canUseFullScreenIntent())
            hint("⚠ Vollbild-Alarm erlauben", Intent(SysSettings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, pkg))
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)
            hint("⚠ Benachrichtigungen erlauben", Intent(SysSettings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(SysSettings.EXTRA_APP_PACKAGE, packageName))
        if (!getSystemService(android.os.PowerManager::class.java).isIgnoringBatteryOptimizations(packageName))
            hint("Tipp: Akku-Optimierung für den Wecker ausschalten", Intent(SysSettings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
    }

    private fun showPaperCode() {
        val bmp = BarcodeEncoder().encodeBitmap(s.paperCode, BarcodeFormat.QR_CODE, 900, 900)
        AlertDialog.Builder(this)
            .setTitle("Dein Ausdruck-Code")
            .setMessage("Screenshot machen, ausdrucken und dort aufhängen, wo du morgens hinmusst. Mit diesem Handy selbst lässt er sich nicht vom Bildschirm scannen.")
            .setView(ImageView(this).apply { setImageBitmap(bmp); adjustViewBounds = true })
            .setPositiveButton("Fertig", null)
            .show()
    }
}
