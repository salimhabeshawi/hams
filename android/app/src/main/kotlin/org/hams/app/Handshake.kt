// SPDX-License-Identifier: GPL-3.0-or-later
package org.hams.app

import java.io.DataInputStream
import java.io.DataOutputStream
import java.net.InetSocketAddress
import java.net.Socket
import java.net.SocketTimeoutException
import java.nio.charset.StandardCharsets
import java.security.PublicKey
import java.security.SecureRandom
import java.util.concurrent.atomic.AtomicInteger

object JoinProtocol {
    const val KEY_REQUEST = "KEY_REQUEST"
    const val KEY = "KEY"
    const val JOIN_REQUEST = "JOIN_REQUEST"
    const val JOIN_PENDING = "JOIN_PENDING"
    const val JOIN_ACCEPT = "JOIN_ACCEPT"
    const val JOIN_DENY = "JOIN_DENY"
    const val PING = "PING"
    const val PONG = "PONG"
    const val STATE = "STATE"
    const val KICK = "KICK"
    const val LEAVE = "LEAVE"
    const val REKEY = "REKEY"
    const val SESSION_INFO = "SESSION_INFO"
    const val LISTENER_STATUS = "LISTENER_STATUS"
    /** Encrypted for one listener: `{data}`, see [ChatCipher]. */
    const val CHAT = "CHAT"
    const val AAD = "hams-join"
}

data class SpeakerPeer(
    val socket: Socket,
    /** Keep reading from this stream: it may already hold the next frames. */
    val input: DataInputStream,
    val deviceId: String,
    val name: String,
    val publicKey: PublicKey,
    val sharedSecret: ByteArray,
    val receivedAtMs: Long,
)

sealed class JoinOutcome {
    data class Pending(val peer: SpeakerPeer) : JoinOutcome()
    data class Accepted(val peer: SpeakerPeer, val listenerId: Int) : JoinOutcome()
    data class Denied(val reason: String, val retryAfterSec: Int) : JoinOutcome()
}

/**
 * Pure-JVM speaker side of the admission handshake. No Android types, so it
 * can be exercised over 127.0.0.1 by the JUnit suite.
 */
