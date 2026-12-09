package com.hrdcoreee.axis

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Intent
import android.net.VpnService
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.service.quicksettings.TileService
import hev.htproxy.TProxyService
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.InetSocketAddress
import java.net.Socket
import java.util.concurrent.TimeUnit

class AxisVpnService : VpnService() {
    companion object {
        const val ACTION_START = "com.hrdcoreee.axis.START_VPN"
        const val ACTION_STOP = "com.hrdcoreee.axis.STOP_VPN"
        const val ACTION_UPDATE_NOTIFICATION = "com.hrdcoreee.axis.UPDATE_NOTIFICATION"
        const val EXTRA_MIHOMO_PATH = "mihomo_path"
        const val EXTRA_DATA_DIR = "data_dir"
        const val EXTRA_CONFIG_PATH = "config_path"
        const val EXTRA_SERVER_NAME = "server_name"
        const val EXTRA_SPLIT_MODE = "split_mode"
        const val EXTRA_SPLIT_PACKAGES = "split_packages"
        const val STATE_MARKER_FILE = "vpn_active"
        const val LAUNCH_CONFIG_FILE = "last_vpn_launch.json"

        private const val CHANNEL_ID = "axis_vpn_channel"
        private const val NOTIFICATION_ID = 1

        @Volatile
        var isRunning: Boolean = false
            private set
    }

