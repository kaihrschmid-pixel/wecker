package local.wecker

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat

/** Klingelt, bis per QR-Scan ausgeschaltet wird (höchstens eine Stunde). */
class AlarmService : Service() {
    companion object {
        const val ACTION_STOP = "local.wecker.STOP"
        const val MAX_MS = 60 * 60 * 1000L
        private const val CHANNEL = "alarm"
        private const val ID = 1

        fun stop(ctx: Context) {
            Settings(ctx).ringingSince = 0
            ctx.startService(Intent(ctx, AlarmService::class.java).setAction(ACTION_STOP))
        }
    }

    private var player: MediaPlayer? = null
    private var vibrator: Vibrator? = null
    private var wake: PowerManager.WakeLock? = null
    private val handler = Handler(Looper.getMainLooper())
    private var started = 0L

    override fun onBind(i: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val s = Settings(this)
        // Ohne Benachrichtigung darf der Dienst nicht laufen, also immer zuerst in den Vordergrund
        ServiceCompat.startForeground(this, ID, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        if (intent?.action == ACTION_STOP || s.ringingSince == 0L ||
            System.currentTimeMillis() - s.ringingSince > MAX_MS
        ) {
            s.ringingSince = 0
            shutdown()
            return START_NOT_STICKY
        }
        if (player == null) ring()
        return START_STICKY // vom System beendet: neu starten und weiterklingeln
    }

    private fun notification(): Notification {
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(
            NotificationChannel(CHANNEL, "Alarm", NotificationManager.IMPORTANCE_HIGH).apply {
                setSound(null, null); enableVibration(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
        )
        val full = PendingIntent.getActivity(
            this, 3, Intent(this, AlarmActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        return NotificationCompat.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_alarm)
            .setContentTitle("Guten Morgen!")
            .setContentText(
                when (Settings(this).aufgabe) {
                    "text" -> "Zum Ausschalten einen Spruch abtippen."
                    "beide" -> "Zum Ausschalten den QR-Code scannen und einen Spruch abtippen."
                    else -> "Zum Ausschalten den QR-Code scannen."
                }
            )
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setContentIntent(full)
            .setFullScreenIntent(full, true)
            .build()
    }

    private fun ring() {
        started = System.currentTimeMillis()
        wake = getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Wecker:alarm").apply { acquire(MAX_MS) }
        player = MediaPlayer().apply {
            setAudioAttributes(
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build()
            )
            val afd = resources.openRawResourceFd(R.raw.morgenstimmung)
            setDataSource(afd.fileDescriptor, afd.startOffset, afd.length); afd.close()
            isLooping = true
            setVolume(0.2f, 0.2f)
            prepare(); start()
        }
        @Suppress("DEPRECATION")
        vibrator = (getSystemService(Context.VIBRATOR_SERVICE) as Vibrator).apply {
            vibrate(VibrationEffect.createWaveform(longArrayOf(0, 600, 900), 0), 
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build())
        }
        handler.post(keepUp)
    }

    /** Alle 2 s: Alarm-Lautstärke wieder auf Maximum, Musik in 2 min von 20 % auf 100 %, Anzeige zurückholen. */
    private val keepUp = object : Runnable {
        override fun run() {
            val am = getSystemService(AudioManager::class.java)
            val max = am.getStreamMaxVolume(AudioManager.STREAM_ALARM)
            if (am.getStreamVolume(AudioManager.STREAM_ALARM) < max) am.setStreamVolume(AudioManager.STREAM_ALARM, max, 0)
            val v = (0.2f + 0.8f * (System.currentTimeMillis() - started) / 120_000f).coerceAtMost(1f)
            player?.setVolume(v, v)
            if (System.currentTimeMillis() - Settings(this@AlarmService).ringingSince > MAX_MS) {
                AlarmService.stop(this@AlarmService); return
            }
            handler.postDelayed(this, 2000)
        }
    }

    private fun shutdown() {
        handler.removeCallbacks(keepUp)
        player?.run { stop(); release() }; player = null
        vibrator?.cancel(); vibrator = null
        wake?.takeIf { it.isHeld }?.release(); wake = null
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        handler.removeCallbacks(keepUp)
        player?.release(); player = null
        vibrator?.cancel()
        wake?.takeIf { it.isHeld }?.release()
        super.onDestroy()
    }
}
