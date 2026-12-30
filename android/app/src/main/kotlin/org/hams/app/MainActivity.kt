// SPDX-License-Identifier: GPL-3.0-or-later
package org.hams.app

import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        SessionEngine.attach(applicationContext, this)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        EngineApi.setUp(messenger, SessionEngine.api())
        EventChannel(messenger, "hams/events").setStreamHandler(SessionEngine.events)
        MethodChannel(messenger, "hams/settings").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "openBatteryOptimization" -> {
                        openFirst(
                            listOf(
                                Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS),
                                Intent(Settings.ACTION_SETTINGS),
                            ),
                        )
                        result.success(null)
                    }
                    "openHotspotSettings" -> {
                        openFirst(
                            listOf(
                                Intent().setComponent(
                                    ComponentName(
                                        "com.android.settings",
                                        "com.android.settings.TetherSettings",
                                    ),
                                ),
                                Intent(Settings.ACTION_WIRELESS_SETTINGS),
                                Intent(Settings.ACTION_SETTINGS),
                            ),
                        )
                        result.success(null)
                    }
                    "openWifiSettings" -> {
                        openFirst(
                            listOf(
                                Intent(Settings.ACTION_WIFI_SETTINGS),
                                Intent(Settings.ACTION_WIRELESS_SETTINGS),
                                Intent(Settings.ACTION_SETTINGS),
                            ),
                        )
                        result.success(null)
                    }
                    "openAppSettings" -> {
                        openFirst(
                            listOf(
                                Intent(
                                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                    Uri.parse("package:$packageName"),
                                ),
                                Intent(Settings.ACTION_SETTINGS),
                            ),
                        )
                        result.success(null)
                    }
                    "openExternalUrl" -> {
                        val uri = call.argument<String>("url")?.let(Uri::parse)
                        if (
                            uri == null ||
                            uri.scheme != "https" ||
                            uri.host !in setOf("github.com", "t.me")
                        ) {
                            result.error(
                                "invalid_url",
                                "Only approved HTTPS links can be opened",
                                null,
                            )
                        } else {
                            val intent = Intent(Intent.ACTION_VIEW, uri)
                                .addCategory(Intent.CATEGORY_BROWSABLE)
                            try {
                                startActivity(intent)
                                result.success(null)
                            } catch (error: ActivityNotFoundException) {
                                result.error(
                                    "link_unavailable",
                                    error.javaClass.simpleName,
                                    null,
                                )
                            }
                        }
                    }
                    "takeOpenQuestions" -> result.success(SessionEngine.takeOpenQuestions())
                    "setKeepScreenOn" -> {
                        if (call.argument<Boolean>("enabled") == true) {
                            window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        result.success(null)
                    }
                    "setNoiseReduction" -> {
                        SessionEngine.setNoiseReduction(call.argument<Boolean>("enabled") == true)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Throwable) {
                HamsLog.error("settings", "method ${call.method} failed: ${error.javaClass.simpleName}")
                result.error("settings_failed", error.javaClass.simpleName, null)
            }
        }
        MethodChannel(messenger, "hams/diagnostics").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "report" -> result.success(SessionEngine.report())
                    "logs" -> result.success(HamsLog.snapshot())
                    "clearLogs" -> {
                        HamsLog.clear()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Throwable) {
                HamsLog.error("diagnostics", "method ${call.method} failed: ${error.javaClass.simpleName}")
                result.error("diagnostics_failed", error.javaClass.simpleName, null)
            }
        }
    }

    private fun openFirst(intents: List<Intent>) {
        for (intent in intents) {
            try {
                startActivity(intent)
                return
            } catch (error: ActivityNotFoundException) {
                HamsLog.warn("settings", "settings activity unavailable: ${error.javaClass.simpleName}")
            } catch (error: SecurityException) {
                HamsLog.warn("settings", "settings activity blocked: ${error.javaClass.simpleName}")
            } catch (error: Throwable) {
                HamsLog.warn("settings", "settings activity failed: ${error.javaClass.simpleName}")
            }
        }
        HamsLog.error("settings", "no settings activity available")
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        try {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
            when (requestCode) {
                SessionEngine.RECORD_AUDIO_REQUEST -> SessionEngine.onRecordAudioPermissionResult(
                    grantResults.firstOrNull() ==
                        android.content.pm.PackageManager.PERMISSION_GRANTED,
                )
                41712 -> SessionEngine.onNotificationPermissionResult()
            }
        } catch (error: Throwable) {
            HamsLog.error("permission", "permission callback failed: ${error.javaClass.simpleName}")
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // A recreated activity gets its old intent again; only a fresh tap counts.
        if (savedInstanceState == null) noteQuestionTap(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        noteQuestionTap(intent)
    }

    private fun noteQuestionTap(intent: Intent?) {
        if (intent?.action == QuestionNotifier.ACTION_OPEN_QUESTIONS) {
            SessionEngine.requestOpenQuestions()
        }
    }

    override fun onStart() {
        super.onStart()
        SessionEngine.setAppVisible(true)
    }

    override fun onStop() {
        SessionEngine.setAppVisible(false)
        super.onStop()
    }

    override fun onDestroy() {
        SessionEngine.detachActivity(this)
        super.onDestroy()
    }
}
