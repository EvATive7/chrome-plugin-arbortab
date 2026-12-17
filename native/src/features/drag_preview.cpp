#include "features/drag_preview.h"

#include <algorithm>
#include <cstring>

// <gdiplus.h> relies on unqualified min/max when compiled with NOMINMAX.
using std::max;
using std::min;
#include <objidl.h>
#include <gdiplus.h>

#include "core/log.h"
#include "features/drag_preview_layout.h"

namespace arbortab {
namespace {

constexpr wchar_t kPreviewClassName[] = L"ArborTabDragPreview";
constexpr BYTE kPreviewWindowAlpha = 232;  // ~91% opacity so rows underneath remain subtly visible

using GetDpiForMonitorFn = HRESULT(WINAPI*)(HMONITOR monitor, int dpi_type, UINT* dpi_x,
                                            UINT* dpi_y);

struct PreviewWindowState {
  HWND hwnd = nullptr;
  DWORD thread_id = 0;
  uint32_t dpi = 96;
  int width_px = 0;
  int height_px = 0;
  bool gdiplus_ready = false;
  ULONG_PTR gdiplus_token = 0;
  DragPreviewContent content;
};

PreviewWindowState g_preview;

uint32_t DpiAtPoint(POINT point, PreviewRect& work_area) {
  work_area = PreviewRect{};
  HMONITOR monitor = MonitorFromPoint(point, MONITOR_DEFAULTTONEAREST);
  if (monitor) {
    MONITORINFO mi{};
    mi.cbSize = sizeof(mi);
    if (GetMonitorInfoW(monitor, &mi)) {
      work_area = PreviewRect{mi.rcWork.left, mi.rcWork.top, mi.rcWork.right, mi.rcWork.bottom};
    }
    static GetDpiForMonitorFn get_dpi = []() -> GetDpiForMonitorFn {
      HMODULE shcore = LoadLibraryW(L"shcore.dll");
      return shcore ? reinterpret_cast<GetDpiForMonitorFn>(
                          GetProcAddress(shcore, "GetDpiForMonitor"))
                    : nullptr;
    }();
    if (get_dpi) {
      UINT dpi_x = 0;
      UINT dpi_y = 0;
      // MDT_EFFECTIVE_DPI == 0
      if (SUCCEEDED(get_dpi(monitor, 0, &dpi_x, &dpi_y)) && dpi_x >= 96) {
        return dpi_x;
      }
    }
  }
  const UINT sys_dpi = GetDpiForSystem();
  return sys_dpi >= 96 ? sys_dpi : 96;
}

bool EnsureGdiPlus() {
  if (g_preview.gdiplus_ready) {
    return true;
  }
  Gdiplus::GdiplusStartupInput input;
  if (Gdiplus::GdiplusStartup(&g_preview.gdiplus_token, &input, nullptr) != Gdiplus::Ok) {
    ARB_WARN("GdiplusStartup failed for drag preview");
    return false;
  }
  g_preview.gdiplus_ready = true;
  return true;
}

bool EnsureWindowClass() {
  static bool registered = false;
  if (registered) {
    return true;
  }
  WNDCLASSEXW cls{};
  cls.cbSize = sizeof(cls);
  cls.lpfnWndProc = &DefWindowProcW;
  cls.hInstance = GetModuleHandleW(nullptr);
  cls.lpszClassName = kPreviewClassName;
  if (!RegisterClassExW(&cls) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS) {
    ARB_WARN("RegisterClassExW(%ls) failed: %lu", kPreviewClassName, GetLastError());
    return false;
  }
  registered = true;
  return true;
}

Gdiplus::Color ArgbColor(uint32_t argb) {
  return Gdiplus::Color(static_cast<BYTE>(argb >> 24), static_cast<BYTE>((argb >> 16) & 0xFFu),
                        static_cast<BYTE>((argb >> 8) & 0xFFu), static_cast<BYTE>(argb & 0xFFu));
}

void AddRoundRectPath(Gdiplus::GraphicsPath& path, Gdiplus::REAL x, Gdiplus::REAL y,
                      Gdiplus::REAL width, Gdiplus::REAL height, Gdiplus::REAL radius) {
  const Gdiplus::REAL d = (std::min)(width, (std::min)(height, radius * 2.f));
  if (d <= 0.f) {
    path.AddRectangle(Gdiplus::RectF(x, y, width, height));
    return;
  }
  path.AddArc(x, y, d, d, 180.f, 90.f);
  path.AddArc(x + width - d, y, d, d, 270.f, 90.f);
  path.AddArc(x + width - d, y + height - d, d, d, 0.f, 90.f);
  path.AddArc(x, y + height - d, d, d, 90.f, 90.f);
  path.CloseFigure();
}

void DrawDefaultFavicon(Gdiplus::Graphics& g, float x, float y, float size, uint32_t color) {
  const float stroke = (std::max)(1.f, size / 12.f);
  Gdiplus::Pen pen(ArgbColor(color), stroke);
  const float inset = stroke * 0.75f;
  const float box = size - inset * 2.f;
  const float cx = x + size / 2.f;
  const float cy = y + size / 2.f;
  // Clean globe glyph matching Chrome's fallback tab icon.
  g.DrawEllipse(&pen, x + inset, y + inset, box, box);
  g.DrawEllipse(&pen, cx - box * 0.24f, y + inset, box * 0.48f, box);
  g.DrawLine(&pen, x + inset + 0.5f, cy, x + size - inset - 0.5f, cy);
}

bool TryDrawFaviconBytes(Gdiplus::Graphics& g, const std::vector<uint8_t>& bytes, float x, float y,
                         float size) {
  if (bytes.empty()) {
    return false;
  }
  HGLOBAL mem = GlobalAlloc(GMEM_MOVEABLE, bytes.size());
  if (!mem) {
    return false;
  }
  void* locked = GlobalLock(mem);
  if (!locked) {
    GlobalFree(mem);
    return false;
  }
  memcpy(locked, bytes.data(), bytes.size());
  GlobalUnlock(mem);

  IStream* stream = nullptr;
  if (FAILED(CreateStreamOnHGlobal(mem, TRUE, &stream)) || !stream) {
    GlobalFree(mem);
    return false;
  }
  Gdiplus::Bitmap bitmap(stream, FALSE);
  stream->Release();
  if (bitmap.GetLastStatus() != Gdiplus::Ok || bitmap.GetWidth() == 0 || bitmap.GetHeight() == 0) {
    return false;
  }
  g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
  g.DrawImage(&bitmap, Gdiplus::RectF(x, y, size, size));
  return true;
}

std::wstring MakeUiFontFamily() {
  NONCLIENTMETRICSW ncm{};
  ncm.cbSize = sizeof(ncm);
  if (SystemParametersInfoW(SPI_GETNONCLIENTMETRICS, sizeof(ncm), &ncm, 0) &&
      ncm.lfMessageFont.lfFaceName[0] != L'\0') {
    return ncm.lfMessageFont.lfFaceName;
  }
  return L"Segoe UI";
}

bool RenderAndPositionPreview(POINT cursor, const PreviewRect& work_area, uint32_t dpi) {
  if (!g_preview.hwnd || !EnsureGdiPlus()) {
    return false;
  }

  const std::wstring font_name = MakeUiFontFamily();
  const Gdiplus::REAL title_font_px = static_cast<Gdiplus::REAL>(ScaleDipToPx(12, dpi));
  const Gdiplus::REAL badge_font_px = static_cast<Gdiplus::REAL>(ScaleDipToPx(11, dpi));
  Gdiplus::FontFamily family(font_name.c_str());
  Gdiplus::Font title_font(&family, title_font_px, Gdiplus::FontStyleRegular, Gdiplus::UnitPixel);
  Gdiplus::Font badge_font(&family, badge_font_px, Gdiplus::FontStyleBold, Gdiplus::UnitPixel);

  const std::wstring title_w(g_preview.content.title.begin(), g_preview.content.title.end());
  const std::string badge_utf8 = FormatDescendantBadge(g_preview.content.descendant_count);
  const std::wstring badge_w(badge_utf8.begin(), badge_utf8.end());
  const bool has_badge = !badge_w.empty();

  // Measure title and badge using a temporary 1x1 DC before allocating the exact card DIB.
  HDC screen_dc = GetDC(nullptr);
  HDC measure_dc = CreateCompatibleDC(screen_dc);
  int title_width_dip = 0;
  int badge_width_dip = 0;
  if (measure_dc) {
    Gdiplus::Graphics mg(measure_dc);
    mg.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAliasGridFit);
    Gdiplus::StringFormat measure_fmt(Gdiplus::StringFormat::GenericTypographic());
    measure_fmt.SetFormatFlags(Gdiplus::StringFormatFlagsNoWrap |
                               Gdiplus::StringFormatFlagsMeasureTrailingSpaces);
    Gdiplus::RectF box;
    if (!title_w.empty()) {
      mg.MeasureString(title_w.c_str(), static_cast<INT>(title_w.size()), &title_font,
                       Gdiplus::PointF(0.f, 0.f), &measure_fmt, &box);
      title_width_dip = static_cast<int>(std::ceil(box.Width * 96.0 / dpi));
    }
    if (has_badge) {
      mg.MeasureString(badge_w.c_str(), static_cast<INT>(badge_w.size()), &badge_font,
                       Gdiplus::PointF(0.f, 0.f), &measure_fmt, &box);
      badge_width_dip =
          static_cast<int>(std::ceil(box.Width * 96.0 / dpi)) + kPreviewBadgePadXDip * 2;
    }
    DeleteDC(measure_dc);
  }
  if (screen_dc) {
    ReleaseDC(nullptr, screen_dc);
  }