    private var tunInterface: ParcelFileDescriptor? = null
    private var mihomoProcess: Process? = null
    private var workerThread: Thread? = null
    private var watchdogThread: Thread? = null
    private var activeServerName: String? = null
    private var lastMihomoPath: String? = null
    private var lastDataDir: String? = null
    private var lastConfigPath: String? = null
    @Volatile
    private var isStopping: Boolean = false
    @Volatile
    private var isRestartingMihomo: Boolean = false
    private var restartAttempts: Int = 0
    private var lastRestartAtMs: Long = 0L
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopVpn()
            return START_NOT_STICKY
        }
        if (intent?.action == ACTION_UPDATE_NOTIFICATION) {
            val serverName = intent.getStringExtra(EXTRA_SERVER_NAME)?.trim()
            if (!serverName.isNullOrEmpty()) {
                activeServerName = serverName
                saveLaunchConfig(null, null, null, serverName)
            }
            if (isRunning) {
                val manager = getSystemService(NotificationManager::class.java)
                manager?.notify(NOTIFICATION_ID, buildNotification())
                requestTileUpdate()
            }
            return START_NOT_STICKY
        }

        val mihomoPath = intent?.getStringExtra(EXTRA_MIHOMO_PATH)
        val dataDir = intent?.getStringExtra(EXTRA_DATA_DIR)
        val configPath = intent?.getStringExtra(EXTRA_CONFIG_PATH)
        val serverName = intent?.getStringExtra(EXTRA_SERVER_NAME)?.trim()
        val splitMode = intent?.getStringExtra(EXTRA_SPLIT_MODE)?.trim()
        val splitPackages = intent?.getStringArrayListExtra(EXTRA_SPLIT_PACKAGES)
        if (!serverName.isNullOrEmpty()) {
            activeServerName = serverName
        }
        saveLaunchConfig(mihomoPath, dataDir, configPath, serverName, splitMode, splitPackages)

        startForegroundNotification()
        startVpnAsync(mihomoPath, dataDir, configPath, splitMode, splitPackages)
        return START_NOT_STICKY
    }

    private fun buildNotification(): Notification {
        createNotificationChannel()
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        val contentIntent = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val stopIntent = Intent(this, AxisVpnService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPendingIntent = PendingIntent.getService(
            this,
            1,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val contentText = activeServerName?.takeIf { it.isNotBlank() } ?: "VPN active"

        return Notification.Builder(this, CHANNEL_ID)
            .setContentTitle("Axis")
            .setContentText(contentText)
            .setSmallIcon(R.drawable.ic_stat_axis)
            .setContentIntent(contentIntent)
            .setOngoing(true)
            .addAction(
                Notification.Action.Builder(
                    null,
                    "Disconnect",
                    stopPendingIntent
                ).build()
            )
            .build()
    }

    private fun startForegroundNotification() {
        startForeground(NOTIFICATION_ID, buildNotification())
    }

    private fun startVpnAsync(
        mihomoPath: String?,
        dataDir: String?,
        configPath: String?,
        splitMode: String?,
        splitPackages: List<String>?
    ) {
        workerThread?.interrupt()
        val thread = Thread {
            startVpnInternal(mihomoPath, dataDir, configPath, splitMode, splitPackages)
        }.apply {
            isDaemon = true
            name = "AxisVpnStarter"
        }
        workerThread = thread
        thread.start()
    }

    @Synchronized
    private fun startVpnInternal(
        mihomoPath: String?,
        dataDir: String?,
        configPath: String?,
        splitMode: String?,
        splitPackages: List<String>?
    ) {
        if (tunInterface != null && isRunning) return

        isStopping = false
        restartAttempts = 0
        lastMihomoPath = mihomoPath
        lastDataDir = dataDir
        lastConfigPath = configPath

        // Stop any stale Mihomo instance before starting a fresh one.
        stopMihomoProcess()

        if (!mihomoPath.isNullOrEmpty() && !dataDir.isNullOrEmpty() && !configPath.isNullOrEmpty()) {
            val started = startMihomoProcess(mihomoPath, dataDir, configPath)
            if (!started) {
                mainHandler.post { stopVpn() }
                return
            }
        }

        val builder = Builder()
            .setSession("Axis")
            .setMtu(8500)
            .addAddress("172.19.0.1", 30)
            .addRoute("0.0.0.0", 0)
            .addDnsServer("1.1.1.1")
            .addDnsServer("8.8.8.8")

        val packages = (splitPackages ?: emptyList()).filter { it.isNotBlank() && it != packageName }
        if (splitMode == "only" && packages.isNotEmpty()) {
            for (pkg in packages) {
                try {
                    builder.addAllowedApplication(pkg)
                } catch (_: Exception) {
                }
            }
        } else {
            try {
                builder.addDisallowedApplication(packageName)
            } catch (_: Exception) {
            }
            if (splitMode == "bypass") {
                for (pkg in packages) {
                    try {
                        builder.addDisallowedApplication(pkg)
                    } catch (_: Exception) {
                    }
                }
            }
        }

        val pfd = builder.establish()
        if (pfd == null) {
            mainHandler.post { stopVpn() }
            return
        }
        tunInterface = pfd
        isRunning = true
        writeStateMarker(true)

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
        requestTileUpdate()
        startWatchdog()
    }

    private fun startMihomoProcess(mihomoPath: String, dataDir: String, configPath: String): Boolean {
        return try {
            val proc = ProcessBuilder(mihomoPath, "-d", dataDir, "-f", configPath)
                .directory(File(dataDir))
                .redirectErrorStream(true)
                .start()
            mihomoProcess = proc

            // Drain process output so the pipe buffer never blocks Mihomo.
            Thread {
                try {
                    proc.inputStream.bufferedReader().use { reader ->
                        while (reader.readLine() != null) {
                            // Discard logs after draining.
                        }
                    }
                } catch (_: Exception) {
                }
            }.apply {
                isDaemon = true
                name = "AxisMihomoStdout"
                start()
            }

            // Monitor unexpected Mihomo exit and attempt up to 2 soft restarts before tearing down VPN.
            Thread {
                try {
                    proc.waitFor()
                } catch (_: InterruptedException) {
                    return@Thread
                }
                if (mihomoProcess === proc && isRunning && !isStopping) {
                    val now = System.currentTimeMillis()
                    if (now - lastRestartAtMs > 120_000L) {
                        restartAttempts = 0
                    }
                    val path = lastMihomoPath
                    val dir = lastDataDir
                    val cfg = lastConfigPath
                    if (restartAttempts < 2 && !path.isNullOrEmpty() && !dir.isNullOrEmpty() && !cfg.isNullOrEmpty()) {
                        restartAttempts++
                        lastRestartAtMs = now
                        isRestartingMihomo = true
                        try {
                            Thread.sleep(400)
                        } catch (_: InterruptedException) {
                            isRestartingMihomo = false
                            return@Thread
                        }
                        if (isRunning && !isStopping) {
                            val restarted = startMihomoProcess(path, dir, cfg)
                            isRestartingMihomo = false
                            if (restarted) return@Thread
                        } else {
                            isRestartingMihomo = false
                            return@Thread
                        }
                    }
                    mainHandler.post { stopVpn() }
                }
            }.apply {
                isDaemon = true
                name = "AxisMihomoExitMonitor"
                start()
            }

            // Wait up to 8s for SOCKS5 port 2080 before establishing TUN.
            for (i in 0 until 53) {
                if (Thread.currentThread().isInterrupted) return false
                if (!isProcessAlive(proc)) return false
                if (isLocalPortOpen(2080, 150)) return true
                try {
                    Thread.sleep(150)
                } catch (_: InterruptedException) {
                    return false
                }
            }
            isLocalPortOpen(2080, 300)
        } catch (_: Exception) {
            false
        }
    }

    private fun isProcessAlive(proc: Process): Boolean {
        return try {
            proc.exitValue()
            false
        } catch (_: IllegalThreadStateException) {
            true
        }
    }

    private fun isLocalPortOpen(port: Int, timeoutMs: Int): Boolean {
        return try {
            Socket().use { socket ->
                socket.connect(InetSocketAddress("127.0.0.1", port), timeoutMs)
                true
            }
        } catch (_: Exception) {
            false
        }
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
                if (isRestartingMihomo) continue
                val procAlive = mihomoProcess?.let { isProcessAlive(it) } ?: true
                val portAlive = procAlive && isLocalPortOpen(2080, 800)
                if (portAlive) {
                    consecutiveFailures = 0
                } else {
                    consecutiveFailures++
                    if ((!procAlive || consecutiveFailures >= 3) && isRunning) {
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

    private fun stopMihomoProcess() {
        val proc = mihomoProcess ?: return
        mihomoProcess = null
        try {
            proc.destroy()
            if (!proc.waitFor(800, TimeUnit.MILLISECONDS)) {
                proc.destroyForcibly()
            }
        } catch (_: Exception) {
            try {
                proc.destroyForcibly()
            } catch (_: Exception) {
            }
        }
    }

    private fun saveLaunchConfig(
        mihomoPath: String?,
        dataDir: String?,
        configPath: String?,
        serverName: String?,
        splitMode: String? = null,
        splitPackages: List<String>? = null
    ) {
        try {
            val file = File(filesDir, LAUNCH_CONFIG_FILE)
            val json = if (file.exists()) {
                try {
                    JSONObject(file.readText())
                } catch (_: Exception) {
                    JSONObject()
                }
            } else {
                JSONObject()
            }
            if (!mihomoPath.isNullOrBlank()) json.put("mihomoPath", mihomoPath)
            if (!dataDir.isNullOrBlank()) json.put("dataDir", dataDir)
            if (!configPath.isNullOrBlank()) json.put("configPath", configPath)
            if (!serverName.isNullOrBlank()) json.put("serverName", serverName)
            if (!splitMode.isNullOrBlank()) json.put("splitMode", splitMode)
            if (splitPackages != null) json.put("splitPackages", JSONArray(splitPackages))
            file.writeText(json.toString())
        } catch (_: Exception) {
        }
    }

    private fun requestTileUpdate() {
        try {
            TileService.requestListeningState(
                this,
                ComponentName(this, AxisTileService::class.java)
            )
        } catch (_: Exception) {
        }
    }

    private fun writeStateMarker(active: Boolean) {
        try {
            val marker = File(filesDir, STATE_MARKER_FILE)
            if (active) {
                marker.writeText(System.currentTimeMillis().toString())
            } else if (marker.exists()) {
                marker.delete()
            }
        } catch (_: Exception) {
        }
    }

    @Synchronized
    private fun stopVpn() {
        isStopping = true
        isRestartingMihomo = false
        restartAttempts = 0
        isRunning = false
        writeStateMarker(false)
        workerThread?.interrupt()
        workerThread = null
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
        stopMihomoProcess()
        requestTileUpdate()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // Keep VPN + Mihomo running in background when the user swipes the UI task away.
        super.onTaskRemoved(rootIntent)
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