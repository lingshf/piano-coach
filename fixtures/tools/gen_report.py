"""Generate the "Practise these measures" fixture (rule R10) from hand-written cases.

Usage: python fixtures/tools/gen_report.py
Writes fixtures/report/practise-measures.json. Each case states the range the author expects; the
script computes it with a small reference implementation of R10 (and R8.10 for sections), fails if
any result differs, and writes the cases with the computed ranges.
Design: docs/report-completion.md sections 3.2 and 6.1.
"""

from __future__ import annotations

import json
from pathlib import Path
from typing import TypedDict

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "report" / "practise-measures.json"
FOCUS_MEASURES = 3
MAX_PLAYED_MEASURES = 8

# One event per played measure: 1.1, 2.1-2.10, 3.1. The shortest order where R8.10's joining takes a
# selection past the cap.
REPEAT_10 = "repeat-10"

# id | score | hands | section | wrongNoteEvents | measureErrors | expected | kind
# section: from-to or from/fromOccurrence-to; measureErrors: measure:errors; expected:
# from/fromOccurrence-to firstEvent-lastEvent (whole-score indices), or null.
CASES = """
TC-P1 | twinkle | right | - | 7 15 | 3:1 5:1 | 3/1-5 7-17 | normal
TC-P2 | twinkle | right | - | 0 25 | 1:1 8:1 | 1/1-8 0-27 | boundary: selection of 8 played
TC-P3 | twinkle | right | - | 0 28 | 1:1 9:1 | 1/1-1 0-3 | boundary: selection of 9 played -> hotspot
TC-P4 | twinkle | right | 5-8 | 4 | 6:1 | 6/1-6 18-20 | normal: inside a section
TC-P5 | twinkle | right | - | 21 22 32 33 33 35 36 39 40 | 7:2 10:3 11:2 12:2 | 7/1-11 21-38 | normal: top three, tie by position
TC-R1 | synthetic-ds-coda | right | - | 3 6 | 2:1 3:1 | 2/1-3 2-6 | volta crossing
TC-R2 | synthetic-ds-coda | right | - | 8 8 9 | 1:1 5:2 | 5/1-1 8-10 | D.S. jump crossing
TC-R3 | synthetic-ds-coda | right | - | 6 11 12 | 3:2 4:1 | 3/1-3 6-6 | not expressible -> hotspot
TC-R4 | synthetic-ds-coda | right | - | 0 13 | 1:1 6:1 | 1/1-1 0-1 | selection of 10 played -> hotspot
TC-R5 | synthetic-ds-coda | right | - | 7 8 9 11 | 1:1 3:1 4:1 5:1 | 4/1-1 7-10 | tie by first position, not number
TC-R6 | synthetic-single-staff | right | - | 9 | 3:1 | 3/2-3 8-13 | one-measure repeat run
TC-R7 | synthetic-single-staff | right | - | 14 16 | 1:1 4:1 | 4/1-1 14-18 | D.C. crossing
TC-R8 | synthetic-nested-repeats | right | - | 2 5 | 2:1 3:1 | 2/1-2 2-2 | nested repeat, not expressible
TC-R9 | synthetic-ds-coda | right | 1/2-4 | 1 | 1:1 | 1/2-1 4-5 | section from a 2nd time
TC-C1 | repeat-10 | right | - | 3 | 2:1 | 2/3-2 3-10 | cap boundary: joined selection of exactly 8 is kept
TC-C2 | repeat-10 | right | - | 2 | 2:1 | null | cap boundary: joined selection of 9 -> hotspot, which also selects 9
TC-C3 | repeat-10 | right | - | 0 0 1 | 1:2 2:1 | 1/1-1 0-0 | range within the cap, selection over it -> hotspot
TC-M1 | twinkle | right | - | 0 39 | 6:5 1:1 12:1 | 1/1-1 0-3 | fallback with mixed records: top measure has only truncated records
TC-M2 | twinkle | right | - | 0 39 40 41 | 1:5 12:3 | 1/1-1 0-3 | fallback to the top-ranked hotspot when only the aggregate makes it top
TC-M3 | synthetic-ds-coda | right | - | 0 4 9 9 13 | 1:4 6:1 | 1/3-1 9-10 | hotspot picks the run with the most kept positions
TC-H1 | twinkle | left | - | 1 5 | 2:1 4:1 | 2/1-4 1-6 | hands: left, plain
TC-H2 | synthetic-ds-coda | both | - | 3 6 | 2:1 3:1 | 2/1-3 2-7 | hands: both, volta crossing
TC-H3 | synthetic-nested-repeats | left | - | 0 3 | 2:1 3:1 | 2/1-2 0-0 | hands: left, not expressible -> hotspot
TC-H4 | twinkle | both | - | 0 28 | 1:1 9:1 | 1/1-1 0-3 | hands: both, cap -> hotspot
TC-F1 | twinkle | right | - | - | - | null | failure: no mistakes
TC-F2 | twinkle | right | 6-6 | 0 | 6:1 | null | failure: same as practised section
TC-F3 | twinkle | right | - | - | 5:2 | null | failure: no kept record (records beyond the cap)
"""


