// SPDX-License-Identifier: GPL-3.0-or-later
package org.hams.app

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat

private const val CHANNEL_ID = "hams-session"
private const val ACTION_MUTE = "org.hams.app.action.MUTE"
private const val ACTION_END = "org.hams.app.action.END"
private const val ACTION_DISCONNECT = "org.hams.app.action.DISCONNECT"

abstract class SessionForegroundService : Service() {
    private var wifiLock: WifiManager.WifiLock? = null
    private var multicastLock: WifiManager.MulticastLock? = null
    private var wakeLock: android.os.PowerManager.WakeLock? = null
    private var audioFocusRequest: AudioFocusRequest? = null
    private var audioManager: AudioManager? = null
    private var focusListener: AudioManager.OnAudioFocusChangeListener? = null
    private var foregroundStarted = false

    abstract val notificationTitle: String
    abstract val isSpeaker: Boolean

    override fun onCreate() {
        super.onCreate()
        activeService = this
        createChannel()
        if (!ensureForeground()) {
            stopSelf()
            return
        }
        try {
            val power = getSystemService(android.os.PowerManager::class.java)
            wakeLock = power?.newWakeLock(android.os.PowerManager.PARTIAL_WAKE_LOCK, "hams:session")
                ?.apply { setReferenceCounted(false); acquire() }
        } catch (error: Throwable) {
            HamsLog.warn("service", "wakeLock failed: ${error.javaClass.simpleName}")
        }
        try {
            val wifi = applicationContext.getSystemService(WifiManager::class.java)
            @Suppress("DEPRECATION")
            val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                WifiManager.WIFI_MODE_FULL_LOW_LATENCY
            } else {
                WifiManager.WIFI_MODE_FULL_HIGH_PERF
            }
            wifiLock = wifi?.createWifiLock(mode, "hams:session")
                ?.apply { setReferenceCounted(false); acquire() }
        } catch (error: Throwable) {
            HamsLog.warn("service", "wifiLock failed: ${error.javaClass.simpleName}")
        }
        try {
            audioManager = getSystemService(AudioManager::class.java)
            requestAudioFocus()
        } catch (error: Throwable) {
            HamsLog.warn("service", "audioFocus failed: ${error.javaClass.simpleName}")
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        createChannel()
        if (!ensureForeground()) {
            stopSelf()
            return START_NOT_STICKY
        }
        try {
            when (intent?.action) {
                ACTION_MUTE -> {
                    ServiceSessionState.muted = !ServiceSessionState.muted
                    SessionRuntimeHolder.mute?.invoke(ServiceSessionState.muted)
                    ensureForeground()
                }
                ACTION_END, ACTION_DISCONNECT -> stopSession()
            }
        } catch (error: Throwable) {
            HamsLog.error("service", "onStartCommand failed: ${error.javaClass.simpleName}")
        }
        return START_NOT_STICKY
    }

