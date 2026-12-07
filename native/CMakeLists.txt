cmake_minimum_required(VERSION 3.22)
project(nknorm LANGUAGES C CXX)

# Estonian text normalisation for the TTS engines: Vabamorf (vendored, LGPL),
# PCRE2 (vendored) and nknorm (a port of tts_preprocess_et with its C API).
# Built for the host (tests and tools/nkmorph), by Gradle for Android and by
# the Xcode "Build nknorm" phase (scripts/xcode-build-nknorm.sh) for Apple.

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_VISIBILITY_PRESET hidden)
set(CMAKE_VISIBILITY_INLINES_HIDDEN ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

option(NKNORM_BUILD_TOOLS "Build host command-line tools used by the parity tests" OFF)
option(NKNORM_SHARED "Build nknorm as a shared library (Android, host); OFF for Apple static linking" ON)

set(VM_DIR ${CMAKE_CURRENT_SOURCE_DIR}/vabamorf/lib)
file(GLOB VM_SOURCES
  ${VM_DIR}/etana/*.cpp
  ${VM_DIR}/etyhh/*.cpp
  ${VM_DIR}/fsc/*.cpp
  ${VM_DIR}/proof/*.cpp)

if(NKNORM_SHARED)
  set(NK_LIB_TYPE SHARED)
else()
  set(NK_LIB_TYPE STATIC)
endif()

# --- Vabamorf (LGPL) --------------------------------------------------------
# Always linked INTO libnknorm, never a separate shared library: its string
# class keeps the empty-string sentinel in a function-local static of inline
# templates, so two images each get their own copy and a string created in one
# and released in the other writes to the other's read-only sentinel (SIGBUS).
# LGPL relinking stays possible because the whole app is open source.
add_library(vabamorf STATIC ${VM_SOURCES})
target_include_directories(vabamorf PUBLIC
  ${VM_DIR}/fsc ${VM_DIR}/etana ${VM_DIR}/etyhh ${VM_DIR}/proof)
# Vabamorf only knows WIN32 / UNIX / classic-Mac; every target we build for is
# POSIX. The null-pointer flag matches upstream's own Makefile (the string pool
# relies on `if (this)` checks).
target_compile_definitions(vabamorf PUBLIC UNIX NDEBUG)
target_compile_options(vabamorf PRIVATE
  -fno-delete-null-pointer-checks -w)
# Upstream builds with -std=gnu++11 (the code uses `register`, gone in C++17).
set_target_properties(vabamorf PROPERTIES
  CXX_STANDARD 11
  CXX_EXTENSIONS ON)
find_package(Threads REQUIRED)
target_link_libraries(vabamorf PUBLIC Threads::Threads)

# --- PCRE2 (BSD-3-Clause WITH PCRE2-exception) -----------------------------
# Regex engine for the ported Python patterns; 32-bit code units so offsets
# are code points like Python str indices. No JIT: iOS forbids writable +
# executable memory, and pcre2_jit_compile.c compiles to stubs without it.
set(PCRE2_DIR ${CMAKE_CURRENT_SOURCE_DIR}/pcre2/src)
add_library(pcre2 STATIC
  ${PCRE2_DIR}/pcre2_auto_possess.c
  ${PCRE2_DIR}/pcre2_chartables.c
  ${PCRE2_DIR}/pcre2_chkdint.c
  ${PCRE2_DIR}/pcre2_compile.c
  ${PCRE2_DIR}/pcre2_compile_cgroup.c
  ${PCRE2_DIR}/pcre2_compile_class.c
  ${PCRE2_DIR}/pcre2_config.c
  ${PCRE2_DIR}/pcre2_context.c
  ${PCRE2_DIR}/pcre2_convert.c
  ${PCRE2_DIR}/pcre2_dfa_match.c
  ${PCRE2_DIR}/pcre2_error.c
  ${PCRE2_DIR}/pcre2_extuni.c
  ${PCRE2_DIR}/pcre2_find_bracket.c
  ${PCRE2_DIR}/pcre2_jit_compile.c
  ${PCRE2_DIR}/pcre2_maketables.c
  ${PCRE2_DIR}/pcre2_match.c
  ${PCRE2_DIR}/pcre2_match_data.c
  ${PCRE2_DIR}/pcre2_match_next.c
  ${PCRE2_DIR}/pcre2_newline.c
  ${PCRE2_DIR}/pcre2_ord2utf.c
  ${PCRE2_DIR}/pcre2_pattern_info.c
  ${PCRE2_DIR}/pcre2_script_run.c
  ${PCRE2_DIR}/pcre2_serialize.c
  ${PCRE2_DIR}/pcre2_string_utils.c
  ${PCRE2_DIR}/pcre2_study.c
  ${PCRE2_DIR}/pcre2_substitute.c
  ${PCRE2_DIR}/pcre2_substring.c
  ${PCRE2_DIR}/pcre2_tables.c
  ${PCRE2_DIR}/pcre2_ucd.c
  ${PCRE2_DIR}/pcre2_valid_utf.c
  ${PCRE2_DIR}/pcre2_xclass.c)
target_include_directories(pcre2 PUBLIC ${PCRE2_DIR})
target_compile_definitions(pcre2
  PUBLIC PCRE2_STATIC PCRE2_CODE_UNIT_WIDTH=32
  PRIVATE HAVE_CONFIG_H SUPPORT_UNICODE)
target_compile_options(pcre2 PRIVATE -w)

# --- nknorm: our code + the C API the platforms call. -----------------------
add_library(nknorm ${NK_LIB_TYPE}
  nknorm/src/data.cpp
  nknorm/src/estnltk.cpp
  nknorm/src/morph.cpp
  nknorm/src/nknorm.cpp
  nknorm/src/pyre.cpp
  nknorm/src/sentences.cpp
  nknorm/src/tts.cpp
  nknorm/src/ustr.cpp)
target_include_directories(nknorm
  PUBLIC nknorm/include
  PRIVATE nknorm/src)
# Vabamorf's headers are included from C++17 code; tolerate their `register`.
target_compile_options(nknorm PRIVATE -fno-delete-null-pointer-checks -Wno-register)
target_link_libraries(nknorm PRIVATE vabamorf pcre2)
if(ANDROID)
  # JNI entry points for ee.ut.cs.nlp.neurokone.NkNorm.
  target_sources(nknorm PRIVATE nknorm/src/android_jni.cpp)
  # Play requires 16 KB-page-aligned native libraries (2027-02-01); NDK r27
  # still defaults to 4 KB.
  # --exclude-libs keeps the statically linked libc++ out of the export table.
  target_link_options(nknorm PRIVATE -Wl,-z,max-page-size=16384 -Wl,--gc-sections
    -Wl,--exclude-libs,ALL)
endif()
if(APPLE AND NKNORM_SHARED)
  target_link_options(nknorm PRIVATE -Wl,-dead_strip)
endif()

if(NKNORM_BUILD_TOOLS)
  add_executable(nkmorph tools/nkmorph.cpp)
  target_link_libraries(nkmorph PRIVATE nknorm)
endif()