class SpeakerHandshake(
    private val sessionKeys: SessionKeys,
    private val speakerKeys: java.security.KeyPair,
    private val pin: String?,
    private val admission: AdmissionController,
    private val sessionId: String,
    private val speakerName: String?,
    private val title: String?,
    private val udpPort: () -> Int,
    private val sessionSalt: ByteArray = ByteArray(4).also(SecureRandom()::nextBytes),
    private val clock: () -> Long = { System.currentTimeMillis() },
) {
    private val codec = LengthPrefixedJsonCodec()
    private val nextListenerId = AtomicInteger(1)

    fun salt(): ByteArray = sessionSalt.copyOf()

    fun handle(socket: Socket): JoinOutcome {
        socket.soTimeout = 60_000
        return try {
            val input = DataInputStream(socket.getInputStream().buffered())
            val output = DataOutputStream(socket.getOutputStream())
            var message = codec.read(input)
            if (message["type"] == JoinProtocol.KEY_REQUEST) {
                codec.write(
                    output,
                    mapOf(
                        "type" to JoinProtocol.KEY,
                        "pubKey" to HamsCrypto.publicKey(speakerKeys),
                        "sessionId" to sessionId,
                    ),
                )
                HamsLog.event("speaker", "key exchange sent")
                message = codec.read(input)
            }
            if (message["type"] != JoinProtocol.JOIN_REQUEST) {
                sendDeny(socket, "declined", 0)
                return JoinOutcome.Denied("declined", 0)
            }
            val deviceId = message["deviceId"]?.toString()
            val listenerName = message["name"]?.toString()
            val publicKeyText = message["pubKey"]?.toString()
            if (deviceId.isNullOrBlank() || listenerName.isNullOrBlank() || publicKeyText.isNullOrBlank()) {
                sendDeny(socket, "declined", 0)
                return JoinOutcome.Denied("declined", 0)
            }
            val listenerPublic = HamsCrypto.decodePublic(publicKeyText)
            val shared = HamsCrypto.sharedSecret(speakerKeys.private, listenerPublic)
            val pinCorrect = pin == null || verifyPin(shared, message["pinProof"]?.toString())
            val decision = admission.decide(deviceId, pinCorrect, accept = true)
            val peer = SpeakerPeer(
                socket = socket,
                input = input,
                deviceId = deviceId,
                name = listenerName,
                publicKey = listenerPublic,
                sharedSecret = shared,
                receivedAtMs = clock(),
            )
            when (decision.decision) {
                AdmissionDecision.ACCEPT -> {
                    val listenerId = accept(peer)
                    if (listenerId == null) {
                        admission.hold(deviceId)
                        JoinOutcome.Denied("error", 0)
                    } else {
                        HamsLog.event("speaker", "JOIN_ACCEPT sent")
                        JoinOutcome.Accepted(peer, listenerId)
                    }
                }
                AdmissionDecision.PENDING -> {
                    codec.write(output, mapOf("type" to JoinProtocol.JOIN_PENDING))
                    HamsLog.event("speaker", "JOIN_PENDING sent")
                    JoinOutcome.Pending(peer)
                }
                else -> {
                    val reason = reasonFor(decision.decision)
                    sendDeny(socket, reason, decision.retryAfterSec)
                    HamsLog.event("speaker", "JOIN_DENY $reason")
                    JoinOutcome.Denied(reason, decision.retryAfterSec)
                }
            }
        } catch (timeout: SocketTimeoutException) {
            sendDeny(socket, "timeout", 0)
            HamsLog.warn("speaker", "JOIN_REQUEST timed out")
            JoinOutcome.Denied("timeout", 0)
        } catch (error: Exception) {
            HamsLog.warn("speaker", "join failed: ${error.javaClass.simpleName}")
            JoinOutcome.Denied("error", 0)
        }
    }

    fun accept(peer: SpeakerPeer): Int? = try {
        val listenerId = nextListenerId.getAndUpdate { if (it >= 0xffff) 1 else it + 1 }
        val wrapKey = HamsCrypto.hkdfSha256(peer.sharedSecret, length = 16)
        val wrapped = HamsCrypto.wrap(
            wrapKey,
            sessionKeys.key,
            JoinProtocol.AAD.toByteArray(StandardCharsets.UTF_8),
        )
        val output = DataOutputStream(peer.socket.getOutputStream())
        codec.write(
            output,
            mapOf(
                "type" to JoinProtocol.JOIN_ACCEPT,
                "listenerId" to listenerId,
                "epoch" to sessionKeys.epoch,
                "salt" to HamsBase64.encode(sessionSalt),
                "wrappedSessionKey" to HamsBase64.encode(wrapped),
                "audio" to mapOf(
                    "rate" to 48000,
                    "ch" to 1,
                    "frameMs" to 20,
                    "codec" to "opus",
                ),
                "udpPort" to udpPort(),
                "sessionId" to sessionId,
                "speakerName" to speakerName,
                "title" to title,
            ),
        )
        listenerId
    } catch (error: Exception) {
        HamsLog.error("speaker", "JOIN_ACCEPT failed: ${error.javaClass.simpleName}")
        null
    }

    fun deny(peer: SpeakerPeer, reason: String, retryAfterSec: Int = 0): Boolean =
        sendDeny(peer.socket, reason, retryAfterSec)

    fun sendDeny(socket: Socket, reason: String, retryAfterSec: Int = 0): Boolean = try {
        val output = DataOutputStream(socket.getOutputStream())
        codec.write(
            output,
            mapOf(
                "type" to JoinProtocol.JOIN_DENY,
                "reason" to reason,
                "retryAfterSec" to retryAfterSec,
            ),
        )
        true
    } catch (error: Exception) {
        HamsLog.warn("speaker", "JOIN_DENY failed: ${error.javaClass.simpleName}")
        false
    }

    private fun verifyPin(shared: ByteArray, proofText: String?): Boolean {
        if (pin == null) return true
        if (proofText.isNullOrBlank()) return false
        return try {
            HamsCrypto.constantTimeEquals(
                HamsCrypto.pinProof(shared, pin),
                HamsBase64.decode(proofText),
            )
        } catch (error: Exception) {
            HamsLog.warn("speaker", "PIN proof invalid: ${error.javaClass.simpleName}")
            false
        }
    }

    private fun reasonFor(decision: AdmissionDecision): String = when (decision) {
        AdmissionDecision.BLOCK -> "blocked"
        AdmissionDecision.FULL -> "full"
        AdmissionDecision.WRONG_PIN -> "wrong_pin"
        AdmissionDecision.LOCKED -> "locked"
        AdmissionDecision.DECLINE -> "declined"
        else -> "declined"
    }
}

sealed class ListenerJoinResult {
    data class Accepted(
        val socket: Socket,
        /** Keep reading from this stream: it may already hold the next frames. */
        val input: DataInputStream,
        val sessionKey: ByteArray,
        val salt: ByteArray,
        val epoch: Int,
        val listenerId: Int,
        val udpPort: Int,
        val speakerName: String?,
        val title: String?,
        val sharedSecret: ByteArray,
    ) : ListenerJoinResult()

