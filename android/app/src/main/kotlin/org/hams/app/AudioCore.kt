// SPDX-License-Identifier: GPL-3.0-or-later
package org.hams.app

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec
import kotlin.math.log10

data class AudioPacket(
    val listenerId: Int,
    val epoch: Int,
    val sequence: Long,
    val timestampMs: Long,
    val payload: ByteArray,
)

/** The UDP header is authenticated as GCM AAD and is never encrypted. */
object AudioPacketCodec {
    private const val MAGIC_0: Byte = 'H'.code.toByte()
    private const val MAGIC_1: Byte = 'M'.code.toByte()
    private const val VERSION: Byte = 1
    private const val AUDIO: Byte = 1
    const val HEADER_SIZE = 15
    private const val TAG_SIZE = 16

    fun encode(packet: AudioPacket, key: ByteArray, salt: ByteArray): ByteArray {
        require(key.size == 16 && salt.size == 4)
        val header = header(packet)
        val encrypted = cipher(Cipher.ENCRYPT_MODE, key, nonce(packet.epoch, packet.sequence, salt), header)
            .doFinal(packet.payload)
        return header + encrypted
    }

    fun decode(bytes: ByteArray, key: ByteArray, salt: ByteArray): AudioPacket {
        require(bytes.size >= HEADER_SIZE + TAG_SIZE)
        require(bytes[0] == MAGIC_0 && bytes[1] == MAGIC_1 && bytes[2] == VERSION && bytes[3] == AUDIO)
        val header = bytes.copyOfRange(0, HEADER_SIZE)
        val view = ByteBuffer.wrap(header).order(ByteOrder.BIG_ENDIAN)
        view.position(4)
        val packet = AudioPacket(
            view.short.toInt() and 0xffff,
            view.get().toInt() and 0xff,
            view.int.toLong() and 0xffffffffL,
            view.int.toLong() and 0xffffffffL,
            ByteArray(0),
        )
        val plain = cipher(Cipher.DECRYPT_MODE, key, nonce(packet.epoch, packet.sequence, salt), header)
            .doFinal(bytes, HEADER_SIZE, bytes.size - HEADER_SIZE)
        return packet.copy(payload = plain)
    }

    private fun header(packet: AudioPacket): ByteArray = ByteBuffer.allocate(HEADER_SIZE)
        .order(ByteOrder.BIG_ENDIAN)
        .put(MAGIC_0).put(MAGIC_1).put(VERSION).put(AUDIO)
        .putShort(packet.listenerId.toShort()).put(packet.epoch.toByte())
        .putInt(packet.sequence.toInt()).putInt(packet.timestampMs.toInt()).array()

    private fun nonce(epoch: Int, sequence: Long, salt: ByteArray): ByteArray =
        salt + byteArrayOf(epoch.toByte(), 0, 0, 0) +
            ByteBuffer.allocate(4).order(ByteOrder.BIG_ENDIAN).putInt(sequence.toInt()).array()

    private fun cipher(mode: Int, key: ByteArray, nonce: ByteArray, aad: ByteArray): Cipher =
        Cipher.getInstance("AES/GCM/NoPadding").also {
            it.init(mode, SecretKeySpec(key, "AES"), GCMParameterSpec(128, nonce))
            it.updateAAD(aad)
        }
}

fun randomAudioSalt(random: SecureRandom = SecureRandom()): ByteArray =
    ByteArray(4).also(random::nextBytes)

internal fun rmsToMeterLevel(rms: Float): Double {
    if (!rms.isFinite() || rms <= 0f) return 0.0
    val dbfs = 20.0 * log10(rms.toDouble())
    return ((dbfs + 60.0) / 60.0).coerceIn(0.0, 1.0)
}
