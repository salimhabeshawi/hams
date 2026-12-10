// SPDX-License-Identifier: GPL-3.0-or-later
package org.hams.app

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiManager
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel
import java.io.DataInputStream
import java.io.DataOutputStream
import java.lang.ref.WeakReference
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.MulticastSocket
import java.net.ServerSocket
import java.net.Socket
import java.net.SocketTimeoutException
import java.nio.charset.StandardCharsets
import java.security.KeyPair
import java.security.SecureRandom
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong

private data class SpeakerStart(
    val deviceId: String,
    val name: String,
    val title: String?,
    val pin: String?,
    val autoAccept: Boolean,
)

private data class PendingRequest(val peer: SpeakerPeer, val receivedAt: Long)

private data class ListenerSession(
    val peer: SpeakerPeer,
    val listenerId: Int,
    val name: String,
    @Volatile var headphones: Boolean = false,
    @Volatile var state: String = "connected",
    @Volatile var lastSeen: Long = System.currentTimeMillis(),
    val writeLock: Any = Any(),
)

private data class ReconnectRequest(
    val address: String,
    val port: Int,
    val pin: String?,
    val deviceId: String,
    val name: String,
)

/**
 * Process-wide session engine. It is not owned by the Activity, so the
 * foreground services keep it alive when the Flutter UI is destroyed.
 */
object SessionEngine {
    const val RECORD_AUDIO_REQUEST = 41713
    private const val MAX_LISTENERS = 50L

    private lateinit var appContext: Context
    private var activityRef: WeakReference<Activity>? = null
    private var initialized = false

    private val lock = Any()
    private val speakerLifecycleLock = Any()
    private val io = Executors.newCachedThreadPool()
    private val scheduler = Executors.newScheduledThreadPool(2)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val encodedScratch = ByteArray(1024)
    private val sequence = AtomicLong(0)
    private val decryptFailureCount = AtomicLong(0)
    private val speakerFrameLogged = AtomicBoolean(false)
    private val captureSignalLogged = AtomicBoolean(false)
    private val playbackSignalLogged = AtomicBoolean(false)
    private val listenerFrameQueuedLogged = AtomicBoolean(false)
    private val listenerFrameRejectedLogged = AtomicBoolean(false)
    private val listenerGeneration = AtomicInteger(0)
    private val speakerGeneration = AtomicInteger(0)
    @Volatile private var uncaughtHandlerInstalled = false

    @Volatile private var role = "idle"
    @Volatile private var state = "idle"
    @Volatile private var reason: String? = null
    @Volatile private var headphonesConnected = false
    @Volatile private var muted = false
    private var sessionId: String? = null
    private var deviceId: String? = null
    private var name: String? = null
    private var title: String? = null
    private var pin: String? = null
    private var autoAccept = false
    private var boost = 2.0
    private var noiseReductionEnabled = false
    private var developerLoopback = false
    private var developerTone = false
    private var eventSink: EventChannel.EventSink? = null
    private var audioRoute: AudioRoute? = null
    private var pendingStart: SpeakerStart? = null

    private var speakerKeys: KeyPair? = null
    private var sessionKeys: SessionKeys? = null
    private var sessionSalt: ByteArray = ByteArray(4)
    private var speakerHandshake: SpeakerHandshake? = null
    private var admission: AdmissionController? = null
    private var serverSocket: ServerSocket? = null
    private var discoverySocket: MulticastSocket? = null
    private var tcpPort = 0
    @Volatile private var udpPort = 0
    private var speakerAudio: SpeakerAudioTransport? = null
    private var speakerPump: ScheduledFuture<*>? = null
    @Volatile private var meterFuture: ScheduledFuture<*>? = null
    @Volatile private var audioLevel = 0.0
    private var heartbeatFuture: ScheduledFuture<*>? = null
    private var announceFuture: ScheduledFuture<*>? = null
    private val pending = LinkedHashMap<String, PendingRequest>()
    private val pendingTimeouts = mutableMapOf<String, ScheduledFuture<*>>()
    private val listeners = LinkedHashMap<String, ListenerSession>()

    private var connectingSocket: Socket? = null
    private var controlSocket: Socket? = null
    private var listenerAudio: ListenerAudioTransport? = null
    private var listenerHeartbeat: ScheduledFuture<*>? = null
    private var listenerSessionKey: ByteArray? = null
    private var listenerSalt: ByteArray? = null
    private var listenerEpoch = 0
    private var listenerId = 0
    private var listenerWrapKey: ByteArray? = null
    private var lastSpeakerAddress: String? = null
    private var lastSpeakerPort = 0
    private var lastSpeakerName: String? = null
    private var lastSpeakerTitle: String? = null
    private var playbackStarted = false
    private var reconnectRequest: ReconnectRequest? = null
    private var reconnectFuture: ScheduledFuture<*>? = null
    private var reconnectStartedAt = 0L
    private var reconnectAttempt = 0

    private var boundNetwork: Network? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    private var multicastLock: WifiManager.MulticastLock? = null
    private val found = LinkedHashMap<String, SpeakerAnnouncement>()
    private val foundAt = LinkedHashMap<String, Long>()

    private fun emitError(code: String) {
        mainHandler.post {
            try {
                eventSink?.success(mapOf("eventType" to "error", "errorCode" to code))
            } catch (error: Exception) {
                HamsLog.warn("event", "error emit failed: ${error.javaClass.simpleName}")
            }
        }
    }

    private fun startMetering() {
        if (meterFuture?.isDone == false) return
        audioLevel = 0.0
        meterFuture = scheduler.scheduleAtFixedRate(
            {
                val level = if (role == "speaker") {
                    val rms = NativeAudio.inputRms()
                    if (rms >= 0.001f && captureSignalLogged.compareAndSet(false, true)) {
                        HamsLog.event("audio", "microphone signal detected")
                    }
                    rms
                } else if (role == "listener") {
                    val rms = NativeAudio.outputRms()
                    if (rms >= 0.001f && playbackSignalLogged.compareAndSet(false, true)) {
                        HamsLog.event("audio", "headphone output signal detected")
                    }
                    rms
                } else {
                    0f
                }
                audioLevel = rmsToMeterLevel(level)
                emitLevel()
            },
            0,
            50,
            TimeUnit.MILLISECONDS,
        )
    }

    private fun emitLevel() {
        val level = audioLevel
        mainHandler.post {
            try {
                eventSink?.success(mapOf("eventType" to "level", "level" to level))
            } catch (error: Exception) {
                HamsLog.warn("event", "level emit failed: ${error.javaClass.simpleName}")
            }
        }
    }

    private fun reportTransientError(hop: String, code: String, error: Throwable? = null) {
        val suffix = error?.let { ": ${it.javaClass.simpleName}" } ?: ""
        HamsLog.warn(hop, "$code$suffix")
        emitError(code)
    }