    private fun ensureForeground(): Boolean {
        if (isSpeaker && checkSelfPermission(Manifest.permission.RECORD_AUDIO) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            HamsLog.error("service", "speaker service blocked: missing RECORD_AUDIO")
            SessionRuntimeHolder.onServiceFailed?.invoke("microphone_permission")
            return false
        }
        return try {
            val serviceType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                if (isSpeaker) ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                else ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && !isSpeaker) {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            } else {
                0
            }
            ServiceCompat.startForeground(this, NOTIFICATION_ID, notification(), serviceType)
            foregroundStarted = true
            true
        } catch (error: SecurityException) {
            HamsLog.error("service", "startForeground security error: ${error.javaClass.simpleName}")
            SessionRuntimeHolder.onServiceFailed?.invoke(
                if (isSpeaker) "microphone_permission" else "service_failed",
            )
            false
        } catch (error: Throwable) {
            HamsLog.error("service", "startForeground failed: ${error.javaClass.simpleName}")
            SessionRuntimeHolder.onServiceFailed?.invoke("service_failed")
            false
        }
    }

    fun enableMulticastLock() {
        if (multicastLock == null) {
            try {
                multicastLock = applicationContext.getSystemService(WifiManager::class.java)
                    ?.createMulticastLock("hams:discovery")
                    ?.apply { setReferenceCounted(false); acquire() }
            } catch (error: Throwable) {
                HamsLog.warn("service", "multicastLock failed: ${error.javaClass.simpleName}")
            }
        }
    }

    private fun requestAudioFocus() {
        val manager = audioManager ?: return
        val listener = AudioManager.OnAudioFocusChangeListener { change ->
            when {
                change == AudioManager.AUDIOFOCUS_LOSS ||
                    change == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                    ServiceSessionState.pausedForFocus = true
                    ServiceSessionState.muted = true
                    SessionRuntimeHolder.mute?.invoke(true)
                }
                change == AudioManager.AUDIOFOCUS_GAIN &&
                    ServiceSessionState.pausedForFocus -> {
                    ServiceSessionState.pausedForFocus = false
                    ServiceSessionState.muted = false
                    SessionRuntimeHolder.mute?.invoke(false)
                }
            }
        }
        focusListener = listener
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            audioFocusRequest = AudioFocusRequest.Builder(
                if (isSpeaker) AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE
                else AudioManager.AUDIOFOCUS_GAIN
            ).setOnAudioFocusChangeListener(listener).build()
            manager.requestAudioFocus(audioFocusRequest!!)
        } else {
            @Suppress("DEPRECATION")
            manager.requestAudioFocus(
                listener,
                AudioManager.STREAM_MUSIC,
                if (isSpeaker) AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE
                else AudioManager.AUDIOFOCUS_GAIN
            )
        }
    }

    private fun notification(): Notification {
        val open = PendingIntent.getActivity(
            this, 1, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setContentTitle(notificationTitle)
            .setContentText(if (isSpeaker) "Hams is sharing locally" else "Hams is receiving locally")
            .setOngoing(true)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setContentIntent(open)
            .setSilent(true)
        if (isSpeaker) {
            builder.addAction(action(ACTION_MUTE, if (ServiceSessionState.muted) "Unmute" else "Mute"))
                .addAction(action(ACTION_END, "End"))
        } else {
            builder.addAction(action(ACTION_DISCONNECT, "Disconnect"))
        }
        return builder.build()
    }

    private fun action(action: String, title: String): NotificationCompat.Action =
        NotificationCompat.Action.Builder(
            0,
            title,
            PendingIntent.getService(
                this, action.hashCode(), Intent(this, javaClass).setAction(action),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        ).build()

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        try {
            val manager = getSystemService(NotificationManager::class.java) ?: return
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Hams sessions", NotificationManager.IMPORTANCE_LOW)
            )
        } catch (error: Throwable) {
            HamsLog.warn("service", "createChannel failed: ${error.javaClass.simpleName}")
        }
    }

    private fun stopSession() {
        SessionRuntimeHolder.stop?.invoke()
        ServiceSessionState.clear()
        if (foregroundStarted) {
            ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
            foregroundStarted = false
        }
        stopSelf()
    }

    override fun onDestroy() {
        if (activeService === this) activeService = null
        HamsLog.close("service") { multicastLock?.let { if (it.isHeld) it.release() } }
        HamsLog.close("service") { wifiLock?.let { if (it.isHeld) it.release() } }
        HamsLog.close("service") { wakeLock?.let { if (it.isHeld) it.release() } }
        HamsLog.close("service") {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                audioFocusRequest?.let { audioManager?.abandonAudioFocusRequest(it) }
            } else {
                @Suppress("DEPRECATION")
                focusListener?.let { audioManager?.abandonAudioFocus(it) }
            }
        }
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    companion object {
        const val NOTIFICATION_ID = 41711
        private var activeService: SessionForegroundService? = null
        fun enableMulticast() { activeService?.enableMulticastLock() }
        fun start(context: Context, service: Class<out SessionForegroundService>): Boolean = try {
            val intent = Intent(context, service)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
            true
        } catch (error: Throwable) {
            HamsLog.error("service", "service start failed: ${error.javaClass.simpleName}")
            false
        }
    }
}

object ServiceSessionState {
    @Volatile var muted = false
    @Volatile var pausedForFocus = false
    fun clear() { muted = false; pausedForFocus = false }
}

object SessionRuntimeHolder {
    var stop: (() -> Unit)? = null
    var mute: ((Boolean) -> Unit)? = null
    var onServiceFailed: ((String) -> Unit)? = null
}
