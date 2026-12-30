// SPDX-License-Identifier: GPL-3.0-or-later
package org.hams.app

import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.atomic.AtomicLong
import kotlin.concurrent.thread
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ListenerSessionPolicyTest {
    @Test fun reconnectKeepsTryingForTenMinutesAfterTheDrop() {
        val clock = AtomicLong(3_600_000) // The session was already an hour old.
        val policy = ReconnectPolicy(now = { clock.get() })
        assertEquals(1_000L, policy.nextDelayMs())
        assertEquals(2_000L, policy.nextDelayMs())
        assertEquals(3_000L, policy.nextDelayMs())
        assertEquals(5_000L, policy.nextDelayMs())
        clock.addAndGet(599_999)
        assertEquals(5_000L, policy.nextDelayMs())
        clock.addAndGet(1)
        assertNull(policy.nextDelayMs())
    }

    @Test fun successfulReconnectOpensAFreshWindowForTheNextDrop() {
        val clock = AtomicLong(0)
        val policy = ReconnectPolicy(now = { clock.get() })
        policy.nextDelayMs()
        policy.nextDelayMs()
        policy.reset()
        clock.addAndGet(700_000)
        assertEquals(1_000L, policy.nextDelayMs())
        assertEquals(1, policy.attempts())
    }

    @Test fun missingHeadphonesOutrankEveryOtherListenerState() {
        assertEquals("waiting_headphones", listenerState(false, true, true))
        assertEquals("interrupted", listenerState(true, true, true))
        assertEquals("paused", listenerState(true, false, true))
        assertEquals("connected", listenerState(true, false, false))
    }

    @Test fun endOfACallDoesNotUnmuteAUserWhoMutedThemselves() {
        val mute = MuteState()
        mute.setByUser(true)
        mute.setInterrupted(true)
        mute.setInterrupted(false)
        assertTrue(mute.muted)
        mute.setByUser(false)
        mute.setInterrupted(true)
        assertTrue(mute.muted)
        mute.setInterrupted(false)
        assertFalse(mute.muted)
    }

    @Test fun unmutingDuringAnInterruptionAsksForAudioFocusAgain() {
        val mute = MuteState()
        mute.setInterrupted(true)
        assertTrue(mute.setByUser(false))
        assertFalse(mute.muted)
        assertFalse(mute.setByUser(false))
    }

    @Test fun concurrentWritersNeverInterleaveFrames() {
        ServerSocket(0, 1, InetAddress.getLoopbackAddress()).use { server ->
            Socket(InetAddress.getLoopbackAddress(), server.localPort).use { client ->
                server.accept().use { peer ->
                    val channel = ControlChannel(client)
                    val writers = (0 until 4).map { writer ->
                        thread {
                            repeat(200) { channel.send(mapOf("w" to writer, "p" to "x".repeat(writer * 50))) }
                        }
                    }
                    val input = java.io.DataInputStream(peer.getInputStream().buffered())
                    val codec = LengthPrefixedJsonCodec()
                    val counts = IntArray(4)
                    repeat(800) {
                        val message = codec.read(input)
                        val writer = (message["w"] as Number).toInt()
                        assertEquals(writer * 50, message["p"].toString().length)
                        counts[writer]++
                    }
                    writers.forEach { it.join() }
                    assertTrue(counts.all { it == 200 })
                }
            }
        }
    }

    @Test fun goodbyeSentBeforeClosingReachesTheListener() {
        ServerSocket(0, 1, InetAddress.getLoopbackAddress()).use { server ->
            Socket(InetAddress.getLoopbackAddress(), server.localPort).use { listener ->
                val speaker = ControlChannel(server.accept())
                speaker.send(mapOf("type" to JoinProtocol.STATE, "state" to "ended"))
                speaker.finishSending()
                val codec = LengthPrefixedJsonCodec()
                val input = java.io.DataInputStream(listener.getInputStream())
                assertEquals("ended", codec.read(input)["state"])
                assertTrue(codec.read(input).isEmpty())
                speaker.close()
            }
        }
    }
}
