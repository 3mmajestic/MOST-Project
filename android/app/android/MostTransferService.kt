package pl.majestic.most

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

class MostTransferService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null

    private var english = false
    private var progress = false
    private var busy = false
    private var connected = false
    private var percent = 0

    companion object {
        private var current: MostTransferService? = null
        fun report(value: Int) {
            val service = current ?: return
            if (!service.busy || !service.progress || service.percent == value) return
            service.percent = value.coerceIn(0, 100)
            runCatching {
                (service.getSystemService(NOTIFICATION_SERVICE) as NotificationManager)
                    .notify(NOTIFICATION_ID, service.buildNotification())
            }
        }
        private const val CHANNEL_ID = "most_file_transfer"
        private const val NOTIFICATION_ID = 45874
        private const val WAKE_LOCK_TIMEOUT_MS = 3L * 60L * 60L * 1000L
    }

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        english = intent?.getBooleanExtra("english", false) == true
        progress = intent?.getBooleanExtra("progress", false) == true
        // Without "busy" MOST is only connected: no wake lock, so the phone
        // can sleep, but the service keeps the session and its socket alive.
        busy = intent?.getBooleanExtra("busy", true) != false
        connected = intent?.getBooleanExtra("connected", true) != false
        percent = 0
        current = this
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
        if (busy) acquireWakeLock() else releaseWakeLock()
        if (busy && intent?.getBooleanExtra("receiving", false) == true) acquireWifiLock() else releaseWifiLock()
        return START_NOT_STICKY
    }

    // Android 15 limits data sync services to 6 hours a day. Stop cleanly
    // instead of being stopped with an error; MOST then behaves as before.
    override fun onTimeout(startId: Int, fgsType: Int) {
        stopSelf()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Transfer plików Flit",
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "Widoczne, gdy Flit czeka na połączenia, jest połączony lub przesyła plik."
            setShowBadge(false)
        }
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }

    private fun buildNotification(): Notification {
        val openApp = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            },
            PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        if (busy && progress) builder.setProgress(100, percent, false)
        return builder
            .setSmallIcon(android.R.drawable.stat_sys_upload)
            .setContentTitle("Flit")
            .setContentText(when {
                busy && english -> "Local network file transfer"
                busy -> "Przesyłanie pliku w sieci lokalnej"
                connected && english -> "Connected on the local network. Tap to open."
                connected -> "Połączono w sieci lokalnej. Dotknij, aby otworzyć."
                english -> "Waiting for computers on the local network."
                else -> "Czekam na komputery w sieci lokalnej."
            })
            .setCategory(Notification.CATEGORY_SERVICE)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openApp)
            .build()
    }

    private fun acquireWakeLock() {
        val powerManager = getSystemService(POWER_SERVICE) as PowerManager
        if (wakeLock?.isHeld == true) return
        wakeLock = powerManager.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "MOST:FileTransfer"
        ).apply {
            setReferenceCounted(false)
            acquire(WAKE_LOCK_TIMEOUT_MS)
        }
    }

    // Wi-Fi power saving delays frames that the router buffers for the phone,
    // which slows downloads. Held only while the phone receives: in 0.3.6-dev
    // holding it while sending coincided with slower uploads.
    // Android 10+ honours the low-latency mode while MOST is on screen;
    // older versions use the high-performance mode.
    private fun acquireWifiLock() {
        if (wifiLock?.isHeld == true) return
        runCatching {
            val wifi = applicationContext.getSystemService(WIFI_SERVICE) as WifiManager
            val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                WifiManager.WIFI_MODE_FULL_LOW_LATENCY
            } else {
                @Suppress("DEPRECATION")
                WifiManager.WIFI_MODE_FULL_HIGH_PERF
            }
            wifiLock = wifi.createWifiLock(mode, "MOST:FileTransfer").apply {
                setReferenceCounted(false)
                acquire()
            }
        }
    }

    private fun releaseWakeLock() {
        wakeLock?.let { lock ->
            runCatching { if (lock.isHeld) lock.release() }
        }
        wakeLock = null
    }

    private fun releaseWifiLock() {
        wifiLock?.let { lock ->
            runCatching { if (lock.isHeld) lock.release() }
        }
        wifiLock = null
    }

    override fun onDestroy() {
        if (current === this) current = null
        releaseWifiLock()
        releaseWakeLock()
        super.onDestroy()
    }

    // MOST was swiped away from the recent apps: end the session and the
    // process, so the next start begins with free ports.
    override fun onTaskRemoved(rootIntent: Intent?) {
        stopSelf()
        MainActivity.endProcessWhenClosed(true)
        super.onTaskRemoved(rootIntent)
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
