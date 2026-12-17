#include "features/drop_indicator.h"

#include <cmath>
#include <cstdio>
#include <cstdlib>

namespace {

int g_failures = 0;

void Check(bool condition, const char* expr, int line) {
  if (!condition) {
    std::fprintf(stderr, "drop_indicator_test:%d: check failed: %s\n", line, expr);
    ++g_failures;
  }
}

#define CHECK(expr) Check(static_cast<bool>(expr), #expr, __LINE__)

bool Near(float a, float b) { return std::fabs(a - b) < 1e-4f; }

void TestRadius() {
  CHECK(Near(arbortab::DropStrokeRadius(34.f), 8.f));
  CHECK(Near(arbortab::DropStrokeRadius(16.f), 8.f));
  CHECK(Near(arbortab::DropStrokeRadius(12.f), 6.f));
}

void TestBeforeHalfAndFade() {
  const float width = 220.f;
  const float height = 34.f;
  const arbortab::DropGradientSegments before =
      arbortab::BuildDropGradientStroke(width, height, arbortab::DropIndicatorKind::kBefore);
  CHECK(before.count > 10);

  // First segment is the full-opacity top horizontal edge.
  const arbortab::DropStrokeSegment& top_bar = before.segments[0];
  CHECK(Near(top_bar.alpha, 1.f));
  CHECK(Near(top_bar.y1, 1.75f));
  CHECK(Near(top_bar.y2, 1.75f));
  CHECK(top_bar.x2 > top_bar.x1);

  float min_alpha = 1.f;
  for (size_t i = 0; i < before.count; ++i) {
    const arbortab::DropStrokeSegment& seg = before.segments[i];
    CHECK(seg.y1 >= 1.f && seg.y1 <= height / 2.f + 1e-4f);
    CHECK(seg.y2 >= 1.f && seg.y2 <= height / 2.f + 1e-4f);
    CHECK(seg.alpha > 0.f && seg.alpha <= 1.f);
    if (seg.alpha < min_alpha) {
      min_alpha = seg.alpha;
    }
  }
  // Gradient reaches near zero by the vertical midline.
  CHECK(min_alpha < 0.15f);
}

void TestAfterMirrorsBefore() {
  const float width = 220.f;
  const float height = 34.f;
  const arbortab::DropGradientSegments before =
      arbortab::BuildDropGradientStroke(width, height, arbortab::DropIndicatorKind::kBefore);
  const arbortab::DropGradientSegments after =
      arbortab::BuildDropGradientStroke(width, height, arbortab::DropIndicatorKind::kAfter);
  CHECK(before.count == after.count);
  for (size_t i = 0; i < before.count; ++i) {
    CHECK(Near(after.segments[i].x1, before.segments[i].x1));
    CHECK(Near(after.segments[i].x2, before.segments[i].x2));
    CHECK(Near(after.segments[i].y1, height - before.segments[i].y1));
    CHECK(Near(after.segments[i].y2, height - before.segments[i].y2));
    CHECK(Near(after.segments[i].alpha, before.segments[i].alpha));
    CHECK(after.segments[i].y1 >= height / 2.f - 1e-4f);
    CHECK(after.segments[i].y2 >= height / 2.f - 1e-4f);
  }
}

void TestCompactAndDegenerateRows() {
  const arbortab::DropGradientSegments compact =
      arbortab::BuildDropGradientStroke(180.f, 14.f, arbortab::DropIndicatorKind::kBefore);
  CHECK(compact.count > 0);
  for (size_t i = 0; i < compact.count; ++i) {
    CHECK(compact.segments[i].y1 <= 7.f + 1e-4f);
    CHECK(compact.segments[i].y2 <= 7.f + 1e-4f);
  }

  const arbortab::DropGradientSegments tiny =
      arbortab::BuildDropGradientStroke(3.f, 3.f, arbortab::DropIndicatorKind::kBefore);
  CHECK(tiny.count == 0);
}

}  // namespace

int main() {
  TestRadius();
  TestBeforeHalfAndFade();
  TestAfterMirrorsBefore();
  TestCompactAndDegenerateRows();
  if (g_failures > 0) {
    return EXIT_FAILURE;
  }
  std::puts("drop_indicator_test: ok");
  return EXIT_SUCCESS;
}
