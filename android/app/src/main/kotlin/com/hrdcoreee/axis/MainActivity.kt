package com.hrdcoreee.axis

import android.app.Activity
import android.content.Intent
import android.net.VpnService
import android.os.Build
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "axis/native"
        private const val VPN_REQUEST_CODE = 1001
    }

    private var pendingVpnResult: MethodChannel.Result? = null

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
                    "isVpnRunning" -> result.success(AxisVpnService.isRunning)
                    "startVpn" -> handleStartVpn(result)
                    "stopVpn" -> {
                        val intent = Intent(this, AxisVpnService::class.java).apply {
                            action = AxisVpnService.ACTION_STOP
                        }
                        startService(intent)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun handleStartVpn(result: MethodChannel.Result) {
        val prepareIntent = VpnService.prepare(this)
        if (prepareIntent != null) {
            pendingVpnResult = result
            @Suppress("DEPRECATION")
            startActivityForResult(prepareIntent, VPN_REQUEST_CODE)
        } else {
            launchVpnService()
            result.success(true)
        }
    }

    private fun launchVpnService() {
        val intent = Intent(this, AxisVpnService::class.java).apply {
            action = AxisVpnService.ACTION_START
        }
        ContextCompat.startForegroundService(this, intent)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == VPN_REQUEST_CODE) {
            val res = pendingVpnResult
            pendingVpnResult = null
            if (resultCode == Activity.RESULT_OK) {
                launchVpnService()
                res?.success(true)
            } else {
                res?.success(false)
            }
        }
    }
}
