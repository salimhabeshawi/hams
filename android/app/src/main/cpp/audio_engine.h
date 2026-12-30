// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <array>
#include <atomic>
#include <cstdint>
#include <memory>
#include <mutex>
#include <thread>
#include <oboe/Oboe.h>
#include "vendor/include/opus.h"

namespace hams {

class FloatRing final {
 public:
  static constexpr uint32_t kFrames = 16384;  // Power of two: indices wrap safely.
  bool push(const float* input, uint32_t count) noexcept;
  uint32_t pop(float* output, uint32_t count) noexcept;
  uint32_t size() const noexcept {
    return write_.load(std::memory_order_acquire) - read_.load(std::memory_order_acquire);
  }
  void reset() noexcept {
    read_.store(0, std::memory_order_release);
    write_.store(0, std::memory_order_release);
  }
 private:
  float data_[kFrames]{};
  std::atomic<uint32_t> read_{0};
  std::atomic<uint32_t> write_{0};
};

/** How the decoder must treat a queued entry. Values are shared with Kotlin. */
enum class FrameKind : uint8_t {
  kNormal = 0,
  kRecover = 1,  // Rebuild the previous, lost frame from this frame's FEC data.
  kConceal = 2,  // No data: synthesize a replacement for a lost frame.
};

/** Fixed-slot ring for encoded Opus frames (one producer, one consumer). */
class FrameRing final {
 public:
  static constexpr uint32_t kSlots = 64;
  static constexpr uint32_t kMaxFrame = 512;
  bool push(const uint8_t* input, uint32_t count,
            FrameKind kind = FrameKind::kNormal) noexcept;
  uint32_t pop(uint8_t* output, uint32_t maxCount) noexcept;
  /** Returns false when empty; a kConceal entry has a size of zero. */
  bool popEntry(uint8_t* output, uint32_t maxCount, uint32_t& size, FrameKind& kind) noexcept;
  uint32_t size() const noexcept {
    return write_.load(std::memory_order_acquire) - read_.load(std::memory_order_acquire);
  }
  void reset() noexcept {
    read_.store(0, std::memory_order_release);
    write_.store(0, std::memory_order_release);
  }
 private:
  std::array<std::array<uint8_t, kMaxFrame>, kSlots> data_{};
  std::array<uint16_t, kSlots> sizes_{};
  std::array<FrameKind, kSlots> kinds_{};
  std::atomic<uint32_t> read_{0};
  std::atomic<uint32_t> write_{0};
};

class AudioEngine final : public oboe::AudioStreamDataCallback,
                          public oboe::AudioStreamErrorCallback {
 public:
  AudioEngine() = default;
  ~AudioEngine() override;

  bool startCapture(int32_t deviceId);
  void stop() noexcept;
  int32_t audioSessionId() const noexcept {
    return input_ ? input_->getSessionId() : oboe::kUnspecified;
  }
  float inputRms() const noexcept {
    return inputRms_.load(std::memory_order_acquire);
  }
  float outputRms() const noexcept {
    return outputRms_.load(std::memory_order_acquire);
  }
  void setMuted(bool muted) noexcept { muted_.store(muted, std::memory_order_release); }
  void setPushToTalk(bool enabled, bool pressed) noexcept {
    ptt_.store(!enabled || pressed, std::memory_order_release);
  }
  void setBoost(float boost) noexcept { boost_.store(boost, std::memory_order_release); }
  void setNoiseReduction(bool enabled) noexcept {
    noiseReduction_.store(enabled, std::memory_order_release);
  }

  uint32_t pollEncoded(uint8_t* output, uint32_t maxCount) noexcept {
    return encoded_.pop(output, maxCount);
  }
  /** Not for real-time threads: excludes the queue resets in start and stop. */
  bool pushEncoded(const uint8_t* data, uint32_t count, FrameKind kind) noexcept {
    std::lock_guard<std::mutex> lock(lifecycleMutex_);
    return playbackRunning_.load(std::memory_order_acquire) &&
           playbackEncoded_.push(data, count, kind);
  }
  /** Audio accepted for playback that the output has not consumed yet. */
  int32_t playbackBufferedMs() const noexcept {
    return static_cast<int32_t>(playbackEncoded_.size() * 20 + playbackPcm_.size() / 48);
  }
  /** True after the output device went away underneath the stream. */
  bool playbackLost() const noexcept { return playbackLost_.load(std::memory_order_acquire); }
  bool startPlayback(int32_t deviceId);
  void stopPlayback() noexcept;

  oboe::DataCallbackResult onAudioReady(oboe::AudioStream* stream, void* audioData,
                                        int32_t numFrames) noexcept override;
  void onErrorBeforeClose(oboe::AudioStream*, oboe::Result) override {}
  void onErrorAfterClose(oboe::AudioStream* stream, oboe::Result) override;

 private:
  void stopLocked() noexcept;
  void stopPlaybackLocked() noexcept;
  void encodeLoop();
  void decodeLoop();

  std::mutex lifecycleMutex_;
  std::shared_ptr<oboe::AudioStream> input_;
  std::unique_ptr<OpusEncoder, void (*)(OpusEncoder*)> encoder_{nullptr, opus_encoder_destroy};
  FloatRing ring_;
  FrameRing encoded_;
  std::atomic<bool> running_{false};
  std::atomic<bool> muted_{false};
  std::atomic<bool> ptt_{true};
  std::atomic<float> inputRms_{0.0f};
  std::atomic<float> boost_{2.0f};
  std::atomic<bool> noiseReduction_{false};
  std::unique_ptr<std::thread> encoderThread_;

  std::shared_ptr<oboe::AudioStream> output_;
  std::unique_ptr<OpusDecoder, void (*)(OpusDecoder*)> decoder_{nullptr, opus_decoder_destroy};
  FrameRing playbackEncoded_;
  FloatRing playbackPcm_;
  std::atomic<bool> playbackRunning_{false};
  std::atomic<bool> playbackLost_{false};
  std::atomic<float> outputRms_{0.0f};
  std::unique_ptr<std::thread> decoderThread_;
  std::array<float, 2048> playbackScratch_{};
};

}  // namespace hams
