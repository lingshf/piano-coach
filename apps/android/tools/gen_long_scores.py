"""Generate the Android-only long example scores (AN15) as MusicXML, in the shared generator's format.

Usage: python apps/android/tools/gen_long_scores.py
Writes apps/android/scores/<name>.musicxml. Both are original simplified arrangements of public-domain
works, released under CC0 (see apps/android/scores/SOURCES.md); they are long enough to need page
turns, which the shared fixture scores are not.
"""

import sys
from pathlib import Path
from typing import TypedDict

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "fixtures" / "tools"))
from gen_scores import score_xml  # noqa: E402

# BWV 846: each measure is one five-note chord, bass two notes (left hand) and three broken above.
PRELUDE_CHORDS = [
    "C4 E4 G4 C5 E5",
    "C4 D4 A4 D5 F5",
    "B3 D4 G4 D5 F5",
    "C4 E4 G4 C5 E5",
    "C4 E4 A4 E5 A5",
    "C4 D4 F#4 A4 D5",
    "B3 D4 G4 D5 G5",
    "B3 C4 E4 G4 C5",
    "A3 C4 E4 G4 C5",
    "D3 A3 D4 F#4 C5",
    "G3 B3 D4 G4 B4",
    "G3 Bb3 E4 G4 C#5",
    "F3 A3 D4 A4 D5",
    "F3 Ab3 D4 F4 B4",
    "E3 G3 C4 G4 C5",
    "E3 F3 A3 C4 F4",
    "D3 F3 A3 C4 F4",
    "G2 D3 G3 B3 F4",
    "C3 E3 G3 C4 E4",
    "C3 G3 Bb3 C4 E4",
    "F2 F3 A3 C4 E4",
    "F#2 C3 A3 C4 Eb4",
    "Ab2 F3 B3 C4 D4",
    "G2 F3 G3 B3 D4",
    "G2 E3 G3 C4 E4",
    "G2 D3 G3 C4 F4",
    "G2 D3 G3 B3 F4",
    "G2 Eb3 A3 C4 F#4",
    "G2 E3 G3 C4 G4",
    "G2 D3 G3 C4 F4",
    "G2 D3 G3 B3 F4",
    "C2 C3 G3 Bb3 E4",
    "C2 C3 F3 A3 C4",
    "C2 B2 G3 D4 F4",
]


class Score(TypedDict):
    """The fields `score_xml` reads from a score."""

    title: str
    composer: str
    tempo: int
    beats: int
    fifths: int
    rh: list[str]
    lh: list[str]


def prelude() -> Score:
    rh: list[str] = []
    lh: list[str] = []
    for chord in PRELUDE_CHORDS:
        p1, p2, p3, p4, p5 = chord.split()
        half = f"r:e {p3}:s {p4}:s {p5}:s {p3}:s {p4}:s {p5}:s"
        rh.append(f"{half} {half}")
        lh.append(f"{p1}:s {p2}:e.~ {p2}:q {p1}:s {p2}:e.~ {p2}:q")
    rh.append("E4+G4+C5:w")
    lh.append("C2+C3:w")
    return {
        "title": "C 大调前奏曲 / Prelude in C (after J. S. Bach, BWV 846)",
        "composer": "J. S. Bach, simplified",
        "tempo": 66,
        "beats": 4,
        "fifths": 0,
        "rh": rh,
        "lh": lh,
    }


CANON_BASS = ["D3:h A2:h", "B2:h F#2:h", "G2:h D2:h", "G2:h A2:h"]
CANON_VARIATIONS = [
    ["F#5:h E5:h", "D5:h C#5:h", "B4:h A4:h", "B4:h C#5:h"],
    ["D5:h C#5:h", "B4:h A4:h", "G4:h F#4:h", "G4:h E4:h"],
    [
        "D4:q F#4:q A4:q G4:q",
        "F#4:q D4:q F#4:q E4:q",
        "D4:q B3:q D4:q A4:q",
        "G4:q B4:q A4:q G4:q",
    ],
    [
        "D5:e C#5:e D5:e D4:e C#4:e A4:e E4:e F#4:e",
        "D4:e D5:e C#5:e B4:e C#5:e F#5:e A5:e B5:e",
        "G5:e F#5:e E5:e G5:e F#5:e E5:e D5:e C#5:e",
        "B4:e A4:e G4:e F#4:e E4:e G4:e F#4:e E4:e",
    ],
    ["F#5:h E5:h", "D5:h C#5:h", "B4:h A4:h", "B4:h C#5:h"],
]


def canon() -> Score:
    rh = [m for v in CANON_VARIATIONS for m in v] + ["D5+F#5+A5:w"]
    lh = CANON_BASS * len(CANON_VARIATIONS) + ["D2+D3:w"]
    return {
        "title": "D 大调卡农 / Canon in D (after J. Pachelbel)",
        "composer": "J. Pachelbel, simplified",
        "tempo": 72,
        "beats": 4,
        "fifths": 2,
        "rh": rh,
        "lh": lh,
    }


def main() -> None:
    out = Path(__file__).resolve().parent.parent / "scores"
    out.mkdir(exist_ok=True)
    for name, s in {"prelude-in-c": prelude(), "pachelbel-canon": canon()}.items():
        (out / f"{name}.musicxml").write_text(
            score_xml(dict(s)), encoding="utf-8", newline="\n"
        )
        print("wrote", name)


if __name__ == "__main__":
    main()
