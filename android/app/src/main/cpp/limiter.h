// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <cmath>

namespace hams {

/**
 * Soft limiter: transparent below the knee, then bends smoothly towards the
 * ceiling. Value and slope are both continuous at the knee, so loud speech
 * rounds off instead of jumping.
 */
inline float softLimit(float sample) noexcept {
  constexpr float kKnee = 0.6f;
  constexpr float kCeiling = 0.89125f;
  const float magnitude = std::fabs(sample);
  if (magnitude <= kKnee) return sample;
  constexpr float kRange = kCeiling - kKnee;
  return std::copysign(kKnee + kRange * std::tanh((magnitude - kKnee) / kRange), sample);
}

}  // namespace hams
