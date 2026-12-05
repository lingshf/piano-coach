"""Reference implementation of suggested fingering (docs/fingering.md); writes fixtures/fingering/*.json.

Run from the repository root: python fixtures/tools/gen_fingering.py
"""

from __future__ import annotations

import json
import xml.etree.ElementTree as ET
from pathlib import Path

FIXTURES = Path(__file__).resolve().parent.parent
OUT = FIXTURES / "fingering"
SCORES = [
    "scores/c-major-scale.musicxml",
    "scores/twinkle.musicxml",
    "scores/ode-to-joy.musicxml",
    "scores/minuet-in-g.musicxml",
    "scores/fur-elise.musicxml",
    "scores/canon-in-d.musicxml",
    "complex/scores/satie-gymnopedie-1.musicxml",
    "complex/scores/chopin-nocturne-op9-no2.musicxml",
    "fingering/scores/synthetic-fingering.musicxml",
]
OUTER_SCORES = ["fingering/outer/shared-letter.musicxml"]
STEPS = "CDEFGAB"
RISING = [1, 2, 3, 1, 2, 3, 4]
SEMITONES = [0, 2, 4, 5, 7, 9, 11]


def pitch_name(pitch: ET.Element) -> str:
    alter = int(float(pitch.findtext("alter", "0")))
    acc = "#" * alter if alter > 0 else "b" * -alter
    return f"{pitch.findtext('step')}{acc}{pitch.findtext('octave')}"


def diatonic(pitch: ET.Element) -> int:
    return int(pitch.findtext("octave")) * 7 + STEPS.index(pitch.findtext("step"))


def midi(pitch: ET.Element) -> int:
    semis = SEMITONES[STEPS.index(pitch.findtext("step"))]
    alter = int(float(pitch.findtext("alter", "0")))
    return (int(pitch.findtext("octave")) + 1) * 12 + semis + alter


def outer(notes: list[ET.Element], hand: str) -> ET.Element:
    """The note that shows an event's number: the outer letter, then the outer MIDI pitch, then note order."""
    sign = -1 if hand == "L" else 1

    def key(n: ET.Element) -> tuple[int, int]:
        p = n.find("pitch")
        return (sign * diatonic(p), sign * midi(p))

    best = max(key(n) for n in notes)
    return next(n for n in notes if key(n) == best)


def fingerable(note: ET.Element) -> bool:
    if (
        note.find("pitch") is None
        or note.find("grace") is not None
        or note.find("cue") is not None
    ):
        return False
    ties = {t.get("type") for t in note.findall("tie")}
    return not ("stop" in ties and "start" not in ties)


def rising(n: int) -> list[int]:
    fingers = [RISING[i % 7] for i in range(n)]
    if n >= 2 and fingers[-1] == 1 and fingers[-2] in (3, 4):
        fingers[-1] = fingers[-2] + 1
    return fingers


def chord(ds: list[int]) -> dict[int, int] | None:
    distinct = sorted(set(ds))
    if len(distinct) > 5:
        return None
    d0, s = distinct[0], distinct[-1] - distinct[0]
    result: dict[int, int] = {}
    prev = 0
    for i, d in enumerate(distinct):
        f = 1 + (d - d0) if s <= 4 else 1 + (8 * (d - d0) + s) // (2 * s)
        f = min(max(f, prev + 1), 5 - (len(distinct) - 1 - i))
        result[d] = prev = f
    return result


def segment(ds: list[int]) -> list[int]:
    """Fingers for one melodic segment of single-pitch events (diatonic numbers, already mirrored)."""
    n = len(ds)
    fingers = [0] * n
    in_run = [False] * n
    i = 0
    while i < n - 1:
        step = ds[i + 1] - ds[i]
        j = i + 1
        if step in (1, -1):
            while j + 1 < n and ds[j + 1] - ds[j] == step:
                j += 1
        if step in (1, -1) and j - i + 1 >= 6:
            run = rising(j - i + 1)
            if step == -1:
                run.reverse()
            fingers[i : j + 1] = run
            for k in range(i, j + 1):
                in_run[k] = True
            i = j + 1
        else:
            i += 1
    thumb = None
    for i in range(n):
        if in_run[i]:
            thumb = (
                ds[i] - (fingers[i] - 1) if i + 1 == n or not in_run[i + 1] else None
            )
            continue
        if thumb is None or not thumb <= ds[i] <= thumb + 4:
            lo = hi = ds[i]
            k = i + 1
            while k < n and not in_run[k] and max(hi, ds[k]) - min(lo, ds[k]) <= 4:
                lo, hi = min(lo, ds[k]), max(hi, ds[k])
                k += 1
            thumb = lo
        fingers[i] = 1 + ds[i] - thumb
    return fingers