class Played(TypedDict):
    measure: int
    occurrence: int


def repeat_10() -> list[Played]:
    events = [Played(measure=1, occurrence=1)]
    events += [Played(measure=2, occurrence=k) for k in range(1, 11)]
    return [*events, Played(measure=3, occurrence=1)]


def load_events(score: str, hands: str) -> list[Played]:
    if score == REPEAT_10:
        return repeat_10()
    name = f"{score}.expected-events.json"
    path = ROOT / "expected" / name
    if not path.exists():
        path = ROOT / "complex" / "expected" / name
    events = []
    for row in json.loads(path.read_text(encoding="utf-8"))[hands]:
        occurrence = row.get("occurrence", 1)
        events.append(Played(measure=row["measure"], occurrence=occurrence))
    return events


def parse_section(text: str) -> dict[str, int]:
    start, end = text.split("-")
    measure, _, occurrence = start.partition("/")
    return {
        "from": int(measure),
        "to": int(end),
        "fromOccurrence": int(occurrence or 1),
    }


def parse_expected(text: str) -> dict[str, int] | None:
    if text == "null":
        return None
    span, events = text.split()
    found = parse_section(span)
    first, last = events.split("-")
    return {**found, "firstEvent": int(first), "lastEvent": int(last)}


def select(events: list[Played], section: dict[str, int]) -> tuple[int, int] | None:
    """R8.10 `Section.select` as whole-score index bounds, or None when empty."""
    start, end, occurrence = section["from"], section["to"], section["fromOccurrence"]
    if occurrence == 1 and all(e["occurrence"] == 1 for e in events):
        low, high = min(start, end), max(start, end)
        found = [i for i, e in enumerate(events) if low <= e["measure"] <= high]
        if not found:
            return None
        assert found == list(range(found[0], found[-1] + 1)), "selection is continuous"
        return found[0], found[-1]
    starts = [
        i
        for i, e in enumerate(events)
        if e["measure"] == start and e["occurrence"] == occurrence
    ]
    if not starts:
        return None
    first = starts[0]
    ends = [i for i in range(first, len(events)) if events[i]["measure"] == end]
    if not ends:
        return None
    last = ends[0]
    while last + 1 < len(events) and events[last + 1]["measure"] == end:
        last += 1
    return first, last


def run_of(events: list[Played], index: int) -> tuple[int, int]:
    """The run (events with the same measure and occurrence) holding `index`."""
    first, last = index, index
    while first > 0 and events[first - 1] == events[index]:
        first -= 1
    while last + 1 < len(events) and events[last + 1] == events[index]:
        last += 1
    return first, last


def candidate(
    all_events: list[Played],
    offset: int,
    first: int,
    last: int,
) -> dict[str, int] | None:
    """The section from the run at `first` to the run at `last`, if it qualifies."""
    start, end = all_events[first + offset], all_events[last + offset]
    found = {
        "from": start["measure"],
        "to": end["measure"],
        "fromOccurrence": start["occurrence"],
    }
    bounds = select(all_events, found)
    if bounds is None or bounds[0] != first + offset or bounds[1] < last + offset:
        return None
    low, high = bounds
    played = {(e["measure"], e["occurrence"]) for e in all_events[low : high + 1]}
    if len(played) > MAX_PLAYED_MEASURES:
        return None
    return {**found, "firstEvent": bounds[0], "lastEvent": bounds[1]}


