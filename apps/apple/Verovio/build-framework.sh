#!/usr/bin/env bash
# Builds Verovio as a dynamic framework from the unmodified upstream release, so the app
# links it dynamically (LGPL-3.0 section 4(d)(1)). Anyone can rerun this script on a modified
# Verovio source and replace Verovio.framework inside the app bundle (see apps/apple/README.md).
#
# Usage: [PLATFORM=ios|iossim|maccatalyst] build-framework.sh <output-dir> [verovio-source-dir]
# Output: <output-dir>/Verovio.framework and <output-dir>/VerovioData (fonts and resources).
# PLATFORM=ios (default) builds arm64 for iPhone/iPad; iossim for the arm64 iOS Simulator (CI tests); maccatalyst builds arm64 for Apple silicon Macs
# as a versioned macOS-style framework.
set -euo pipefail

VERSION="6.4.1"
MIN_IOS="17.0"
PLATFORM="${PLATFORM:-ios}"
case "$PLATFORM" in
  ios) SDK_NAME=iphoneos TARGET="arm64-apple-ios${MIN_IOS}" BUNDLE_PLATFORM=iPhoneOS ;;
  iossim) SDK_NAME=iphonesimulator TARGET="arm64-apple-ios${MIN_IOS}-simulator" BUNDLE_PLATFORM=iPhoneSimulator ;;
  maccatalyst) SDK_NAME=macosx TARGET="arm64-apple-ios${MIN_IOS}-macabi" BUNDLE_PLATFORM=MacOSX ;;
  *) echo "Unknown PLATFORM=$PLATFORM (use ios, iossim or maccatalyst)" >&2; exit 2 ;;
esac
OUT="$(mkdir -p "$1" && cd "$1" && pwd)"
HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

if [[ $# -ge 2 ]]; then
  SRC="$(cd "$2" && pwd)"
else
  curl -fsSL "https://github.com/rism-digital/verovio/archive/refs/tags/version-${VERSION}.tar.gz" | tar xz -C "$WORK"
  SRC="$WORK/verovio-version-${VERSION}"
fi

SDK="$(xcrun --sdk "$SDK_NAME" --show-sdk-path)"
CXX="$(xcrun --sdk "$SDK_NAME" --find clang++)"
INCLUDES=()
for dir in crc hum json midi pugi tuning-library utf8 vrv zip; do
  INCLUDES+=("-I$SRC/include/$dir")
done
INCLUDES+=("-I$SRC/libmei/dist" "-I$SRC/libmei/addons")
export CXX SDK TARGET WORK SRC
export INCLUDE_FLAGS="${INCLUDES[*]}"

mkdir -p "$WORK/obj"
compile() {
  local source="$1"
  local object="$WORK/obj/$(echo "${source#"$SRC"/}" | tr '/' '_').o"
  # shellcheck disable=SC2086
  "$CXX" -c "$source" -o "$object" -target "$TARGET" -isysroot "$SDK" \
    -std=c++23 -O2 -fPIC -fvisibility=default -DNDEBUG -w $INCLUDE_FLAGS
}
export -f compile

find "$SRC/src" "$SRC/libmei/dist" "$SRC/libmei/addons" \( -name '*.cpp' -o -name '*.cc' \) -print0 \
  | cat - <(printf '%s\0' "$SRC/tools/c_wrapper.cpp") \
  | xargs -0 -n 1 -P "$(sysctl -n hw.ncpu)" bash -c 'compile "$0"'

FW="$OUT/Verovio.framework"
rm -rf "$FW" "$OUT/VerovioData"
if [[ "$PLATFORM" == maccatalyst ]]; then
  # macOS frameworks are versioned: Versions/A holds the files, top-level symlinks point into it.
  CONTENTS="$FW/Versions/A"
  INSTALL_NAME=@rpath/Verovio.framework/Versions/A/Verovio
  PLIST="$CONTENTS/Resources/Info.plist"
  mkdir -p "$CONTENTS/Headers" "$CONTENTS/Modules" "$CONTENTS/Resources"
  ln -s A "$FW/Versions/Current"
  for item in Verovio Headers Modules Resources; do ln -s "Versions/Current/$item" "$FW/$item"; done
else
  CONTENTS="$FW"
  INSTALL_NAME=@rpath/Verovio.framework/Verovio
  PLIST="$FW/Info.plist"
  mkdir -p "$FW/Headers" "$FW/Modules"
fi
"$CXX" -dynamiclib -target "$TARGET" -isysroot "$SDK" \
  -install_name "$INSTALL_NAME" \
  -current_version "$VERSION" -compatibility_version 6.0.0 \
  -o "$CONTENTS/Verovio" "$WORK"/obj/*.o -lz

cp "$SRC/tools/c_wrapper.h" "$CONTENTS/Headers/c_wrapper.h"
cp "$HERE/Verovio.h" "$CONTENTS/Headers/Verovio.h"
cp "$HERE/module.modulemap" "$CONTENTS/Modules/module.modulemap"
sed "s/@VERSION@/$VERSION/g; s/@MIN_IOS@/$MIN_IOS/g; s/@PLATFORM@/$BUNDLE_PLATFORM/g" "$HERE/Info.plist.in" > "$PLIST"
cp -R "$SRC/data" "$OUT/VerovioData"
cp "$SRC/COPYING" "$OUT/VerovioData/COPYING" 2>/dev/null || true
cp "$SRC/COPYING.LESSER" "$OUT/VerovioData/COPYING.LESSER" 2>/dev/null || true
echo "Built $FW for $PLATFORM ($(du -sh "$CONTENTS/Verovio" | cut -f1))"
