// SPDX-License-Identifier: GPL-3.0-or-later
package org.hams.app

import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.SocketTimeoutException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong

private const val HELLO_TYPE = 2
private const val HEADER_SIZE = 15
private const val STALE_AFTER_MS = 7_000L

/**
 * Speaker-side UDP audio transport. It learns each listener's address from the
 * authenticated HELLO header the listener sends every second, then unicasts one
 * encoded frame to every live listener.
 */
class SpeakerAudioTransport(
    private val socket: DatagramSocket,
    private val encode: (AudioPacket) -> ByteArray,
    private val onFailure: (String) -> Unit = {},
) : AutoCloseable {
    private data class Endpoint(val address: InetSocketAddress, @Volatile var lastSeen: Long)

    private val endpoints = ConcurrentHashMap<Int, Endpoint>()
    private val running = AtomicBoolean(true)
    private val firstAudioSent = AtomicBoolean(false)
    private val receiver = Thread({ receiveLoop() }, "hams-speaker-audio-rx").apply {
        isDaemon = true
    }

    init {
        socket.soTimeout = 1_000
        try {
            socket.trafficClass = 0xB8
        } catch (error: Exception) {
            HamsLog.warn("audio", "traffic class unavailable: ${error.javaClass.simpleName}")
        }
    }

    fun start() {
        receiver.start()
    }

    fun sendToAll(packet: AudioPacket) {
        if (!running.get() || socket.isClosed) return
        val bytes = try {
            encode(packet)
        } catch (error: Throwable) {
            HamsLog.warn("audio", "encode packet failed: ${error.javaClass.simpleName}")
            return
        }
        if (bytes.isEmpty()) return
        val now = System.currentTimeMillis()
        endpoints.entries.removeIf { now - it.value.lastSeen > STALE_AFTER_MS }
        endpoints.values.forEach { endpoint ->
            if (now - endpoint.lastSeen <= STALE_AFTER_MS && running.get() && !socket.isClosed) {
                try {
                    socket.send(DatagramPacket(bytes, bytes.size, endpoint.address))
                    if (firstAudioSent.compareAndSet(false, true)) {
                        HamsLog.event("audio", "first encrypted audio datagram sent")
                    }
                } catch (error: Exception) {
                    if (running.get() && !socket.isClosed) {
                        HamsLog.warn("audio", "send failed: ${error.javaClass.simpleName}")
                        onFailure("network_lost")
                    }
                }
            }
        }
    }

    fun listenerCount(): Int = endpoints.size

    private fun receiveLoop() {
        val buffer = ByteArray(64)
        var announced = false
        while (running.get() && !socket.isClosed) {
            try {
                val packet = DatagramPacket(buffer, buffer.size)
                socket.receive(packet)
                if (packet.length >= 6 &&
                    buffer[0] == 'H'.code.toByte() &&
                    buffer[1] == 'M'.code.toByte() &&
                    buffer[3] == HELLO_TYPE.toByte()
                ) {
                    val listenerId =
                        ((buffer[4].toInt() and 0xff) shl 8) or (buffer[5].toInt() and 0xff)
                    endpoints[listenerId] = Endpoint(
                        InetSocketAddress(packet.address, packet.port),
                        System.currentTimeMillis(),
                    )
                    if (!announced) {
                        announced = true
                        HamsLog.event("audio", "HELLO received, audio path ready")
                    }
                }
            } catch (_: SocketTimeoutException) {
                continue
            } catch (error: Throwable) {
                if (running.get() && !socket.isClosed) {
                    HamsLog.warn("audio", "receive failed: ${error.javaClass.simpleName}")
                    onFailure("network_lost")
                }
                if (socket.isClosed) break
            }
        }
    }

    override fun close() {
        running.set(false)
        HamsLog.close("audio") { socket.close() }
        HamsLog.close("audio") { receiver.join(300) }
        endpoints.clear()
    }
}

/**
 * Listener-side UDP transport. Sends HELLO every second, decrypts received
 * audio packets and hands the Opus payload to the native playback engine.
 */
class ListenerAudioTransport(
    speakerAddress: String,
    private val speakerUdpPort: Int,
    private val listenerId: Int,
    @Volatile var key: ByteArray,
    @Volatile var salt: ByteArray,
    private val onPacket: (AudioPacket) -> Unit,
    private val onFailure: (String) -> Unit = {},
) : AutoCloseable {
    private val speaker = InetAddress.getByName(speakerAddress)
    private val socket = DatagramSocket()
    private val running = AtomicBoolean(true)
    private val sequence = AtomicLong(0)
    private val firstAudioReceived = AtomicBoolean(false)
    private val scheduler = Executors.newSingleThreadScheduledExecutor()
    private val receiver = Thread({ receiveLoop() }, "hams-listener-audio-rx").apply {
        isDaemon = true
    }

    fun start(bind: (DatagramSocket) -> Unit) {
        bind(socket)
        socket.soTimeout = 1_000
        try {
            socket.trafficClass = 0xB8
        } catch (error: Exception) {
            HamsLog.warn("audio", "traffic class unavailable: ${error.javaClass.simpleName}")
        }
        scheduler.scheduleAtFixedRate(
            {
                try {
                    sendHello()
                } catch (error: Exception) {
                    HamsLog.error("audio", "HELLO task failed: ${error.javaClass.simpleName}")
                    onFailure("network_lost")
                }
            },
            0,
            1,
            TimeUnit.SECONDS,
        )
        receiver.start()
    }

    fun updateKey(key: ByteArray, salt: ByteArray) {
        this.key = key
        this.salt = salt
    }

    private fun sendHello() {
        val header = java.nio.ByteBuffer.allocate(HEADER_SIZE)
            .order(java.nio.ByteOrder.BIG_ENDIAN)
            .put('H'.code.toByte())
            .put('M'.code.toByte())
            .put(1)
            .put(HELLO_TYPE.toByte())
            .putShort(listenerId.toShort())
            .put(0)
            .putInt(sequence.getAndIncrement().toInt())
            .putInt((System.currentTimeMillis() and 0xffffffffL).toInt())
            .array()
        try {
            socket.send(DatagramPacket(header, header.size, speaker, speakerUdpPort))
        } catch (error: Exception) {
            if (running.get()) {
                HamsLog.warn("audio", "HELLO failed: ${error.javaClass.simpleName}")
                onFailure("network_lost")
            }
        }
    }

    private fun receiveLoop() {
        val buffer = ByteArray(2048)
        var failures = 0
        while (running.get() && !socket.isClosed) {
            try {
                val packet = DatagramPacket(buffer, buffer.size)
                socket.receive(packet)
                val bytes = packet.data.copyOf(packet.length)
                val decoded = AudioPacketCodec.decode(bytes, key, salt)
                if (firstAudioReceived.compareAndSet(false, true)) {
                    HamsLog.event("audio", "first encrypted audio datagram received")
                }
                onPacket(decoded)
            } catch (_: SocketTimeoutException) {
                continue
            } catch (error: Throwable) {
                failures++
                if (running.get() && !socket.isClosed) {
                    onFailure("decrypt_failed")
                    if (failures % 50 == 1) {
                        HamsLog.warn("audio", "packet rejected: ${error.javaClass.simpleName}")
                    }
                }
                if (socket.isClosed) break
            }
        }
    }

    override fun close() {
        running.set(false)
        HamsLog.close("audio") { scheduler.shutdownNow() }
        HamsLog.close("audio") { socket.close() }
        HamsLog.close("audio") { receiver.join(300) }
    }
}
