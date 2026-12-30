// SPDX-License-Identifier: GPL-3.0-or-later
package org.hams.app

import java.util.TreeMap
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.abs

sealed class Playout {
    class Frame(val payload: ByteArray) : Playout()

    /** The expected frame is lost; rebuild it from the next frame's FEC data. */
    class Recover(val nextPayload: ByteArray) : Playout()

    /** The expected frame is lost and there is nothing to rebuild it from. */
    object Conceal : Playout()
    object Wait : Playout()
}

/** Reorders frames and decides how to fill gaps. Not thread-safe by itself. */
class AdaptiveJitterBuffer(private val minFrames: Int = 2, private val maxFrames: Int = 8) {
    private companion object {
        const val MAX_TARGET = 4
        const val MAX_CONCEALED = 5
        const val RESYNC_GAP = 50
        const val STABLE_FRAMES = 500
        const val EXCESS_FRAMES = 50
        const val LOSS_WINDOW = 500
    }

    private val frames = TreeMap<Long, ByteArray>()
    private var expected: Long? = null
    private var buffering = true
    private var stable = 0
    private var excess = 0
    private var concealed = 0
    private val lossWindow = BooleanArray(LOSS_WINDOW)
    private var outcomes = 0
    var target = minFrames
        private set

    init { require(minFrames in 1..MAX_TARGET && maxFrames > MAX_TARGET) }

    val size: Int get() = frames.size

    fun lossPercent(): Double {
        val count = minOf(outcomes, LOSS_WINDOW)
        if (count == 0) return 0.0
        return (0 until count).count { lossWindow[it] } * 100.0 / count
    }

    fun offer(sequence: Long, payload: ByteArray) {
        val next = expected
        if (next != null) {
            if (sequence < next) {
                grow()
                return
            }
            if (sequence - next > RESYNC_GAP) {
                frames.clear()
                expected = null
                buffering = true
            }
        }
        if (!frames.containsKey(sequence)) frames[sequence] = payload
        while (frames.size > maxFrames) {
            frames.pollFirstEntry()
            if (expected != null) expected = frames.firstKey()
        }
    }

    /**
     * @param urgent the output is about to run dry, so a missing frame can no
     * longer be waited for.
     */
    fun next(urgent: Boolean): Playout {
        if (buffering) {
            if (frames.size < target) return Playout.Wait
            buffering = false
            expected = frames.firstKey()
        }
        val sequence = expected ?: return Playout.Wait
        frames.remove(sequence)?.let { payload ->
            expected = sequence + 1
            concealed = 0
            record(lost = false)
            if (++stable >= STABLE_FRAMES) {
                stable = 0
                target = maxOf(minFrames, target - 1)
            }
            trimStandingDelay()
            return Playout.Frame(payload)
        }
        if (frames.isEmpty() || !urgent) return Playout.Wait
        if (concealed >= MAX_CONCEALED) {
            expected = frames.firstKey()
            return next(urgent)
        }
        record(lost = true)
        concealed++
        expected = sequence + 1
        return frames[sequence + 1]?.let { Playout.Recover(it) } ?: Playout.Conceal
    }

    /** The output ran dry: refill to a deeper target before resuming. */
    fun underrun() {
        if (buffering) return
        buffering = true
        grow()
    }

    fun reset() {
        frames.clear()
        expected = null
        buffering = true
        excess = 0
        concealed = 0
    }

    private fun grow() {
        stable = 0
        target = minOf(MAX_TARGET, target + 1)
    }

    /** A burst or clock drift must not leave the listener permanently behind. */
    private fun trimStandingDelay() {
        if (frames.size <= target + 1) {
            excess = 0
        } else if (++excess >= EXCESS_FRAMES) {
            excess = 0
            frames.pollFirstEntry()
            expected = frames.firstKey()
        }
    }

    private fun record(lost: Boolean) {
        lossWindow[outcomes % LOSS_WINDOW] = lost
        outcomes = if (outcomes == Int.MAX_VALUE) LOSS_WINDOW else outcomes + 1
    }
}

interface PlaybackSink {
    /** Audio already handed over but not yet played. */
    fun bufferedMs(): Int
    fun frame(payload: ByteArray)
    fun recover(nextPayload: ByteArray)
    fun conceal()
}

/** Feeds the native decoder at the pace the headphones consume audio. */
class ListenerPlayout(
    private val sink: PlaybackSink,
    private val now: () -> Long = { System.nanoTime() / 1_000_000 },
) : AutoCloseable {
    private companion object {
        const val OUTPUT_TARGET_MS = 40
        const val URGENT_MS = 20
        const val FRAME_MS = 20
        const val TICK_MS = 5L
    }

    private val buffer = AdaptiveJitterBuffer()
    private val running = AtomicBoolean(false)
    private var lastTransit: Long? = null
    private var jitter = 0.0
    private var thread: Thread? = null

    fun start() {
        if (!running.compareAndSet(false, true)) return
        thread = Thread({
            HamsLog.close("audio") {
                android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_URGENT_AUDIO)
            }
            while (running.get()) {
                tick()
                try {
                    Thread.sleep(TICK_MS)
                } catch (_: InterruptedException) {
                    break
                }
            }
        }, "hams-listener-playout").apply {
            isDaemon = true
            start()
        }
    }

    @Synchronized fun offer(packet: AudioPacket) {
        val transit = now() - packet.timestampMs
        lastTransit?.let { jitter += (abs(transit - it) - jitter) / 16.0 }
        lastTransit = transit
        buffer.offer(packet.sequence, packet.payload)
    }

    @Synchronized fun tick() {
        while (true) {
            val buffered = sink.bufferedMs()
            if (buffered >= OUTPUT_TARGET_MS) return
            when (val step = buffer.next(urgent = buffered <= URGENT_MS)) {
                is Playout.Frame -> sink.frame(step.payload)
                is Playout.Recover -> sink.recover(step.nextPayload)
                Playout.Conceal -> sink.conceal()
                Playout.Wait -> {
                    if (buffered == 0) buffer.underrun()
                    return
                }
            }
        }
    }

    @Synchronized fun reset() {
        buffer.reset()
        lastTransit = null
    }

    @Synchronized fun lossPercent(): Double = buffer.lossPercent()
    @Synchronized fun jitterMs(): Double = jitter
    @Synchronized fun depthMs(): Int = buffer.size * FRAME_MS + sink.bufferedMs()

    override fun close() {
        running.set(false)
        thread?.interrupt()
    }
}
