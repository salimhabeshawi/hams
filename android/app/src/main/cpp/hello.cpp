// SPDX-License-Identifier: GPL-3.0-or-later
#include <jni.h>
#include <algorithm>
#include <array>
#include "audio_engine.h"

namespace {
hams::AudioEngine engine;
}

extern "C" JNIEXPORT jstring JNICALL
Java_org_hams_app_NativeAudio_nativeHello(JNIEnv* env, jobject) {
    return env->NewStringUTF("hello");
}

extern "C" JNIEXPORT jboolean JNICALL
Java_org_hams_app_NativeAudio_nativeStartCapture(JNIEnv*, jobject, jint device_id) {
    return engine.startCapture(device_id) ? JNI_TRUE : JNI_FALSE;
}

extern "C" JNIEXPORT jint JNICALL
Java_org_hams_app_NativeAudio_nativeAudioSessionId(JNIEnv*, jobject) {
    return engine.audioSessionId();
}

extern "C" JNIEXPORT jfloat JNICALL
Java_org_hams_app_NativeAudio_nativeInputRms(JNIEnv*, jobject) {
    return engine.inputRms();
}

extern "C" JNIEXPORT jfloat JNICALL
Java_org_hams_app_NativeAudio_nativeOutputRms(JNIEnv*, jobject) {
    return engine.outputRms();
}

extern "C" JNIEXPORT void JNICALL
Java_org_hams_app_NativeAudio_nativeStopAudio(JNIEnv*, jobject) { engine.stop(); }

extern "C" JNIEXPORT void JNICALL
Java_org_hams_app_NativeAudio_nativeSetMuted(JNIEnv*, jobject, jboolean muted) {
    engine.setMuted(muted == JNI_TRUE);
}

extern "C" JNIEXPORT void JNICALL
Java_org_hams_app_NativeAudio_nativeSetBoost(JNIEnv*, jobject, jfloat boost) {
    engine.setBoost(boost);
}

extern "C" JNIEXPORT void JNICALL
Java_org_hams_app_NativeAudio_nativeSetNoiseReduction(JNIEnv*, jobject, jboolean enabled) {
    engine.setNoiseReduction(enabled == JNI_TRUE);
}

extern "C" JNIEXPORT jint JNICALL
Java_org_hams_app_NativeAudio_nativePollEncoded(JNIEnv* env, jobject, jbyteArray out) {
    if (out == nullptr) return 0;
    const jsize capacity = env->GetArrayLength(out);
    if (capacity <= 0) return 0;
    std::array<uint8_t, hams::FrameRing::kMaxFrame> buffer{};
    const uint32_t size = engine.pollEncoded(
        buffer.data(),
        std::min<uint32_t>(static_cast<uint32_t>(capacity), buffer.size()));
    if (size == 0) return 0;
    env->SetByteArrayRegion(out, 0, static_cast<jsize>(size),
                            reinterpret_cast<const jbyte*>(buffer.data()));
    return static_cast<jint>(size);
}

extern "C" JNIEXPORT jboolean JNICALL
Java_org_hams_app_NativeAudio_nativeStartPlayback(JNIEnv*, jobject, jint device_id) {
    return engine.startPlayback(device_id) ? JNI_TRUE : JNI_FALSE;
}

extern "C" JNIEXPORT jboolean JNICALL
Java_org_hams_app_NativeAudio_nativePushEncoded(JNIEnv* env, jobject, jbyteArray data) {
    if (data == nullptr) return JNI_FALSE;
    const jsize size = env->GetArrayLength(data);
    if (size <= 0) return JNI_FALSE;
    jbyte* bytes = env->GetByteArrayElements(data, nullptr);
    if (bytes == nullptr) return JNI_FALSE;
    const bool ok = engine.pushEncoded(reinterpret_cast<const uint8_t*>(bytes),
                                       static_cast<uint32_t>(size));
    env->ReleaseByteArrayElements(data, bytes, JNI_ABORT);
    return ok ? JNI_TRUE : JNI_FALSE;
}

extern "C" JNIEXPORT void JNICALL
Java_org_hams_app_NativeAudio_nativeStopPlayback(JNIEnv*, jobject) {
    engine.stopPlayback();
}
