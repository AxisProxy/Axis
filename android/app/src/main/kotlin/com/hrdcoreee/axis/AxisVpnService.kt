package com.hrdcoreee.axis

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.net.VpnService
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import hev.htproxy.TProxyService
import java.io.File
import java.net.InetSocketAddress
import java.net.Socket

class AxisVpnService : VpnService() {
    companion object {
        const val ACTION_START = "com.hrdcoreee.axis.START_VPN"
        const val ACTION_STOP = "com.hrdcoreee.axis.STOP_VPN"
        private const val CHANNEL_ID = "axis_vpn_channel"
        private const val NOTIFICATION_ID = 1

        @Volatile
        var isRunning: Boolean = false
            private set
    }

    private var tunInterface: ParcelFileDescriptor? = null
    private var watchdogThread: Thread? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopVpn()
            return START_NOT_STICKY
        }
        startVpn()
        return START_NOT_STICKY
    }

    @Synchronized
    private fun startVpn() {
        createNotificationChannel()
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
        val pendingIntent = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val notification = Notification.Builder(this, CHANNEL_ID)
            .setContentTitle("Axis")
            .setContentText("VPN active")
            .setSmallIcon(R.drawable.ic_launcher_monochrome)
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .build()

        startForeground(NOTIFICATION_ID, notification)

        if (tunInterface != null) return

        val builder = Builder()
            .setSession("Axis")
            .setMtu(8500)
            .addAddress("172.19.0.1", 30)
            .addRoute("0.0.0.0", 0)
            .addDnsServer("1.1.1.1")
            .addDnsServer("8.8.8.8")

        try {
            builder.addDisallowedApplication(packageName)
        } catch (_: Exception) {
        }

        val pfd = builder.establish()
        if (pfd == null) {
            stopVpn()
            return
        }
        tunInterface = pfd
        isRunning = true

        val configFile = File(cacheDir, "tproxy.yaml")
        configFile.writeText(
            """
            tunnel:
              mtu: 8500
            socks5:
              port: 2080
              address: 127.0.0.1
              udp: udp
            misc:
              task-stack-size: 81920
            """.trimIndent()
        )

        TProxyService.TProxyStartService(configFile.absolutePath, pfd.fd)
        startWatchdog()
    }

    private fun startWatchdog() {
        watchdogThread?.interrupt()
        val thread = Thread {
            var consecutiveFailures = 0
            while (isRunning && !Thread.currentThread().isInterrupted) {
                try {
                    Thread.sleep(4000)
                } catch (_: InterruptedException) {
                    break
                }
                if (!isRunning) break
                val alive = try {
                    Socket().use { socket ->
                        socket.connect(InetSocketAddress("127.0.0.1", 2080), 800)
                        true
                    }
                } catch (_: Exception) {
                    false
                }
                if (alive) {
                    consecutiveFailures = 0
                } else {
                    consecutiveFailures++
                    if (consecutiveFailures >= 3 && isRunning) {
                        mainHandler.post { stopVpn() }
                        break
                    }
                }
            }
        }.apply {
            isDaemon = true
            name = "AxisMihomoWatchdog"
        }
        watchdogThread = thread
        thread.start()
    }

    @Synchronized
    private fun stopVpn() {
        isRunning = false
        watchdogThread?.interrupt()
        watchdogThread = null
        try {
            TProxyService.TProxyStopService()
        } catch (_: Exception) {
        }
        try {
            tunInterface?.close()
        } catch (_: Exception) {
        }
        tunInterface = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onRevoke() {
        stopVpn()
        super.onRevoke()
    }

    override fun onDestroy() {
        stopVpn()
        super.onDestroy()
    }

    private fun createNotificationChannel() {
        val manager = getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) == null) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Axis VPN",
                NotificationManager.IMPORTANCE_LOW
            )
            manager.createNotificationChannel(channel)
        }
    }
}
