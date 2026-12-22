package io.github.kaihrschmidpixel.wecker

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log

/** Was die Dart-Seite zuletzt gestellt hat. Übersteht App-Ende und Neustart. */
class Plan(ctx: Context) {
    private val p = ctx.getSharedPreferences("wecker_plan", Context.MODE_PRIVATE)

    var zeiten: List<Long>
        get() = p.getString("zeiten", "")!!.split(',').mapNotNull { it.toLongOrNull() }
        set(v) { p.edit().putString("zeiten", v.joinToString(",")).commit() }
    var klang: String
        get() = p.getString("klang", "morgenstimmung")!!
        set(v) = p.edit().putString("klang", v).apply()
    var titel: String
        get() = p.getString("titel", "Guten Morgen!")!!
        set(v) = p.edit().putString("titel", v).apply()

    /** 0 = klingelt gerade nicht. */
    var klingeltSeit: Long
        get() = p.getLong("klingeltSeit", 0)
        set(v) { p.edit().putLong("klingeltSeit", v).commit() }
}

object Planer {
    private fun ausloeser(ctx: Context) = PendingIntent.getBroadcast(
        ctx, 1, Intent(ctx, AlarmEmpfaenger::class.java), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
    )

    /** Stellt den nächsten Alarm der Liste; jeder Alarm stellt dann den folgenden. */
    fun stellen(ctx: Context, sofort: Boolean = false) {
        val am = ctx.getSystemService(AlarmManager::class.java)
        val jetzt = System.currentTimeMillis()
        val t = if (sofort) jetzt + 5000 else Plan(ctx).zeiten.filter { it > jetzt }.minOrNull()
        if (t == null) { am.cancel(ausloeser(ctx)); return }
        val zeigen = PendingIntent.getActivity(ctx, 2, Intent(ctx, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        try {
            am.setAlarmClock(AlarmManager.AlarmClockInfo(t, zeigen), ausloeser(ctx))
        } catch (e: SecurityException) { // Android 12 ohne Erlaubnis für exakte Alarme
            Log.w("Wecker", "exakter Alarm nicht erlaubt", e)
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, t, ausloeser(ctx))
        }
    }

    fun darfExakt(ctx: Context) = Build.VERSION.SDK_INT < 31 || ctx.getSystemService(AlarmManager::class.java).canScheduleExactAlarms()
}

class AlarmEmpfaenger : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        val p = Plan(ctx)
        if (p.klingeltSeit == 0L) p.klingeltSeit = System.currentTimeMillis()
        ctx.startForegroundService(Intent(ctx, Klingeldienst::class.java))
        Planer.stellen(ctx)
    }
}

class NeustartEmpfaenger : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        val p = Plan(ctx)
        val seit = p.klingeltSeit
        // Handy während des Alarms neu gestartet: gleich weiterklingeln
        val weiter = seit != 0L && System.currentTimeMillis() - seit < Klingeldienst.MAX_MS
        if (!weiter) p.klingeltSeit = 0
        Planer.stellen(ctx, sofort = weiter)
    }
}
