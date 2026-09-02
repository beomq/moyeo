package com.beomseok.moyeo

import android.app.UiModeManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            THEME_CHANNEL,
        ).setMethodCallHandler { call, result ->
            if (call.method != SET_APPLICATION_NIGHT_MODE) {
                result.notImplemented()
                return@setMethodCallHandler
            }

            val requestedMode = call.arguments as? String
            val nightMode =
                when (requestedMode) {
                    "light" -> UiModeManager.MODE_NIGHT_NO
                    "dark" -> UiModeManager.MODE_NIGHT_YES
                    "system" -> UiModeManager.MODE_NIGHT_AUTO
                    else -> {
                        result.error("invalid_theme_mode", null, null)
                        return@setMethodCallHandler
                    }
                }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                getSystemService(UiModeManager::class.java)
                    .setApplicationNightMode(nightMode)
                result.success(true)
            } else {
                result.success(false)
            }
        }
    }

    private companion object {
        const val THEME_CHANNEL = "com.beomseok.moyeo/theme"
        const val SET_APPLICATION_NIGHT_MODE = "setApplicationNightMode"
    }
}
