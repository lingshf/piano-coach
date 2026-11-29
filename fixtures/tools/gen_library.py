"""Generate the library's own engravings of traditional and public-domain melodies as MusicXML.

Usage: python fixtures/tools/gen_library.py
Writes fixtures/library/scores/<id>.musicxml. Every score here is an original, simple arrangement written
for this project note by note (CC0 1.0); none is copied from an edition, engraving or recording.
Token format as in gen_scores.py: "<pitch>[+<pitch>...]:<dur>[.][~]", dur w/h/q/e/s.
A piece that starts with an upbeat begins with a rest bar instead (as the Für Elise arrangement does).
"""

from pathlib import Path
from xml.sax.saxutils import escape

from gen_scores import DIVISIONS, notes_xml

OUT = Path(__file__).resolve().parent.parent / "library" / "scores"
RIGHTS = "Arrangement by Piano Coach, CC0 1.0 (https://creativecommons.org/publicdomain/zero/1.0/)"


def same(chord: str, n: int) -> list[str]:
    return [chord] * n


LIBRARY: dict[str, dict] = {
    "two-tigers": {
        "title": "两只老虎 / Frère Jacques (Two Tigers)",
        "composer": "Traditional (France)",
        "tempo": 100,
        "time": (4, 4),
        "fifths": 0,
        "rh": [
            "C4:q D4:q E4:q C4:q",
            "C4:q D4:q E4:q C4:q",
            "E4:q F4:q G4:h",
            "E4:q F4:q G4:h",
            "G4:e A4:e G4:e F4:e E4:q C4:q",
            "G4:e A4:e G4:e F4:e E4:q C4:q",
            "C4:q G3:q C4:h",
            "C4:q G3:q C4:h",
        ],
        "lh": [*same("C3:w", 6), "C3:h G2:h", "C3:w"],
    },
    "mary-had-a-little-lamb": {
        "title": "玛丽有只小羊羔 / Mary Had a Little Lamb",
        "composer": "Traditional (USA)",
        "tempo": 100,
        "time": (4, 4),
        "fifths": 0,
        "rh": [
            "E4:q D4:q C4:q D4:q",
            "E4:q E4:q E4:h",
            "D4:q D4:q D4:h",
            "E4:q G4:q G4:h",
            "E4:q D4:q C4:q D4:q",
            "E4:q E4:q E4:q E4:q",
            "D4:q D4:q E4:q D4:q",
            "C4:w",
        ],
        "lh": ["C3:w", "C3:w", "G2:w", "C3:w", "C3:w", "C3:w", "G2:w", "C3:w"],
    },
    "london-bridge": {
        "title": "伦敦桥 / London Bridge Is Falling Down",
        "composer": "Traditional (England)",
        "tempo": 100,
        "time": (4, 4),
        "fifths": 0,
        "rh": [
            "G4:q. A4:e G4:q F4:q",
            "E4:q F4:q G4:h",
            "D4:q E4:q F4:h",
            "E4:q F4:q G4:h",
            "G4:q. A4:e G4:q F4:q",
            "E4:q F4:q G4:h",
            "D4:h G4:h",
            "E4:q C4:h.",
        ],
        "lh": ["C3:w", "C3:w", "G2:w", "C3:w", "C3:w", "C3:w", "G2:w", "C3:w"],
    },
    "lightly-row": {
        "title": "小蜜蜂 / Lightly Row",
        "composer": "Traditional (Germany)",
        "tempo": 100,
        "time": (4, 4),
        "fifths": 0,
        "rh": [
            "G4:q E4:q E4:h",
            "F4:q D4:q D4:h",
            "C4:q D4:q E4:q F4:q",
            "G4:q G4:q G4:h",
            "G4:q E4:q E4:h",
            "F4:q D4:q D4:h",
            "C4:q E4:q G4:q G4:q",
            "E4:w",
            "D4:q D4:q D4:q D4:q",
            "D4:q E4:q F4:h",
            "E4:q E4:q E4:q E4:q",
            "E4:q F4:q G4:h",
            "G4:q E4:q E4:h",
            "F4:q D4:q D4:h",
            "C4:q E4:q G4:q G4:q",
            "C4:w",
        ],
        "lh": [
            *["C3:w", "G2:w", "C3:w", "C3:w", "C3:w", "G2:w", "C3:w", "C3:w"],
            *["G2:w", "G2:w", "C3:w", "C3:w", "C3:w", "G2:w", "C3:w", "C3:w"],
        ],
    },
    "row-your-boat": {
        "title": "划船歌 / Row, Row, Row Your Boat",
        "composer": "Traditional (USA)",
        "tempo": 60,
        "time": (6, 8),
        "fifths": 0,
        "rh": [
            "C4:q. C4:q.",
            "C4:q D4:e E4:q.",
            "E4:q D4:e E4:q F4:e",
            "G4:h.",
            "C5:e C5:e C5:e G4:e G4:e G4:e",
            "E4:e E4:e E4:e C4:e C4:e C4:e",
            "G4:q F4:e E4:q D4:e",
            "C4:h.",
        ],
        "lh": [*same("C3:h.", 6), "G2:h.", "C3:h."],
    },
    "happy-new-year": {
        "title": "新年好 / Happy New Year",
        "composer": "Traditional (England)",
        "tempo": 120,
        "time": (3, 4),
        "fifths": 0,
        "rh": [
            "C4:e C4:e C4:q G3:q",
            "E4:e E4:e E4:q C4:q",
            "C4:e E4:e G4:q G4:q",
            "F4:e E4:e D4:h",
            "D4:e E4:e F4:q F4:q",
            "E4:e D4:e E4:q C4:q",
            "C4:e E4:e D4:q G3:q",
            "B3:e D4:e C4:h",
        ],
        "lh": [
            *["C3:h.", "C3:h.", "C3:h.", "G2:h."],
            *["G2:h.", "C3:h.", "G2:h.", "G2:q C3:h"],
        ],
    },
    "jingle-bells": {
        "title": "铃儿响叮当 / Jingle Bells",
        "composer": "J. Pierpont (1857)",
        "tempo": 120,
        "time": (4, 4),
        "fifths": 0,
        "rh": [
            "E4:q E4:q E4:h",
            "E4:q E4:q E4:h",
            "E4:q G4:q C4:q. D4:e",
            "E4:w",
            "F4:q F4:q F4:q. F4:e",
            "F4:q E4:q E4:q E4:e E4:e",
            "E4:q D4:q D4:q E4:q",
            "D4:h G4:h",
            "E4:q E4:q E4:h",
            "E4:q E4:q E4:h",
            "E4:q G4:q C4:q. D4:e",
            "E4:w",
            "F4:q F4:q F4:q. F4:e",
            "F4:q E4:q E4:q E4:e E4:e",
            "G4:q G4:q F4:q D4:q",
            "C4:w",
        ],
        "lh": [
            *same("C3+G3:h C3+G3:h", 3),
            "C3+G3:w",
            "F2+C3:h F2+C3:h",
            "C3+G3:h C3+G3:h",
            "G2+D3:w",
            "G2+D3:h G2+B2:h",
            *same("C3+G3:h C3+G3:h", 3),
            "C3+G3:w",
            "F2+C3:h F2+C3:h",
            "C3+G3:h C3+G3:h",
            "G2+F3:w",
            "C3+G3:w",
        ],
    },
    "silent-night": {
        "title": "平安夜 / Silent Night",
        "composer": "F. X. Gruber (1818)",
        "tempo": 50,
        "time": (6, 8),
        "fifths": 0,
        "rh": [
            "G4:e. A4:s G4:e E4:q.",
            "G4:e. A4:s G4:e E4:q.",
            "D5:q D5:e B4:q.",
            "C5:q C5:e G4:q.",
            "A4:q A4:e C5:e. B4:s A4:e",
            "G4:e. A4:s G4:e E4:q.",
            "A4:q A4:e C5:e. B4:s A4:e",
            "G4:e. A4:s G4:e E4:q.",
            "D5:q D5:e F5:e. D5:s B4:e",
            "C5:q. E5:q.",
            "C5:e G4:e E4:e G4:e. F4:s D4:e",
            "C4:h.",
        ],
        "lh": [
            *["C3+G3:h.", "C3+G3:h.", "G2+F3:h.", "C3+E3:h."],
            *["F2+C3:h.", "C3+G3:h.", "F2+C3:h.", "C3+G3:h."],
            *["G2+F3:h.", "C3+G3:h.", "C3+G3:q. G2+F3:q.", "C3:h."],
        ],
    },
    "farewell": {
        "title": "送别 / Farewell",
        "composer": "J. P. Ordway (1851); Chinese lyrics Li Shutong",
        "tempo": 72,
        "time": (4, 4),
        "fifths": 0,
        "rh": [
            "G4:q E4:e G4:e C5:h",
            "A4:q C5:q G4:h",
            "G4:q C4:e D4:e E4:q D4:e C4:e",
            "D4:w",
            "G4:q E4:e G4:e C5:q. B4:e",
            "A4:q C5:q G4:h",
            "G4:q D4:e E4:e F4:q. B3:e",
            "C4:w",
            "A4:q C5:q C5:h",
            "B4:q A4:e B4:e C5:h",
            "A4:e B4:e C5:e A4:e A4:e G4:e E4:e C4:e",
            "D4:w",
            "G4:q E4:e G4:e C5:q. B4:e",
            "A4:q C5:q G4:h",
            "G4:q D4:e E4:e F4:q. B3:e",
            "C4:w",
        ],
        "lh": [
            *["C3+G3:w", "F2+C3:h C3+G3:h", "C3+G3:w", "G2+D3:w"],
            *["C3+G3:w", "F2+C3:h C3+G3:h", "G2+D3:h G2+F3:h", "C3+G3:w"],
            *["F2+C3:w", "C3+G3:w", "F2+C3:h C3+G3:h", "G2+D3:w"],
            *["C3+G3:w", "F2+C3:h C3+G3:h", "G2+D3:h G2+F3:h", "C3+G3:w"],
        ],
    },
    "jasmine-flower": {
        "title": "茉莉花 / Jasmine Flower",
        "composer": "Chinese folk song (Jiangsu)",
        "tempo": 66,
        "time": (2, 4),
        "fifths": 0,
        "rh": [
            "E4:q E4:e G4:e",
            "A4:e C5:e C5:e A4:e",
            "G4:q G4:e A4:e",
            "G4:h",
            "E4:q E4:e G4:e",
            "A4:e C5:e C5:e A4:e",
            "G4:q G4:e A4:e",
            "G4:h",
            "G4:q G4:q",
            "G4:q E4:e G4:e",
            "A4:q A4:q",
            "G4:h",
            "E4:q D4:e E4:e",
            "G4:q E4:e D4:e",
            "C4:q C4:e D4:e",
            "C4:h",
            "E4:e D4:e C4:e E4:e",
            "D4:h",
            "E4:e G4:e A4:e C5:e",
            "G4:h",
            "D4:q E4:e G4:e",
            "D4:e E4:e C4:e A3:e",
            "G3:h",
            "A3:e C4:e D4:q",
            "E4:e C4:e D4:e C4:s A3:s",
            "G3:h",
        ],
        "lh": [
            *same("C3+G3:h", 17),
            "G2+D3:h",
            *same("C3+G3:h", 3),
            "G2+D3:h",
            "C3+G3:h",
            "F2+C3:h",
            "G2+D3:h",
            "C3+G3:h",
        ],
    },
    "kangding-love-song": {
        "title": "康定情歌 / Kangding Love Song",
        "composer": "Chinese folk song (Sichuan)",
        "tempo": 76,
        "time": (2, 4),
        "fifths": 0,
        "rh": [
            *["E4:e G4:e A4:s A4:s G4:e", "A4:e E4:e D4:q"],
            *["E4:e G4:e A4:s A4:s G4:e", "A4:h"],
            *["A4:e A4:e G4:s A4:s E4:e", "D4:h"],
            *["G4:e E4:e D4:s E4:s D4:e", "C4:e A3:e A3:q"],
        ]
        * 2,
        "lh": [
            *["A2+E3:h", "G2+D3:h", "A2+E3:h", "A2+E3:h"],
            *["A2+E3:h", "G2+D3:h", "C3+G3:h", "A2+E3:h"],
        ]
        * 2,
    },
    "sakura": {
        "title": "樱花 / Sakura, Sakura",
        "composer": "Traditional (Japan)",
        "tempo": 72,
        "time": (4, 4),
        "fifths": 0,
        "rh": [
            "A4:q A4:q B4:h",
            "A4:q A4:q B4:h",
            "A4:q B4:q C5:q B4:q",
            "A4:q B4:e A4:e F4:h",
            "E4:q C4:q E4:q F4:q",
            "E4:q E4:e C4:e B3:h",
            "A4:q B4:q C5:q B4:q",
            "A4:q B4:e A4:e F4:h",
            "E4:q C4:q E4:q F4:q",
            "E4:q E4:e C4:e B3:h",
            "A4:q A4:q B4:h",
            "A4:q A4:q B4:h",
            "E4:q F4:q B4:e A4:e F4:q",
            "E4:w",
        ],
        "lh": [
            *["A2+E3:w", "A2+E3:w", "A2+E3:w", "D3+A3:w"],
            *["A2+E3:w", "E2+B2:w", "A2+E3:w", "D3+A3:w"],
            *["A2+E3:w", "E2+B2:w", "A2+E3:w", "A2+E3:w"],
            *["D3+A3:w", "E2+B2:w"],
        ],
    },
    "auld-lang-syne": {
        "title": "友谊地久天长 / Auld Lang Syne",
        "composer": "Traditional (Scotland)",
        "tempo": 80,
        "time": (4, 4),
        "fifths": 0,
        "rh": [
            "r:h. G3:q",
            "C4:q. C4:e C4:q E4:q",
            "D4:q. C4:e D4:q E4:q",
            "C4:q. C4:e E4:q G4:q",
            "A4:h. A4:q",
            "G4:q. E4:e E4:q C4:q",
            "D4:q. C4:e D4:q E4:e D4:e",
            "C4:q. A3:e A3:q G3:q",
            "C4:h. A4:q",
            "G4:q. E4:e E4:q C4:q",
            "D4:q. C4:e D4:q A4:q",
            "G4:q. E4:e E4:q G4:q",
            "A4:h. C5:q",
            "G4:q. E4:e E4:q C4:q",
            "D4:q. C4:e D4:q E4:e D4:e",
            "C4:q. A3:e A3:q G3:q",
            "C4:w",
        ],
        "lh": [
            *["r:w", "C3+G3:w", "G2+D3:w", "C3+G3:w", "F2+C3:w"],
            *["C3+G3:w", "G2+D3:w", "F2+C3:h G2+D3:h", "C3+G3:w"],
            *["C3+G3:w", "G2+D3:w", "C3+G3:w", "F2+C3:w"],
            *["C3+G3:w", "G2+D3:w", "F2+C3:h G2+D3:h", "C3+G3:w"],
        ],
    },
    "brahms-lullaby": {
        "title": "摇篮曲 / Lullaby (Wiegenlied)",
        "composer": "J. Brahms, Op. 49 No. 4 (1868)",
        "tempo": 80,
        "time": (3, 4),
        "fifths": 0,
        "rh": [
            "r:h E4:e E4:e",
            "G4:h E4:e E4:e",
            "G4:h E4:e G4:e",
            "C5:q B4:q A4:q",
            "A4:q G4:q D4:e E4:e",
            "F4:q D4:q D4:e E4:e",
            "F4:h D4:e F4:e",
            "B4:q A4:q G4:q",
            "B4:q C5:q C4:e C4:e",
            "C5:h A4:e F4:e",
            "G4:h E4:e C4:e",
            "F4:q G4:q A4:q",
            "G4:h C4:e C4:e",
            "C5:h A4:e F4:e",
            "G4:h E4:e C4:e",
            "F4:q E4:q D4:q",
            "C4:h.",
        ],
        "lh": [
            *["r:h.", "C3+G3:h.", "C3+G3:h.", "F2+C3:h.", "C3+G3:h."],
            *["G2+F3:h.", "G2+F3:h.", "G2+F3:h.", "C3+G3:h."],
            *["F2+C3:h.", "C3+G3:h.", "F2+C3:h.", "C3+G3:h."],
            *["F2+C3:h.", "C3+G3:h.", "G2+F3:h.", "C3+G3:h."],
        ],
    },
}


