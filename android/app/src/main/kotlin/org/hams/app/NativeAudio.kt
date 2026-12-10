// SPDX-License-Identifier: GPL-3.0-or-later
package org.hams.app

/**
 * JNI boundary. Keeping this outside MainActivity lets the session engine
 * outlive the Flutter activity and keeps native calls in one place.
 */
object NativeAudio {
    @Volatile
    private var loaded: Boolean = false

    init {
        loaded = try {
            System.loadLibrary("hams_native")
            true
        } catch (error: Throwable) {
            HamsLog.error("native", "loadLibrary failed: ${error.javaClass.simpleName}")
            false
        }
    }

    fun isReady(): Boolean = loaded

    fun hello(): String = guard("hello", "") { nativeHello() }
    fun startCapture(deviceId: Int): Boolean = guard("startCapture", false) { nativeStartCapture(deviceId) }
    fun audioSessionId(): Int = guard("audioSessionId", -1) { nativeAudioSessionId() }
    fun inputRms(): Float = guard("inputRms", 0f) { nativeInputRms() }
    fun outputRms(): Float = guard("outputRms", 0f) { nativeOutputRms() }
    fun stopAudio() = guard("stopAudio", Unit) { nativeStopAudio() }
    fun setMuted(muted: Boolean) = guard("setMuted", Unit) { nativeSetMuted(muted) }
    fun setBoost(boost: Float) = guard("setBoost", Unit) { nativeSetBoost(boost) }
    fun setNoiseReduction(enabled: Boolean) = guard("setNoiseReduction", Unit) { nativeSetNoiseReduction(enabled) }

    fun pollEncoded(buffer: ByteArray): Int = guard("pollEncoded", 0) { nativePollEncoded(buffer) }
    fun startPlayback(deviceId: Int): Boolean = guard("startPlayback", false) { nativeStartPlayback(deviceId) }
    fun pushEncoded(buffer: ByteArray): Boolean = guard("pushEncoded", false) { nativePushEncoded(buffer) }
    fun stopPlayback() = guard("stopPlayback", Unit) { nativeStopPlayback() }

    private inline fun <T> guard(op: String, fallback: T, block: () -> T): T {
        if (!loaded) {
            HamsLog.warn("native", "$op skipped: native library unavailable")
            return fallback
        }
        return try {
            block()
        } catch (error: Throwable) {
            HamsLog.error("native", "$op failed: ${error.javaClass.simpleName}")
            fallback
        }
    }

    private external fun nativeHello(): String
    private external fun nativeStartCapture(deviceId: Int): Boolean
    private external fun nativeAudioSessionId(): Int
    private external fun nativeInputRms(): Float
    private external fun nativeOutputRms(): Float
    private external fun nativeStopAudio()
    private external fun nativeSetMuted(muted: Boolean)
    private external fun nativeSetBoost(boost: Float)
    private external fun nativeSetNoiseReduction(enabled: Boolean)

    private external fun nativePollEncoded(buffer: ByteArray): Int
    private external fun nativeStartPlayback(deviceId: Int): Boolean
    private external fun nativePushEncoded(buffer: ByteArray): Boolean
    private external fun nativeStopPlayback()
}
