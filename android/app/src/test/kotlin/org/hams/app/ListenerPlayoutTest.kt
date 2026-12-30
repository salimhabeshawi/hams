// SPDX-License-Identifier: GPL-3.0-or-later
package org.hams.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ListenerPlayoutTest {
    /** Records what is played and drains at the pace of real headphones. */
    private class FakeSink : PlaybackSink {
        val played = mutableListOf<String>()
        var buffered = 0
        override fun bufferedMs() = buffered
        override fun frame(payload: ByteArray) = add("${payload[0]}")
        override fun recover(nextPayload: ByteArray) = add("fec${nextPayload[0]}")
        override fun conceal() = add("plc")
        private fun add(entry: String) { played += entry; buffered += 20 }
        fun drain() { buffered = maxOf(0, buffered - 20) }
    }

    private val sink = FakeSink()
    private var clock = 0L
    private val playout = ListenerPlayout(sink) { clock }

    private fun offer(vararg sequences: Int) = sequences.forEach {
        playout.offer(AudioPacket(0, 0, it.toLong(), it * 20L, byteArrayOf(it.toByte())))
    }

    private fun play(ticks: Int) = repeat(ticks) { playout.tick(); sink.drain() }

    @Test fun reordersFramesAndDropsDuplicates() {
        offer(2, 1, 1, 3)
        play(4)
        assertEquals(listOf("1", "2", "3"), sink.played)
    }

    @Test fun waitsForAPrebufferBeforeStarting() {
        offer(1)
        play(3)
        assertTrue(sink.played.isEmpty())
        offer(2)
        play(3)
        assertEquals(listOf("1", "2"), sink.played)
    }

    @Test fun singleLossIsRebuiltFromTheNextFrame() {
        offer(1, 2, 4, 5)
        play(6)
        assertEquals(listOf("1", "2", "fec4", "4", "5"), sink.played)
        assertEquals(20.0, playout.lossPercent(), 0.01)
    }

    @Test fun longerLossIsConcealedThenRebuilt() {
        offer(1, 2, 5, 6)
        play(7)
        assertEquals(listOf("1", "2", "plc", "fec5", "5", "6"), sink.played)
    }

    @Test fun lateArrivalIsUsedWhileThereIsStillTime() {
        offer(1, 2, 4)
        playout.tick() // 40 ms queued: frame 3 is not urgent yet.
        offer(3)
        sink.drain()
        play(4)
        assertEquals(listOf("1", "2", "3", "4"), sink.played)
    }

    @Test fun packetArrivingAfterItsSlotIsDropped() {
        offer(1, 2, 4, 5)
        play(5)
        offer(3)
        play(3)
        assertEquals(listOf("1", "2", "fec4", "4", "5"), sink.played)
    }

    @Test fun backlogIsBounded() {
        offer(*IntArray(40) { it + 1 })
        assertTrue(playout.depthMs() <= 8 * 20)
        playout.tick()
        assertEquals("33", sink.played.first())
    }

    @Test fun standingDelayIsWorkedOff() {
        offer(*IntArray(8) { it + 1 })
        for (sequence in 9..120) {
            offer(sequence)
            play(1)
        }
        // Clock drift and bursts may not leave the listener far behind.
        repeat(300) { offer(121 + it); play(1) }
        assertTrue("depth ${playout.depthMs()}", playout.depthMs() <= 120)
    }

    @Test fun pauseAndResumeContinuesWithoutReportingLoss() {
        offer(1, 2, 3)
        play(20)
        offer(4, 5, 6)
        play(10)
        assertEquals(listOf("1", "2", "3", "4", "5", "6"), sink.played)
        assertEquals(0.0, playout.lossPercent(), 0.0)
    }

    @Test fun hugeGapResynchronizesInsteadOfConcealing() {
        offer(1, 2)
        play(3)
        playout.offer(AudioPacket(0, 0, 1_000, 0, byteArrayOf(100)))
        playout.offer(AudioPacket(0, 0, 1_001, 0, byteArrayOf(101)))
        playout.offer(AudioPacket(0, 0, 1_002, 0, byteArrayOf(102)))
        play(4)
        assertEquals(listOf("1", "2", "100", "101", "102"), sink.played)
    }
}
