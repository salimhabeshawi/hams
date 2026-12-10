// SPDX-License-Identifier: GPL-3.0-or-later
package org.hams.app

/**
 * Pure Kotlin base64 (standard alphabet, padded). Used instead of
 * android.util.Base64 so the handshake stays unit-testable on the JVM and
 * works on API 24.
 */
object HamsBase64 {
    private const val ALPHABET =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    private val reverse = IntArray(128) { -1 }.also { table ->
        ALPHABET.forEachIndexed { index, char -> table[char.code] = index }
    }

    fun encode(data: ByteArray): String {
        if (data.isEmpty()) return ""
        val out = StringBuilder((data.size + 2) / 3 * 4)
        var i = 0
        while (i < data.size) {
            val b0 = data[i].toInt() and 0xff
            val b1 = if (i + 1 < data.size) data[i + 1].toInt() and 0xff else 0
            val b2 = if (i + 2 < data.size) data[i + 2].toInt() and 0xff else 0
            out.append(ALPHABET[b0 ushr 2])
            out.append(ALPHABET[((b0 and 0x03) shl 4) or (b1 ushr 4)])
            out.append(if (i + 1 < data.size) ALPHABET[((b1 and 0x0f) shl 2) or (b2 ushr 6)] else '=')
            out.append(if (i + 2 < data.size) ALPHABET[b2 and 0x3f] else '=')
            i += 3
        }
        return out.toString()
    }

    fun decode(text: String): ByteArray {
        val clean = text.filterNot { it.isWhitespace() }
        if (clean.isEmpty()) return ByteArray(0)
        val out = java.io.ByteArrayOutputStream(clean.length / 4 * 3)
        var buffer = 0
        var bits = 0
        for (char in clean) {
            if (char == '=') break
            val value = if (char.code < reverse.size) reverse[char.code] else -1
            require(value >= 0) { "invalid base64" }
            buffer = (buffer shl 6) or value
            bits += 6
            if (bits >= 8) {
                bits -= 8
                out.write((buffer ushr bits) and 0xff)
            }
        }
        return out.toByteArray()
    }
}
