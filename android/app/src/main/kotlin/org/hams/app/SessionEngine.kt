// SPDX-License-Identifier: GPL-3.0-or-later
package org.hams.app

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiManager
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.plugin.common.EventChannel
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
    val trustedDeviceIds: List<String>,
    val questionsEnabled: Boolean,
)

private data class PendingRequest(val peer: SpeakerPeer, val receivedAt: Long)

private data class ListenerSession(
    val peer: SpeakerPeer,
    val listenerId: Int,
    val name: String,
    val channel: ControlChannel,
    /** Null until the listener has reported its headphone status. */
    @Volatile var headphones: Boolean? = null,
    @Volatile var lastSeen: Long = System.currentTimeMillis(),
) {
    val chatCipher = ChatCipher(peer.sharedSecret, speaker = true)
    /** Set once the listener has asked for the chat; older versions never do. */
    @Volatile var chatLink: ChatLink? = null

    val state: String
        get() = when (headphones) {
            null -> "connected"
            true -> "listening"
            false -> "waiting_headphones"
        }
}

private data class ReconnectRequest(
    val address: String,
    val port: Int,
    val pin: String?,
    val deviceId: String,
    val name: String,
    val speakerDeviceId: String?,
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
    private val playbackLock = Any()
    private val io = Executors.newCachedThreadPool()
    /** One thread, so state updates reach peers in the order they happened. */
    private val controlOut = Executors.newSingleThreadExecutor()
    private val scheduler = Executors.newScheduledThreadPool(2)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val encodedScratch = ByteArray(1024)
    private val sequence = AtomicLong(0)
    private val decryptFailureCount = AtomicLong(0)
    private val speakerFrameLogged = AtomicBoolean(false)
    private val captureSignalLogged = AtomicBoolean(false)
    private val playbackSignalLogged = AtomicBoolean(false)
    private val listenerFrameQueuedLogged = AtomicBoolean(false)
    private val listenerGeneration = AtomicInteger(0)
    private val speakerGeneration = AtomicInteger(0)
    /** Identifies one established listener link; events from older links are ignored. */
    private val listenerLink = AtomicInteger(0)
    private val liveListenerStates = setOf("connected", "paused", "waiting_headphones", "interrupted")
    @Volatile private var uncaughtHandlerInstalled = false

    @Volatile private var role = "idle"
    @Volatile private var state = "idle"
    @Volatile private var reason: String? = null
    @Volatile private var headphonesConnected = false
    private val mute = MuteState()
    @Volatile private var speakerPaused = false
    private var startedAtMs = 0L
    private var sessionId: String? = null
    private var deviceId: String? = null
    private var name: String? = null
    private var title: String? = null
    private var pin: String? = null
    private var autoAccept = false
    private var boost = 2.0
    private var noiseReductionEnabled = false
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
    private var listenerChannel: ControlChannel? = null
    private var playout: ListenerPlayout? = null
    @Volatile private var roundTripMs: Long? = null
    private var listenerAudio: ListenerAudioTransport? = null
    private var listenerHeartbeat: ScheduledFuture<*>? = null
    private var listenerSessionKey: ByteArray? = null
    private var listenerSalt: ByteArray? = null
    private var listenerWrapKey: ByteArray? = null
    private var lastSpeakerName: String? = null
    private var lastSpeakerTitle: String? = null
    /** The headphone device the output stream is open on, if any. */
    @Volatile private var playbackDeviceId: Int? = null
    private var reconnectRequest: ReconnectRequest? = null
    private var reconnectFuture: ScheduledFuture<*>? = null
    private val reconnectPolicy = ReconnectPolicy()

    /** The speaker's questions; null unless speaking. */
    @Volatile private var board: QuestionBoard? = null
    /** The listener's side of the same. */
    private val inbox = QuestionInbox()
    private var listenerCipher: ChatCipher? = null
    private val chatRevision = AtomicLong(0)
    private val chatSyncQueued = AtomicBoolean(false)
    @Volatile private var chatOpen = false
    @Volatile private var appVisible = false
    @Volatile private var openQuestionsRequested = false
    private val notifier by lazy {
        QuestionNotifier(appContext) { board?.unreadQuestions().orEmpty() }
    }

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
                    if (NativeAudio.playbackLost()) {
                        executeIo("audio", "audio_failed") { syncPlayback() }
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
        notifier.clearStale()
        audioRoute = AudioRoute(appContext).also { route ->
            route.start { allowed -> onHeadphoneChanged(allowed) }
        }
        SessionRuntimeHolder.stop = { stopSession() }
        SessionRuntimeHolder.mute = { setMuted(it) }
        SessionRuntimeHolder.isMuted = { mute.muted }
        SessionRuntimeHolder.onInterrupted = { onInterrupted(it) }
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
        if (activityRef?.get() !== activity) return
        activityRef = null
        chatOpen = false
        updateWatching()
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
            trustedDeviceIds: List<String>,
            questionsEnabled: Boolean,
        ) = safeApi("startSpeaker", Unit) {
            startSpeakerRequested(
                SpeakerStart(
                    deviceId, name, title, pin, autoAccept, trustedDeviceIds, questionsEnabled,
                ),
            )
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

        override fun setTrusted(deviceId: String, trusted: Boolean) = safeApi("setTrusted", Unit) {
            val current = synchronized(lock) { admission }
            if (trusted) current?.trust(deviceId) else current?.untrust(deviceId)
            Unit
        }

        override fun resumeAudio() = safeApi("resumeAudio", Unit) { SessionEngine.resumeAudio() }
        override fun setMuted(muted: Boolean) =
            safeApi("setMuted", Unit) { SessionEngine.setMuted(muted) }
        override fun setBoost(boost: Double) =
            safeApi("setBoost", Unit) { SessionEngine.setBoost(boost) }
        override fun chat(): ChatState = safeApi("chat", ChatState()) { chatState() }
        override fun setChatOpen(open: Boolean) = safeApi("setChatOpen", Unit) {
            chatOpen = open
            updateWatching()
        }

        override fun setQuestionAlerts(sound: Boolean, vibration: Boolean) =
            safeApi("setQuestionAlerts", Unit) {
                notifier.sound = sound
                notifier.vibration = vibration
            }

        override fun setQuestionsEnabled(enabled: Boolean) =
            changeBoard("setQuestionsEnabled") { it.setEnabled(enabled) }
        override fun setQuestionsStopped(deviceId: String, stopped: Boolean) =
            changeBoard("setQuestionsStopped") { it.setStopped(deviceId, stopped) }
        override fun markAnswered(id: String) = changeBoard("markAnswered") { it.markAnswered(id) }
        override fun shareItem(id: String, answerId: String?, shared: Boolean) =
            changeBoard("shareItem") { it.share(id, answerId, shared) }
        override fun closePoll(id: String) = changeBoard("closePoll") { it.closePoll(id) }

        override fun replyToQuestion(id: String, text: String) =
            tryBoard("replyToQuestion") { it.reply(id, text) }
        override fun messageEveryone(text: String) =
            tryBoard("messageEveryone") { it.messageEveryone(text) }
        override fun askEveryone(text: String, choices: List<String>) =
            tryBoard("askEveryone") { it.askEveryone(text, choices) }

        override fun askQuestion(text: String) = tryInbox("askQuestion") { it.ask(text) }
        override fun withdrawQuestion(id: String) =
            tryInbox("withdrawQuestion") { it.withdraw(id) }
        override fun answerPoll(id: String, text: String?, choice: Long?) =
            tryInbox("answerPoll") { it.answer(id, text, choice?.toInt()) }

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

    // -------------------------------------------------------------- questions

    private fun chatState(): ChatState {
        val current = board ?: return inbox.state(chatRevision.get())
        return ChatState(
            revision = chatRevision.get(), online = true, enabled = current.enabled,
            canAsk = false, items = current.items(),
        )
    }

    private fun changeBoard(op: String, change: (QuestionBoard) -> Unit) = safeApi(op, Unit) {
        board?.let { change(it); onBoardChanged() }
        Unit
    }

    /** Runs [change], which returns a problem or null. */
    private fun tryBoard(op: String, change: (QuestionBoard) -> String?): String? =
        safeApi(op, "unavailable") {
            val current = board
            if (current == null) "unavailable"
            else change(current).also { if (it == null) onBoardChanged() }
        }

    private fun tryInbox(op: String, request: (QuestionInbox) -> ChatRequest): String? =
        safeApi(op, "unavailable") {
            val result = request(inbox)
            result.message?.let(::sendToSpeaker)
            if (result.problem == null) onChatChanged()
            result.problem
        }

    private fun onChatChanged() {
        chatRevision.incrementAndGet()
        emit()
    }

    private fun onBoardChanged(newQuestion: Boolean = false) {
        // Many answers can arrive at once; one queued update covers them all.
        if (chatSyncQueued.compareAndSet(false, true)) {
            controlOut.execute {
                chatSyncQueued.set(false)
                val current = board ?: return@execute
                synchronized(lock) { listeners.values.toList() }.forEach { session ->
                    session.chatLink?.next(current)?.let { sendChat(session, it) }
                }
            }
        }
        notifier.refresh(newQuestion)
        onChatChanged()
    }

    /** Call only on [controlOut]: the cipher counts messages in sending order. */
    private fun sendChat(session: ListenerSession, message: Map<String, Any?>) {
        sendToSession(
            session,
            mapOf("type" to JoinProtocol.CHAT, "data" to session.chatCipher.seal(message)),
        )
    }

    private fun onListenerChat(session: ListenerSession, data: String) {
        val message = session.chatCipher.open(data)
        val current = board ?: return
        if (message["op"] == ChatOp.HELLO) {
            if (session.chatLink != null) return
            session.chatLink = ChatLink(
                current.join(session.peer.deviceId, session.name, message["token"] as? String),
            )
            onBoardChanged()
            return
        }
        val token = session.chatLink?.token ?: return
        val clientId = message["clientId"] as? String ?: ""
        val text = message["text"] as? String
        when (message["op"]) {
            ChatOp.ASK -> {
                val outcome = current.ask(token, clientId, text.orEmpty())
                if (outcome.problem != null) {
                    val refusal = mapOf(
                        "op" to ChatOp.REJECT, "clientId" to clientId, "reason" to outcome.problem,
                    )
                    controlOut.execute { sendChat(session, refusal) }
                } else if (outcome.added) {
                    HamsLog.event("questions", "question received")
                    onBoardChanged(newQuestion = true)
                }
            }
            ChatOp.WITHDRAW -> if (current.withdraw(token, clientId)) onBoardChanged()
            ChatOp.ANSWER -> {
                val choice = (message["choice"] as? Number)?.toInt()
                if (current.answer(token, message["id"] as? String ?: "", text, choice)) {
                    onBoardChanged()
                }
            }
        }
    }

    private fun sendToSpeaker(message: Map<String, Any?>) {
        controlOut.execute {
            val (channel, cipher) = synchronized(lock) { listenerChannel to listenerCipher }
            if (channel == null || cipher == null) return@execute
            try {
                channel.send(mapOf("type" to JoinProtocol.CHAT, "data" to cipher.seal(message)))
            } catch (error: Exception) {
                HamsLog.warn("questions", "send failed: ${error.javaClass.simpleName}")
            }
        }
    }

    private fun onSpeakerChat(message: Map<String, Any?>) {
        val (notices, again) = inbox.apply(message)
        again.forEach(::sendToSpeaker)
        if (!appVisible) notifier.notifyListener(notices)
        onChatChanged()
    }

    fun setAppVisible(visible: Boolean) {
        appVisible = visible
        updateWatching()
        if (visible) notifier.clearListener()
    }

    private fun updateWatching() {
        val watching = chatOpen && appVisible
        inbox.watching = watching
        board?.let {
            it.watching = watching
            notifier.refresh(alert = false)
        }
        onChatChanged()
    }

    fun requestOpenQuestions() { openQuestionsRequested = true }

    /** The role whose questions a tapped notification asked for, once. */
    fun takeOpenQuestions(): String? {
        if (!openQuestionsRequested) return null
        openQuestionsRequested = false
        return when {
            board != null -> "speaker"
            role == "listener" && (state in liveListenerStates || state == "reconnecting") -> "listener"
            else -> null
        }
    }

    fun replyFromNotification(context: Context, id: String, text: String) {
        attach(context)
        val problem = api().replyToQuestion(id, text)
        if (problem != null) notifier.replyFailed(id, problem)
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
            "bufferDepthMs" to playout?.depthMs(),
            "estimatedLatencyMs" to estimatedLatencyMs(),
            "packetLossPercent" to playout?.lossPercent(),
            "jitterMs" to playout?.jitterMs(),
            "decryptFailures" to decryptFailureCount.get(),
            "codec" to "Opus 48 kHz mono, 32 kbps constrained VBR",
            "logLines" to HamsLog.snapshot().size,
        )
    }

    /** Network, buffer and codec delay. Headphones may add their own. */
    private fun estimatedLatencyMs(): Long? {
        val depth = playout?.depthMs() ?: return null
        val roundTrip = roundTripMs ?: return null
        return roundTrip / 2 + depth + 20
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
                val admission = AdmissionController().apply {
                    autoAccept = start.autoAccept
                    start.trustedDeviceIds.forEach(::trust)
                }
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
                board = QuestionBoard(start.questionsEnabled)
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
                    startedAtMs = SystemClock.elapsedRealtime()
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
                val replaced = synchronized(lock) {
                    pending.put(outcome.peer.deviceId, pendingRequest)
                }
                closeQuietly("speaker") { replaced?.peer?.socket?.close() }
                schedulePendingTimeout(outcome.peer.deviceId)
                HamsLog.event("speaker", "JOIN_REQUEST pending")
                emit()
            }
            is JoinOutcome.Accepted -> {
                registerListener(outcome.peer, outcome.listenerId, handshake)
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
                    registerListener(request.peer, listenerId, handshake)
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

    private fun registerListener(peer: SpeakerPeer, listenerId: Int, handshake: SpeakerHandshake) {
        val session = ListenerSession(peer, listenerId, peer.name, ControlChannel(peer.socket))
        val replaced = synchronized(lock) {
            if (speakerHandshake !== handshake) {
                closeQuietly("speaker") { peer.socket.close() }
                return
            }
            listeners.put(peer.deviceId, session)
        }
        // The same listener came back before its old connection was noticed as dead.
        closeQuietly("speaker") { replaced?.channel?.close() }
        HamsLog.event("speaker", "listener admitted")
        executeIo("speaker", "control_failed") { controlReader(session) }
        sendSpeakerState { listOf(session) }
        emit()
    }

    /** Reads the mute state when sending, so late joiners get the current one. */
    private fun sendSpeakerState(targets: () -> List<ListenerSession>) {
        controlOut.execute {
            val message = mapOf(
                "type" to JoinProtocol.STATE,
                "state" to if (mute.muted) "paused" else "live",
            )
            targets().forEach { sendToSession(it, message) }
        }
    }

    private fun controlReader(session: ListenerSession) {
        val codec = LengthPrefixedJsonCodec()
        var left = false
        try {
            while (!left) {
                val message = codec.read(session.peer.input)
                if (message.isEmpty()) break
                session.lastSeen = System.currentTimeMillis()
                when (message["type"]) {
                    JoinProtocol.PING -> sendToSession(
                        session,
                        mapOf("type" to JoinProtocol.PONG, "t" to message["t"]),
                    )
                    JoinProtocol.LISTENER_STATUS -> {
                        session.headphones = message["headphones"] as? Boolean
                        emit()
                    }
                    JoinProtocol.CHAT ->
                        (message["data"] as? String)?.let { onListenerChat(session, it) }
                    JoinProtocol.LEAVE -> left = true
                }
            }
        } catch (error: Exception) {
            if (synchronized(lock) { listeners[session.peer.deviceId] } === session) {
                HamsLog.warn("speaker", "control connection closed: ${error.javaClass.simpleName}")
            }
        } finally {
            dropSession(session, left)
        }
    }

    private fun sendToSession(session: ListenerSession, message: Map<String, Any?>): Boolean =
        try {
            session.channel.send(message)
            true
        } catch (error: Exception) {
            HamsLog.warn("speaker", "control write failed: ${error.javaClass.simpleName}")
            false
        }

    /**
     * The connection is gone. Acts only while [session] is still the current one
     * for its device, so a stale socket can never disconnect its replacement.
     */
    private fun dropSession(session: ListenerSession, left: Boolean) {
        val deviceId = session.peer.deviceId
        val removed = synchronized(lock) {
            (listeners[deviceId] === session).also { current ->
                if (current) {
                    listeners.remove(deviceId)
                    if (left) admission?.release(deviceId) else admission?.hold(deviceId)
                }
            }
        }
        closeQuietly("speaker") { session.channel.close() }
        if (!removed) return
        HamsLog.event("speaker", if (left) "listener left" else "listener dropped")
        emit()
    }

    private fun startHeartbeat(generation: Int) {
        heartbeatFuture?.cancel(false)
        heartbeatFuture = scheduler.scheduleAtFixedRate({ runScheduled("speaker", "heartbeat_failed") {
            if (speakerGeneration.get() != generation) return@runScheduled
            val sessions = synchronized(lock) { listeners.values.toList() }
            val now = System.currentTimeMillis()
            sessions.forEach { session ->
                if (now - session.lastSeen > 7_000) {
                    dropSession(session, left = false)
                } else {
                    sendToSession(session, mapOf("type" to JoinProtocol.PING))
                }
            }
        } }, 0, 2, TimeUnit.SECONDS)
    }

    private fun removeListener(deviceId: String, block: Boolean) {
        executeIo("speaker", "control_failed") {
            val session = synchronized(lock) {
                if (block) admission?.block(deviceId) else admission?.remove(deviceId)
                listeners.remove(deviceId)
            }
            if (session != null) {
                val reason = if (block) "blocked" else "removed"
                sendToSession(session, mapOf("type" to JoinProtocol.KICK, "reason" to reason))
                closeQuietly("speaker") { session.channel.finishSending() }
                scheduler.schedule(
                    { closeQuietly("speaker") { session.channel.close() } }, 300, TimeUnit.MILLISECONDS,
                )
                HamsLog.event("speaker", "listener removed: $reason")
            }
            if (block) {
                board?.dropWaiting(deviceId)
                onBoardChanged()
            }
            rekey()
            emit()
        }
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
                "state" to if (mute.muted) "paused" else "live",
            ),
        )
    }

    private fun stopSession() {
        if (role == "listener") cancelConnection() else stopInternal(notify = true)
    }

    /** Tells everyone the session is over, then closes their connections. */
    private fun sayGoodbye(
        sessions: List<ListenerSession>,
        waiting: List<PendingRequest>,
        handshake: SpeakerHandshake?,
    ) {
        if (sessions.isEmpty() && waiting.isEmpty()) return
        executeIo("speaker", "control_failed") {
            val ended = mapOf("type" to JoinProtocol.STATE, "state" to "ended")
            sessions.forEach { session ->
                sendToSession(session, ended)
                closeQuietly("speaker") { session.channel.finishSending() }
            }
            waiting.forEach { handshake?.deny(it.peer, "ended") }
            Thread.sleep(300)
            sessions.forEach { closeQuietly("speaker") { it.channel.close() } }
            waiting.forEach { closeQuietly("speaker") { it.peer.socket.close() } }
        }
    }

    private fun stopInternal(notify: Boolean) {
        teardownListener()
        listenerGeneration.incrementAndGet()
        reconnectFuture?.cancel(false)
        reconnectFuture = null
        meterFuture?.cancel(false)
        meterFuture = null
        audioLevel = 0.0
        pendingTimeouts.values.forEach { it.cancel(false) }
        pendingTimeouts.clear()
        speakerPump?.cancel(false)
        heartbeatFuture?.cancel(false)
        announceFuture?.cancel(false)
        speakerPump = null
        heartbeatFuture = null
        announceFuture = null
        closeQuietly("session") { serverSocket?.close() }
        closeQuietly("session") { discoverySocket?.close() }
        closeQuietly("session") { speakerAudio?.close() }
        synchronized(lock) {
            sayGoodbye(listeners.values.toList(), pending.values.toList(), speakerHandshake)
            pending.clear()
            listeners.clear()
            serverSocket = null
            discoverySocket = null
            speakerAudio = null
            reconnectRequest = null
            speakerKeys = null
            sessionKeys = null
            speakerHandshake = null
            admission = null
            sessionId = null
            tcpPort = 0
            udpPort = 0
            startedAtMs = 0
            lastSpeakerName = null
            lastSpeakerTitle = null
            role = "idle"
            state = "idle"
            reason = null
            mute.reset()
        }
        if (board != null) {
            board = null
            notifier.refresh(alert = false)
        }
        NativeAudio.stopAudio()
        releaseNetwork()
        releaseMulticastLock()
        closeQuietly("session") {
            SessionForegroundService.stop(appContext, SpeakerService::class.java)
            SessionForegroundService.stop(appContext, ListenerService::class.java)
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
        if (role == "speaker") stopInternal(notify = false)
        cancelListenerInternal(notify = false)
        val generation = listenerGeneration.get()
        reconnectPolicy.reset()
        val request = synchronized(lock) {
            val speakerDeviceId = found.values
                .firstOrNull { it.address == address && it.tcpPort?.toInt() == port }?.deviceId
            role = "listener"
            state = "connecting"
            reason = null
            ReconnectRequest(address, port, pin, deviceId, name, speakerDeviceId)
                .also { reconnectRequest = it }
        }
        HamsLog.event("listener", "connect requested")
        emit()
        // Started once per session: Android forbids starting it from the background,
        // so it must keep running while the listener reconnects.
        if (!SessionForegroundService.start(appContext, ListenerService::class.java)) {
            finishListener("error", "service_failed")
            return
        }
        ensureWifiNetwork()
        executeIo("listener", "connect_failed") { join(request, generation, reconnecting = false) }
    }

    /** Blocking; runs on an io thread. */
    private fun join(request: ReconnectRequest, generation: Int, reconnecting: Boolean) {
        var askedSpeaker = false
        val result = ListenerHandshake(
            deviceId = request.deviceId,
            name = request.name,
            pin = request.pin,
            onSocket = { socket -> synchronized(lock) { connectingSocket = socket } },
            bindSocket = { socket -> bindSocketToWifi(socket) },
            onPending = {
                askedSpeaker = true
                if (generation == listenerGeneration.get()) {
                    synchronized(lock) { state = "pending" }
                    HamsLog.event("listener", "waiting for approval")
                    emit()
                }
            },
        ).connect(request.address, request.port)
        if (generation != listenerGeneration.get()) {
            if (result is ListenerJoinResult.Accepted) closeQuietly("listener") { result.socket.close() }
            return
        }
        when (result) {
            is ListenerJoinResult.Accepted -> onListenerAccepted(result, request, generation)
            is ListenerJoinResult.Denied -> {
                HamsLog.event("listener", "denied ${result.reason}")
                if (result.reason == "ended") finishListener("ended", "ended")
                else finishListener("denied", result.reason)
            }
            ListenerJoinResult.Timeout -> {
                HamsLog.warn("listener", "join timed out")
                if (reconnecting && !askedSpeaker) scheduleReconnect("network_lost", generation)
                else finishListener("denied", "timeout")
            }
            is ListenerJoinResult.Failed -> {
                HamsLog.warn("listener", "connect failed")
                if (reconnecting) scheduleReconnect("network_lost", generation)
                else finishListener("error", "unreachable")
            }
        }
    }

    private fun onListenerAccepted(
        result: ListenerJoinResult.Accepted,
        request: ReconnectRequest,
        generation: Int,
    ) {
        listenerFrameQueuedLogged.set(false)
        playbackSignalLogged.set(false)
        val channel = ControlChannel(result.socket)
        val newPlayout = ListenerPlayout(NativePlaybackSink)
        val link = synchronized(lock) {
            if (generation != listenerGeneration.get()) {
                closeQuietly("listener") { result.socket.close() }
                return
            }
            connectingSocket = null
            controlSocket = result.socket
            listenerChannel = channel
            playout = newPlayout
            listenerSessionKey = result.sessionKey
            listenerSalt = result.salt
            listenerWrapKey = HamsCrypto.hkdfSha256(result.sharedSecret, length = 16)
            listenerCipher = ChatCipher(result.sharedSecret, speaker = false)
            lastSpeakerName = result.speakerName
            lastSpeakerTitle = result.title
            speakerPaused = false
            state = listenerState(headphonesConnected, mute.interrupted, speakerPaused)
            reason = null
            listenerLink.incrementAndGet()
        }
        reconnectPolicy.reset()
        HamsLog.event("listener", "session key received")
        startMetering()
        newPlayout.start()
        startListenerAudio(result, request.address, newPlayout, link)
        startListenerControl(result, channel, link)
        startListenerHeartbeat(channel, link)
        sendToSpeaker(inbox.hello())
        sendListenerStatus()
        syncPlayback()
        emit()
    }

    private object NativePlaybackSink : PlaybackSink {
        override fun bufferedMs() = NativeAudio.playbackBufferedMs()
        override fun frame(payload: ByteArray) { NativeAudio.pushFrame(payload) }
        override fun recover(nextPayload: ByteArray) { NativeAudio.pushRecovery(nextPayload) }
        override fun conceal() { NativeAudio.pushConcealment() }
    }

    private fun sendListenerStatus() {
        controlOut.execute {
            val channel = synchronized(lock) { listenerChannel } ?: return@execute
            try {
                channel.send(
                    mapOf(
                        "type" to JoinProtocol.LISTENER_STATUS,
                        "headphones" to headphonesConnected,
                    ),
                )
            } catch (error: Exception) {
                HamsLog.warn("listener", "status failed: ${error.javaClass.simpleName}")
            }
        }
    }

    private fun startListenerAudio(
        result: ListenerJoinResult.Accepted,
        address: String,
        target: ListenerPlayout,
        link: Int,
    ) {
        val transport = try {
            ListenerAudioTransport(
                speakerAddress = address,
                speakerUdpPort = result.udpPort,
                listenerId = result.listenerId,
                key = result.sessionKey,
                salt = result.salt,
                onPacket = { packet ->
                    if (playbackDeviceId == null) {
                        target.reset()
                    } else {
                        target.offer(packet)
                        if (listenerFrameQueuedLogged.compareAndSet(false, true)) {
                            HamsLog.event("audio", "first listener frame queued for playback")
                        }
                    }
                },
                onFailure = { code ->
                    if (code == "network_lost") {
                        executeIo("listener", "reconnect_failed") { onLinkDropped(link, code) }
                    } else {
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
            val current = synchronized(lock) {
                (link == listenerLink.get()).also { if (it) listenerAudio = transport }
            }
            if (!current) {
                closeQuietly("audio") { transport.close() }
                return
            }
            transport.start { socket -> bindSocketToWifi(socket) }
        } catch (error: Exception) {
            closeQuietly("audio") { transport.close() }
            HamsLog.error("audio", "listener transport start failed: ${error.javaClass.simpleName}")
            finishListener("error", "audio_failed")
            return
        }
        HamsLog.event("audio", "listener audio transport ready")
    }

    private fun startListenerControl(
        result: ListenerJoinResult.Accepted,
        channel: ControlChannel,
        link: Int,
    ) {
        executeIo("listener", "control_failed") {
            val codec = LengthPrefixedJsonCodec()
            val cipher = synchronized(lock) { listenerCipher }
            var finished: Pair<String, String>? = null
            try {
                while (finished == null) {
                    val message = codec.read(result.input)
                    if (message.isEmpty()) break
                    when (message["type"]) {
                        JoinProtocol.PING -> channel.send(mapOf("type" to JoinProtocol.PONG))
                        JoinProtocol.PONG -> (message["t"] as? Number)?.let {
                            roundTripMs = SystemClock.elapsedRealtime() - it.toLong()
                        }
                        JoinProtocol.STATE -> when (message["state"]?.toString()) {
                            "ended" -> finished = "ended" to "ended"
                            else -> {
                                speakerPaused = message["state"] == "paused"
                                refreshListenerState()
                                emit()
                            }
                        }
                        JoinProtocol.KICK -> {
                            HamsLog.event("listener", "KICK received")
                            finished = "denied" to (message["reason"]?.toString() ?: "removed")
                        }
                        JoinProtocol.REKEY -> applyRekey(message)
                        JoinProtocol.CHAT -> {
                            val data = message["data"] as? String
                            if (data != null && cipher != null) {
                                val chat = cipher.open(data)
                                if (link == listenerLink.get()) onSpeakerChat(chat)
                            }
                        }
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
                if (link == listenerLink.get()) {
                    HamsLog.warn("listener", "control closed: ${error.javaClass.simpleName}")
                }
            }
            val outcome = finished
            if (outcome == null) onLinkDropped(link, "network_lost")
            else if (link == listenerLink.get()) finishListener(outcome.first, outcome.second)
        }
    }

    private fun refreshListenerState() = synchronized(lock) {
        if (role == "listener" && state in liveListenerStates) {
            state = listenerState(headphonesConnected, mute.interrupted, speakerPaused)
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
            val salt = synchronized(lock) { listenerSalt } ?: ByteArray(4)
            synchronized(lock) { listenerSessionKey = key }
            listenerAudio?.updateKey(key, salt)
            HamsLog.event("audio", "rekey applied")
        } catch (error: Exception) {
            HamsLog.warn("audio", "rekey rejected: ${error.javaClass.simpleName}")
            reportTransientError("audio", "decrypt_failed")
        }
    }

    private fun startListenerHeartbeat(channel: ControlChannel, link: Int) {
        listenerHeartbeat?.cancel(false)
        listenerHeartbeat = scheduler.scheduleAtFixedRate({ runScheduled("listener", "heartbeat_failed") {
            if (link != listenerLink.get()) return@runScheduled
            try {
                channel.send(
                    mapOf("type" to JoinProtocol.PING, "t" to SystemClock.elapsedRealtime()),
                )
            } catch (error: Exception) {
                HamsLog.warn("listener", "heartbeat failed: ${error.javaClass.simpleName}")
                executeIo("listener", "reconnect_failed") { onLinkDropped(link, "network_lost") }
            }
            // Retries a headphone stream that could not be opened earlier.
            syncPlayback()
        } }, 0, 2, TimeUnit.SECONDS)
    }

    private fun cancelConnection() {
        val channel = synchronized(lock) {
            listenerChannel.also { listenerChannel = null; controlSocket = null }
        }
        if (channel != null) {
            executeIo("listener", "control_failed") {
                closeQuietly("listener") {
                    channel.send(mapOf("type" to JoinProtocol.LEAVE))
                    channel.finishSending()
                }
                closeQuietly("listener") { channel.close() }
            }
        }
        cancelListenerInternal(notify = true)
    }

    /** Closes the link to the speaker but keeps the session and its service. */
    private fun teardownListener() {
        listenerLink.incrementAndGet()
        listenerHeartbeat?.cancel(false)
        listenerHeartbeat = null
        val audio: ListenerAudioTransport?
        synchronized(lock) {
            closeQuietly("listener") { connectingSocket?.close() }
            closeQuietly("listener") { controlSocket?.close() }
            audio = listenerAudio
            playout?.close()
            connectingSocket = null
            controlSocket = null
            listenerChannel = null
            listenerAudio = null
            playout = null
            roundTripMs = null
            listenerSessionKey = null
            listenerSalt = null
            listenerWrapKey = null
            listenerCipher = null
        }
        inbox.offline()
        closeQuietly("listener") { audio?.close() }
        syncPlayback()
    }

    private fun cancelListenerInternal(notify: Boolean) {
        listenerGeneration.incrementAndGet()
        teardownListener()
        meterFuture?.cancel(false)
        meterFuture = null
        audioLevel = 0.0
        reconnectFuture?.cancel(false)
        reconnectFuture = null
        synchronized(lock) {
            lastSpeakerName = null
            lastSpeakerTitle = null
            reconnectRequest = null
            mute.reset()
            role = "idle"
            state = "idle"
            reason = null
        }
        inbox.clear()
        notifier.clearListener()
        chatRevision.incrementAndGet()
        releaseNetwork()
        releaseMulticastLock()
        closeQuietly("listener") {
            SessionForegroundService.stop(appContext, ListenerService::class.java)
        }
        HamsLog.event("listener", "connection cancelled")
        if (notify) emit()
    }

    private fun finishListener(finalState: String, finalReason: String) {
        cancelListenerInternal(notify = false)
        synchronized(lock) {
            role = "listener"
            state = finalState
            reason = finalReason
        }
        emit()
    }

    /** An established link broke. Later reports about the same link are ignored. */
    private fun onLinkDropped(link: Int, cause: String) {
        val generation = synchronized(lock) {
            if (link != listenerLink.get() || reconnectRequest == null) return
            if (state !in liveListenerStates) return
            state = "reconnecting"
            reason = cause
            listenerGeneration.get()
        }
        teardownListener()
        scheduleReconnect(cause, generation)
    }

    private fun scheduleReconnect(cause: String, generation: Int) {
        val delay = reconnectPolicy.nextDelayMs()
        if (delay == null) {
            finishListener("error", "reconnect_timeout")
            return
        }
        synchronized(lock) {
            if (generation != listenerGeneration.get()) return
            state = "reconnecting"
            reason = cause
            reconnectFuture = scheduler.schedule({
                executeIo("listener", "reconnect_failed") { reconnect(generation) }
            }, delay, TimeUnit.MILLISECONDS)
        }
        HamsLog.warn("listener", "reconnecting after $cause")
        emit()
    }

    private fun reconnect(generation: Int) {
        if (generation != listenerGeneration.get()) return
        HamsLog.event("listener", "reconnect attempt")
        try {
            ensureWifiNetwork()
            // The first retry uses the known address. After that the speaker's
            // address may have changed, so look for the same speaker again.
            if (reconnectPolicy.attempts() > 1) probe()
        } catch (error: Exception) {
            HamsLog.warn("listener", "rediscovery failed: ${error.javaClass.simpleName}")
        }
        val request = synchronized(lock) {
            if (generation != listenerGeneration.get()) return
            val known = reconnectRequest ?: return
            val speaker = known.speakerDeviceId?.let { id ->
                visibleSpeakers().lastOrNull { it.deviceId == id }
            }
            val address = speaker?.address ?: known.address
            val port = speaker?.tcpPort?.toInt() ?: known.port
            known.copy(address = address, port = port).also { reconnectRequest = it }
        }
        join(request, generation, reconnecting = true)
    }

    /**
     * Makes the output stream match the current situation: open on the preferred
     * allowed headphone device, or closed. Safe to call at any time.
     */
    private fun syncPlayback() {
        synchronized(playbackLock) {
            val hasSession = synchronized(lock) { listenerSessionKey != null }
            val route = if (hasSession && !mute.interrupted) audioRoute?.current() else null
            val current = playbackDeviceId
            if (current != null && current == route?.id && !NativeAudio.playbackLost()) return
            if (current != null) {
                playbackDeviceId = null
                NativeAudio.stopPlayback()
                HamsLog.event("audio", "headphone playback stopped")
            }
            if (route == null) return
            playbackSignalLogged.set(false)
            if (NativeAudio.startPlayback(route.id)) {
                playbackDeviceId = route.id
                HamsLog.event("audio", "headphone playback started")
            } else {
                HamsLog.warn("audio", "headphone playback failed to start")
            }
        }
    }

    private fun onHeadphoneChanged(allowed: AllowedHeadphone?) {
        val connected = allowed != null
        val changed = connected != headphonesConnected
        headphonesConnected = connected
        if (role == "listener") {
            syncPlayback()
            refreshListenerState()
            if (changed) sendListenerStatus()
        }
        if (changed || role == "listener") emit()
    }

    /** A call or another app took, or gave back, the audio output. */
    private fun onInterrupted(interrupted: Boolean) {
        if (role == "idle") return
        mute.setInterrupted(interrupted)
        HamsLog.event("audio", if (interrupted) "audio focus lost" else "audio focus regained")
        if (role == "speaker") {
            applyMute()
        } else {
            syncPlayback()
            refreshListenerState()
            emit()
        }
    }

    private fun resumeAudio() {
        if (role != "listener") return
        mute.setInterrupted(false)
        SessionForegroundService.requestFocus()
        syncPlayback()
        refreshListenerState()
        emit()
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
                        if (role == "listener") {
                            val link = listenerLink.get()
                            executeIo("listener", "reconnect_failed") {
                                onLinkDropped(link, "network_lost")
                            }
                        } else {
                            emitError("network_lost")
                        }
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
        if (role != "speaker") return
        if (mute.setByUser(value)) SessionForegroundService.requestFocus()
        applyMute()
    }

    private fun applyMute() {
        val muted = mute.muted
        NativeAudio.setMuted(muted)
        synchronized(lock) {
            if (state == "live" || state == "paused") state = if (muted) "paused" else "live"
        }
        sendSpeakerState { synchronized(lock) { listeners.values.toList() } }
        SessionForegroundService.refreshNotification()
        emit()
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
            muted = mute.muted,
            elapsedSeconds = if (startedAtMs == 0L) null
            else (SystemClock.elapsedRealtime() - startedAtMs) / 1_000,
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
                    questionsStopped = board?.isStopped(it.peer.deviceId) == true,
                )
            },
            chatRevision = chatRevision.get(),
            chatUnread = (board?.unreadCount() ?: inbox.unreadCount()).toLong(),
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