def practise_measures(
    all_events: list[Played],
    practised: dict[str, int] | None,
    measure_errors: list[dict[str, int]],
    kept: list[int],
) -> dict[str, int] | None:
    """Rule R10: the mistake range to offer, or None."""
    offset, practised_last = 0, len(all_events) - 1
    if practised is not None:
        bounds = select(all_events, practised)
        assert bounds is not None, "the practised section has events"
        offset, practised_last = bounds
    events = all_events[offset : practised_last + 1]
    first_kept: dict[int, int] = {}
    for position in kept:
        first_kept.setdefault(events[position]["measure"], position)
    missing = len(events)
    ranked = []
    for m in measure_errors:
        if m["errors"] > 0:
            position = first_kept.get(m["measure"], missing)
            ranked.append((-m["errors"], position, m["measure"]))
    focus = [measure for _, _, measure in sorted(ranked)[:FOCUS_MEASURES]]
    positions = [p for p in kept if events[p]["measure"] in focus]
    if not positions:
        return None
    first = run_of(events, min(positions))[0]
    last = run_of(events, max(positions))[1]
    found = candidate(all_events, offset, first, last)
    if found is None:
        hotspot = next(m for m in focus if m in first_kept)
        per_run: dict[tuple[int, int], int] = {}
        for p in kept:
            if events[p]["measure"] == hotspot:
                run = run_of(events, p)
                per_run[run] = per_run.get(run, 0) + 1
        most = max(per_run.values())
        first, last = min(run for run, count in per_run.items() if count == most)
        found = candidate(all_events, offset, first, last)
    if found is None:
        return None
    if (found["firstEvent"], found["lastEvent"]) == (offset, practised_last):
        return None
    return found


def build_case(row: str) -> dict[str, object]:
    cells = [cell.strip() for cell in row.split("|")]
    case_id, score, hands, section, kept, errors, expected, kind = cells
    practised = None if section == "-" else parse_section(section)
    positions = [] if kept == "-" else [int(p) for p in kept.split()]
    measure_errors = []
    if errors != "-":
        pairs = (pair.split(":") for pair in errors.split())
        measure_errors = [{"measure": int(m), "errors": int(n)} for m, n in pairs]
        measure_errors.sort(key=lambda m: m["measure"])
    events = load_events(score, hands)
    got = practise_measures(events, practised, measure_errors, positions)
    want = parse_expected(expected)
    if got != want:
        raise SystemExit(f"{case_id}: want {want}, got {got}")
    case: dict[str, object] = {"id": case_id, "kind": kind}
    if score == REPEAT_10:
        case["events"] = events
    else:
        case["score"] = score
    case["hands"] = hands
    if practised is not None:
        case["section"] = practised
    case["measureErrors"] = measure_errors
    case["wrongNoteEvents"] = positions
    case["expected"] = got
    return case


def main() -> None:
    cases = [build_case(row) for row in CASES.strip().splitlines()]
    fixture = {
        "rule": "R10",
        "description": (
            "Practise these measures: the mistake range a report offers "
            "(docs/report-completion.md 3.2). Generated by "
            "fixtures/tools/gen_report.py from hand-written cases checked "
            "against its reference implementation. score is "
            "expected/<score>.expected-events.json or "
            "complex/expected/<score>.expected-events.json; events is an "
            "inline performance order. wrongNoteEvents are section indices; "
            "firstEvent and lastEvent are whole-score indices."
        ),
        "focusMeasures": FOCUS_MEASURES,
        "maxPlayedMeasures": MAX_PLAYED_MEASURES,
        "cases": cases,
    }
    OUT.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(fixture, indent=2) + "\n"
    OUT.write_text(text, encoding="utf-8", newline="\n")
    print(f"wrote {OUT.relative_to(ROOT.parent)} ({len(cases)} cases)")


if __name__ == "__main__":
    main()
