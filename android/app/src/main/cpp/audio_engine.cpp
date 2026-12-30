// SPDX-License-Identifier: GPL-3.0-or-later
#include "audio_engine.h"
#include "limiter.h"

#include <android/log.h>
#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <cstring>
#include <thread>
#include <utility>

namespace hams {

namespace {
constexpr const char* kLogTag = "Hams";
}

bool FloatRing::push(const float* input, uint32_t count) noexcept {
  const auto write = write_.load(std::memory_order_relaxed);
  const auto read = read_.load(std::memory_order_acquire);
  if (count > kFrames - (write - read)) return false;
  for (uint32_t i = 0; i < count; ++i) data_[(write + i) % kFrames] = input[i];
  write_.store(write + count, std::memory_order_release);
  return true;
}

uint32_t FloatRing::pop(float* output, uint32_t count) noexcept {
  const auto read = read_.load(std::memory_order_relaxed);
  const auto write = write_.load(std::memory_order_acquire);
  const auto available = std::min(count, write - read);
  for (uint32_t i = 0; i < available; ++i) output[i] = data_[(read + i) % kFrames];
  read_.store(read + available, std::memory_order_release);
  return available;
}

bool FrameRing::push(const uint8_t* input, uint32_t count, FrameKind kind) noexcept {
  if (count > kMaxFrame || (count == 0) != (kind == FrameKind::kConceal)) return false;
  const auto write = write_.load(std::memory_order_relaxed);
  const auto read = read_.load(std::memory_order_acquire);
  if (write - read >= kSlots) return false;
  const auto slot = write % kSlots;
  if (count > 0) std::memcpy(data_[slot].data(), input, count);
  kinds_[slot] = kind;
  sizes_[slot] = static_cast<uint16_t>(count);
  write_.store(write + 1, std::memory_order_release);
  return true;
}

uint32_t FrameRing::pop(uint8_t* output, uint32_t maxCount) noexcept {
  uint32_t size = 0;
  FrameKind kind = FrameKind::kNormal;
  return popEntry(output, maxCount, size, kind) ? size : 0;
}

bool FrameRing::popEntry(uint8_t* output, uint32_t maxCount, uint32_t& size,
                         FrameKind& kind) noexcept {
  const auto read = read_.load(std::memory_order_relaxed);
  const auto write = write_.load(std::memory_order_acquire);
  if (read == write) return false;
  const auto slot = read % kSlots;
  size = std::min<uint32_t>(sizes_[slot], maxCount);
  kind = kinds_[slot];
  std::memcpy(output, data_[slot].data(), size);
  read_.store(read + 1, std::memory_order_release);
  return true;
}

AudioEngine::~AudioEngine() {
  stop();
  stopPlayback();
}

bool AudioEngine::startCapture(int32_t deviceId) {
  std::lock_guard<std::mutex> lock(lifecycleMutex_);
  stopLocked();
  inputRms_.store(0.0f, std::memory_order_release);
  int error = OPUS_OK;
  encoder_.reset(opus_encoder_create(48000, 1, OPUS_APPLICATION_VOIP, &error));
  if (!encoder_ || error != OPUS_OK) {
    __android_log_print(ANDROID_LOG_ERROR, kLogTag,
                        "[native] opus_encoder_create failed: %d", error);
    encoder_.reset();
    return false;
  }
  opus_encoder_ctl(encoder_.get(), OPUS_SET_BITRATE(32000));
  opus_encoder_ctl(encoder_.get(), OPUS_SET_VBR(1));
  opus_encoder_ctl(encoder_.get(), OPUS_SET_VBR_CONSTRAINT(1));
  opus_encoder_ctl(encoder_.get(), OPUS_SET_COMPLEXITY(6));
  opus_encoder_ctl(encoder_.get(), OPUS_SET_INBAND_FEC(1));
  opus_encoder_ctl(encoder_.get(), OPUS_SET_PACKET_LOSS_PERC(10));
  opus_encoder_ctl(encoder_.get(), OPUS_SET_DTX(0));
  ring_.reset();
  encoded_.reset();
  oboe::AudioStreamBuilder builder;
  builder.setDirection(oboe::Direction::Input)
      ->setFormat(oboe::AudioFormat::Float)
      ->setChannelCount(1)
      ->setSampleRate(48000)
      ->setFormatConversionAllowed(true)
      ->setChannelConversionAllowed(true)
      ->setSampleRateConversionQuality(oboe::SampleRateConversionQuality::Medium)
      ->setPerformanceMode(oboe::PerformanceMode::LowLatency)
      ->setSharingMode(oboe::SharingMode::Shared)
      ->setInputPreset(oboe::InputPreset::VoiceRecognition)
      ->setDeviceId(deviceId)
      ->setDataCallback(this)
      ->setErrorCallback(this);
  oboe::Result openResult = builder.openStream(input_);
  if (openResult != oboe::Result::OK || !input_) {
    input_.reset();
    // Some devices do not expose a low-latency path; use the normal shared path.
    builder.setPerformanceMode(oboe::PerformanceMode::None)
        ->setBufferCapacityInFrames(480 * 8);
    openResult = builder.openStream(input_);
    if (openResult != oboe::Result::OK || !input_) {
      input_.reset();
      builder.setInputPreset(oboe::InputPreset::Generic)
          ->setDeviceId(oboe::kUnspecified);
      openResult = builder.openStream(input_);
      if (openResult != oboe::Result::OK || !input_) {
        __android_log_print(ANDROID_LOG_ERROR, kLogTag,
                            "[native] openStream(input) failed: %d",
                            static_cast<int>(openResult));
        input_.reset();
        encoder_.reset();
        return false;
      }
    }
  }
  muted_.store(false, std::memory_order_release);
  ptt_.store(true, std::memory_order_release);
  running_.store(true, std::memory_order_release);
  encoderThread_ = std::make_unique<std::thread>(&AudioEngine::encodeLoop, this);
  const oboe::Result startResult = input_->requestStart();
  if (startResult != oboe::Result::OK) {
    __android_log_print(ANDROID_LOG_ERROR, kLogTag,
                        "[native] input requestStart failed: %d",
                        static_cast<int>(startResult));
    stopLocked();
    return false;
  }
  return true;
}

void AudioEngine::stop() noexcept {
  std::lock_guard<std::mutex> lock(lifecycleMutex_);
  stopLocked();
}

void AudioEngine::stopLocked() noexcept {
  running_.store(false, std::memory_order_release);
  inputRms_.store(0.0f, std::memory_order_release);
  if (input_) input_->requestStop();
  if (encoderThread_ && encoderThread_->joinable()) encoderThread_->join();
  encoderThread_.reset();
  if (input_) input_->close();
  input_.reset();
  encoder_.reset();
  ring_.reset();
  encoded_.reset();
}

bool AudioEngine::startPlayback(int32_t deviceId) {
  std::lock_guard<std::mutex> lock(lifecycleMutex_);
  stopPlaybackLocked();
  outputRms_.store(0.0f, std::memory_order_release);
  playbackLost_.store(false, std::memory_order_release);
  int error = OPUS_OK;
  decoder_.reset(opus_decoder_create(48000, 1, &error));
  if (!decoder_ || error != OPUS_OK) {
    __android_log_print(ANDROID_LOG_ERROR, kLogTag,
                        "[native] opus_decoder_create failed: %d", error);
    decoder_.reset();
    return false;
  }
  playbackEncoded_.reset();
  playbackPcm_.reset();
  oboe::AudioStreamBuilder builder;
  builder.setDirection(oboe::Direction::Output)
      ->setFormat(oboe::AudioFormat::Float)
      ->setChannelCount(2)
      ->setSampleRate(48000)
      ->setFormatConversionAllowed(true)
      ->setChannelConversionAllowed(true)
      ->setSampleRateConversionQuality(oboe::SampleRateConversionQuality::Medium)
      ->setPerformanceMode(oboe::PerformanceMode::LowLatency)
      ->setSharingMode(oboe::SharingMode::Shared)
      ->setDeviceId(deviceId)
      ->setDataCallback(this)
      ->setErrorCallback(this);
  oboe::Result openResult = builder.openStream(output_);
  if (openResult != oboe::Result::OK || !output_) {
    output_.reset();
    builder.setPerformanceMode(oboe::PerformanceMode::None)
        ->setBufferCapacityInFrames(480 * 8);
    openResult = builder.openStream(output_);
    if (openResult != oboe::Result::OK || !output_) {
      __android_log_print(ANDROID_LOG_ERROR, kLogTag,
                          "[native] openStream(output) failed: %d",
                          static_cast<int>(openResult));
      output_.reset();
      decoder_.reset();
      return false;
    }
  }
  playbackRunning_.store(true, std::memory_order_release);
  decoderThread_ = std::make_unique<std::thread>(&AudioEngine::decodeLoop, this);
  const oboe::Result startResult = output_->requestStart();
  if (startResult != oboe::Result::OK) {
    __android_log_print(ANDROID_LOG_ERROR, kLogTag,
                        "[native] output requestStart failed: %d",
                        static_cast<int>(startResult));
    stopPlaybackLocked();
    return false;
  }
  return true;
}

void AudioEngine::stopPlayback() noexcept {
  std::lock_guard<std::mutex> lock(lifecycleMutex_);
  stopPlaybackLocked();
}

void AudioEngine::stopPlaybackLocked() noexcept {
  playbackRunning_.store(false, std::memory_order_release);
  outputRms_.store(0.0f, std::memory_order_release);
  playbackLost_.store(false, std::memory_order_release);
  if (output_) output_->requestStop();
  if (decoderThread_ && decoderThread_->joinable()) decoderThread_->join();
  decoderThread_.reset();
  if (output_) output_->close();
  output_.reset();
  decoder_.reset();
  playbackEncoded_.reset();
  playbackPcm_.reset();
}

void AudioEngine::onErrorAfterClose(oboe::AudioStream* stream, oboe::Result) {
  // Never reopen here: the session engine must first confirm that an allowed
  // headphone route still exists.
  if (stream != nullptr && stream->getDirection() == oboe::Direction::Output) {
    playbackLost_.store(true, std::memory_order_release);
  }
}

oboe::DataCallbackResult AudioEngine::onAudioReady(oboe::AudioStream* stream, void* audioData,
                                                    int32_t numFrames) noexcept {
  if (audioData == nullptr || numFrames <= 0) {
    return oboe::DataCallbackResult::Continue;
  }
  if (stream == output_.get()) {
    const uint32_t wanted =
        std::min<uint32_t>(static_cast<uint32_t>(numFrames), playbackScratch_.size());
    const uint32_t got = playbackPcm_.pop(playbackScratch_.data(), wanted);
    float* out = static_cast<float*>(audioData);
    double energy = 0.0;
    for (int32_t i = 0; i < numFrames; ++i) {
      const float sample = i < static_cast<int32_t>(got) ? playbackScratch_[i] : 0.0f;
      out[i * 2] = sample;
      out[i * 2 + 1] = sample;
      energy += static_cast<double>(sample) * sample;
    }
    outputRms_.store(
        static_cast<float>(std::sqrt(energy / numFrames)),
        std::memory_order_release);
    return oboe::DataCallbackResult::Continue;
  }
  if (stream == input_.get()) {
    const float* input = static_cast<const float*>(audioData);
    double energy = 0.0;
    for (int32_t i = 0; i < numFrames; ++i) {
      energy += static_cast<double>(input[i]) * input[i];
    }
    inputRms_.store(
        static_cast<float>(std::sqrt(energy / numFrames)),
        std::memory_order_release);
    if (!muted_.load(std::memory_order_acquire) &&
        ptt_.load(std::memory_order_acquire)) {
      ring_.push(input, static_cast<uint32_t>(numFrames));
    }
  }
  return oboe::DataCallbackResult::Continue;
}

void AudioEngine::encodeLoop() {
  std::array<float, 960> frame{};
  std::array<unsigned char, 4000> encoded{};
  const uint32_t frameSize = static_cast<uint32_t>(frame.size());
  uint32_t frameFill = 0;
  float previousInput = 0.0f;
  float previousOutput = 0.0f;
  float noiseFloor = 0.0025f;
  while (running_.load(std::memory_order_acquire)) {
    const uint32_t popped =
        ring_.pop(frame.data() + frameFill, frameSize - frameFill);
    if (popped == 0) {
      std::this_thread::sleep_for(std::chrono::milliseconds(2));
      continue;
    }
    frameFill += popped;
    if (frameFill < frameSize) continue;
    frameFill = 0;
    if (noiseReduction_.load(std::memory_order_acquire)) {
      for (float& sample : frame) {
        const float filtered = sample - previousInput + 0.995f * previousOutput;
        previousInput = sample;
        previousOutput = filtered;
        const float magnitude = std::fabs(filtered);
        noiseFloor += (magnitude - noiseFloor) * (magnitude < noiseFloor ? 0.02f : 0.0005f);
        const float reduction = std::max(0.0f, magnitude - noiseFloor * 1.5f);
        const float denoised = magnitude > 1e-6f
            ? filtered * (reduction / magnitude)
            : 0.0f;
        // Keep 20% of the dry signal to avoid a processed or gated voice.
        sample = 0.8f * denoised + 0.2f * filtered;
      }
    }
    const int encodedBytes = opus_encode_float(
        encoder_.get(), frame.data(), 960, encoded.data(),
        static_cast<opus_int32>(encoded.size()));
    if (encodedBytes > 0) {
      encoded_.push(encoded.data(), static_cast<uint32_t>(encodedBytes));
    }
  }
}

void AudioEngine::decodeLoop() {
  std::array<unsigned char, FrameRing::kMaxFrame> frame{};
  std::array<float, 960> pcm{};
  float levelerGain = 1.0f;
  while (playbackRunning_.load(std::memory_order_acquire)) {
    uint32_t size = 0;
    FrameKind kind = FrameKind::kNormal;
    if (!playbackEncoded_.popEntry(frame.data(), frame.size(), size, kind)) {
      std::this_thread::sleep_for(std::chrono::milliseconds(2));
      continue;
    }
    const int decoded = opus_decode_float(
        decoder_.get(), kind == FrameKind::kConceal ? nullptr : frame.data(),
        static_cast<opus_int32>(size), pcm.data(), static_cast<int>(pcm.size()),
        kind == FrameKind::kRecover ? 1 : 0);
    if (decoded > 0) {
      double energy = 0.0;
      for (int i = 0; i < decoded; ++i) {
        energy += static_cast<double>(pcm[i]) * pcm[i];
      }
      const float rms = static_cast<float>(std::sqrt(energy / decoded));
      constexpr float kGateRms = 0.001778f;
      constexpr float kTargetRms = 0.1259f;
      constexpr float kMaxLevelerGain = 15.85f;
      if (rms >= kGateRms) {
        const float targetGain =
            std::clamp(kTargetRms / rms, 1.0f, kMaxLevelerGain);
        const float timeConstantMs = targetGain < levelerGain ? 50.0f : 800.0f;
        const float alpha = 1.0f - std::exp(
            -static_cast<float>(decoded) / (timeConstantMs * 48.0f));
        levelerGain += (targetGain - levelerGain) * alpha;
      }
      const float boost = boost_.load(std::memory_order_acquire);
      for (int i = 0; i < decoded; ++i) pcm[i] = softLimit(pcm[i] * levelerGain * boost);
      playbackPcm_.push(pcm.data(), static_cast<uint32_t>(decoded));
    }
  }
}

}  // namespace hams