  const int width_dip = ComputePreviewCardWidthDip(title_width_dip, badge_width_dip, has_badge);
  const int width_px = ScaleDipToPx(width_dip, dpi);
  const int height_px = ScaleDipToPx(kPreviewHeightDip, dpi);

  BITMAPINFO bmi{};
  bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bmi.bmiHeader.biWidth = width_px;
  bmi.bmiHeader.biHeight = -height_px;  // top-down
  bmi.bmiHeader.biPlanes = 1;
  bmi.bmiHeader.biBitCount = 32;
  bmi.bmiHeader.biCompression = BI_RGB;

  void* bits = nullptr;
  HDC mem_dc = CreateCompatibleDC(nullptr);
  HBITMAP dib = mem_dc ? CreateDIBSection(mem_dc, &bmi, DIB_RGB_COLORS, &bits, nullptr, 0) : nullptr;
  if (!mem_dc || !dib || !bits) {
    if (dib) DeleteObject(dib);
    if (mem_dc) DeleteDC(mem_dc);
    return false;
  }
  HGDIOBJ old_bmp = SelectObject(mem_dc, dib);
  memset(bits, 0, static_cast<size_t>(width_px) * static_cast<size_t>(height_px) * 4u);

  const PreviewThemeColors colors = ComputePreviewThemeColors(
      g_preview.content.accent, g_preview.content.ink.on_surface,
      g_preview.content.ink.on_surface_subtle);

