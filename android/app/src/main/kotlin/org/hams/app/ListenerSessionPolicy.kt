// SPDX-License-Identifier: GPL-3.0-or-later
package org.hams.app

import java.io.DataOutputStream
import java.net.Socket

/**
 * Decides when a dropped listener may try again. The window opens at the drop,
 * not at the first connect, so a session of any length can be recovered.
 */
class ReconnectPolicy(
    private val windowMs: Long = 10 * 60_000L,
    private val now: () -> Long = { System.nanoTime() / 1_000_000 },
) {
    private val backoff = ReconnectBackoff()
    private var droppedAt: Long? = null

    /** Delay before the next attempt, or null once the window has closed. */
    @Synchronized fun nextDelayMs(): Long? {
        val started = droppedAt ?: now().also { droppedAt = it }
        if (now() - started >= windowMs) return null
        return backoff.nextDelaySeconds() * 1_000L
    }

    @Synchronized fun attempts(): Int = backoff.attempts()

    @Synchronized fun reset() {
        droppedAt = null
        backoff.reset()
    }
}

/** What a listener with an established session is doing right now. */
fun listenerState(headphones: Boolean, interrupted: Boolean, speakerPaused: Boolean): String = when {
    !headphones -> "waiting_headphones"
    interrupted -> "interrupted"
    speakerPaused -> "paused"
    else -> "connected"
}

/** Tracks the user's mute separately from pauses caused by calls or other apps. */
class MuteState {
    @Volatile var userMuted = false
        private set
    @Volatile var interrupted = false
        private set
    val muted: Boolean get() = userMuted || interrupted

    /** Returns true when audio focus must be requested again. */
    @Synchronized fun setByUser(value: Boolean): Boolean {
        userMuted = value
        val refocus = !value && interrupted
        if (refocus) interrupted = false
        return refocus
    }

    @Synchronized fun setInterrupted(value: Boolean) { interrupted = value }

    @Synchronized fun reset() {
        userMuted = false
        interrupted = false
    }
}

/** Serializes writers so frames from different threads never interleave. */
class ControlChannel(private val socket: Socket) {
    private val codec = LengthPrefixedJsonCodec()
    private val output = DataOutputStream(socket.getOutputStream())

    @Synchronized fun send(message: Map<String, Any?>) = codec.write(output, message)

    /** Lets queued messages, such as a goodbye, reach the peer before closing. */
    @Synchronized fun finishSending() = socket.shutdownOutput()

    fun close() = socket.close()
}