def suggest(path: Path, events_out: list[dict] | None = None) -> list[dict]:
    root = ET.parse(path).getroot()
    index = {id(n): i for i, n in enumerate(root.iter("note"))}
    out: dict[int, dict] = {}
    for part in root.findall("part"):
        staves = max((int(s.text) for s in part.iter("staves")), default=1)
        clef_f = False
        events: dict[str, dict[int, list[ET.Element]]] = {"R": {}, "L": {}}
        start = pos = furthest = 0
        for measure in part.findall("measure"):
            start, pos = furthest, 0
            last = start
            for el in measure:
                if el.tag == "attributes":
                    for clef in el.findall("clef"):
                        if clef.get("number", "1") == "1":
                            clef_f = clef.findtext("sign") == "F"
                elif el.tag == "backup":
                    pos -= int(el.findtext("duration"))
                elif el.tag == "forward":
                    pos += int(el.findtext("duration"))
                    furthest = max(furthest, start + pos)
                elif el.tag == "note":
                    if el.find("chord") is not None:
                        onset = last
                    else:
                        onset = last = start + pos
                        if el.find("grace") is None:
                            pos += int(el.findtext("duration", "0"))
                    furthest = max(furthest, start + pos)
                    if not fingerable(el):
                        continue
                    if staves >= 2:
                        hand = "R" if el.findtext("staff", "1") == "1" else "L"
                    else:
                        hand = "L" if clef_f else "R"
                    events[hand].setdefault(onset, []).append(el)
        for hand, by_onset in events.items():
            sign = -1 if hand == "L" else 1
            seg: list[list[ET.Element]] = []

            def flush(
                seg: list[list[ET.Element]] = seg, sign: int = sign, hand: str = hand
            ) -> None:
                fingers = segment([sign * diatonic(ev[0].find("pitch")) for ev in seg])
                for ev, f in zip(seg, fingers, strict=True):
                    for note in ev:
                        out[index[id(note)]] = {"note": note, "hand": hand, "finger": f}
                seg.clear()

            for onset in sorted(by_onset):
                notes = by_onset[onset]
                ds = [sign * diatonic(n.find("pitch")) for n in notes]
                fingers = chord(ds) if len(set(ds)) > 1 else None
                if events_out is not None and (len(set(ds)) == 1 or fingers):
                    top = outer(notes, hand)
                    events_out.append(
                        {
                            "hand": hand,
                            "notes": sorted(index[id(n)] for n in notes),
                            "outer": index[id(top)],
                            "pitch": pitch_name(top.find("pitch")),
                        }
                    )
                if len(set(ds)) == 1:
                    seg.append(notes)
                    continue
                flush()
                if fingers is not None:
                    for note, d in zip(notes, ds, strict=True):
                        out[index[id(note)]] = {
                            "note": note,
                            "hand": hand,
                            "finger": fingers[d],
                        }
            flush()
    return [
        {
            "index": i,
            "pitch": pitch_name(v["note"].find("pitch")),
            "hand": v["hand"],
            "finger": v["finger"],
        }
        for i, v in sorted(out.items())
    ]


def main() -> None:
    for rel in SCORES:
        notes = suggest(FIXTURES / rel)
        assert all(1 <= n["finger"] <= 5 for n in notes), rel
        name = Path(rel).name.removesuffix(".musicxml")
        text = json.dumps(
            {"score": rel, "notes": notes},
            ensure_ascii=False,
            indent=None,
            separators=(",", ":"),
        )
        text = (
            text.replace('"notes":[', '"notes":[\n')
            .replace("},{", "},\n{")
            .replace("}]}", "}\n]}")
        )
        (OUT / f"{name}.json").write_text(text + "\n", encoding="utf-8", newline="\n")
        print(f"{name}: {len(notes)} notes")
    for rel in OUTER_SCORES:
        events: list[dict] = []
        suggest(FIXTURES / rel, events)
        name = Path(rel).name.removesuffix(".musicxml")
        text = json.dumps(
            {"score": rel, "events": events},
            ensure_ascii=False,
            separators=(",", ":"),
        )
        text = (
            text.replace('"events":[', '"events":[\n')
            .replace("},{", "},\n{")
            .replace("}]}", "}\n]}")
        )
        path = OUT / "outer" / f"{name}.json"
        path.write_text(text + "\n", encoding="utf-8", newline="\n")
        print(f"outer/{name}: {len(events)} events")


if __name__ == "__main__":
    main()
