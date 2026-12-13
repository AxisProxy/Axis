package com.hrdcoreee.axis

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import com.google.zxing.integration.android.IntentIntegrator
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "axis/native"
        private const val VPN_REQUEST_CODE = 1001
        private const val INSTALL_PERMISSION_REQUEST_CODE = 1002
        private const val BACKUP_EXPORT_REQUEST_CODE = 1003
        private const val BACKUP_IMPORT_REQUEST_CODE = 1004
        private const val UPDATE_CHANNEL_ID = "axis_updates_channel"
        private const val UPDATE_NOTIFICATION_ID = 2
        private const val EXTRA_INSTALL_APK_PATH = "install_apk_path"
    }

    private var pendingVpnResult: MethodChannel.Result? = null
    private var pendingMihomoPath: String? = null
    private var pendingDataDir: String? = null
    private var pendingConfigPath: String? = null
    private var pendingServerName: String? = null
    private var pendingSplitMode: String = "off"
    private var pendingSplitPackages: ArrayList<String> = arrayListOf()
    private var pendingInstallApkPath: String? = null
    private var pendingQrResult: MethodChannel.Result? = null
    private var pendingBackupExportResult: MethodChannel.Result? = null
    private var pendingBackupExportContent: String? = null
    private var pendingBackupImportResult: MethodChannel.Result? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getNativeLibDir" -> result.success(applicationInfo.nativeLibraryDir)
                    "getSystemAccentColor" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            result.success(
                                ContextCompat.getColor(
                                    this,
                                    android.R.color.system_accent1_500
                                )
                            )
                        } else {
                            result.success(null)
                        }
                    }
                    "isVpnRunning" -> result.success(isAxisVpnActive())
                    "getVpnStartTime" -> result.success(getVpnStartTime())
                    "startVpn" -> {
                        val mihomoPath = call.argument<String>("mihomoPath")
                        val dataDir = call.argument<String>("dataDir")
                        val configPath = call.argument<String>("configPath")
                        val serverName = call.argument<String>("serverName")
                        val splitMode = call.argument<String>("splitMode") ?: "off"
                        val splitPackages = ArrayList(
                            call.argument<List<String>>("splitPackages") ?: emptyList()
                        )
                        handleStartVpn(
                            mihomoPath,
                            dataDir,
                            configPath,
                            serverName,
                            splitMode,
                            splitPackages,
                            result
                        )
                    }
                    "getInstalledApps" -> handleGetInstalledApps(result)
                    "setSplitTunnelConfig" -> {
                        val mode = call.argument<String>("mode") ?: "off"
                        val packages = call.argument<List<String>>("packages") ?: emptyList()
                        saveSplitTunnelConfig(mode, packages)
                        result.success(true)
                    }
                    "getUpdateCacheDir" -> result.success(cacheDir.absolutePath)
                    "showUpdateProgress" -> {
                        val title = call.argument<String>("title") ?: "Axis"
                        val text = call.argument<String>("text") ?: ""
                        val progress = call.argument<Int>("progress") ?: 0
                        val indeterminate = call.argument<Boolean>("indeterminate") ?: false
                        showUpdateProgressNotification(title, text, progress, indeterminate)
                        result.success(true)
                    }
                    "showUpdateReady" -> {
                        val title = call.argument<String>("title") ?: "Axis"
                        val text = call.argument<String>("text") ?: ""
                        val path = call.argument<String>("path")
                        showUpdateReadyNotification(title, text, path)
                        result.success(true)
                    }
                    "cancelUpdateNotification" -> {
                        getSystemService(NotificationManager::class.java)
                            ?.cancel(UPDATE_NOTIFICATION_ID)
                        result.success(true)
                    }
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        result.success(handleInstallApk(path))
                    }
                    "scanQrCode" -> {
                        if (pendingQrResult != null) {
                            result.error("BUSY", "QR scan already in progress", null)
                            return@setMethodCallHandler
                        }
                        pendingQrResult = result
                        @Suppress("DEPRECATION")
                        IntentIntegrator(this).apply {
                            setDesiredBarcodeFormats(IntentIntegrator.QR_CODE)
                            setOrientationLocked(true)
                            setBeepEnabled(false)
                            setPrompt("")
                            initiateScan()
                        }
                    }
                    "updateNotification" -> {
                        val serverName = call.argument<String>("serverName")
                        if (isAxisVpnActive() && !serverName.isNullOrBlank()) {
                            val intent = Intent(this, AxisVpnService::class.java).apply {
                                action = AxisVpnService.ACTION_UPDATE_NOTIFICATION
                                putExtra(AxisVpnService.EXTRA_SERVER_NAME, serverName)
                            }
                            startService(intent)
                        }
                        result.success(true)
                    }
                    "stopVpn" -> {
                        if (isAxisVpnActive()) {
                            val intent = Intent(this, AxisVpnService::class.java).apply {
                                action = AxisVpnService.ACTION_STOP
                            }
                            startService(intent)
                        }
                        result.success(true)
                    }
                    "saveBackupFile" -> {
                        if (pendingBackupExportResult != null) {
                            result.error("BUSY", "Backup export already in progress", null)
                            return@setMethodCallHandler
                        }
                        val suggestedName = call.argument<String>("suggestedName") ?: "axis-backup.json"
                        val content = call.argument<String>("content") ?: ""
                        pendingBackupExportResult = result
                        pendingBackupExportContent = content
                        try {
                            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "application/json"
                                putExtra(Intent.EXTRA_TITLE, suggestedName)
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, BACKUP_EXPORT_REQUEST_CODE)
                        } catch (_: Exception) {
                            pendingBackupExportResult = null
                            pendingBackupExportContent = null
                            result.success(false)
                        }
                    }
                    "pickBackupFile" -> {
                        if (pendingBackupImportResult != null) {
                            result.error("BUSY", "Backup import already in progress", null)
                            return@setMethodCallHandler
                        }
                        pendingBackupImportResult = result
                        try {
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "*/*"
                                putExtra(
                                    Intent.EXTRA_MIME_TYPES,
                                    arrayOf("application/json", "text/plain", "application/octet-stream")
                                )
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, BACKUP_IMPORT_REQUEST_CODE)
                        } catch (_: Exception) {
                            pendingBackupImportResult = null
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun isAxisVpnActive(): Boolean {
        val marker = File(filesDir, AxisVpnService.STATE_MARKER_FILE)
        if (!marker.exists()) return false
        val cm = getSystemService(ConnectivityManager::class.java) ?: return false
        return cm.allNetworks.any { network ->
            val caps = cm.getNetworkCapabilities(network) ?: return@any false
            caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
        }
    }

    private fun getVpnStartTime(): Long? {
        if (!isAxisVpnActive()) return null
        return try {
            File(filesDir, AxisVpnService.STATE_MARKER_FILE).readText().trim().toLongOrNull()
        } catch (_: Exception) {
            null
        }
    }

    private fun ensureUpdateNotificationChannel() {
        val manager = getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(UPDATE_CHANNEL_ID) == null) {
            val channel = NotificationChannel(
                UPDATE_CHANNEL_ID,
                "App Updates",
                NotificationManager.IMPORTANCE_LOW
            )
            manager.createNotificationChannel(channel)
        }
    }

    private fun showUpdateProgressNotification(
        title: String,
        text: String,
        progress: Int,
        indeterminate: Boolean
    ) {
        ensureUpdateNotificationChannel()
        val manager = getSystemService(NotificationManager::class.java) ?: return
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        val contentIntent = PendingIntent.getActivity(
            this,
            10,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val notification = Notification.Builder(this, UPDATE_CHANNEL_ID)
            .setContentTitle(title)
            .setContentText(text)
            .setSmallIcon(R.drawable.ic_stat_axis)
            .setContentIntent(contentIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setProgress(100, progress.coerceIn(0, 100), indeterminate)
            .build()
        manager.notify(UPDATE_NOTIFICATION_ID, notification)
    }

    private fun showUpdateReadyNotification(title: String, text: String, path: String?) {
        ensureUpdateNotificationChannel()
        val manager = getSystemService(NotificationManager::class.java) ?: return
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            if (!path.isNullOrBlank()) {
                putExtra(EXTRA_INSTALL_APK_PATH, path)
            }
        }
        val contentIntent = PendingIntent.getActivity(
            this,
            11,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val notification = Notification.Builder(this, UPDATE_CHANNEL_ID)
            .setContentTitle(title)
            .setContentText(text)
            .setSmallIcon(R.drawable.ic_stat_axis)
            .setContentIntent(contentIntent)
            .setAutoCancel(true)
            .build()
        manager.notify(UPDATE_NOTIFICATION_ID, notification)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val apkPath = intent.getStringExtra(EXTRA_INSTALL_APK_PATH)
        if (!apkPath.isNullOrBlank()) {
            handleInstallApk(apkPath)
        }
    }

    private fun handleInstallApk(path: String?): String {
        if (path.isNullOrBlank()) return "error"
        val apkFile = File(path)
        if (!apkFile.exists()) return "error"

        if (!packageManager.canRequestPackageInstalls()) {
            pendingInstallApkPath = path
            val settingsIntent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName")
            )
            @Suppress("DEPRECATION")
            startActivityForResult(settingsIntent, INSTALL_PERMISSION_REQUEST_CODE)
            return "permission_required"
        }

        return try {
            getSystemService(NotificationManager::class.java)
                ?.cancel(UPDATE_NOTIFICATION_ID)
            val contentUri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                apkFile
            )
            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(contentUri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(installIntent)
            "started"
        } catch (_: Exception) {
            "error"
        }
    }

    private fun handleGetInstalledApps(result: MethodChannel.Result) {
        Thread {
            try {
                val pm = packageManager
                val apps = pm.getInstalledApplications(PackageManager.GET_META_DATA)
                val list = ArrayList<Map<String, Any?>>(apps.size)
                for (app in apps) {
                    if (app.packageName == packageName) continue
                    val isSystem = (app.flags and ApplicationInfo.FLAG_SYSTEM) != 0 &&
                        (app.flags and ApplicationInfo.FLAG_UPDATED_SYSTEM_APP) == 0
                    val label = pm.getApplicationLabel(app).toString()
                    val iconBytes = try {
                        drawableToPngBytes(pm.getApplicationIcon(app))
                    } catch (_: Exception) {
                        null
                    }
                    list.add(
                        mapOf(
                            "packageName" to app.packageName,
                            "label" to label,
                            "isSystem" to isSystem,
                            "icon" to iconBytes
                        )
                    )
                }
                mainHandler.post { result.success(list) }
            } catch (e: Exception) {
                mainHandler.post { result.error("APPS_ERROR", e.message, null) }
            }
        }.start()
    }

    private fun drawableToPngBytes(drawable: Drawable): ByteArray? {
        val size = 64
        val bitmap = if (drawable is BitmapDrawable && drawable.bitmap != null) {
            Bitmap.createScaledBitmap(drawable.bitmap, size, size, true)
        } else {
            val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bmp)
            drawable.setBounds(0, 0, size, size)
            drawable.draw(canvas)
            bmp
        }
        val stream = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.PNG, 85, stream)
        return stream.toByteArray()
    }

    private fun saveSplitTunnelConfig(mode: String, packages: List<String>) {
        try {
            val file = File(filesDir, AxisVpnService.LAUNCH_CONFIG_FILE)
            val json = if (file.exists()) {
                try {
                    JSONObject(file.readText())
                } catch (_: Exception) {
                    JSONObject()
                }
            } else {
                JSONObject()
            }
            json.put("splitMode", mode)
            json.put("splitPackages", JSONArray(packages))
            file.writeText(json.toString())
        } catch (_: Exception) {
        }
    }

    private fun handleStartVpn(
        mihomoPath: String?,
        dataDir: String?,
        configPath: String?,
        serverName: String?,
        splitMode: String,
        splitPackages: ArrayList<String>,
        result: MethodChannel.Result
    ) {
        val prepareIntent = VpnService.prepare(this)
        if (prepareIntent != null) {
            pendingVpnResult = result
            pendingMihomoPath = mihomoPath
            pendingDataDir = dataDir
            pendingConfigPath = configPath
            pendingServerName = serverName
            pendingSplitMode = splitMode
            pendingSplitPackages = splitPackages
            @Suppress("DEPRECATION")
            startActivityForResult(prepareIntent, VPN_REQUEST_CODE)
        } else {
            launchVpnService(
                mihomoPath,
                dataDir,
                configPath,
                serverName,
                splitMode,
                splitPackages
            )
            result.success(true)
        }
    }

    private fun launchVpnService(
        mihomoPath: String?,
        dataDir: String?,
        configPath: String?,
        serverName: String?,
        splitMode: String,
        splitPackages: ArrayList<String>
    ) {
        val intent = Intent(this, AxisVpnService::class.java).apply {
            action = AxisVpnService.ACTION_START
            putExtra(AxisVpnService.EXTRA_MIHOMO_PATH, mihomoPath)
            putExtra(AxisVpnService.EXTRA_DATA_DIR, dataDir)
            putExtra(AxisVpnService.EXTRA_CONFIG_PATH, configPath)
            putExtra(AxisVpnService.EXTRA_SERVER_NAME, serverName)
            putExtra(AxisVpnService.EXTRA_SPLIT_MODE, splitMode)
            putStringArrayListExtra(AxisVpnService.EXTRA_SPLIT_PACKAGES, splitPackages)
        }
        ContextCompat.startForegroundService(this, intent)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        val scanResult = IntentIntegrator.parseActivityResult(requestCode, resultCode, data)
        if (scanResult != null) {
            val res = pendingQrResult
            pendingQrResult = null
            val contents = scanResult.contents?.trim()
            res?.success(if (contents.isNullOrEmpty()) null else contents)
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == VPN_REQUEST_CODE) {
            val res = pendingVpnResult
            val mihomoPath = pendingMihomoPath
            val dataDir = pendingDataDir
            val configPath = pendingConfigPath
            val serverName = pendingServerName
            val splitMode = pendingSplitMode
            val splitPackages = pendingSplitPackages
            pendingVpnResult = null
            pendingMihomoPath = null
            pendingDataDir = null
            pendingConfigPath = null
            pendingServerName = null
            pendingSplitMode = "off"
            pendingSplitPackages = arrayListOf()
            if (resultCode == Activity.RESULT_OK) {
                launchVpnService(
                    mihomoPath,
                    dataDir,
                    configPath,
                    serverName,
                    splitMode,
                    splitPackages
                )
                res?.success(true)
            } else {
                res?.success(false)
            }
        } else if (requestCode == INSTALL_PERMISSION_REQUEST_CODE) {
            val apkPath = pendingInstallApkPath
            pendingInstallApkPath = null
            if (!apkPath.isNullOrBlank() && packageManager.canRequestPackageInstalls()) {
                handleInstallApk(apkPath)
            }
        } else if (requestCode == BACKUP_EXPORT_REQUEST_CODE) {
            val res = pendingBackupExportResult
            val content = pendingBackupExportContent ?: ""
            pendingBackupExportResult = null
            pendingBackupExportContent = null
            val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (uri != null) {
                try {
                    contentResolver.openOutputStream(uri)?.use { stream ->
                        stream.write(content.toByteArray(Charsets.UTF_8))
                    }
                    res?.success(true)
                } catch (_: Exception) {
                    res?.success(false)
                }
            } else {
                res?.success(false)
            }
        } else if (requestCode == BACKUP_IMPORT_REQUEST_CODE) {
            val res = pendingBackupImportResult
            pendingBackupImportResult = null
            val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (uri != null) {
                try {
                    val bytes = contentResolver.openInputStream(uri)?.use { stream ->
                        val maxBytes = 20 * 1024 * 1024
                        val out = ByteArrayOutputStream()
                        val buf = ByteArray(8192)
                        var total = 0
                        while (true) {
                            val read = stream.read(buf)
                            if (read <= 0) break
                            total += read
                            if (total > maxBytes) {
                                throw IllegalStateException("Backup file too large")
                            }
                            out.write(buf, 0, read)
                        }
                        out.toByteArray()
                    }
                    res?.success(bytes?.toString(Charsets.UTF_8))
                } catch (_: Exception) {
                    res?.success(null)
                }
            } else {
                res?.success(null)
            }
        }
    }
}