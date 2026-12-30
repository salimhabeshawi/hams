// SPDX-License-Identifier: GPL-3.0-or-later
package org.hams.app

import org.junit.Assert.*
import org.junit.Test

class AudioCoreTest {
    @Test fun packetCodecAuthenticatesHeaderAndRoundTrips() {
        val packet = AudioPacket(7, 2, 42, 1234, byteArrayOf(1, 2, 3))
        val encoded = AudioPacketCodec.encode(packet, ByteArray(16) { 4 }, byteArrayOf(5, 6, 7, 8))
        val decoded = AudioPacketCodec.decode(encoded, ByteArray(16) { 4 }, byteArrayOf(5, 6, 7, 8))
        assertEquals(packet.listenerId, decoded.listenerId)
        assertEquals(packet.sequence, decoded.sequence)
        assertArrayEquals(packet.payload, decoded.payload)
        encoded[10] = (encoded[10].toInt() xor 1).toByte()
        assertThrows(Exception::class.java) {
            AudioPacketCodec.decode(encoded, ByteArray(16) { 4 }, byteArrayOf(5, 6, 7, 8))
        }
    }

    @Test fun rmsMeterMapsSilenceToZeroAndSpeechToVisibleRange() {
        assertEquals(0.0, rmsToMeterLevel(0f), 0.0)
        assertEquals(0.0, rmsToMeterLevel(0.001f), 0.001)
        assertEquals(0.5, rmsToMeterLevel(0.0316228f), 0.01)
        assertEquals(1.0, rmsToMeterLevel(1.5f), 0.0)
        assertEquals(0.0, rmsToMeterLevel(Float.NaN), 0.0)
    }
}
