package com.example.phone_audio_speaker

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.EventChannel

class MainActivity : FlutterActivity() {
    private val AUDIO_CHANNEL = "com.phone_audio_speaker/audio"
    private val AUDIO_EVENT_CHANNEL = "com.phone_audio_speaker/audio_events"
    private val WIFI_LOCK_CHANNEL = "com.phone_audio_speaker/wifi_lock"

    private var audioPlugin: AudioPlugin? = null
    private var wifiLock: WifiManager.WifiLock? = null
    private var wakeLock: PowerManager.WakeLock? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        audioPlugin = AudioPlugin(this)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, AUDIO_CHANNEL).setMethodCallHandler { call, result ->
            audioPlugin?.onMethodCall(call, result)
        }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, AUDIO_EVENT_CHANNEL).setStreamHandler(
            audioPlugin
        )

        // WiFi lock channel for maintaining WiFi connection during streaming
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WIFI_LOCK_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "checkBatteryOptimization" -> {
                    try {
                        val powerManager = applicationContext.getSystemService(Context.POWER_SERVICE) as PowerManager
                        val isIgnoringBatteryOptimizations = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            powerManager.isIgnoringBatteryOptimizations(packageName)
                        } else {
                            true // Older versions don't have battery optimization
                        }
                        result.success(isIgnoringBatteryOptimizations)
                    } catch (e: Exception) {
                        result.error("BATTERY_CHECK_ERROR", "Failed to check battery optimization: ${e.message}", null)
                    }
                }
                "requestBatteryOptimization" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                            intent.data = Uri.parse("package:$packageName")
                            startActivity(intent)
                            result.success(true)
                        } else {
                            result.success(true) // No need on older versions
                        }
                    } catch (e: Exception) {
                        result.error("BATTERY_REQUEST_ERROR", "Failed to request battery optimization: ${e.message}", null)
                    }
                }
                "acquireWifiLock" -> {
                    try {
                        val wifiManager = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                        val powerManager = applicationContext.getSystemService(Context.POWER_SERVICE) as PowerManager

                        // Release existing locks if any
                        releaseAllLocks()

                        // Acquire WiFi high-performance lock (prevents WiFi from sleeping)
                        wifiLock = wifiManager.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "PhoneAudioSpeaker::WifiLock")
                        wifiLock?.acquire()

                        // Acquire partial wake lock (keeps CPU running)
                        wakeLock = powerManager.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "PhoneAudioSpeaker::WakeLock")
                        wakeLock?.acquire(10*60*1000L /*10 minutes*/)

                        result.success(true)
                    } catch (e: Exception) {
                        result.error("WIFI_LOCK_ERROR", "Failed to acquire WiFi lock: ${e.message}", null)
                    }
                }
                "releaseWifiLock" -> {
                    try {
                        releaseAllLocks()
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("WIFI_LOCK_ERROR", "Failed to release WiFi lock: ${e.message}", null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun releaseAllLocks() {
        if (wifiLock?.isHeld == true) {
            wifiLock?.release()
        }
        if (wakeLock?.isHeld == true) {
            wakeLock?.release()
        }
        wifiLock = null
        wakeLock = null
    }

    override fun onDestroy() {
        releaseAllLocks()
        audioPlugin?.dispose()
        super.onDestroy()
    }
}