    private fun executeIo(hop: String, errorCode: String, task: () -> Unit) {
        io.execute {
            try {
                task()
            } catch (error: Throwable) {
                reportTransientError(hop, errorCode, error)
            }
        }
    }

    private fun closeQuietly(hop: String, action: () -> Unit) = HamsLog.close(hop, action)

    private fun failSpeaker(code: String) {
        try {
            stopInternal(notify = false)
        } catch (error: Throwable) {
            HamsLog.warn("speaker", "cleanup during fail failed: ${error.javaClass.simpleName}")
        }
        synchronized(lock) {
            role = "speaker"
            state = "error"
            reason = code
        }
        HamsLog.error("speaker", "session stopped: $code")
        emit()
        emitError(code)
    }

    fun attach(context: Context, activity: Activity? = null) {
        appContext = context.applicationContext
        if (activity != null) activityRef = WeakReference(activity)
        installUncaughtHandler()
        synchronized(lock) {
            if (initialized) return
            initialized = true
        }
        audioRoute = AudioRoute(appContext).also { route ->
            route.start { allowed -> onHeadphoneChanged(allowed) }
        }
        SessionRuntimeHolder.stop = { stopSession() }
        SessionRuntimeHolder.mute = { setMuted(it) }
        SessionRuntimeHolder.onServiceFailed = { code ->
            if (role == "speaker") failSpeaker(code)
            else finishListener("error", code)
        }
        HamsLog.event("engine", "attached")
    }

    private fun installUncaughtHandler() {
        if (uncaughtHandlerInstalled) return
        synchronized(lock) {
            if (uncaughtHandlerInstalled) return
            uncaughtHandlerInstalled = true
            val previous = Thread.getDefaultUncaughtExceptionHandler()
            Thread.setDefaultUncaughtExceptionHandler { thread, throwable ->
                try {
                    HamsLog.error("uncaught", "${thread.name}: ${throwable.javaClass.simpleName}")
                    if (thread !== Looper.getMainLooper().thread) {
                        val wasSpeaker = role == "speaker"
                        stopInternal(notify = false)
                        synchronized(lock) {
                            state = "error"
                            reason = "engine_error"
                        }
                        if (wasSpeaker) emit()
                        emitError("engine_error")
                        return@setDefaultUncaughtExceptionHandler
                    }
                } catch (_: Throwable) {
                }
                previous?.uncaughtException(thread, throwable)
            }
        }
    }

    fun detachActivity(activity: Activity) {
        if (activityRef?.get() === activity) activityRef = null
    }

    val events = object : EventChannel.StreamHandler {
        override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
            eventSink = events
            emit()
        }

