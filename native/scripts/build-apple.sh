#!/usr/bin/env bash
# Builds NkNorm.xcframework (static library + C header) for the iOS app and
# speech extension (device + simulator) and the macOS extension.
#
#   native/scripts/build-apple.sh [OUT_DIR]     (default: build/native-apple)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:-$ROOT/build/native-apple}"
CMAKE_BIN="$(ls -d "${ANDROID_HOME:-$HOME/Library/Android/sdk}"/cmake/*/bin 2>/dev/null | sort -V | tail -1 || true)"
[ -n "$CMAKE_BIN" ] && export PATH="$CMAKE_BIN:$PATH"
command -v cmake >/dev/null || { echo "cmake not found" >&2; exit 1; }

IOS_MIN=16.0    # ios/Podfile
MACOS_MIN=14.0  # macos/Podfile

build() {  # name system sysroot archs min
  local B="$OUT/$1"
  cmake -S "$ROOT/native" -B "$B" -G Ninja \
    -DCMAKE_SYSTEM_NAME="$2" -DCMAKE_OSX_SYSROOT="$3" \
    -DCMAKE_OSX_ARCHITECTURES="$4" -DCMAKE_OSX_DEPLOYMENT_TARGET="$5" \
    -DNKNORM_SHARED=OFF -DCMAKE_BUILD_TYPE=Release >/dev/null
  cmake --build "$B" >/dev/null
  # One archive per slice: our code + the Vabamorf and PCRE2 it links.
  libtool -static -o "$B/libNkNorm.a" "$B/libnknorm.a" "$B/libvabamorf.a" \
    "$B/libpcre2.a" 2>/dev/null
  printf '%-16s %6.2f MB\n' "$1" "$(echo "$(stat -f %z "$B/libNkNorm.a")/1048576" | bc -l)"
}

build ios-device    iOS    iphoneos         "arm64"        "$IOS_MIN"
build ios-simulator iOS    iphonesimulator  "arm64;x86_64" "$IOS_MIN"
build macos         Darwin macosx           "arm64;x86_64" "$MACOS_MIN"

rm -rf "$OUT/NkNorm.xcframework"
xcodebuild -create-xcframework \
  -library "$OUT/ios-device/libNkNorm.a"    -headers "$ROOT/native/nknorm/include" \
  -library "$OUT/ios-simulator/libNkNorm.a" -headers "$ROOT/native/nknorm/include" \
  -library "$OUT/macos/libNkNorm.a"         -headers "$ROOT/native/nknorm/include" \
  -output "$OUT/NkNorm.xcframework" >/dev/null
echo "-> $OUT/NkNorm.xcframework"
