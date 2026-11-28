"""Generate the built-in example scores (public-domain melodies, simple arrangements) as MusicXML.

Usage: python fixtures/tools/gen_scores.py
Writes fixtures/scores/<name>.musicxml and fixtures/expected/<name>.expected-events.json (independent expected events).
Token format per note: "<pitch>[+<pitch>...]:<dur>[.][~]" where pitch is e.g. C4, F#5, Bb3 or r (rest),
dur is w/h/q/e/s, "." adds a dot and "~" ties into the next note.
"""

import json
from pathlib import Path
from xml.sax.saxutils import escape

DIVISIONS = 4
DUR = {"w": 16, "h": 8, "q": 4, "e": 2, "s": 1}
TYPE = {"w": "whole", "h": "half", "q": "quarter", "e": "eighth", "s": "16th"}

SCORES = {
    "c-major-scale": {
        "title": "C 大调音阶 / C Major Scale",
        "composer": "Exercise",
        "tempo": 80,
        "beats": 4,
        "fifths": 0,
        "rh": [
            "C4:q D4:q E4:q F4:q",
            "G4:q A4:q B4:q C5:q",
            "C5:q B4:q A4:q G4:q",
            "F4:q E4:q D4:q C4:q",
        ],
        "lh": ["C3:w", "G2:w", "F2:h G2:h", "C3:w"],
    },
    "twinkle": {
        "title": "小星星 / Twinkle, Twinkle, Little Star",
        "composer": "Traditional",
        "tempo": 100,
        "beats": 4,
        "fifths": 0,
        "rh": [
            "C4:q C4:q G4:q G4:q",
            "A4:q A4:q G4:h",
            "F4:q F4:q E4:q E4:q",
            "D4:q D4:q C4:h",
            "G4:q G4:q F4:q F4:q",
            "E4:q E4:q D4:h",
            "G4:q G4:q F4:q F4:q",
            "E4:q E4:q D4:h",
            "C4:q C4:q G4:q G4:q",
            "A4:q A4:q G4:h",
            "F4:q F4:q E4:q E4:q",
            "D4:q D4:q C4:h",
        ],
        "lh": [
            "C3+G3:w",
            "F3+A3:h C3+G3:h",
            "F3+A3:h C3+G3:h",
            "G2+G3:h C3+G3:h",
            "C3+E3:h F3+A3:h",
            "C3+G3:h G2+G3:h",
            "C3+E3:h F3+A3:h",
            "C3+G3:h G2+G3:h",
            "C3+G3:w",
            "F3+A3:h C3+G3:h",
            "F3+A3:h C3+G3:h",
            "G2+G3:h C3+G3:h",
        ],
    },
    "ode-to-joy": {
        "title": "欢乐颂 / Ode to Joy",
        "composer": "L. van Beethoven",
        "tempo": 100,
        "beats": 4,
        "fifths": 0,
        "rh": [
            "E4:q E4:q F4:q G4:q",
            "G4:q F4:q E4:q D4:q",
            "C4:q C4:q D4:q E4:q",
            "E4:q. D4:e D4:h",
            "E4:q E4:q F4:q G4:q",
            "G4:q F4:q E4:q D4:q",
            "C4:q C4:q D4:q E4:q",
            "D4:q. C4:e C4:h",
        ],
        "lh": [
            "C3:w",
            "G2:w",
            "A2:h F2:h",
            "G2:w~",
            "G2:h C3:h",
            "G2:w",
            "A2:h F2:h",
            "G2:h C3:h",
        ],
    },
    "minuet-in-g": {
        "title": "G 大调小步舞曲 / Minuet in G",
        "composer": "C. Petzold",
        "tempo": 110,
        "beats": 3,
        "fifths": 1,
        "rh": [
            "D5:q G4:e A4:e B4:e C5:e",
            "D5:q G4:q G4:q",
            "E5:q C5:e D5:e E5:e F#5:e",
            "G5:q G4:q G4:q",
            "C5:q D5:e C5:e B4:e A4:e",
            "B4:q C5:e B4:e A4:e G4:e",
            "F#4:q G4:e A4:e B4:e G4:e",
            "A4:h.",
        ],
        "lh": [
            "G3+B3:h A3:q",
            "B3:h.",
            "C4:h.",
            "B3:h.",
            "A3:h.",
            "G3:h.",
            "D3:h B2:q",
            "D3:h F#3:q",
        ],
    },
}

STEPS = "CDEFGAB"


def pitch_xml(p: str) -> str:
    step, rest = p[0], p[1:]
    alter = 0
    while rest and rest[0] in "#b":
        alter += 1 if rest[0] == "#" else -1
        rest = rest[1:]
    assert step in STEPS, p
    alter_xml = f"<alter>{alter}</alter>" if alter else ""
    return f"<pitch><step>{step}</step>{alter_xml}<octave>{int(rest)}</octave></pitch>"


SEMITONE = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def midi_number(p: str) -> int:
    step, rest = p[0], p[1:]
    alter = 0
    while rest and rest[0] in "#b":
        alter += 1 if rest[0] == "#" else -1
        rest = rest[1:]
    return 12 * (int(rest) + 1) + SEMITONE[step] + alter


Onsets = dict[tuple[float, int, float], set[int]]


