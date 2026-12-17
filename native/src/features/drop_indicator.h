// Pure geometry and alpha gradient generation for before/after/blank drop indicators.
// Kept header-only and trivially destructible so UI paint hooks can use it inside SEH blocks.
#pragma once

#include <algorithm>
#include <array>
#include <cmath>
#include <cstddef>

namespace arbortab {

inline constexpr size_t kMaxDropSegments = 48;
inline constexpr float kDropStrokeWidth = 1.5f;

enum class DropIndicatorKind {
  kBefore,
  kAfter,
};

struct DropStrokeSegment {
  float x1 = 0.f;
  float y1 = 0.f;
  float x2 = 0.f;
  float y2 = 0.f;
  float alpha = 0.f;
};

struct DropGradientSegments {
  std::array<DropStrokeSegment, kMaxDropSegments> segments{};
  size_t count = 0;
};

inline float DropStrokeRadius(float height) {
  return height / 2.f < 8.f ? height / 2.f : 8.f;
}

inline DropGradientSegments BuildDropGradientStroke(float width, float height,
                                                    DropIndicatorKind kind,
                                                    float stroke = kDropStrokeWidth) {
  DropGradientSegments result;
  if (width <= 2.f + stroke || height <= 2.f + stroke || stroke <= 0.f) {
    return result;
  }

  const float half = stroke / 2.f;
  const float left = 1.f + half;
  const float top = 1.f + half;
  const float right = width - 1.f - half;
  const float radius = DropStrokeRadius(height);
  float inner_r = std::max(0.f, radius - half);
  inner_r = std::min(inner_r, (right - left) / 2.f);
  const float mid_y = height / 2.f;
  const float span = mid_y - top;
  if (span <= 0.001f) {
    return result;
  }

  const auto alpha_at = [top, span](float y) -> float {
    return std::clamp(1.f - (y - top) / span, 0.f, 1.f);
  };
  const auto push = [&result, kind, height](float x1, float y1, float x2, float y2, float alpha) {
    if (alpha <= 0.001f || result.count >= kMaxDropSegments) {
      return;
    }
    if (kind == DropIndicatorKind::kAfter) {
      y1 = height - y1;
      y2 = height - y2;
    }
    result.segments[result.count++] = DropStrokeSegment{x1, y1, x2, y2, alpha};
  };

  // Bright top (or mirrored bottom) edge across the straight run between the corners.
  const float bar_left = left + inner_r;
  const float bar_right = right - inner_r;
  if (bar_right > bar_left) {
    push(bar_left, top, bar_right, top, 1.f);
  }

  // Left and right rounded corners subdivided into short chords fading toward the midline.
  constexpr int kCornerSteps = 8;
  constexpr float kHalfPi = 1.5707963267948966f;
  if (inner_r > 0.f) {
    const float cy = top + inner_r;
    for (int i = 0; i < kCornerSteps; ++i) {
      const float t0 = kHalfPi * static_cast<float>(i) / static_cast<float>(kCornerSteps);
      const float t1 = kHalfPi * static_cast<float>(i + 1) / static_cast<float>(kCornerSteps);
      const float s0 = std::sin(t0);
      const float c0 = std::cos(t0);
      const float s1 = std::sin(t1);
      const float c1 = std::cos(t1);

      float ly0 = cy - inner_r * c0;
      float ly1 = cy - inner_r * c1;
      if (ly0 >= mid_y) {
        continue;
      }
      float lx0 = bar_left - inner_r * s0;
      float lx1 = bar_left - inner_r * s1;
      float rx0 = bar_right + inner_r * s0;
      float rx1 = bar_right + inner_r * s1;
      if (ly1 > mid_y && ly1 > ly0) {
        const float ratio = (mid_y - ly0) / (ly1 - ly0);
        lx1 = lx0 + (lx1 - lx0) * ratio;
        rx1 = rx0 + (rx1 - rx0) * ratio;
        ly1 = mid_y;
      }
      const float alpha = alpha_at((ly0 + ly1) * 0.5f);
      push(lx0, ly0, lx1, ly1, alpha);
      push(rx0, ly0, rx1, ly1, alpha);
    }
  }

  // Left and right vertical sides fading down to 0 at the vertical midline.
  const float side_top = top + inner_r;
  if (side_top < mid_y) {
    constexpr int kSideSteps = 6;
    for (int i = 0; i < kSideSteps; ++i) {
      const float y0 = side_top + (mid_y - side_top) * static_cast<float>(i) / kSideSteps;
      const float y1 = side_top + (mid_y - side_top) * static_cast<float>(i + 1) / kSideSteps;
      const float alpha = alpha_at((y0 + y1) * 0.5f);
      push(left, y0, left, y1, alpha);
      push(right, y0, right, y1, alpha);
    }
  }

  return result;
}

}  // namespace arbortab
