package local.wecker

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        val s = Settings(ctx)
        if (s.ringingSince == 0L) s.ringingSince = System.currentTimeMillis()
        ctx.startForegroundService(Intent(ctx, AlarmService::class.java))
        Scheduler.schedule(ctx) // gleich den nächsten Tag planen
    }
}

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        val s = Settings(ctx)
        val since = s.ringingSince
        if (since != 0L && System.currentTimeMillis() - since < AlarmService.MAX_MS) {
            // Handy während des Alarms neu gestartet: in 5 s weiterklingeln. Danach wieder den Tagesplan.
            Scheduler.schedule(ctx, System.currentTimeMillis() + 5000)
        } else {
            if (since != 0L) s.ringingSince = 0
            Scheduler.schedule(ctx)
        }
    }
}