def hand_onsets(measures: list[str], measure_len: int) -> Onsets:
    """Map (quarter onset, measure number, beat) to the MIDI pitches struck there, skipping rests and tie ends."""
    onsets: Onsets = {}
    carry: set[str] = set()
    for index, tokens in enumerate(measures):
        position = index * measure_len
        for token in tokens.split():
            pitches, dur = token.split(":")
            tie = dur.endswith("~")
            base = dur.rstrip("~").rstrip(".")
            length = DUR[base] * 3 // 2 if dur.rstrip("~").endswith(".") else DUR[base]
            struck = {
                midi_number(x)
                for x in pitches.split("+")
                if x != "r" and x not in carry
            }
            if struck:
                beat = (position - index * measure_len) / DIVISIONS + 1
                onsets.setdefault(
                    (position / DIVISIONS, index + 1, beat), set()
                ).update(struck)
            carry = set(pitches.split("+")) if tie else set()
            position += length
    return onsets


def expected_steps(s: dict) -> dict:
    measure_len = s["beats"] * DIVISIONS
    right = hand_onsets(s["rh"], measure_len)
    left = hand_onsets(s["lh"], measure_len)
    both: Onsets = {}
    for onsets in (right, left):
        for key, pitches in onsets.items():
            both.setdefault(key, set()).update(pitches)

    def as_list(onsets: dict) -> list[dict]:
        return [
            {
                "quarter": q,
                "measure": m,
                "beat": b,
                "pitches": sorted(onsets[(q, m, b)]),
            }
            for q, m, b in sorted(onsets)
        ]

    return {
        "tempo": s["tempo"],
        "both": as_list(both),
        "right": as_list(right),
        "left": as_list(left),
    }


def notes_xml(tokens: str, staff: int, voice: int, carry_tie: set) -> tuple[str, int]:
    out, total = [], 0
    for token in tokens.split():
        pitches, dur = token.split(":")
        tie = dur.endswith("~")
        dur = dur.rstrip("~")
        dotted = dur.endswith(".")
        base = dur.rstrip(".")
        length = DUR[base] * 3 // 2 if dotted else DUR[base]
        total += length
        for i, p in enumerate(pitches.split("+")):
            parts = ["<note>"]
            if i:
                parts.append("<chord/>")
            parts.append("<rest/>" if p == "r" else pitch_xml(p))
            parts.append(f"<duration>{length}</duration>")
            stop = p in carry_tie
            if stop:
                parts.append('<tie type="stop"/>')
            if tie:
                parts.append('<tie type="start"/>')
            parts.append(f"<voice>{voice}</voice><type>{TYPE[base]}</type>")
            if dotted:
                parts.append("<dot/>")
            parts.append(f"<staff>{staff}</staff>")
            if stop or tie:
                tied = ('<tied type="stop"/>' if stop else "") + (
                    '<tied type="start"/>' if tie else ""
                )
                parts.append(f"<notations>{tied}</notations>")
            parts.append("</note>")
            out.append("".join(parts))
        carry_tie.clear()
        if tie:
            carry_tie.update(pitches.split("+"))
    return "\n      ".join(out), total


def score_xml(s: dict) -> str:
    measure_len = s["beats"] * DIVISIONS
    measures = []
    rh_tie, lh_tie = set(), set()
    for i, (rh, lh) in enumerate(zip(s["rh"], s["lh"], strict=True)):
        rh_xml, rh_len = notes_xml(rh, 1, 1, rh_tie)
        lh_xml, lh_len = notes_xml(lh, 2, 5, lh_tie)
        assert rh_len == measure_len and lh_len == measure_len, (
            s["title"],
            i,
            rh_len,
            lh_len,
        )
        head = ""
        if i == 0:
            head = (
                f"<attributes><divisions>{DIVISIONS}</divisions><key><fifths>{s['fifths']}</fifths></key>"
                f"<time><beats>{s['beats']}</beats><beat-type>4</beat-type></time><staves>2</staves>"
                '<clef number="1"><sign>G</sign><line>2</line></clef>'
                '<clef number="2"><sign>F</sign><line>4</line></clef></attributes>\n      '
                f'<sound tempo="{s["tempo"]}"/>\n      '
            )
        measures.append(
            f'    <measure number="{i + 1}">\n      {head}{rh_xml}\n      '
            f"<backup><duration>{measure_len}</duration></backup>\n      {lh_xml}\n    </measure>"
        )
    body = "\n".join(measures)
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE score-partwise PUBLIC "-//Recordare//DTD MusicXML 4.0 Partwise//EN" "http://www.musicxml.org/dtds/partwise.dtd">
<score-partwise version="4.0">
  <work><work-title>{escape(s["title"])}</work-title></work>
  <identification><creator type="composer">{escape(s["composer"])}</creator></identification>
  <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
  <part id="P1">
{body}
  </part>
</score-partwise>
"""


def main() -> None:
    root = Path(__file__).resolve().parent.parent
    for name, s in SCORES.items():
        (root / "scores" / f"{name}.musicxml").write_text(
            score_xml(s), encoding="utf-8", newline="\n"
        )
        expected = expected_steps(s)
        text = (
            "{\n"
            + f' "tempo": {expected["tempo"]},\n'
            + ",\n".join(
                f' "{hand}": [\n  '
                + ",\n  ".join(json.dumps(step) for step in expected[hand])
                + "\n ]"
                for hand in ("both", "right", "left")
            )
            + "\n}"
        )
        (root / "expected" / f"{name}.expected-events.json").write_text(
            text + "\n", encoding="utf-8", newline="\n"
        )
        print("wrote", name)


if __name__ == "__main__":
    main()
