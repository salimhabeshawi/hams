// SPDX-License-Identifier: GPL-3.0-or-later
// Host test: c++ -std=c++20 limiter_test.cpp -o limiter_test && ./limiter_test
#include "../../main/cpp/limiter.h"

#include <cstdio>

int main() {
  constexpr float kStep = 0.0001f;
  float previous = hams::softLimit(0.0f);
  for (int i = 1; i <= 100000; ++i) {
    const float input = static_cast<float>(i) * kStep;
    const float output = hams::softLimit(input);
    const bool monotonic = output >= previous;
    const bool continuous = output - previous <= kStep * 1.5f;
    const bool bounded = output <= 0.89126f && output <= input + 1e-6f;
    const bool symmetric = hams::softLimit(-input) == -output;
    if (!monotonic || !continuous || !bounded || !symmetric) {
      std::printf("limiter failed at %f: %f -> %f\n", input, previous, output);
      return 1;
    }
    previous = output;
  }
  std::puts("limiter ok");
  return 0;
}
