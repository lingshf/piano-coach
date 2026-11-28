#!/usr/bin/env bash
# Builds Verovio as a dynamic iOS framework from the unmodified upstream release, so the app
# links it dynamically (LGPL-3.0 section 4(d)(1)). Anyone can rerun this script on a modified
# Verovio source and replace Verovio.framework inside the app bundle (see apps/apple/README.md).
#
# Usage: build-framework.sh <output-dir> [verovio-source-dir]
# Output: <output-dir>/Verovio.framework and <output-dir>/VerovioData (fonts and resources).
set -euo pipefail

VERSION="6.4.1"
MIN_IOS="17.0"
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

SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
CXX="$(xcrun --sdk iphoneos --find clang++)"
INCLUDES=()
for dir in crc hum json midi pugi tuning-library utf8 vrv zip; do
  INCLUDES+=("-I$SRC/include/$dir")
done
INCLUDES+=("-I$SRC/libmei/dist" "-I$SRC/libmei/addons")
export CXX SDK MIN_IOS WORK SRC
export INCLUDE_FLAGS="${INCLUDES[*]}"

mkdir -p "$WORK/obj"
compile() {
  local source="$1"
  local object="$WORK/obj/$(echo "${source#"$SRC"/}" | tr '/' '_').o"
  # shellcheck disable=SC2086
  "$CXX" -c "$source" -o "$object" -target "arm64-apple-ios${MIN_IOS}" -isysroot "$SDK" \
    -std=c++23 -O2 -fPIC -fvisibility=default -DNDEBUG -w $INCLUDE_FLAGS
}
export -f compile

find "$SRC/src" "$SRC/libmei/dist" "$SRC/libmei/addons" \( -name '*.cpp' -o -name '*.cc' \) -print0 \
  | cat - <(printf '%s\0' "$SRC/tools/c_wrapper.cpp") \
  | xargs -0 -n 1 -P "$(sysctl -n hw.ncpu)" bash -c 'compile "$0"'

FW="$OUT/Verovio.framework"
rm -rf "$FW" "$OUT/VerovioData"
mkdir -p "$FW/Headers" "$FW/Modules"
"$CXX" -dynamiclib -target "arm64-apple-ios${MIN_IOS}" -isysroot "$SDK" \
  -install_name @rpath/Verovio.framework/Verovio \
  -current_version "$VERSION" -compatibility_version 6.0.0 \
  -o "$FW/Verovio" "$WORK"/obj/*.o -lz

cp "$SRC/tools/c_wrapper.h" "$FW/Headers/c_wrapper.h"
cp "$HERE/Verovio.h" "$FW/Headers/Verovio.h"
cp "$HERE/module.modulemap" "$FW/Modules/module.modulemap"
sed "s/@VERSION@/$VERSION/g; s/@MIN_IOS@/$MIN_IOS/g" "$HERE/Info.plist.in" > "$FW/Info.plist"
cp -R "$SRC/data" "$OUT/VerovioData"
cp "$SRC/COPYING" "$OUT/VerovioData/COPYING" 2>/dev/null || true
cp "$SRC/COPYING.LESSER" "$OUT/VerovioData/COPYING.LESSER" 2>/dev/null || true
echo "Built $FW ($(du -sh "$FW/Verovio" | cut -f1))"
