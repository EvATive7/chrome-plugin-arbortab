// Floating layered preview card that follows the cursor during an owned tab drag.
// All calls must happen on the UI thread.
#pragma once

#include <windows.h>

#include <cstdint>
#include <string>
#include <vector>

#include "features/paint.h"

namespace arbortab {

struct DragPreviewContent {
  std::u16string title;
  int descendant_count = 0;
  std::vector<uint8_t> favicon_bytes;
  Ink ink{};
  uint32_t accent = 0;
};

void ShowDragPreview(POINT cursor, const DragPreviewContent& content);
void MoveDragPreview(POINT cursor);
void DestroyDragPreview();

}  // namespace arbortab