  {
    Gdiplus::Graphics g(mem_dc);
    g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
    g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);
    g.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAliasGridFit);

    const float w = static_cast<float>(width_px);
    const float h = static_cast<float>(height_px);
    const float radius = static_cast<float>(ScaleDipToPx(kPreviewRadiusDip, dpi));

    Gdiplus::GraphicsPath card_path;
    AddRoundRectPath(card_path, 0.5f, 0.5f, w - 1.f, h - 1.f, radius);
    Gdiplus::SolidBrush bg_brush(ArgbColor(colors.background));
    g.FillPath(&bg_brush, &card_path);
    Gdiplus::Pen border_pen(ArgbColor(colors.border), 1.f);
    g.DrawPath(&border_pen, &card_path);

    const float pad_x = static_cast<float>(ScaleDipToPx(kPreviewPadXDip, dpi));
    const float icon_size = static_cast<float>(ScaleDipToPx(kPreviewIconSizeDip, dpi));
    const float gap = static_cast<float>(ScaleDipToPx(kPreviewGapDip, dpi));
    const float icon_x = pad_x;
    const float icon_y = (h - icon_size) / 2.f;

    if (!TryDrawFaviconBytes(g, g_preview.content.favicon_bytes, icon_x, icon_y, icon_size)) {
      DrawDefaultFavicon(g, icon_x, icon_y, icon_size, colors.icon_fallback);
    }

    float badge_w_px = 0.f;
    if (has_badge) {
      const int clamped_badge_dip = std::max(kPreviewBadgeMinWidthDip, badge_width_dip);
      badge_w_px = static_cast<float>(ScaleDipToPx(clamped_badge_dip, dpi));
      const float badge_h_px = static_cast<float>(ScaleDipToPx(kPreviewBadgeHeightDip, dpi));
      const float badge_x = w - pad_x - badge_w_px;
      const float badge_y = (h - badge_h_px) / 2.f;

      Gdiplus::GraphicsPath badge_path;
      AddRoundRectPath(badge_path, badge_x, badge_y, badge_w_px, badge_h_px, badge_h_px / 2.f);
      Gdiplus::SolidBrush badge_bg(ArgbColor(colors.badge_background));
      g.FillPath(&badge_bg, &badge_path);

      Gdiplus::StringFormat badge_fmt;
      badge_fmt.SetAlignment(Gdiplus::StringAlignmentCenter);
      badge_fmt.SetLineAlignment(Gdiplus::StringAlignmentCenter);
      badge_fmt.SetFormatFlags(Gdiplus::StringFormatFlagsNoWrap);
      Gdiplus::SolidBrush badge_fg(ArgbColor(colors.badge_text));
      g.DrawString(badge_w.c_str(), static_cast<INT>(badge_w.size()), &badge_font,
                   Gdiplus::RectF(badge_x, badge_y, badge_w_px, badge_h_px), &badge_fmt, &badge_fg);
    }

