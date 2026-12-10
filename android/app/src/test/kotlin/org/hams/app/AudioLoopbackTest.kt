// SPDX-License-Identifier: GPL-3.0-or-later
package org.hams.app

import java.net.DatagramSocket
import java.net.InetAddress
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class AudioLoopbackTest {
    @Test fun oneEncryptedPacketTravelsFromSpeakerToListener() {
        val key = ByteArray(16) { 9 }
        val salt = byteArrayOf(1, 2, 3, 4)
        val speakerSocket = DatagramSocket(0, InetAddress.getLoopbackAddress())
        val captured = AtomicReference<AudioPacket?>()
        val received = CountDownLatch(1)
        val speaker = SpeakerAudioTransport(
            socket = speakerSocket,
            encode = { packet -> AudioPacketCodec.encode(packet, key, salt) },
        )
        speaker.start()
        val listener = ListenerAudioTransport(
            speakerAddress = "127.0.0.1",
            speakerUdpPort = speakerSocket.localPort,
            listenerId = 7,
            key = key,
            salt = salt,
            onPacket = { packet ->
                captured.set(packet)
                received.countDown()
            },
        )
        try {
            listener.start { }
            val deadline = System.currentTimeMillis() + 2_000
            while (speaker.listenerCount() == 0 && System.currentTimeMillis() < deadline) {
                Thread.sleep(20)
            }
            assertEquals(1, speaker.listenerCount())

            val payload = byteArrayOf(10, 20, 30, 40, 50)
            speaker.sendToAll(AudioPacket(7, 0, 1, 1_000, payload))

            assertTrue("listener did not receive audio", received.await(2, TimeUnit.SECONDS))
            val packet = captured.get()
            assertArrayEquals(payload, packet?.payload)
            assertEquals(1L, packet?.sequence)
            assertEquals(7, packet?.listenerId)
        } finally {
            listener.close()
            speaker.close()
        }
    }
}
