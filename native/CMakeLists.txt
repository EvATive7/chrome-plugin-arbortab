cmake_minimum_required(VERSION 3.21)
project(arbortab_native LANGUAGES C CXX)

if(NOT MSVC)
  message(FATAL_ERROR "ArborTab's native module targets Windows/MSVC only")
endif()

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")

# MinHook (BSD-2-Clause), vendored under third_party/minhook, built as a static library.
add_library(minhook STATIC
  third_party/minhook/src/buffer.c
  third_party/minhook/src/hook.c
  third_party/minhook/src/trampoline.c
  third_party/minhook/src/hde/hde32.c
  third_party/minhook/src/hde/hde64.c
)
target_include_directories(minhook PUBLIC third_party/minhook/include)
target_compile_definitions(minhook PUBLIC WIN32_LEAN_AND_MEAN NOMINMAX _CRT_SECURE_NO_WARNINGS)
if(MSVC)
  target_compile_options(minhook PRIVATE /W3 /O2)
endif()

# The release version has a single source: the repository's VERSION file (see AGENTS.md).
file(READ "${CMAKE_CURRENT_SOURCE_DIR}/../VERSION" ARBORTAB_VERSION)
string(STRIP "${ARBORTAB_VERSION}" ARBORTAB_VERSION)
if(NOT ARBORTAB_VERSION MATCHES "^([0-9]+)[.]([0-9]+)[.]([0-9]+)$")
  message(FATAL_ERROR "VERSION must be MAJOR.MINOR.PATCH, got '${ARBORTAB_VERSION}'")
endif()
set(ARBORTAB_VERSION_MAJOR ${CMAKE_MATCH_1})
set(ARBORTAB_VERSION_MINOR ${CMAKE_MATCH_2})
set(ARBORTAB_VERSION_PATCH ${CMAKE_MATCH_3})
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/../VERSION")
# One version-resource template for both binaries; the installer identifies ArborTab files by
# their ProductName.
set(RC_FILETYPE VFT_DLL)
set(RC_DESCRIPTION "ArborTab native module (version.dll proxy)")
set(RC_NAME version)
set(RC_FILENAME version.dll)
configure_file(src/version.rc.in "${CMAKE_CURRENT_BINARY_DIR}/version.rc" @ONLY)
set(RC_FILETYPE VFT_APP)
set(RC_DESCRIPTION "ArborTab Native Messaging bridge")
set(RC_NAME arbortab-bridge)
set(RC_FILENAME arbortab-bridge.exe)
configure_file(src/version.rc.in "${CMAKE_CURRENT_BINARY_DIR}/bridge.rc" @ONLY)

set(ARBORTAB_SOURCES
  src/main.cpp
  src/core/chrome_api.cpp
  src/core/cig.cpp
  src/core/crash_guard.cpp
  src/core/hooks.cpp
  src/core/log.cpp
  src/core/offsets.cpp
  src/core/offsets_trust.cpp
  src/core/paths.cpp
  src/core/state.cpp
  src/core/ui_thread.cpp
  src/features/anim.cpp
  src/features/decor.cpp
  src/features/drag.cpp
  src/features/drag_preview.cpp
  src/features/layout.cpp
  src/features/mouse.cpp
  src/features/paint.cpp
  src/link/pipe_io.cpp
  src/link/pipe_server.cpp
  src/link/server.cpp
  src/link/ws_server.cpp
  src/proxy/exports.cpp
)

add_library(version SHARED ${ARBORTAB_SOURCES} version.def "${CMAKE_CURRENT_BINARY_DIR}/version.rc")
target_include_directories(version PRIVATE src third_party third_party/json)
# version.dll itself is never linked: every forwarded call goes through GetProcAddress.
target_link_libraries(version PRIVATE minhook winhttp shlwapi shell32 gdiplus)
target_compile_definitions(version PRIVATE WIN32_LEAN_AND_MEAN NOMINMAX _CRT_SECURE_NO_WARNINGS
  ARBORTAB_VERSION="${ARBORTAB_VERSION}")
# Build time written to native.log (main.cpp), so tools/dev/dev.py can tell which DLL a
# running browser loaded. Taken at configure time; tools/dev/build-native.ps1 reconfigures on
# every build.
string(TIMESTAMP ARBORTAB_BUILD_STAMP "%m-%d %H:%M")
set_source_files_properties(src/main.cpp PROPERTIES
  COMPILE_DEFINITIONS "ARBORTAB_BUILD_STAMP=\"${ARBORTAB_BUILD_STAMP}\"")
if(MSVC)
  target_compile_options(version PRIVATE /W4 /permissive- /Zc:__cplusplus /utf-8 /EHsc)
  # Keep a PDB so crash addresses inside this DLL can be symbolised during development.
  target_compile_options(version PRIVATE $<$<CONFIG:Release>:/Zi>)
  target_link_options(version PRIVATE /DEBUG /OPT:REF /OPT:ICF)
endif()

# Native Messaging host: connects the extension to the pipe of the browser that started it.
add_executable(arbortab-bridge bridge/bridge.cpp src/link/pipe_io.cpp
  "${CMAKE_CURRENT_BINARY_DIR}/bridge.rc")
target_include_directories(arbortab-bridge PRIVATE src)
target_compile_definitions(arbortab-bridge PRIVATE WIN32_LEAN_AND_MEAN NOMINMAX UNICODE _UNICODE
  ARBORTAB_VERSION="${ARBORTAB_VERSION}")
target_compile_options(arbortab-bridge PRIVATE /W4 /permissive- /utf-8 /EHsc)

# No import library or debug naming tricks: the artifact must be exactly version.dll.
set_target_properties(version PROPERTIES
  PREFIX ""
  OUTPUT_NAME "version"
  SUFFIX ".dll"
  LINK_FLAGS "/INCREMENTAL:NO"
)

enable_testing()
add_executable(drag_preview_test tests/drag_preview_test.cpp)
target_include_directories(drag_preview_test PRIVATE src)
target_compile_options(drag_preview_test PRIVATE /W4 /permissive- /Zc:__cplusplus /utf-8 /EHsc)
add_test(NAME drag_preview_test COMMAND drag_preview_test)

add_executable(drop_indicator_test tests/drop_indicator_test.cpp)
target_include_directories(drop_indicator_test PRIVATE src)
target_compile_options(drop_indicator_test PRIVATE /W4 /permissive- /Zc:__cplusplus /utf-8 /EHsc)
add_test(NAME drop_indicator_test COMMAND drop_indicator_test)