    const float title_x = icon_x + icon_size + gap;
    const float title_right = w - pad_x - (has_badge ? badge_w_px + gap : 0.f);
    const float title_w_px = (std::max)(0.f, title_right - title_x);
    if (!title_w.empty() && title_w_px > 2.f) {
      Gdiplus::StringFormat title_fmt;
      title_fmt.SetAlignment(Gdiplus::StringAlignmentNear);
      title_fmt.SetLineAlignment(Gdiplus::StringAlignmentCenter);
      title_fmt.SetFormatFlags(Gdiplus::StringFormatFlagsNoWrap);
      title_fmt.SetTrimming(Gdiplus::StringTrimmingEllipsisCharacter);
      Gdiplus::SolidBrush title_brush(ArgbColor(colors.text));
      g.DrawString(title_w.c_str(), static_cast<INT>(title_w.size()), &title_font,
                   Gdiplus::RectF(title_x, 0.f, title_w_px, h), &title_fmt, &title_brush);
    }
  }

  const PreviewPoint pos = ComputePreviewWindowPos(cursor.x, cursor.y, width_px, height_px,
                                                   work_area, dpi);
  POINT dst_pt{pos.x, pos.y};
  SIZE size{width_px, height_px};
  POINT src_pt{0, 0};
  BLENDFUNCTION blend{AC_SRC_OVER, 0, kPreviewWindowAlpha, AC_SRC_ALPHA};
  const BOOL updated = UpdateLayeredWindow(g_preview.hwnd, nullptr, &dst_pt, &size, mem_dc,
                                           &src_pt, 0, &blend, ULW_ALPHA);

  SelectObject(mem_dc, old_bmp);
  DeleteObject(dib);
  DeleteDC(mem_dc);

  if (!updated) {
    return false;
  }
  g_preview.dpi = dpi;
  g_preview.width_px = width_px;
  g_preview.height_px = height_px;
  SetWindowPos(g_preview.hwnd, HWND_TOPMOST, pos.x, pos.y, width_px, height_px,
               SWP_NOACTIVATE | SWP_SHOWWINDOW);
  return true;
}

}  // namespace

void ShowDragPreview(POINT cursor, const DragPreviewContent& content) {
  DestroyDragPreview();
  if (!EnsureWindowClass() || !EnsureGdiPlus()) {
    return;
  }
  PreviewRect work_area;
  const uint32_t dpi = DpiAtPoint(cursor, work_area);
  const DWORD ex_style = WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_NOACTIVATE |
                         WS_EX_TOOLWINDOW | WS_EX_TOPMOST;
  HWND hwnd = CreateWindowExW(ex_style, kPreviewClassName, L"", WS_POPUP, cursor.x, cursor.y, 1, 1,
                              nullptr, nullptr, GetModuleHandleW(nullptr), nullptr);
  if (!hwnd) {
    ARB_WARN("CreateWindowExW(%ls) failed: %lu", kPreviewClassName, GetLastError());
    return;
  }
  g_preview.hwnd = hwnd;
  g_preview.thread_id = GetCurrentThreadId();
  g_preview.content = content;
  if (!RenderAndPositionPreview(cursor, work_area, dpi)) {
    DestroyDragPreview();
  }
}

void MoveDragPreview(POINT cursor) {
  if (!g_preview.hwnd || g_preview.thread_id != GetCurrentThreadId() || !IsWindow(g_preview.hwnd)) {
    return;
  }
  PreviewRect work_area;
  const uint32_t dpi = DpiAtPoint(cursor, work_area);
  if (dpi != g_preview.dpi) {
    RenderAndPositionPreview(cursor, work_area, dpi);
    return;
  }
  const PreviewPoint pos = ComputePreviewWindowPos(cursor.x, cursor.y, g_preview.width_px,
                                                   g_preview.height_px, work_area, dpi);
  SetWindowPos(g_preview.hwnd, HWND_TOPMOST, pos.x, pos.y, 0, 0, SWP_NOSIZE | SWP_NOACTIVATE);
}

void DestroyDragPreview() {
  if (g_preview.hwnd) {
    if (g_preview.thread_id == GetCurrentThreadId() && IsWindow(g_preview.hwnd)) {
      DestroyWindow(g_preview.hwnd);
    }
    g_preview.hwnd = nullptr;
  }
  g_preview.thread_id = 0;
  g_preview.width_px = 0;
  g_preview.height_px = 0;
  g_preview.content = {};
}

}  // namespace arbortab
