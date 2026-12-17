package local.wecker

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import java.security.SecureRandom
import java.util.Calendar

/** Einstellungen und Zeitplanung. Wochentage: 1 = Montag … 7 = Sonntag. */
class Settings(context: Context) {
    private val p = context.getSharedPreferences("wecker", Context.MODE_PRIVATE)

    var enabled: Boolean
        get() = p.getBoolean("enabled", false)
        set(v) = p.edit().putBoolean("enabled", v).apply()
    var hour: Int
        get() = p.getInt("hour", 5)
        set(v) = p.edit().putInt("hour", v).apply()
    var minute: Int
        get() = p.getInt("minute", 30)
        set(v) = p.edit().putInt("minute", v).apply()
    var days: Set<Int>
        get() = p.getStringSet("days", setOf("1", "2", "3", "4", "5", "6", "7"))!!.mapNotNull { it.toIntOrNull() }.toSet()
        set(v) = p.edit().putStringSet("days", v.map { it.toString() }.toSet()).apply()
    /** Seit wann es klingelt (0 = gerade nicht). Übersteht Absturz und Neustart. */
    var ringingSince: Long
        get() = p.getLong("ringingSince", 0)
        set(v) { p.edit().putLong("ringingSince", v).commit() }

    /** Ausschalten durch "qr" (scannen), "text" (Spruch abtippen) oder "beide" (erst scannen, dann abtippen). */
    var aufgabe: String
        get() = p.getString("aufgabe", "qr")!!.takeIf { it in listOf("qr", "text", "beide") } ?: "qr"
        set(v) = p.edit().putString("aufgabe", v).apply()

    /** Spruch für den laufenden Alarm. Bleibt gleich, bis der Alarm aus ist, damit man nicht neu würfeln kann. */
    fun spruch(ctx: Context): String {
        val since = ringingSince
        p.getString("spruch", null)?.takeIf { p.getLong("spruchFuer", -1) == since }?.let { return it }
        return Spruch.alle(ctx).random().also { p.edit().putString("spruch", it).putLong("spruchFuer", since).commit() }
    }

    /** Geheimer Code für den ausgedruckten Notfall-QR-Code. */
    val secret: String
        get() = p.getString("secret", null) ?: ByteArray(12).also { SecureRandom().nextBytes(it) }
            .joinToString("") { "%02x".format(it) }.also { p.edit().putString("secret", it).apply() }
    val paperCode get() = "wecker:$secret"
}

object Scheduler {
    const val ACTION_ALARM = "local.wecker.ALARM"

    fun isoDay(c: Calendar) = (c.get(Calendar.DAY_OF_WEEK) + 5) % 7 + 1

    fun next(s: Settings, now: Long = System.currentTimeMillis()): Long? {
        if (!s.enabled || s.days.isEmpty()) return null
        for (d in 0..7) {
            val c = Calendar.getInstance().apply {
                timeInMillis = now
                add(Calendar.DAY_OF_YEAR, d)
                set(Calendar.HOUR_OF_DAY, s.hour); set(Calendar.MINUTE, s.minute)
                set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
            }
            if (c.timeInMillis > now && isoDay(c) in s.days) return c.timeInMillis
        }
        return null
    }

    private fun operation(ctx: Context) = PendingIntent.getBroadcast(
        ctx, 1, Intent(ctx, AlarmReceiver::class.java).setAction(ACTION_ALARM),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
    )

    /** Plant den nächsten Alarm (oder in [at] ms, z. B. zum Weiterklingeln nach einem Neustart). */
    fun schedule(ctx: Context, at: Long? = null) {
        val am = ctx.getSystemService(AlarmManager::class.java)
        val t = at ?: next(Settings(ctx))
        if (t == null) { am.cancel(operation(ctx)); return }
        val show = PendingIntent.getActivity(ctx, 2, Intent(ctx, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        try {
            am.setAlarmClock(AlarmManager.AlarmClockInfo(t, show), operation(ctx))
        } catch (e: SecurityException) { // Android 12 ohne Erlaubnis für exakte Alarme
            Log.w("Wecker", "exakter Alarm nicht erlaubt", e)
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, t, operation(ctx))
        }
    }

    fun canExact(ctx: Context) =
        Build.VERSION.SDK_INT < 31 || ctx.getSystemService(AlarmManager::class.java).canScheduleExactAlarms()
}
