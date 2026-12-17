// Pure layout, DPI, badge formatting, and theme colour helpers for the drag preview window.
// Kept free of Win32 GUI/GDI+ dependencies so it can be unit tested directly.
#pragma once

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <string>

namespace arbortab {

inline constexpr int kPreviewHeightDip = 32;
inline constexpr int kPreviewMinWidthDip = 120;
inline constexpr int kPreviewMaxWidthDip = 240;
inline constexpr int kPreviewPadXDip = 10;
inline constexpr int kPreviewIconSizeDip = 16;
inline constexpr int kPreviewGapDip = 8;
inline constexpr int kPreviewBadgeMinWidthDip = 22;
inline constexpr int kPreviewBadgeHeightDip = 18;
inline constexpr int kPreviewBadgePadXDip = 6;
inline constexpr int kPreviewCursorOffsetXDip = 14;
inline constexpr int kPreviewCursorOffsetYDip = 18;
inline constexpr int kPreviewRadiusDip = 8;

struct PreviewRect {
  int left = 0;
  int top = 0;
  int right = 0;
  int bottom = 0;
};

struct PreviewPoint {
  int x = 0;
  int y = 0;
};

struct PreviewThemeColors {
  bool is_dark = false;
  uint32_t background = 0;
  uint32_t border = 0;
  uint32_t text = 0;
  uint32_t icon_fallback = 0;
  uint32_t badge_background = 0;
  uint32_t badge_text = 0;
};

inline int ScaleDipToPx(int dip, uint32_t dpi) {
  const uint32_t effective = std::max<uint32_t>(96, dpi);
  return static_cast<int>(std::lround(static_cast<double>(dip) * effective / 96.0));
}

inline std::string FormatDescendantBadge(int descendant_count) {
  if (descendant_count <= 0) {
    return {};
  }
  return "+" + std::to_string(descendant_count);
}

inline int ComputePreviewCardWidthDip(int title_width_dip, int badge_width_dip, bool has_badge) {
  int width = kPreviewPadXDip + kPreviewIconSizeDip + kPreviewGapDip +
              std::max(0, title_width_dip) + kPreviewPadXDip;
  if (has_badge) {
    width += kPreviewGapDip + std::max(kPreviewBadgeMinWidthDip, badge_width_dip);
  }
  return std::clamp(width, kPreviewMinWidthDip, kPreviewMaxWidthDip);
}

inline PreviewPoint ComputePreviewWindowPos(int cursor_x_px, int cursor_y_px, int width_px,
                                            int height_px, const PreviewRect& work_area_px,
                                            uint32_t dpi) {
  PreviewPoint pos{
      cursor_x_px + ScaleDipToPx(kPreviewCursorOffsetXDip, dpi),
      cursor_y_px + ScaleDipToPx(kPreviewCursorOffsetYDip, dpi),
  };
  if (work_area_px.right > work_area_px.left && work_area_px.bottom > work_area_px.top) {
    const int max_x = std::max(work_area_px.left, work_area_px.right - width_px);
    const int max_y = std::max(work_area_px.top, work_area_px.bottom - height_px);
    pos.x = std::clamp(pos.x, work_area_px.left, max_x);
    pos.y = std::clamp(pos.y, work_area_px.top, max_y);
  }
  return pos;
}

inline PreviewThemeColors ComputePreviewThemeColors(uint32_t accent_argb,
                                                    uint32_t on_surface_argb,
                                                    uint32_t on_surface_subtle_argb) {
  const uint32_t r = (on_surface_argb >> 16) & 0xFFu;
  const uint32_t g = (on_surface_argb >> 8) & 0xFFu;
  const uint32_t b = on_surface_argb & 0xFFu;
  const uint32_t luminance = (r * 299u + g * 587u + b * 114u) / 1000u;
  const bool dark = luminance >= 128u;
  const uint32_t text_opaque = 0xFF000000u | (on_surface_argb & 0x00FFFFFFu);
  const uint32_t subtle_opaque = 0xFF000000u | (on_surface_subtle_argb & 0x00FFFFFFu);
  const uint32_t accent_rgb = accent_argb & 0x00FFFFFFu;

  PreviewThemeColors colors;
  colors.is_dark = dark;
  colors.background = dark ? 0xFF292A2Du : 0xFFFFFFFFu;
  colors.border = (dark ? 0x38000000u : 0x26000000u) | (on_surface_argb & 0x00FFFFFFu);
  colors.text = text_opaque;
  colors.icon_fallback = subtle_opaque;
  colors.badge_background = ((dark ? 0x45u : 0x26u) << 24) | accent_rgb;
  colors.badge_text = text_opaque;
  return colors;
}

}  // namespace arbortab