        override fun onCancel(arguments: Any?) {
            eventSink = null
        }
    }

    fun api(): EngineApi = object : EngineApi {
        override fun ping(request: PingRequest) = safeApi("ping", PingReply("", version())) {
            PingReply(NativeAudio.hello(), version())
        }
        override fun version() = "1.0.0"
        override fun networkStatus(): NetworkStatus = safeApi(
            "networkStatus",
            NetworkStatus(wifiConnected = false, localNetworkReady = false),
        ) { SessionEngine.networkStatus() }
        override fun snapshot(): EngineSnapshot = safeApi(
            "snapshot",
            EngineSnapshot(state = "error", reason = "engine_error"),
        ) { buildSnapshot() }
        override fun startSpeaker(
            deviceId: String,
            name: String,
            title: String?,
            pin: String?,
            autoAccept: Boolean,
        ) = safeApi("startSpeaker", Unit) {
            startSpeakerRequested(SpeakerStart(deviceId, name, title, pin, autoAccept))
        }

        override fun stopSession() = safeApi("stopSession", Unit) { SessionEngine.stopSession() }
        override fun discover() = safeApi("discover", Unit) { discoverSpeakers() }
        override fun speakers(): List<SpeakerAnnouncement> =
            safeApi("speakers", emptyList()) { visibleSpeakers() }

        override fun connect(
            address: String,
            port: Long,
            pin: String?,
            deviceId: String,
            name: String,
        ) = safeApi("connect", Unit) {
            connectListener(address, port.toInt(), pin, deviceId, name)
        }

        override fun cancelConnection() =
            safeApi("cancelConnection", Unit) { SessionEngine.cancelConnection() }
        override fun respondToRequest(
            deviceId: String,
            accept: Boolean,
            alwaysAllow: Boolean,
        ) = safeApi("respondToRequest", Unit) {
            SessionEngine.respondToRequest(deviceId, accept, alwaysAllow)
        }

        override fun removeListener(deviceId: String, block: Boolean) =
            safeApi("removeListener", Unit) { SessionEngine.removeListener(deviceId, block) }

        override fun setMuted(muted: Boolean) =
            safeApi("setMuted", Unit) { SessionEngine.setMuted(muted) }
        override fun setBoost(boost: Double) =
            safeApi("setBoost", Unit) { SessionEngine.setBoost(boost) }
        override fun logs(): List<String> = safeApi("logs", emptyList()) { HamsLog.snapshot() }
        override fun clearLogs() = safeApi("clearLogs", Unit) { HamsLog.clear() }
    }

    private inline fun <T> safeApi(op: String, fallback: T, block: () -> T): T = try {
        block()
    } catch (error: Throwable) {
        HamsLog.error("api", "$op failed: ${error.javaClass.simpleName}")
        emitError("engine_error")
        fallback
    }

    fun networkStatus(): NetworkStatus = NetworkStatus(
        wifiConnected = wifiConnected(),
        localNetworkReady = LocalNetwork.hasUsableLocalNetwork(),
    )

    private fun wifiConnected(): Boolean {
        val manager = appContext.getSystemService(ConnectivityManager::class.java)
        val network = manager.activeNetwork ?: return false
        return manager.getNetworkCapabilities(network)
            ?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
    }

    fun report(): Map<String, Any?> = synchronized(lock) {
        mapOf(
            "state" to state,
            "role" to role,
            "session" to (sessionId ?: "none"),
            "listenerCount" to listeners.size,
            "maxListeners" to MAX_LISTENERS,
            "networkReady" to LocalNetwork.hasUsableLocalNetwork(),
            "localAddresses" to IdentitySafeNetwork.localAddresses(),
            "headphonesConnected" to headphonesConnected,
            "audioLevel" to audioLevel,
            "bufferDepthMs" to 40,
            "estimatedLatencyMs" to 40,
            "packetLossPercent" to 0,
            "decryptFailures" to decryptFailureCount.get(),
            "jitterMs" to 0,
            "codec" to "Opus 48 kHz mono, 32 kbps constrained VBR",
            "loopback" to developerLoopback,
            "testTone" to developerTone,
            "logLines" to HamsLog.snapshot().size,
        )
    }

    fun setDeveloperTest(loopback: Boolean, tone: Boolean) {
        developerLoopback = loopback
        developerTone = tone
    }

    fun setNoiseReduction(enabled: Boolean) {
        noiseReductionEnabled = enabled
        NativeAudio.setNoiseReduction(enabled)
    }

    fun onRecordAudioPermissionResult(granted: Boolean) {
        val start = pendingStart
        pendingStart = null
        if (granted && start != null) {
            startSpeakerAfterPermission(start)
        } else {
            synchronized(lock) {
                state = "error"
                reason = "microphone_permission"
            }
            emit()
        }
    }

    fun onNotificationPermissionResult() {
        // Notification permission is optional; the service still runs.
    }

    // ---------------------------------------------------------------- speaker

    private fun startSpeakerRequested(start: SpeakerStart) {
        try {
            if (appContext.checkSelfPermission(Manifest.permission.RECORD_AUDIO) !=
                PackageManager.PERMISSION_GRANTED
            ) {
                pendingStart = start
                val activity = activityRef?.get()
                if (activity != null) {
                    HamsLog.event("permission", "requesting microphone")
                    activity.requestPermissions(
                        arrayOf(Manifest.permission.RECORD_AUDIO),
                        RECORD_AUDIO_REQUEST,
                    )
                } else {
                    synchronized(lock) {
                        state = "error"
                        reason = "microphone_permission"
                    }
                    emit()
                    emitError("microphone_permission")
                }
                return
            }
            startSpeakerAfterPermission(start)
        } catch (error: Throwable) {
            HamsLog.error("speaker", "startSpeakerRequested failed: ${error.javaClass.simpleName}")
            failSpeaker("engine_error")
        }
    }

    private fun startSpeakerAfterPermission(start: SpeakerStart) {
        synchronized(speakerLifecycleLock) {
            val generation = speakerGeneration.incrementAndGet()
            try {
                if (appContext.checkSelfPermission(Manifest.permission.RECORD_AUDIO) !=
                    PackageManager.PERMISSION_GRANTED
                ) {
                    failSpeaker("microphone_permission")
                    return
                }
                stopInternal(notify = false)
                if (!NativeAudio.isReady()) {
                    HamsLog.error("native", "native library unavailable")
                    failSpeaker("native_error")
                    return
                }
                val keys = HamsCrypto.newKeyPair()
                val sessions = SessionKeys()
                val salt = ByteArray(4).also(SecureRandom()::nextBytes)
                val admission = AdmissionController().apply { autoAccept = start.autoAccept }
                val newSessionId = UUID.randomUUID().toString()
                val handshake = SpeakerHandshake(
                    sessionKeys = sessions,
                    speakerKeys = keys,
                    pin = start.pin,
                    admission = admission,
                    sessionId = newSessionId,
                    speakerName = start.name,
                    title = start.title,
                    udpPort = { udpPort },
                    sessionSalt = salt,
                )
                synchronized(lock) {
                    role = "speaker"
                    deviceId = start.deviceId
                    name = start.name
                    title = start.title
                    pin = start.pin
                    autoAccept = start.autoAccept
                    sessionId = newSessionId
                    speakerKeys = keys
                    sessionKeys = sessions
                    sessionSalt = salt
                    this.admission = admission
                    speakerHandshake = handshake
                    state = "live"
                    reason = null
                    muted = false
                }
                if (!NativeAudio.startCapture(0)) {
                    HamsLog.error("audio", "capture failed to start")
                    failSpeaker("microphone_busy")
                    return
                }
                HamsLog.event("audio", "capture started")
                captureSignalLogged.set(false)
                startMetering()
                val server = bindControlServer()
                if (server == null) {
                    failSpeaker("server_failed")
                    return
                }
                serverSocket = server
                tcpPort = server.localPort
                if (!startSpeakerAudio(generation)) return
                if (!SessionForegroundService.start(appContext, SpeakerService::class.java)) {
                    failSpeaker("service_failed")
                    return
                }
                val discovery = bindDiscoveryServer()
                discoverySocket = discovery
                if (discovery != null) {
                    executeIo("discovery", "discovery_failed") {
                        discoveryLoop(discovery, generation)
                    }
                } else {
                    emitError("port_problem")
                }
                executeIo("speaker", "server_failed") { acceptLoop(server, generation) }
                announceFuture = scheduler.scheduleAtFixedRate(
                    {
                        runScheduled("discovery", "discovery_failed") {
                            if (speakerGeneration.get() == generation) multicastAnnounce()
                        }
                    },
                    2,
                    2,
                    TimeUnit.SECONDS,
                )
                startHeartbeat(generation)
                HamsLog.event("speaker", "session started")
                emit()
            } catch (error: SecurityException) {
                HamsLog.error("speaker", "permission/service error: ${error.javaClass.simpleName}")
                failSpeaker("service_failed")
            } catch (error: Throwable) {
                HamsLog.error("speaker", "startSpeaker failed: ${error.javaClass.simpleName}")
                failSpeaker("engine_error")
            }
        }
    }

    private fun runScheduled(hop: String, errorCode: String, task: () -> Unit) {
        try {
            task()
        } catch (error: Throwable) {
            reportTransientError(hop, errorCode, error)
        }
    }

    private fun bindControlServer(): ServerSocket? = try {
        ServerSocket().apply {
            reuseAddress = true
            soTimeout = 1_000
            bind(InetSocketAddress(41711))
        }.also { HamsLog.event("speaker", "control server on port ${it.localPort}") }
    } catch (first: Exception) {
        HamsLog.warn("speaker", "control port busy, using ephemeral")
        try {
            ServerSocket(0).also {
                it.soTimeout = 1_000
                HamsLog.event("speaker", "control server on port ${it.localPort}")
            }
        } catch (second: Exception) {
            HamsLog.error("speaker", "control bind failed: ${second.javaClass.simpleName}")
            null
        }
    }

    private fun acceptLoop(server: ServerSocket, generation: Int) {
        while (!server.isClosed && speakerGeneration.get() == generation) {
            val socket = try {
                server.accept()
            } catch (_: SocketTimeoutException) {
                continue
            } catch (error: Throwable) {
                if (!server.isClosed && speakerGeneration.get() == generation) {
                    HamsLog.warn("speaker", "accept failed: ${error.javaClass.simpleName}")
                }
                break
            }
            executeIo("speaker", "handshake_failed") { handleIncoming(socket) }
        }
    }

    private fun handleIncoming(socket: Socket) {
        val handshake = synchronized(lock) { speakerHandshake }
        if (handshake == null) {
            closeQuietly("speaker") { socket.close() }
            return
        }
        when (val outcome = handshake.handle(socket)) {
            is JoinOutcome.Pending -> {
                val pendingRequest = PendingRequest(outcome.peer, System.currentTimeMillis())
                synchronized(lock) { pending[outcome.peer.deviceId] = pendingRequest }
                schedulePendingTimeout(outcome.peer.deviceId)
                HamsLog.event("speaker", "JOIN_REQUEST pending")
                emit()
            }
            is JoinOutcome.Accepted -> {
                registerListener(outcome.peer, outcome.listenerId)
            }
            is JoinOutcome.Denied -> {
                HamsLog.event("speaker", "request denied ${outcome.reason}")
                closeQuietly("speaker") { socket.close() }
                emit()
            }
        }
    }

    private fun schedulePendingTimeout(deviceId: String) {
        pendingTimeouts.remove(deviceId)?.cancel(false)
        pendingTimeouts[deviceId] = scheduler.schedule({ runScheduled("speaker", "request_timeout_failed") {
            val request = synchronized(lock) { pending.remove(deviceId) }
            if (request != null) {
                synchronized(lock) { speakerHandshake }?.deny(request.peer, "timeout", 0)
                closeQuietly("speaker") { request.peer.socket.close() }
                HamsLog.event("speaker", "request timed out")
                emit()
            }
        } }, 60, TimeUnit.SECONDS)
    }

    private fun respondToRequest(deviceId: String, accept: Boolean, alwaysAllow: Boolean) {
        val request = synchronized(lock) { pending.remove(deviceId) }
        pendingTimeouts.remove(deviceId)?.cancel(false)
        if (request == null) return
        val handshake = synchronized(lock) { speakerHandshake }
        val currentAdmission = synchronized(lock) { admission }
        executeIo("speaker", "handshake_failed") {
            if (accept) {
                if (alwaysAllow) currentAdmission?.trust(deviceId)
                val listenerId = handshake?.accept(request.peer)
                if (listenerId != null) {
                    currentAdmission?.admit(deviceId)
                    HamsLog.event("speaker", "request accepted")
                    registerListener(request.peer, listenerId)
                } else {
                    closeQuietly("speaker") { request.peer.socket.close() }
                }
            } else {
                handshake?.deny(request.peer, "declined", 60)
                currentAdmission?.decline(deviceId)
                closeQuietly("speaker") { request.peer.socket.close() }
                HamsLog.event("speaker", "request declined")
            }
            emit()
        }
    }

    private fun registerListener(peer: SpeakerPeer, listenerId: Int) {
        val session = ListenerSession(peer, listenerId, peer.name)
        synchronized(lock) { listeners[peer.deviceId] = session }
        HamsLog.event("speaker", "listener admitted")
        executeIo("speaker", "control_failed") { controlReader(session) }
        emit()
    }

    private fun controlReader(session: ListenerSession) {
        val codec = LengthPrefixedJsonCodec()
        try {
            val input = DataInputStream(session.peer.socket.getInputStream().buffered())
            while (true) {
                val message = codec.read(input)
                if (message.isEmpty()) break
                session.lastSeen = System.currentTimeMillis()
                when (message["type"]) {
                    JoinProtocol.PING -> sendToSession(session, mapOf("type" to JoinProtocol.PONG))
                    JoinProtocol.LEAVE -> break
                }
            }
        } catch (error: Exception) {
            if (synchronized(lock) { listeners[session.peer.deviceId] } === session) {
                HamsLog.warn("speaker", "control connection closed: ${error.javaClass.simpleName}")
            }
        } finally {
            removeListenerInternal(session.peer.deviceId, "disconnected")
        }
    }

    private fun sendToSession(session: ListenerSession, message: Map<String, Any?>): Boolean =
        synchronized(session.writeLock) {
            try {
                LengthPrefixedJsonCodec().write(
                    DataOutputStream(session.peer.socket.getOutputStream()),
                    message,
                )
                true
            } catch (error: Exception) {
                HamsLog.warn("speaker", "control write failed: ${error.javaClass.simpleName}")
                false
            }
        }

    private fun startHeartbeat(generation: Int) {
        heartbeatFuture?.cancel(false)
        heartbeatFuture = scheduler.scheduleAtFixedRate({ runScheduled("speaker", "heartbeat_failed") {
            if (speakerGeneration.get() != generation) return@runScheduled
            val sessions = synchronized(lock) { listeners.values.toList() }
            val now = System.currentTimeMillis()
            sessions.forEach { session ->
                if (now - session.lastSeen > 7_000) {
                    removeListenerInternal(session.peer.deviceId, "timeout")
                } else {
                    sendToSession(session, mapOf("type" to JoinProtocol.PING))
                }
            }
        } }, 0, 2, TimeUnit.SECONDS)
    }

    private fun removeListener(deviceId: String, block: Boolean) {
        executeIo("speaker", "control_failed") {
            removeListenerInternal(deviceId, if (block) "blocked" else "removed")
            val currentAdmission = synchronized(lock) { admission }
            if (block) currentAdmission?.block(deviceId) else currentAdmission?.remove(deviceId)
            rekey()
            emit()
        }
    }

    private fun removeListenerInternal(deviceId: String, reason: String) {
        val session = synchronized(lock) { listeners.remove(deviceId) } ?: return
        synchronized(lock) { admission }?.release(deviceId)
        sendToSession(session, mapOf("type" to JoinProtocol.KICK, "reason" to reason))
        closeQuietly("speaker") { session.peer.socket.close() }
        HamsLog.event("speaker", "listener removed: $reason")
        emit()
    }

    private fun rekey() {
        val sessions = synchronized(lock) { sessionKeys }
        val salt = sessionSalt
        val active = synchronized(lock) { listeners.values.toList() }
        if (sessions == null || active.isEmpty()) return
        val newKey = sessions.rekey()
        active.forEach { session ->
            val wrapKey = HamsCrypto.hkdfSha256(session.peer.sharedSecret, length = 16)
            val wrapped = HamsCrypto.wrap(
                wrapKey,
                newKey,
                JoinProtocol.AAD.toByteArray(StandardCharsets.UTF_8),
            )
            sendToSession(
                session,
                mapOf(
                    "type" to JoinProtocol.REKEY,
                    "epoch" to sessions.epoch,
                    "wrappedSessionKey" to HamsBase64.encode(wrapped),
                ),
            )
        }
        HamsLog.event("audio", "session rekeyed")
    }

    private fun startSpeakerAudio(generation: Int): Boolean {
        speakerFrameLogged.set(false)
        val socket = try {
            DatagramSocket(41712).apply { soTimeout = 1_000 }
        } catch (first: Exception) {
            HamsLog.warn("audio", "audio port busy, using ephemeral")
            try {
                DatagramSocket(0).apply { soTimeout = 1_000 }
            } catch (second: Exception) {
                HamsLog.error("audio", "audio bind failed: ${second.javaClass.simpleName}")
                failSpeaker("audio_port_failed")
                return false
            }
        }
        udpPort = socket.localPort
        val transport = SpeakerAudioTransport(socket, { packet ->
            val keys = synchronized(lock) { sessionKeys }
            if (keys == null) {
                ByteArray(0)
            } else {
                AudioPacketCodec.encode(packet, keys.key, sessionSalt)
            }
        }, { code -> reportTransientError("audio", code) })
        speakerAudio = transport
        transport.start()
        speakerPump?.cancel(false)
        speakerPump = scheduler.scheduleAtFixedRate(
            {
                runScheduled("audio", "audio_failed") {
                    if (speakerGeneration.get() == generation) pumpSpeakerAudio()
                }
            },
            0,
            10,
            TimeUnit.MILLISECONDS,
        )
        HamsLog.event("audio", "speaker audio transport on port $udpPort")
        return true
    }

    private fun pumpSpeakerAudio() {
        val transport = speakerAudio ?: return
        val keys = synchronized(lock) { sessionKeys } ?: return
        while (true) {
            val length = NativeAudio.pollEncoded(encodedScratch)
            if (length <= 0) break
            if (speakerFrameLogged.compareAndSet(false, true)) {
                HamsLog.event("audio", "first microphone frame encoded")
            }
            val packet = AudioPacket(
                listenerId = 0,
                epoch = keys.epoch,
                sequence = sequence.getAndIncrement(),
                timestampMs = System.currentTimeMillis(),
                payload = encodedScratch.copyOf(length),
            )
            transport.sendToAll(packet)
        }
    }

    private fun bindDiscoveryServer(): MulticastSocket? = try {
        MulticastSocket(null).apply {
            reuseAddress = true
            soTimeout = 1_000
            bind(InetSocketAddress(DiscoveryPlanner.DISCOVERY_PORT))
            try {
                joinGroup(
                    InetSocketAddress(
                        InetAddress.getByName(DiscoveryPlanner.MULTICAST),
                        DiscoveryPlanner.DISCOVERY_PORT,
                    ),
                    null,
                )
            } catch (error: Exception) {
                HamsLog.warn("discovery", "multicast join failed")
            }
        }.also { HamsLog.event("discovery", "speaker discovery listening") }
    } catch (error: Exception) {
        HamsLog.error("discovery", "bind failed: ${error.javaClass.simpleName}")
        null
    }

    private fun discoveryLoop(socket: MulticastSocket, generation: Int) {
        val buffer = ByteArray(4096)
        while (!socket.isClosed && speakerGeneration.get() == generation) {
            try {
                val packet = DatagramPacket(buffer, buffer.size)
                socket.receive(packet)
                val message = Json.decode(packet.data.copyOf(packet.length))
                if (message["app"] == "hams" && message["type"] == "WHO") {
                    val announcement = announceJson()
                    socket.send(
                        DatagramPacket(
                            announcement,
                            announcement.size,
                            packet.address,
                            packet.port,
                        ),
                    )
                }
            } catch (_: SocketTimeoutException) {
                continue
            } catch (error: Throwable) {
                if (!socket.isClosed && speakerGeneration.get() == generation) {
                    HamsLog.warn("discovery", "receive failed: ${error.javaClass.simpleName}")
                }
            }
        }
    }

    private fun multicastAnnounce() {
        val socket = discoverySocket ?: return
        val announcement = announceJson()
        try {
            socket.send(
                DatagramPacket(
                    announcement,
                    announcement.size,
                    InetAddress.getByName(DiscoveryPlanner.MULTICAST),
                    DiscoveryPlanner.DISCOVERY_PORT,
                ),
            )
        } catch (error: Exception) {
            HamsLog.warn("discovery", "announce failed: ${error.javaClass.simpleName}")
        }
    }

    private fun announceJson(): ByteArray = synchronized(lock) {
        Json.encode(
            mapOf(
                "app" to "hams",
                "v" to 1,
                "type" to "ANNOUNCE",
                "sessionId" to sessionId,
                "deviceId" to deviceId,
                "name" to name,
                "title" to title,
                "pin" to (pin != null),
                "listeners" to listeners.size,
                "max" to MAX_LISTENERS,
                "tcp" to tcpPort,
                "udp" to udpPort,
                "state" to if (muted) "paused" else "live",
            ),
        )
    }

    private fun stopSession() {
        stopInternal(notify = true)
    }

    private fun stopInternal(notify: Boolean) {
        listenerGeneration.incrementAndGet()
        meterFuture?.cancel(false)
        meterFuture = null
        audioLevel = 0.0
        pendingTimeouts.values.forEach { it.cancel(false) }
        pendingTimeouts.clear()
        speakerPump?.cancel(false)
        heartbeatFuture?.cancel(false)
        announceFuture?.cancel(false)
        listenerHeartbeat?.cancel(false)
        speakerPump = null
        heartbeatFuture = null
        announceFuture = null
        listenerHeartbeat = null
        closeQuietly("session") { serverSocket?.close() }
        closeQuietly("session") { discoverySocket?.close() }
        closeQuietly("session") { speakerAudio?.close() }
        closeQuietly("session") { listenerAudio?.close() }
        closeQuietly("session") { controlSocket?.close() }
        closeQuietly("session") { connectingSocket?.close() }
        synchronized(lock) {
            pending.values.forEach { closeQuietly("session") { it.peer.socket.close() } }
            listeners.values.forEach { closeQuietly("session") { it.peer.socket.close() } }
            pending.clear()
            listeners.clear()
            serverSocket = null
            discoverySocket = null
            speakerAudio = null
            listenerAudio = null
            controlSocket = null
            connectingSocket = null
            speakerKeys = null
            sessionKeys = null
            speakerHandshake = null
            admission = null
            sessionId = null
            tcpPort = 0
            udpPort = 0
            listenerSessionKey = null
            listenerSalt = null
            listenerWrapKey = null
            lastSpeakerName = null
            lastSpeakerTitle = null
            playbackStarted = false
            role = "idle"
            state = "idle"
            reason = null
            muted = false
        }
        NativeAudio.stopAudio()
        NativeAudio.stopPlayback()
        releaseNetwork()
        releaseMulticastLock()
        closeQuietly("session") {
            appContext.stopService(Intent(appContext, SpeakerService::class.java))
            appContext.stopService(Intent(appContext, ListenerService::class.java))
        }
        HamsLog.event("session", "stopped")
        if (notify) emit()
    }

    // --------------------------------------------------------------- listener

    private fun connectListener(
        address: String,
        port: Int,
        pin: String?,
        deviceId: String,
        name: String,
    ) {
        val wasReconnecting = synchronized(lock) { state == "reconnecting" && reconnectRequest != null }
        val generation = listenerGeneration.incrementAndGet()
        cancelListenerInternal(notify = false)
        synchronized(lock) {
            reconnectRequest = ReconnectRequest(address, port, pin, deviceId, name)
            if (!wasReconnecting) {
                reconnectStartedAt = System.currentTimeMillis()
                reconnectAttempt = 0
            }
        }
        synchronized(lock) {
            role = "listener"
            state = "connecting"
            reason = null
            lastSpeakerAddress = address
            lastSpeakerPort = port
            lastSpeakerName = null
            lastSpeakerTitle = null
        }
        HamsLog.event("listener", "connect requested")
        emit()
        if (!SessionForegroundService.start(appContext, ListenerService::class.java)) {
            finishListener("error", "service_failed")
            return
        }
        ensureWifiNetwork()
        executeIo("listener", "connect_failed") {
            val result = ListenerHandshake(
                deviceId = deviceId,
                name = name,
                pin = pin,
                onSocket = { socket -> synchronized(lock) { connectingSocket = socket } },
                bindSocket = { socket -> bindSocketToWifi(socket) },
                onPending = {
                    if (generation == listenerGeneration.get()) {
                        synchronized(lock) { state = "pending" }
                        HamsLog.event("listener", "waiting for approval")
                        emit()
                    }
                },
            ).connect(address, port)
            if (generation != listenerGeneration.get()) {
                if (result is ListenerJoinResult.Accepted) closeQuietly("listener") { result.socket.close() }
                return@executeIo
            }
            when (result) {
                is ListenerJoinResult.Accepted -> onListenerAccepted(result)
                is ListenerJoinResult.Denied -> {
                    finishListener("denied", result.reason)
                    HamsLog.event("listener", "denied ${result.reason}")
                }
                ListenerJoinResult.Timeout -> {
                    finishListener("denied", "timeout")
                    HamsLog.warn("listener", "approval timed out")
                }
                is ListenerJoinResult.Failed -> {
                    finishListener("error", "unreachable")
                    HamsLog.warn("listener", "connect failed")
                }
            }
        }
    }

    private fun onListenerAccepted(result: ListenerJoinResult.Accepted) {
        listenerFrameQueuedLogged.set(false)
        listenerFrameRejectedLogged.set(false)
        playbackSignalLogged.set(false)
        synchronized(lock) {
            connectingSocket = null
            controlSocket = result.socket
            listenerSessionKey = result.sessionKey
            listenerSalt = result.salt
            listenerEpoch = result.epoch
            listenerId = result.listenerId
            listenerWrapKey = HamsCrypto.hkdfSha256(result.sharedSecret, length = 16)
            lastSpeakerName = result.speakerName
            lastSpeakerTitle = result.title
            state = if (headphonesConnected) "connected" else "waiting_headphones"
            reason = null
        }
        HamsLog.event("listener", "session key received")
        startMetering()
        startListenerAudio(result)
        startListenerControl(result.socket)
        startListenerHeartbeat()
        maybeStartPlayback()
        emit()
    }

    private fun startListenerAudio(result: ListenerJoinResult.Accepted) {
        val address = synchronized(lock) { lastSpeakerAddress } ?: return
        val transport = try {
            ListenerAudioTransport(
                speakerAddress = address,
                speakerUdpPort = result.udpPort,
                listenerId = result.listenerId,
                key = result.sessionKey,
                salt = result.salt,
                onPacket = { packet ->
                    if (headphonesConnected) {
                        if (NativeAudio.pushEncoded(packet.payload)) {
                            if (listenerFrameQueuedLogged.compareAndSet(false, true)) {
                                HamsLog.event("audio", "first listener frame queued for playback")
                            }
                        } else if (listenerFrameRejectedLogged.compareAndSet(false, true)) {
                            HamsLog.error("audio", "native playback queue rejected audio")
                        }
                    }
                },
                onFailure = { code ->
                    if (code == "network_lost") scheduleReconnect(code)
                    else {
                        decryptFailureCount.incrementAndGet()
                        reportTransientError("audio", code)
                    }
                },
            )
        } catch (error: Exception) {
            HamsLog.error("audio", "listener transport failed: ${error.javaClass.simpleName}")
            finishListener("error", "audio_failed")
            return
        }
        try {
            listenerAudio = transport
            transport.start { socket -> bindSocketToWifi(socket) }
        } catch (error: Exception) {
            closeQuietly("audio") { transport.close() }
            HamsLog.error("audio", "listener transport start failed: ${error.javaClass.simpleName}")
            finishListener("error", "audio_failed")
            return
        }
        HamsLog.event("audio", "listener audio transport ready")
    }

    private fun startListenerControl(socket: Socket) {
        executeIo("listener", "control_failed") {
            val codec = LengthPrefixedJsonCodec()
            try {
                val input = DataInputStream(socket.getInputStream().buffered())
                val output = DataOutputStream(socket.getOutputStream())
                while (true) {
                    val message = codec.read(input)
                    if (message.isEmpty()) break
                    when (message["type"]) {
                        JoinProtocol.PING -> codec.write(output, mapOf("type" to JoinProtocol.PONG))
                        JoinProtocol.STATE -> {
                            val incoming = message["state"]?.toString()
                            synchronized(lock) {
                                state = when (incoming) {
                                    "paused" -> "paused"
                                    "ended" -> "ended"
                                    else -> if (headphonesConnected) "connected" else "waiting_headphones"
                                }
                                if (incoming == "ended") reason = "ended"
                            }
                            emit()
                            if (incoming == "ended") break
                        }
                        JoinProtocol.KICK -> {
                            finishListener("denied", message["reason"]?.toString() ?: "removed")
                            HamsLog.event("listener", "KICK received")
                            break
                        }
                        JoinProtocol.REKEY -> applyRekey(message)
                        JoinProtocol.SESSION_INFO -> {
                            synchronized(lock) {
                                lastSpeakerName =
                                    message["speakerName"]?.toString() ?: lastSpeakerName
                                lastSpeakerTitle =
                                    message["title"]?.toString() ?: lastSpeakerTitle
                            }
                            emit()
                        }
                    }
                }
            } catch (error: Exception) {
                if (synchronized(lock) { controlSocket } === socket) {
                    HamsLog.warn("listener", "control closed: ${error.javaClass.simpleName}")
                }
            } finally {
                val shouldReconnect = synchronized(lock) {
                    controlSocket === socket &&
                        (state == "connected" || state == "paused" || state == "waiting_headphones")
                }
                if (shouldReconnect) {
                    scheduleReconnect("network_lost")
                } else if (synchronized(lock) { state == "ended" }) {
                    finishListener("ended", "ended")
                }
            }
        }
    }

    private fun applyRekey(message: Map<String, Any?>) {
        try {
            val wrapKey = synchronized(lock) { listenerWrapKey } ?: return
            val wrapped = HamsBase64.decode(message["wrappedSessionKey"]?.toString() ?: return)
            val key = HamsCrypto.unwrap(
                wrapKey,
                wrapped,
                JoinProtocol.AAD.toByteArray(StandardCharsets.UTF_8),
            )
            val epoch = (message["epoch"] as? Number)?.toInt() ?: 0
            val salt = synchronized(lock) { listenerSalt } ?: ByteArray(4)
            synchronized(lock) {
                listenerSessionKey = key
                listenerEpoch = epoch
            }
            listenerAudio?.updateKey(key, salt)
            HamsLog.event("audio", "rekey applied")
        } catch (error: Exception) {
            HamsLog.warn("audio", "rekey rejected: ${error.javaClass.simpleName}")
            reportTransientError("audio", "decrypt_failed")
        }
    }

    private fun startListenerHeartbeat() {
        listenerHeartbeat?.cancel(false)
        listenerHeartbeat = scheduler.scheduleAtFixedRate({ runScheduled("listener", "heartbeat_failed") {
            val socket = synchronized(lock) { controlSocket }
            if (socket != null) {
                try {
                    LengthPrefixedJsonCodec().write(
                        DataOutputStream(socket.getOutputStream()),
                        mapOf("type" to JoinProtocol.PING),
                    )
                } catch (error: Exception) {
                    HamsLog.warn("listener", "heartbeat failed: ${error.javaClass.simpleName}")
                    scheduleReconnect("network_lost")
                }
            }
        } }, 0, 2, TimeUnit.SECONDS)
    }

    private fun cancelConnection() {
        listenerGeneration.incrementAndGet()
        cancelListenerInternal(notify = true)
    }

    private fun cancelListenerInternal(notify: Boolean) {
        meterFuture?.cancel(false)
        meterFuture = null
        audioLevel = 0.0
        listenerHeartbeat?.cancel(false)
        listenerHeartbeat = null
        reconnectFuture?.cancel(false)
        reconnectFuture = null
        closeQuietly("listener") { connectingSocket?.close() }
        closeQuietly("listener") { controlSocket?.close() }
        closeQuietly("listener") { listenerAudio?.close() }
        NativeAudio.stopPlayback()
        playbackStarted = false
        synchronized(lock) {
            connectingSocket = null
            controlSocket = null
            listenerAudio = null
            listenerSessionKey = null
            listenerSalt = null
            listenerWrapKey = null
            lastSpeakerName = null
            lastSpeakerTitle = null
            role = "idle"
            state = "idle"
            reason = null
        }
        releaseNetwork()
        releaseMulticastLock()
        closeQuietly("listener") { appContext.stopService(Intent(appContext, ListenerService::class.java)) }
        HamsLog.event("listener", "connection cancelled")
        if (notify) emit()
    }

    private fun finishListener(finalState: String, finalReason: String) {
        cancelListenerInternal(notify = false)
        synchronized(lock) {
            role = "listener"
            state = finalState
            reason = finalReason
            reconnectRequest = null
        }
        emit()
    }

    private fun scheduleReconnect(cause: String) {
        val request = synchronized(lock) { reconnectRequest } ?: return
        if (synchronized(lock) { state == "ended" || state == "denied" }) return
        val elapsed = System.currentTimeMillis() - synchronized(lock) { reconnectStartedAt }
        if (elapsed >= 10 * 60_000L) {
            finishListener("error", "reconnect_timeout")
            return
        }
        synchronized(lock) {
            if (reconnectFuture != null) return
            state = "reconnecting"
            reason = cause
            val delays = longArrayOf(1_000, 2_000, 3_000, 5_000)
            val delay = delays[minOf(reconnectAttempt, delays.lastIndex)]
            reconnectAttempt++
            reconnectFuture = scheduler.schedule({ runScheduled("listener", "reconnect_failed") {
                synchronized(lock) { reconnectFuture = null }
                HamsLog.event("listener", "reconnect attempt")
                connectListener(request.address, request.port, request.pin, request.deviceId, request.name)
            } }, delay, TimeUnit.MILLISECONDS)
        }
        HamsLog.warn("listener", "reconnecting after $cause")
        emit()
    }

    private fun maybeStartPlayback() {
        if (playbackStarted) return
        val route = audioRoute?.current() ?: return
        if (!headphonesConnected) return
        if (synchronized(lock) { listenerSessionKey } == null) return
        playbackSignalLogged.set(false)
        playbackStarted = NativeAudio.startPlayback(route.id)
        if (playbackStarted) {
            HamsLog.event("audio", "headphone playback started")
        } else {
            HamsLog.warn("audio", "headphone playback failed to start")
        }
    }

    private fun onHeadphoneChanged(allowed: AllowedHeadphone?) {
        val connected = allowed != null
        val changed = connected != headphonesConnected
        headphonesConnected = connected
        if (role == "listener") {
            if (connected) {
                maybeStartPlayback()
                synchronized(lock) {
                    if (state == "waiting_headphones") state = "connected"
                }
            } else {
                NativeAudio.stopPlayback()
                playbackStarted = false
                synchronized(lock) {
                    if (state == "connected") state = "waiting_headphones"
                }
            }
        }
        if (changed || role == "listener") emit()
    }

    // -------------------------------------------------------------- discovery

    private fun discoverSpeakers() {
        acquireMulticastLock()
        ensureWifiNetwork()
        executeIo("discovery", "discovery_failed") { probe() }
    }

    private fun probe() {
        val socket = try {
            DatagramSocket().apply {
                broadcast = true
                soTimeout = 300
                bindSocketToWifi(this)
            }
        } catch (error: Exception) {
            HamsLog.error("discovery", "probe socket failed: ${error.javaClass.simpleName}")
            return
        }
        socket.use { probeSocket ->
            val payload = Json.encode(mapOf("app" to "hams", "v" to 1, "type" to "WHO"))
            DiscoveryPlanner.targets(gateway = wifiGateway()).forEach { target ->
                try {
                    probeSocket.send(
                        DatagramPacket(payload, payload.size, target.address, target.port),
                    )
                } catch (error: Exception) {
                    HamsLog.warn("discovery", "send failed ${target.method}")
                }
            }
            val deadline = System.currentTimeMillis() + 1_500
            while (System.currentTimeMillis() < deadline) {
                try {
                    val buffer = ByteArray(4096)
                    val packet = DatagramPacket(buffer, buffer.size)
                    probeSocket.receive(packet)
                    val message = Json.decode(packet.data.copyOf(packet.length))
                    if (message["type"] == "ANNOUNCE" && message["deviceId"] != deviceId) {
                        val id = message["sessionId"]?.toString() ?: continue
                        val announcement = SpeakerAnnouncement(
                            id,
                            message["deviceId"]?.toString(),
                            message["name"]?.toString(),
                            message["title"]?.toString(),
                            message["pin"] as? Boolean,
                            (message["listeners"] as? Number)?.toLong(),
                            (message["max"] as? Number)?.toLong() ?: MAX_LISTENERS,
                            (message["tcp"] as? Number)?.toLong(),
                            (message["udp"] as? Number)?.toLong(),
                            message["state"]?.toString(),
                            packet.address.hostAddress,
                        )
                        val isNew = synchronized(lock) {
                            val added = id !in found
                            found[id] = announcement
                            foundAt[id] = System.currentTimeMillis()
                            added
                        }
                        if (isNew) {
                            HamsLog.event("discovery", "speaker found")
                            emit()
                        }
                    }
                } catch (timeout: SocketTimeoutException) {
                    break
                } catch (error: Exception) {
                    HamsLog.warn("discovery", "receive failed: ${error.javaClass.simpleName}")
                }
            }
        }
    }

    private fun visibleSpeakers(): List<SpeakerAnnouncement> = synchronized(lock) {
        val now = System.currentTimeMillis()
        found.entries.removeIf { now - (foundAt[it.key] ?: 0) > 7_000 }
        foundAt.entries.removeIf { it.key !in found }
        found.values.toList()
    }

    private fun ensureWifiNetwork(): Network? {
        val manager = appContext.getSystemService(ConnectivityManager::class.java)
        val active = manager.activeNetwork
        val activeCapabilities = active?.let { manager.getNetworkCapabilities(it) }
        if (activeCapabilities?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true) {
            return active
        }
        synchronized(lock) { boundNetwork }?.let { return it }
        synchronized(lock) {
            if (networkCallback == null) {
                val request = NetworkRequest.Builder()
                    .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                    .build()
                val callback = object : ConnectivityManager.NetworkCallback() {
                    override fun onAvailable(network: Network) {
                        synchronized(lock) { boundNetwork = network }
                        HamsLog.event("wifi", "network available")
                    }

                    override fun onLost(network: Network) {
                        synchronized(lock) {
                            if (boundNetwork == network) boundNetwork = null
                        }
                        HamsLog.warn("wifi", "network lost")
                        if (role == "listener") scheduleReconnect("network_lost")
                        else emitError("network_lost")
                    }
                }
                networkCallback = callback
                try {
                    manager.requestNetwork(request, callback)
                } catch (error: Exception) {
                    HamsLog.warn("wifi", "requestNetwork failed: ${error.javaClass.simpleName}")
                }
            }
        }
        return synchronized(lock) { boundNetwork }
    }

    private fun bindSocketToWifi(socket: Socket) {
        val network = ensureWifiNetwork() ?: return
        try {
            network.bindSocket(socket)
        } catch (error: Exception) {
            HamsLog.warn("wifi", "socket bind failed: ${error.javaClass.simpleName}")
        }
    }

    private fun bindSocketToWifi(socket: DatagramSocket) {
        val network = ensureWifiNetwork() ?: return
        try {
            network.bindSocket(socket)
        } catch (error: Exception) {
            HamsLog.warn("wifi", "datagram bind failed: ${error.javaClass.simpleName}")
        }
    }

    private fun wifiGateway(): String? {
        val manager = appContext.getSystemService(ConnectivityManager::class.java)
        val network = synchronized(lock) { boundNetwork } ?: manager.activeNetwork ?: return null
        return manager.getLinkProperties(network)
            ?.routes
            ?.firstOrNull { it.isDefaultRoute }
            ?.gateway
            ?.hostAddress
    }

    private fun acquireMulticastLock() {
        if (multicastLock != null) return
        try {
            val wifi = appContext.getSystemService(WifiManager::class.java)
            multicastLock = wifi.createMulticastLock("hams:discovery").apply {
                setReferenceCounted(false)
                acquire()
            }
            HamsLog.event("wifi", "multicast lock acquired")
        } catch (error: Exception) {
            multicastLock = null
            reportTransientError("wifi", "multicast_lock_failed", error)
        }
    }

    private fun releaseMulticastLock() {
        closeQuietly("wifi") { multicastLock?.let { if (it.isHeld) it.release() } }
        multicastLock = null
    }

    private fun releaseNetwork() {
        val manager = appContext.getSystemService(ConnectivityManager::class.java)
        networkCallback?.let { callback ->
            closeQuietly("wifi") { manager.unregisterNetworkCallback(callback) }
        }
        networkCallback = null
        synchronized(lock) { boundNetwork = null }
    }

    // ------------------------------------------------------------------ misc

    private fun setMuted(value: Boolean) {
        muted = value
        NativeAudio.setMuted(value)
        if (role == "speaker") {
            synchronized(lock) { state = if (value) "paused" else "live" }
            val sessions = synchronized(lock) { listeners.values.toList() }
            val message = mapOf(
                "type" to JoinProtocol.STATE,
                "state" to if (value) "paused" else "live",
            )
            if (sessions.isNotEmpty()) {
                executeIo("speaker", "control_failed") {
                    sessions.forEach { sendToSession(it, message) }
                }
            }
            emit()
        }
    }

    private fun setBoost(value: Double) {
        boost = value.coerceIn(1.0, 4.0)
        NativeAudio.setBoost(boost.toFloat())
    }

    private fun buildSnapshot(): EngineSnapshot = synchronized(lock) {
        EngineSnapshot(
            state = state,
            sessionId = sessionId,
            title = if (role == "speaker") title else lastSpeakerTitle,
            speakerName = if (role == "speaker") name else lastSpeakerName,
            listenerCount = listeners.size.toLong(),
            maxListeners = MAX_LISTENERS,
            networkReady = LocalNetwork.hasUsableLocalNetwork(),
            headphonesConnected = headphonesConnected,
            level = audioLevel,
            reason = reason,
            pendingRequests = pending.values.map {
                RequestInfo(
                    deviceId = it.peer.deviceId,
                    name = it.peer.name,
                    receivedAtMs = it.receivedAt,
                )
            },
            listeners = listeners.values.map {
                ListenerInfo(
                    deviceId = it.peer.deviceId,
                    name = it.peer.name,
                    state = it.state,
                    headphones = it.headphones,
                )
            },
        )
    }

    private fun emit() {
        val payload = synchronized(lock) {
            mapOf(
                "state" to state,
                "reason" to reason,
                "sessionId" to sessionId,
                "headphones" to headphonesConnected,
                "level" to audioLevel,
                "eventType" to if (reason != null) "error" else "state",
                "errorCode" to reason,
                "pendingRequests" to pending.values.map {
                    mapOf("deviceId" to it.peer.deviceId, "name" to it.peer.name)
                },
                "listeners" to listeners.values.map {
                    mapOf(
                        "deviceId" to it.peer.deviceId,
                        "name" to it.peer.name,
                        "state" to it.state,
                        "headphones" to it.headphones,
                    )
                },
            )
        }
        mainHandler.post {
            try {
                eventSink?.success(payload)
            } catch (error: Exception) {
                HamsLog.warn("event", "emit failed: ${error.javaClass.simpleName}")
            }
        }
    }
}
