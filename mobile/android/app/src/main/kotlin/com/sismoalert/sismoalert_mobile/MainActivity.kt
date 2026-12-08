package com.sismoalert.sismoalert_mobile

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.sismoalert/mobile/vibration"
    private var vibrator: Vibrator? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val manager = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager
            manager.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        startVibration()
                        result.success(null)
                    }
                    "stop" -> {
                        stopVibration()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.sismoalert/mobile/backup"
        ).setMethodCallHandler { call, result ->
            val intent = when (call.method) {
                "openWifiSettings" -> Intent(Settings.ACTION_WIFI_SETTINGS)
                "isBackupNetworkConnected" -> {
                    result.success(isBackupNetworkConnected())
                    return@setMethodCallHandler
                }
                "openBackupPanel" -> {
                    val url = call.argument<String>("url")
                    val uri = url?.let(Uri::parse)
                    if (uri == null || uri.scheme != "http" || uri.host != "192.168.4.1") {
                        result.error("INVALID_URL", "La dirección del panel no es válida.", null)
                        return@setMethodCallHandler
                    }
                    Intent(Intent.ACTION_VIEW, uri)
                }
                else -> null
            }
            if (intent == null) {
                result.notImplemented()
            } else {
                try {
                    startActivity(intent)
                    result.success(null)
                } catch (error: ActivityNotFoundException) {
                    result.error(
                        "ACTIVITY_NOT_FOUND",
                        "No hay una aplicación disponible para abrir esta opción.",
                        null
                    )
                }
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.sismoalert/mobile/emergency"
        ).setMethodCallHandler { call, result ->
            if (call.method != "openDialer" && call.method != "draftMessage") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val phone = call.argument<String>("phone")?.trim().orEmpty()
            if (!phone.matches(Regex("^[+0-9 ()-]{3,30}$"))) {
                result.error("INVALID_PHONE", "El número de teléfono no es válido.", null)
                return@setMethodCallHandler
            }
            val intent = when (call.method) {
                "openDialer" -> Intent(Intent.ACTION_DIAL, Uri.fromParts("tel", phone, null))
                "draftMessage" -> {
                    val message = call.argument<String>("message")?.take(1000)
                    if (message.isNullOrBlank()) {
                        result.error("INVALID_MESSAGE", "El mensaje está vacío.", null)
                        return@setMethodCallHandler
                    }
                    Intent(Intent.ACTION_SENDTO, Uri.fromParts("smsto", phone, null))
                        .putExtra("sms_body", message)
                }
                else -> null
            }
            if (intent == null) {
                result.notImplemented()
            } else {
                try {
                    startActivity(intent)
                    result.success(null)
                } catch (error: ActivityNotFoundException) {
                    result.error(
                        "ACTIVITY_NOT_FOUND",
                        "No hay una aplicación disponible para esta acción.",
                        null
                    )
                }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun isBackupNetworkConnected(): Boolean {
        return try {
            val manager = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
                ?: return false
            for (network in manager.allNetworks) {
                val capabilities = manager.getNetworkCapabilities(network) ?: continue
                if (!capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) continue
                val link = manager.getLinkProperties(network) ?: continue
                val onBackupSubnet = link.linkAddresses.any { linkAddress ->
                    val host = linkAddress.address.hostAddress ?: return@any false
                    host.startsWith("192.168.4.")
                }
                val hasBackupGateway = link.routes.any { route ->
                    route.gateway?.hostAddress == "192.168.4.1"
                }
                if (onBackupSubnet || hasBackupGateway) return true
            }
            false
        } catch (_: Exception) {
            false
        }
    }

    private fun startVibration() {
        val device = vibrator ?: return
        if (!device.hasVibrator()) return
        val pattern = longArrayOf(0, 800, 400, 800, 400, 800, 400)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            device.vibrate(VibrationEffect.createWaveform(pattern, 0))
        } else {
            @Suppress("DEPRECATION")
            device.vibrate(pattern, 0)
        }
    }

    private fun stopVibration() {
        vibrator?.cancel()
    }
}
