package com.hrdcoreee.axis

import android.app.Activity
import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.VpnService
import android.os.Build
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "axis/native"
        private const val VPN_REQUEST_CODE = 1001
    }

    private var pendingVpnResult: MethodChannel.Result? = null
    private var pendingMihomoPath: String? = null
    private var pendingDataDir: String? = null
    private var pendingConfigPath: String? = null
    private var pendingServerName: String? = null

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
                        handleStartVpn(mihomoPath, dataDir, configPath, serverName, result)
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

    private fun handleStartVpn(
        mihomoPath: String?,
        dataDir: String?,
        configPath: String?,
        serverName: String?,
        result: MethodChannel.Result
    ) {
        val prepareIntent = VpnService.prepare(this)
        if (prepareIntent != null) {
            pendingVpnResult = result
            pendingMihomoPath = mihomoPath
            pendingDataDir = dataDir
            pendingConfigPath = configPath
            pendingServerName = serverName
            @Suppress("DEPRECATION")
            startActivityForResult(prepareIntent, VPN_REQUEST_CODE)
        } else {
            launchVpnService(mihomoPath, dataDir, configPath, serverName)
            result.success(true)
        }
    }

    private fun launchVpnService(
        mihomoPath: String?,
        dataDir: String?,
        configPath: String?,
        serverName: String?
    ) {
        val intent = Intent(this, AxisVpnService::class.java).apply {
            action = AxisVpnService.ACTION_START
            putExtra(AxisVpnService.EXTRA_MIHOMO_PATH, mihomoPath)
            putExtra(AxisVpnService.EXTRA_DATA_DIR, dataDir)
            putExtra(AxisVpnService.EXTRA_CONFIG_PATH, configPath)
            putExtra(AxisVpnService.EXTRA_SERVER_NAME, serverName)
        }
        ContextCompat.startForegroundService(this, intent)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == VPN_REQUEST_CODE) {
            val res = pendingVpnResult
            val mihomoPath = pendingMihomoPath
            val dataDir = pendingDataDir
            val configPath = pendingConfigPath
            val serverName = pendingServerName
            pendingVpnResult = null
            pendingMihomoPath = null
            pendingDataDir = null
            pendingConfigPath = null
            pendingServerName = null
            if (resultCode == Activity.RESULT_OK) {
                launchVpnService(mihomoPath, dataDir, configPath, serverName)
                res?.success(true)
            } else {
                res?.success(false)
            }
        }
    }
}