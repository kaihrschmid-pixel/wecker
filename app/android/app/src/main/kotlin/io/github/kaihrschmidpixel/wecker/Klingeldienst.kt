package io.github.kaihrschmidpixel.wecker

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
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import io.flutter.FlutterInjector

/** Klingelt, bis die App die Aufgabe als gelöst meldet (höchstens eine Stunde). Läuft auch ohne geöffnete App. */
class Klingeldienst : Service() {
    companion object {
        const val MAX_MS = 60 * 60 * 1000L
        private const val KANAL = "alarm"
        private const val NR = 1

        @Volatile var laeuft = false
            private set

        fun stoppen(ctx: Context) {
            Plan(ctx).klingeltSeit = 0
            ctx.stopService(Intent(ctx, Klingeldienst::class.java))
        }
    }

    private var spieler: MediaPlayer? = null
    private var vibrator: Vibrator? = null
    private var wach: PowerManager.WakeLock? = null
    private val takt = Handler(Looper.getMainLooper())
    private var seit = 0L
    private var alteLautstaerke = -1

    override fun onBind(i: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // Android verlangt die Benachrichtigung sofort, auch wenn gleich wieder Schluss ist
        if (Build.VERSION.SDK_INT >= 29) startForeground(NR, mitteilung(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        else startForeground(NR, mitteilung())
        val p = Plan(this)
        if (p.klingeltSeit == 0L || System.currentTimeMillis() - p.klingeltSeit > MAX_MS) {
            p.klingeltSeit = 0
            stopSelf()
            return START_NOT_STICKY
        }
        if (!laeuft) klingeln(p)
        return START_STICKY // vom System beendet: neu starten und weiterklingeln
    }

    private fun mitteilung(): Notification {
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(KANAL, "Alarm", NotificationManager.IMPORTANCE_HIGH).apply {
                setSound(null, null)
                enableVibration(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
        )
        val oeffnen = PendingIntent.getActivity(
            this, 3, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        return Notification.Builder(this, KANAL)
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle(Plan(this).titel)
            .setContentText("Zum Ausschalten die Aufgabe lösen.")
            .setCategory(Notification.CATEGORY_ALARM)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setContentIntent(oeffnen)
            .setFullScreenIntent(oeffnen, true)
            .build()
    }

    private fun klingeln(p: Plan) {
        laeuft = true
        seit = System.currentTimeMillis()
        wach = getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Wecker:alarm").apply { acquire(MAX_MS) }
        val art = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build()
        alteLautstaerke = getSystemService(AudioManager::class.java).getStreamVolume(AudioManager.STREAM_ALARM)
        spieler = runCatching {
            MediaPlayer().apply {
                setAudioAttributes(art)
                val datei = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset("assets/klang/${p.klang}.wav")
                assets.openFd(datei).use { setDataSource(it.fileDescriptor, it.startOffset, it.length) }
                isLooping = true
                setVolume(0.2f, 0.2f)
                prepare()
                start()
            }
        }.getOrNull() ?: MediaPlayer.create(this, android.provider.Settings.System.DEFAULT_ALARM_ALERT_URI, null, art, 0)
            ?.apply { isLooping = true; start() }
        @Suppress("DEPRECATION")
        vibrator = (getSystemService(Context.VIBRATOR_SERVICE) as Vibrator).apply {
            vibrate(VibrationEffect.createWaveform(longArrayOf(0, 600, 900), 0), art)
        }
        takt.post(halten)
    }

    /** Alle 2 s: Alarm-Lautstärke auf Maximum, Musik in 2 Minuten von 20 % auf 100 %. */
    private val halten = object : Runnable {
        override fun run() {
            val am = getSystemService(AudioManager::class.java)
            val max = am.getStreamMaxVolume(AudioManager.STREAM_ALARM)
            if (am.getStreamVolume(AudioManager.STREAM_ALARM) < max) runCatching { am.setStreamVolume(AudioManager.STREAM_ALARM, max, 0) }
            val v = (0.2f + 0.8f * (System.currentTimeMillis() - seit) / 120_000f).coerceAtMost(1f)
            spieler?.setVolume(v, v)
            if (System.currentTimeMillis() - Plan(this@Klingeldienst).klingeltSeit > MAX_MS) return stoppen(this@Klingeldienst)
            takt.postDelayed(this, 2000)
        }
    }

    override fun onDestroy() {
        takt.removeCallbacks(halten)
        spieler?.release()
        spieler = null
        vibrator?.cancel()
        wach?.takeIf { it.isHeld }?.release()
        if (alteLautstaerke >= 0)
            runCatching { getSystemService(AudioManager::class.java).setStreamVolume(AudioManager.STREAM_ALARM, alteLautstaerke, 0) }
        laeuft = false
        super.onDestroy()
    }
}
