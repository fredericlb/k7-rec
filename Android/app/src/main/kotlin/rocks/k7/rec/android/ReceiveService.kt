// ReceiveService.kt: keeps the process, and the Wi-Fi radio, alive while the Receive screen listens (docs/android.md).
// What a reader gets wrong: the server itself lives in `Receiver`; this service only holds the foreground and the locks.
package rocks.k7.rec.android

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.IBinder
import android.os.PowerManager

class ReceiveService : Service() {
    private var wifiLock: WifiManager.WifiLock? = null
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel(CHANNEL, "Receiving", NotificationManager.IMPORTANCE_LOW))
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        val notification = Notification.Builder(this, CHANNEL)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle("K7 REC is waiting for your iPhone")
            .setContentText("Keep this on until the iPhone has finished sending.")
            .setContentIntent(open)
            .setOngoing(true)
            .build()
        startForeground(NOTIFICATION, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        if (wifiLock == null) {
            wifiLock = (applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager)
                .createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "k7rec:receive").apply { setReferenceCounted(false); acquire() }
            wakeLock = (getSystemService(Context.POWER_SERVICE) as PowerManager)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "k7rec:receive").apply { setReferenceCounted(false); acquire(WAKE_LIMIT_MS) }
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        wifiLock?.takeIf { it.isHeld }?.release()
        wakeLock?.takeIf { it.isHeld }?.release()
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL = "receive"
        private const val NOTIFICATION = 7
        /** A wake lock is never held for ever: an hour is more than a push takes. */
        private const val WAKE_LIMIT_MS = 60L * 60 * 1000

        fun start(context: Context) { context.startForegroundService(Intent(context, ReceiveService::class.java)) }
        fun stop(context: Context) { context.stopService(Intent(context, ReceiveService::class.java)) }
    }
}
