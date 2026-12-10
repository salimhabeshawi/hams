// SPDX-License-Identifier: GPL-3.0-or-later
package org.hams.app

import android.util.Log
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Small in-memory, structured ring log. Never pass names, device identifiers,
 * PINs, keys or addresses to this object: hops and outcomes only.
 */
object HamsLog {
    private const val TAG = "Hams"
    private const val MAX_ENTRIES = 500
    private val entries = ArrayDeque<String>()

    fun event(hop: String, message: String) = record("I", hop, message)
    fun warn(hop: String, message: String) = record("W", hop, message)
    fun error(hop: String, message: String) = record("E", hop, message)

    private fun record(level: String, hop: String, message: String) {
        val stamp = SimpleDateFormat("HH:mm:ss.SSS", Locale.US).format(Date())
        val line = "$stamp $level [$hop] $message"
        synchronized(entries) {
            if (entries.size >= MAX_ENTRIES) entries.removeFirst()
            entries.addLast(line)
        }
        when (level) {
            "E" -> Log.e(TAG, "[$hop] $message")
            "W" -> Log.w(TAG, "[$hop] $message")
            else -> Log.i(TAG, "[$hop] $message")
        }
    }

    fun snapshot(): List<String> = synchronized(entries) { entries.toList() }
    fun clear() = synchronized(entries) { entries.clear() }

    /** Cleanup must not mask the original failure, but it must never be silent. */
    fun close(hop: String, action: () -> Unit) {
        try {
            action()
        } catch (error: Exception) {
            warn(hop, "cleanup failed: ${error.javaClass.simpleName}")
        }
    }
}