    data class Denied(val reason: String, val retryAfterSec: Int) : ListenerJoinResult()
    object Timeout : ListenerJoinResult()
    data class Failed(val reason: String) : ListenerJoinResult()
}

/**
 * Pure-JVM listener side of the admission handshake. The caller supplies the
 * socket-binding hook so the engine can pin it to the Wi-Fi Network.
 */
class ListenerHandshake(
    private val deviceId: String,
    private val name: String,
    private val pin: String?,
    private val onSocket: (Socket) -> Unit = {},
    private val bindSocket: (Socket) -> Unit = {},
    private val onPending: () -> Unit = {},
    private val connectTimeoutMs: Int = 5_000,
    private val handshakeTimeoutMs: Int = 60_000,
) {
    private val codec = LengthPrefixedJsonCodec()

    fun connect(address: String, port: Int): ListenerJoinResult {
        val socket = Socket()
        return try {
            bindSocket(socket)
            socket.connect(InetSocketAddress(address, port), connectTimeoutMs)
            onSocket(socket)
            socket.soTimeout = handshakeTimeoutMs
            val input = DataInputStream(socket.getInputStream().buffered())
            val output = DataOutputStream(socket.getOutputStream())
            val keys = HamsCrypto.newKeyPair()
            codec.write(output, mapOf("type" to JoinProtocol.KEY_REQUEST))
            HamsLog.event("listener", "KEY_REQUEST sent")
            val keyMessage = codec.read(input)
            if (keyMessage["type"] != JoinProtocol.KEY) {
                socket.close()
                return ListenerJoinResult.Failed("handshake")
            }
            val speakerPublic = HamsCrypto.decodePublic(keyMessage["pubKey"]?.toString() ?: "")
            val shared = HamsCrypto.sharedSecret(keys.private, speakerPublic)
            val proof = pin?.let { HamsBase64.encode(HamsCrypto.pinProof(shared, it)) }
            codec.write(
                output,
                mapOf(
                    "type" to JoinProtocol.JOIN_REQUEST,
                    "deviceId" to deviceId,
                    "name" to name,
                    "pubKey" to HamsCrypto.publicKey(keys),
                    "pinProof" to proof,
                ),
            )
            HamsLog.event("listener", "JOIN_REQUEST sent")
            var response = codec.read(input)
            var announcedPending = false
            while (response["type"] == JoinProtocol.JOIN_PENDING) {
                HamsLog.event("listener", "JOIN_PENDING received")
                if (!announcedPending) {
                    announcedPending = true
                    onPending()
                }
                response = codec.read(input)
            }
            when (response["type"]) {
                JoinProtocol.JOIN_ACCEPT -> {
                    val wrapKey = HamsCrypto.hkdfSha256(shared, length = 16)
                    val wrapped = HamsBase64.decode(response["wrappedSessionKey"]?.toString() ?: "")
                    val sessionKey = HamsCrypto.unwrap(
                        wrapKey,
                        wrapped,
                        JoinProtocol.AAD.toByteArray(StandardCharsets.UTF_8),
                    )
                    socket.soTimeout = 7_000
                    HamsLog.event("listener", "JOIN_ACCEPT received")
                    ListenerJoinResult.Accepted(
                        socket = socket,
                        input = input,
                        sessionKey = sessionKey,
                        salt = HamsBase64.decode(response["salt"]?.toString() ?: ""),
                        epoch = (response["epoch"] as? Number)?.toInt() ?: 0,
                        listenerId = (response["listenerId"] as? Number)?.toInt() ?: 0,
                        udpPort = (response["udpPort"] as? Number)?.toInt() ?: 41712,
                        speakerName = response["speakerName"]?.toString(),
                        title = response["title"]?.toString(),
                        sharedSecret = shared,
                    )
                }
                JoinProtocol.JOIN_DENY -> {
                    socket.close()
                    val reason = response["reason"]?.toString() ?: "declined"
                    HamsLog.event("listener", "JOIN_DENY $reason")
                    ListenerJoinResult.Denied(
                        reason,
                        (response["retryAfterSec"] as? Number)?.toInt() ?: 0,
                    )
                }
                else -> {
                    socket.close()
                    HamsLog.warn("listener", "unexpected handshake reply")
                    ListenerJoinResult.Failed("handshake")
                }
            }
        } catch (timeout: SocketTimeoutException) {
            HamsLog.close("listener") { socket.close() }
            HamsLog.warn("listener", "handshake timed out")
            ListenerJoinResult.Timeout
        } catch (error: Exception) {
            HamsLog.close("listener") { socket.close() }
            HamsLog.warn("listener", "connect failed: ${error.javaClass.simpleName}")
            ListenerJoinResult.Failed(error.javaClass.simpleName)
        }
    }
}
