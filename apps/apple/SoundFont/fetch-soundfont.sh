#!/usr/bin/env bash
# Fetches the demo piano sound: FreePats "Upright Piano KW" (small, SF2, 2019-07-03),
# published under CC0 1.0 (https://freepats.zenvoid.org/Piano/acoustic-grand-piano.html).
# The archive is pinned by SHA-256, so CI never bundles anything else.
#
# Usage: fetch-soundfont.sh <output-dir>
# Output: <output-dir>/PianoSound/{Piano.sf2,LICENSE-CC0.txt,README.txt}
set -euo pipefail

URL="https://freepats.zenvoid.org/Piano/UprightPianoKW/UprightPianoKW-small-SF2-20190703.7z"
SHA256="3bd025e7c2ffa9e6f3f99215ce383c9cebbac991cfbf9be1453cdb4328ec3492"
NAME="UprightPianoKW-small-SF2-20190703"

OUT="$(mkdir -p "$1/PianoSound" && cd "$1/PianoSound" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

curl -fsSL --retry 3 -o "$WORK/sound.7z" "$URL"
echo "$SHA256  $WORK/sound.7z" | shasum -a 256 -c -
# bsdtar (macOS tar) reads 7z archives.
tar -xf "$WORK/sound.7z" -C "$WORK"
cp "$WORK/$NAME/UprightPianoKW-small-20190703.sf2" "$OUT/Piano.sf2"
cp "$WORK/$NAME/cc0.txt" "$OUT/LICENSE-CC0.txt"
cp "$WORK/$NAME/readme.txt" "$OUT/README.txt"
ls -l "$OUT"