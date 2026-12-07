#!/bin/sh
# Xcode Run Script phase "Build nknorm" (iOS app + speech extension, macOS
# speech extension): builds nknorm, Vabamorf and PCRE2 with CMake for the
# target's SDK and architectures and merges them into one static archive,
# $NKNORM_BUILD_DIR/libnknorm-all.a, which native/scripts/nknorm.xcconfig
# links. Always an optimised build: normalisation runs on every request.
#
# Targets of one platform share the build directory, so a lock serialises
# them (the app and its extension can build in parallel). CMake rebuilds only
# what changed; a no-op build takes well under a second.
set -eu

: "${NKNORM_BUILD_DIR:?include native/scripts/nknorm.xcconfig in this target}"
SRC="$(cd "$(dirname "$0")/.." && pwd)"

# Xcode runs scripts with a minimal PATH; look where cmake usually lives,
# Android Studio's copy (which brings ninja) included.
for d in /opt/homebrew/bin /usr/local/bin "$HOME"/Library/Android/sdk/cmake/*/bin; do
  [ -d "$d" ] && PATH="$PATH:$d"
done
export PATH
if ! command -v cmake >/dev/null 2>&1; then
  echo "error: cmake not found; install it (brew install cmake) to build nknorm" >&2
  exit 1
fi
GENERATOR="Unix Makefiles"
command -v ninja >/dev/null 2>&1 && GENERATOR=Ninja

case "$PLATFORM_NAME" in
  iphoneos | iphonesimulator)
    SYSTEM=iOS
    MIN="$IPHONEOS_DEPLOYMENT_TARGET"
    ;;
  macosx)
    SYSTEM=Darwin
    MIN="$MACOSX_DEPLOYMENT_TARGET"
    ;;
  *)
    echo "error: nknorm: unsupported platform $PLATFORM_NAME" >&2
    exit 1
    ;;
esac
ARCH_LIST="$(echo "$ARCHS" | tr ' ' ';')"

mkdir -p "$NKNORM_BUILD_DIR"
# Xcode's own compiler settings must not leak into the CMake build.
unset CC CXX CFLAGS CXXFLAGS LDFLAGS CPATH LIBRARY_PATH
exec /usr/bin/lockf "$NKNORM_BUILD_DIR.lock" /bin/sh -c '
  set -eu
  B="$1"
  cmake -S "$2" -B "$B" -G "$3" \
    -DCMAKE_SYSTEM_NAME="$4" -DCMAKE_OSX_SYSROOT="$SDKROOT" \
    -DCMAKE_OSX_ARCHITECTURES="$5" -DCMAKE_OSX_DEPLOYMENT_TARGET="$6" \
    -DNKNORM_SHARED=OFF -DCMAKE_BUILD_TYPE=Release >/dev/null
  cmake --build "$B" --parallel
  # Relink the merged archive only when an input changed.
  if [ ! -f "$B/libnknorm-all.a" ] || [ -n "$(find "$B/libnknorm.a" \
      "$B/libvabamorf.a" "$B/libpcre2.a" -newer "$B/libnknorm-all.a")" ]; then
    libtool -static -o "$B/libnknorm-all.a" "$B/libnknorm.a" \
      "$B/libvabamorf.a" "$B/libpcre2.a" 2>/dev/null
  fi
' sh "$NKNORM_BUILD_DIR" "$SRC" "$GENERATOR" "$SYSTEM" "$ARCH_LIST" "$MIN"
