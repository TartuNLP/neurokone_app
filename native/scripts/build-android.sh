#!/usr/bin/env bash
# Cross-compiles libnknorm.so for every ABI the app ships (see
# android/app/build.gradle.kts abiFilters). Gradle builds the same CMake
# project itself; this script is for checking the NDK build in isolation.
#
#   native/scripts/build-android.sh [OUT_DIR]     (default: build/native-android)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:-$ROOT/build/native-android}"
SDK="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
NDK_VERSION="$(sed -n 's/.*ndkVersion = "\(.*\)".*/\1/p' "$ROOT/android/app/build.gradle.kts")"
NDK="$SDK/ndk/$NDK_VERSION"
CMAKE_BIN="$(ls -d "$SDK"/cmake/*/bin | sort -V | tail -1)"
export PATH="$CMAKE_BIN:$PATH"
MIN_SDK=24  # android/app/build.gradle.kts minSdk

[ -d "$NDK" ] || { echo "NDK $NDK_VERSION not found at $NDK" >&2; exit 1; }

for ABI in arm64-v8a armeabi-v7a x86_64 x86; do
  B="$OUT/$ABI"
  cmake -S "$ROOT/native" -B "$B" -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" \
    -DANDROID_ABI="$ABI" -DANDROID_PLATFORM="android-$MIN_SDK" \
    -DANDROID_STL=c++_static \
    -DCMAKE_BUILD_TYPE=Release >/dev/null
  cmake --build "$B" >/dev/null
  "$NDK/toolchains/llvm/prebuilt/darwin-x86_64/bin/llvm-strip" --strip-unneeded \
    -o "$B/libnknorm.stripped.so" "$B/libnknorm.so"
  printf '%-12s %8d bytes (stripped)\n' "$ABI" "$(stat -f %z "$B/libnknorm.stripped.so")"
done
