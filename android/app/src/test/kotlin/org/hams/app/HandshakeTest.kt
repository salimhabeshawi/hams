// SPDX-License-Identifier: GPL-3.0-or-later
package org.hams.app

import java.net.InetAddress
import java.net.ServerSocket
import java.util.concurrent.atomic.AtomicReference
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class HandshakeTest {
    private fun handshake(
        pin: String? = null,
        admission: AdmissionController = AdmissionController(),
        keys: SessionKeys = SessionKeys(),
    ) = SpeakerHandshake(
        sessionKeys = keys,
        speakerKeys = HamsCrypto.newKeyPair(),
        pin = pin,
        admission = admission,
        sessionId = "session-test",
        speakerName = "Speaker",
        title = "Title",
        udpPort = { 41712 },
        sessionSalt = ByteArray(4) { 7 },
    )

    private fun serve(
        handshake: SpeakerHandshake,
        onPending: ((JoinOutcome.Pending) -> Unit)? = null,
    ): Pair<ServerSocket, Thread> {
        val server = ServerSocket(0, 1, InetAddress.getLoopbackAddress())
        val failure = AtomicReference<Throwable?>()
        val thread = Thread {
            try {
                server.accept().use { socket ->
                    when (val outcome = handshake.handle(socket)) {
                        is JoinOutcome.Pending -> {
                            onPending?.invoke(outcome)
                            Thread.sleep(150)
                            handshake.accept(outcome.peer)
                            Thread.sleep(250)
                        }
                        is JoinOutcome.Accepted -> Thread.sleep(250)
                        is JoinOutcome.Denied -> Thread.sleep(100)
                    }
                }
            } catch (error: Throwable) {
                failure.set(error)
            }
        }.apply { isDaemon = true; start() }
        return server to thread
    }

    @Test fun pendingRequestIsAcceptedWithSessionKey() {
        val keys = SessionKeys()
        val server = handshake(admission = AdmissionController(), keys = keys)
        val (socket, thread) = serve(server)
        socket.use {
            val result = ListenerHandshake("listener-1", "Listener", null)
                .connect("127.0.0.1", it.localPort)
            thread.join(3_000)
            assertTrue(result is ListenerJoinResult.Accepted)
            val accepted = result as ListenerJoinResult.Accepted
            assertEquals(1, accepted.listenerId)
            assertEquals(41712, accepted.udpPort)
            assertEquals("Speaker", accepted.speakerName)
            assertArrayEquals(keys.key, accepted.sessionKey)
            assertArrayEquals(server.salt(), accepted.salt)
            accepted.socket.close()
        }
    }

    @Test fun autoAcceptAdmitsImmediately() {
        val admission = AdmissionController().apply { autoAccept = true }
        val server = handshake(admission = admission)
        val (socket, thread) = serve(server)
        socket.use {
            val result = ListenerHandshake("listener-2", "Listener", null)
                .connect("127.0.0.1", it.localPort)
            thread.join(3_000)
            assertTrue(result is ListenerJoinResult.Accepted)
            (result as ListenerJoinResult.Accepted).socket.close()
        }
    }

    @Test fun wrongPinIsDenied() {
        val server = handshake(pin = "1234")
        val (socket, thread) = serve(server)
        socket.use {
            val result = ListenerHandshake("listener-3", "Listener", "0000")
                .connect("127.0.0.1", it.localPort)
            thread.join(3_000)
            assertTrue(result is ListenerJoinResult.Denied)
            assertEquals("wrong_pin", (result as ListenerJoinResult.Denied).reason)
        }
    }

    @Test fun correctPinIsAccepted() {
        val server = handshake(pin = "1234")
        val (socket, thread) = serve(server)
        socket.use {
            val result = ListenerHandshake("listener-4", "Listener", "1234")
                .connect("127.0.0.1", it.localPort)
            thread.join(3_000)
            assertTrue(result is ListenerJoinResult.Accepted)
            (result as ListenerJoinResult.Accepted).socket.close()
        }
    }

    @Test fun unreachableSpeakerFails() {
        val result = ListenerHandshake("listener-5", "Listener", null)
            .connect("127.0.0.1", 1)
        assertTrue(result is ListenerJoinResult.Failed)
    }
}
