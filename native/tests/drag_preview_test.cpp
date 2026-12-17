#include "features/drag_preview_layout.h"

#include <cstdio>
#include <cstdlib>

namespace {

int g_failures = 0;

void Check(bool condition, const char* expr, int line) {
  if (!condition) {
    std::fprintf(stderr, "drag_preview_test:%d: check failed: %s\n", line, expr);
    ++g_failures;
  }
}

#define CHECK(expr) Check(static_cast<bool>(expr), #expr, __LINE__)

void TestDpiScaling() {
  CHECK(arbortab::ScaleDipToPx(16, 96) == 16);
  CHECK(arbortab::ScaleDipToPx(16, 144) == 24);
  CHECK(arbortab::ScaleDipToPx(16, 192) == 32);
  // Floors below 96 DPI should clamp to 96.
  CHECK(arbortab::ScaleDipToPx(16, 0) == 16);
  CHECK(arbortab::ScaleDipToPx(16, 72) == 16);
}

void TestBadgeText() {
  CHECK(arbortab::FormatDescendantBadge(0).empty());
  CHECK(arbortab::FormatDescendantBadge(-3).empty());
  CHECK(arbortab::FormatDescendantBadge(1) == "+1");
  CHECK(arbortab::FormatDescendantBadge(12) == "+12");
}

void TestCardWidth() {
  // Short title without badge clamps to min width.
  CHECK(arbortab::ComputePreviewCardWidthDip(10, 0, false) == arbortab::kPreviewMinWidthDip);
  // Very long title clamps to max width.
  CHECK(arbortab::ComputePreviewCardWidthDip(500, 30, true) == arbortab::kPreviewMaxWidthDip);
  // Medium title with badge grows to accommodate badge.
  const int without_badge = arbortab::ComputePreviewCardWidthDip(110, 0, false);
  const int with_badge = arbortab::ComputePreviewCardWidthDip(110, 26, true);
  CHECK(with_badge > without_badge);
}

void TestWindowPosition() {
  const arbortab::PreviewRect work{0, 0, 1920, 1040};
  const arbortab::PreviewPoint normal =
      arbortab::ComputePreviewWindowPos(200, 300, 200, 32, work, 96);
  CHECK(normal.x == 200 + arbortab::kPreviewCursorOffsetXDip);
  CHECK(normal.y == 300 + arbortab::kPreviewCursorOffsetYDip);

  // High DPI scales cursor offset.
  const arbortab::PreviewPoint hidpi =
      arbortab::ComputePreviewWindowPos(200, 300, 300, 48, work, 144);
  CHECK(hidpi.x == 200 + arbortab::ScaleDipToPx(arbortab::kPreviewCursorOffsetXDip, 144));
  CHECK(hidpi.y == 300 + arbortab::ScaleDipToPx(arbortab::kPreviewCursorOffsetYDip, 144));

  // Near bottom-right edge clamps inside monitor work area.
  const arbortab::PreviewPoint clamped =
      arbortab::ComputePreviewWindowPos(1900, 1030, 200, 32, work, 96);
  CHECK(clamped.x == 1920 - 200);
  CHECK(clamped.y == 1040 - 32);
}

void TestThemeColors() {
  const arbortab::PreviewThemeColors light =
      arbortab::ComputePreviewThemeColors(0xFF0B57D0u, 0xFF1F1F1Fu, 0xFF474747u);
  CHECK(!light.is_dark);
  CHECK(light.background == 0xFFFFFFFFu);

  const arbortab::PreviewThemeColors dark =
      arbortab::ComputePreviewThemeColors(0xFFA8C7FAu, 0xFFE3E3E3u, 0xFF9AA0A6u);
  CHECK(dark.is_dark);
  CHECK(dark.background == 0xFF292A2Du);
}

}  // namespace

int main() {
  TestDpiScaling();
  TestBadgeText();
  TestCardWidth();
  TestWindowPosition();
  TestThemeColors();
  if (g_failures > 0) {
    return EXIT_FAILURE;
  }
  std::puts("drag_preview_test: ok");
  return EXIT_SUCCESS;
}
