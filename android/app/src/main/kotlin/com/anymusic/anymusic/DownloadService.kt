package com.anymusic.anymusic

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/**
 * Garde l'app active pendant les téléchargements, écran éteint ou autre app
 * devant. Il ne télécharge rien : le transfert reste côté Dart, ce service
 * empêche Android de le geler et montre l'avancement.
 */
class DownloadService : Service() {
    companion object {
        private const val CHANNEL = "com.anymusic.anymusic.channel.downloads"
        private const val ID = 4207

        // Android limite ce type de service à six heures par jour.
        private const val MAX_MS = 6 * 60 * 60 * 1000L

        // Tout passe par le fil principal.
        private var running: DownloadService? = null
        private var starting = false
        private var wanted = false
        private var text = ""
        private var percent: Int? = null

        fun show(context: Context, text: String, percent: Int?) {
            this.text = text
            this.percent = percent
            wanted = true
            running?.let { return it.refresh() }
            if (starting) return
            try {
                val intent = Intent(context, DownloadService::class.java)
                if (Build.VERSION.SDK_INT >= 26) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
                starting = true
            } catch (e: IllegalStateException) {
                // Démarrage refusé en arrière-plan : nouvel essai au prochain
                // avancement.
            }
        }

        fun hide() {
            wanted = false
            running?.finish()
        }
    }

    private var wakeLock: PowerManager.WakeLock? = null
    private var bound = false

    private val connection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, service: IBinder?) {}
        override fun onServiceDisconnected(name: ComponentName?) {}
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        starting = false
        try {
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(ID, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            } else {
                startForeground(ID, notification())
            }
        } catch (e: IllegalStateException) {
            stopSelf()
            return START_NOT_STICKY
        }
        running = this
        if (!wanted) {
            finish()
            return START_NOT_STICKY
        }
        if (wakeLock == null) {
            wakeLock = getSystemService(PowerManager::class.java)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "anymusic:downloads")
                .apply {
                    setReferenceCounted(false)
                    acquire(MAX_MS)
                }
        }
        if (!bound) {
            // audio_service détruit le moteur Flutter avec son service : le
            // garder lié laisse finir le téléchargement quand l'app est
            // balayée des applis récentes.
            bound = bindService(
                Intent("android.media.browse.MediaBrowserService")
                    .setClassName(this, "com.ryanheise.audioservice.AudioService"),
                connection,
                BIND_AUTO_CREATE,
            )
        }
        return START_NOT_STICKY
    }

    // Android 15+ : durée quotidienne épuisée, l'arrêt est obligatoire.
    override fun onTimeout(startId: Int, fgsType: Int) = finish()

    override fun onDestroy() {
        release()
        super.onDestroy()
    }

    private fun refresh() {
        getSystemService(NotificationManager::class.java).notify(ID, notification())
    }

    private fun finish() {
        release()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun release() {
        if (running === this) running = null
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        if (bound) {
            bound = false
            unbindService(connection)
        }
    }

    private fun notification(): Notification {
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(
                    CHANNEL,
                    "Téléchargements",
                    NotificationManager.IMPORTANCE_LOW,
                ),
            )
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        if (Build.VERSION.SDK_INT >= 31) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        packageManager.getLaunchIntentForPackage(packageName)?.let {
            builder.setContentIntent(
                PendingIntent.getActivity(this, 0, it, PendingIntent.FLAG_IMMUTABLE),
            )
        }
        return builder
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle("Téléchargement en cours")
            .setContentText(text)
            .setProgress(100, percent ?: 0, percent == null)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .build()
    }
}
