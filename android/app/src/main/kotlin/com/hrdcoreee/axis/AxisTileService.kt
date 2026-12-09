package com.hrdcoreee.axis

import android.app.PendingIntent
import android.content.Intent
import android.graphics.drawable.Icon
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.VpnService
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import androidx.core.content.ContextCompat
import org.json.JSONObject
import java.io.File

class AxisTileService : TileService() {

    override fun onStartListening() {
        super.onStartListening()
        refreshTileState()
    }

    override fun onClick() {
        super.onClick()
        if (isAxisVpnActive()) {
            val stopIntent = Intent(this, AxisVpnService::class.java).apply {
                action = AxisVpnService.ACTION_STOP
            }
            startService(stopIntent)
            updateTileUi(active = false, subtitle = loadSavedServerName())
            return
        }

        if (VpnService.prepare(this) != null) {
            openMainActivity()
            return
        }

        val launch = loadLaunchConfig()
        val mihomoPath = launch.mihomoPath
        val dataDir = launch.dataDir
        val configPath = launch.configPath

        if (mihomoPath == null || !File(mihomoPath).exists() || !File(configPath).exists()) {
            openMainActivity()
            return
        }

        val startIntent = Intent(this, AxisVpnService::class.java).apply {
            action = AxisVpnService.ACTION_START
            putExtra(AxisVpnService.EXTRA_MIHOMO_PATH, mihomoPath)
            putExtra(AxisVpnService.EXTRA_DATA_DIR, dataDir)
            putExtra(AxisVpnService.EXTRA_CONFIG_PATH, configPath)
            if (!launch.serverName.isNullOrBlank()) {
                putExtra(AxisVpnService.EXTRA_SERVER_NAME, launch.serverName)
            }
            putExtra(AxisVpnService.EXTRA_SPLIT_MODE, launch.splitMode)
            putStringArrayListExtra(
                AxisVpnService.EXTRA_SPLIT_PACKAGES,
                ArrayList(launch.splitPackages)
            )
        }
        ContextCompat.startForegroundService(this, startIntent)
        updateTileUi(active = true, subtitle = launch.serverName)
    }

    private fun refreshTileState() {
        val active = isAxisVpnActive()
        updateTileUi(active = active, subtitle = loadSavedServerName())
    }

    private fun updateTileUi(active: Boolean, subtitle: String?) {
        val tile = qsTile ?: return
        tile.state = if (active) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.label = "Axis"
        tile.icon = Icon.createWithResource(this, R.drawable.ic_stat_axis)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            tile.subtitle = subtitle?.takeIf { it.isNotBlank() }
                ?: if (active) "VPN" else "Off"
        }
        tile.updateTile()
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

    private fun loadSavedServerName(): String? = loadLaunchConfig().serverName

    private data class LaunchConfig(
        val mihomoPath: String?,
        val dataDir: String,
        val configPath: String,
        val serverName: String?,
        val splitMode: String = "off",
        val splitPackages: List<String> = emptyList()
    )

    private fun loadLaunchConfig(): LaunchConfig {
        val defaultDataDir = filesDir.absolutePath
        val defaultConfigPath = File(filesDir, "config.yaml").absolutePath
        val defaultMihomo = File(applicationInfo.nativeLibraryDir, "libmihomo.so")
            .takeIf { it.exists() }
            ?.absolutePath

        val file = File(filesDir, AxisVpnService.LAUNCH_CONFIG_FILE)
        if (!file.exists()) {
            return LaunchConfig(defaultMihomo, defaultDataDir, defaultConfigPath, null)
        }
        return try {
            val json = JSONObject(file.readText())
            val mihomo = json.optString("mihomoPath").takeIf { it.isNotBlank() } ?: defaultMihomo
            val dataDir = json.optString("dataDir").takeIf { it.isNotBlank() } ?: defaultDataDir
            val configPath = json.optString("configPath").takeIf { it.isNotBlank() } ?: defaultConfigPath
            val serverName = json.optString("serverName").takeIf { it.isNotBlank() }
            val splitMode = json.optString("splitMode").takeIf { it.isNotBlank() } ?: "off"
            val packages = mutableListOf<String>()
            val arr = json.optJSONArray("splitPackages")
            if (arr != null) {
                for (i in 0 until arr.length()) {
                    val pkg = arr.optString(i).trim()
                    if (pkg.isNotEmpty()) packages.add(pkg)
                }
            }
            LaunchConfig(mihomo, dataDir, configPath, serverName, splitMode, packages)
        } catch (_: Exception) {
            LaunchConfig(defaultMihomo, defaultDataDir, defaultConfigPath, null)
        }
    }

    private fun openMainActivity() {
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        } ?: return

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            val pi = PendingIntent.getActivity(
                this,
                0,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            startActivityAndCollapse(pi)
        } else {
            @Suppress("DEPRECATION")
            startActivityAndCollapse(launchIntent)
        }
    }
}