def score_xml(s: dict) -> str:
    beats, beat_type = s["time"]
    measure_len = beats * DIVISIONS * 4 // beat_type
    measures = []
    rh_tie: set = set()
    lh_tie: set = set()
    last = len(s["rh"]) - 1
    for i, (rh, lh) in enumerate(zip(s["rh"], s["lh"], strict=True)):
        rh_xml, rh_len = notes_xml(rh, 1, 1, rh_tie)
        lh_xml, lh_len = notes_xml(lh, 2, 5, lh_tie)
        assert rh_len == measure_len and lh_len == measure_len, (
            s["title"],
            i + 1,
            rh_len,
            lh_len,
        )
        head = ""
        if i == 0:
            head = (
                f"<attributes><divisions>{DIVISIONS}</divisions><key><fifths>{s['fifths']}</fifths></key>"
                f"<time><beats>{beats}</beats><beat-type>{beat_type}</beat-type></time><staves>2</staves>"
                '<clef number="1"><sign>G</sign><line>2</line></clef>'
                '<clef number="2"><sign>F</sign><line>4</line></clef></attributes>\n      '
                f'<sound tempo="{s["tempo"]}"/>\n      '
            )
        tail = ""
        if i == last:
            tail = '\n      <barline location="right"><bar-style>light-heavy</bar-style></barline>'
        measures.append(
            f'    <measure number="{i + 1}">\n      {head}{rh_xml}\n      '
            f"<backup><duration>{measure_len}</duration></backup>\n      {lh_xml}{tail}\n    </measure>"
        )
    body = "\n".join(measures)
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE score-partwise PUBLIC "-//Recordare//DTD MusicXML 4.0 Partwise//EN" "http://www.musicxml.org/dtds/partwise.dtd">
<score-partwise version="4.0">
  <work><work-title>{escape(s["title"])}</work-title></work>
  <identification><creator type="composer">{escape(s["composer"])}</creator><rights>{escape(RIGHTS)}</rights></identification>
  <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
  <part id="P1">
{body}
  </part>
</score-partwise>
"""


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    for name, s in LIBRARY.items():
        (OUT / f"{name}.musicxml").write_text(
            score_xml(s), encoding="utf-8", newline="\n"
        )
        print("wrote", name)


if __name__ == "__main__":
    main()
