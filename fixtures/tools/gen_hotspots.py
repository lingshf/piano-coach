"""Generate fixtures/hotspots/hotspots.json for rule R10 (mistake hotspots).

Each case is written by hand with its expected hotspots and section; the reference
implementation below must agree with them, and adds the whole-score event indices.
"""

from __future__ import annotations

import json
from pathlib import Path
from typing import Literal, TypedDict

FIXTURES = Path(__file__).resolve().parent.parent
OUT = FIXTURES / "hotspots" / "hotspots.json"
MAX_HOTSPOTS = 3
MAX_LENGTH = 8

HandName = Literal["both", "right", "left"]


class Count(TypedDict):
    measure: int
    count: int


class Event(TypedDict, total=False):
    measure: int
    occurrence: int


Section = TypedDict(
    "Section",
    {
        "hands": HandName,
        "from": int,
        "fromOccurrence": int,
        "to": int,
        "firstEvent": int,
        "lastEvent": int,
    },
)


class Expected(TypedDict):
    hotspots: list[Count]
    section: Section | None


class Case(TypedDict):
    id: str
    description: str
    score: str
    hands: HandName
    sessions: list[list[Count]]
    hotspots: list[tuple[int, int]]
    range: tuple[int, int] | None
    sectionHands: HandName


class OutCase(TypedDict):
    id: str
    description: str
    score: str
    hands: HandName
    sessions: list[list[Count]]
    expected: Expected


TWINKLE = "expected/twinkle.expected-events.json"
DS_CODA = "complex/expected/synthetic-ds-coda.expected-events.json"
NESTED = "complex/expected/synthetic-nested-repeats.expected-events.json"
SINGLE = "complex/expected/synthetic-single-staff.expected-events.json"


def counts(pairs: dict[int, int]) -> list[Count]:
    return [{"measure": m, "count": c} for m, c in sorted(pairs.items())]


def case(
    id_: str,
    description: str,
    score: str,
    hands: HandName,
    sessions: list[dict[int, int]],
    hotspots: list[tuple[int, int]],
    range_: tuple[int, int] | None,
    section_hands: HandName | None = None,
) -> Case:
    return {
        "id": id_,
        "description": description,
        "score": score,
        "hands": hands,
        "sessions": [counts(s) for s in sessions],
        "hotspots": hotspots,
        "range": range_,
        "sectionHands": section_hands or hands,
    }


CASES: list[Case] = [
    case(
        "single-measure",
        "One measure with mistakes: it and one measure on each side.",
        TWINKLE,
        "right",
        [{5: 2}],
        [(5, 2)],
        (4, 6),
    ),
    case(
        "top-three-tie-by-number",
        "Four measures with mistakes; equal counts rank the lower measure first, so 9 is not a hotspot.",
        TWINKLE,
        "right",
        [{3: 1, 5: 2, 6: 1, 9: 1}],
        [(5, 2), (3, 1), (6, 1)],
        (2, 7),
    ),
    case(
        "all-tied-length-eight",
        "All counts equal: the three lowest measures; the span with context is exactly 8 measures.",
        TWINKLE,
        "right",
        [{7: 2, 2: 2, 10: 2, 4: 2}],
        [(2, 2), (4, 2), (7, 2)],
        (1, 8),
    ),
    case(
        "length-nine-falls-back",
        "Span with context is 9 measures, over the limit: the worst measure (tie, lower number) with context.",
        TWINKLE,
        "right",
        [{2: 1, 8: 1}],
        [(2, 1), (8, 1)],
        (1, 3),
    ),
    case(
        "long-span-first-edge",
        "Span 1-11 is over the limit; the worst measure is the first, so context is on one side only.",
        TWINKLE,
        "right",
        [{1: 3, 10: 1}],
        [(1, 3), (10, 1)],
        (1, 2),
    ),
    case(
        "first-measure",
        "The first measure: no measure before it.",
        TWINKLE,
        "right",
        [{1: 1}],
        [(1, 1)],
        (1, 2),
    ),
    case(
        "last-measure",
        "The last measure: no measure after it.",
        TWINKLE,
        "right",
        [{12: 4}],
        [(12, 4)],
        (11, 12),
    ),
    case(
        "no-mistakes",
        "A clean session: no hotspots, no list and no button.",
        TWINKLE,
        "right",
        [{}],
        [],
        None,
    ),
    case(
        "cumulative",
        "History sums three sessions per measure (7: 3, 3: 2, 11: 1); the span is too long, so the worst one.",
        TWINKLE,
        "right",
        [{3: 1, 7: 1}, {7: 2}, {3: 1, 11: 1}],
        [(7, 3), (3, 2), (11, 1)],
        (6, 8),
    ),
    case(
        "cumulative-with-clean-session",
        "A clean saved session adds nothing to the sum.",
        TWINKLE,
        "both",
        [{4: 1}, {}, {4: 1, 6: 1}],
        [(4, 2), (6, 1)],
        (3, 7),
    ),
    case(
        "measure-not-in-score",
        "Counts for a measure the score does not have are ignored.",
        TWINKLE,
        "right",
        [{14: 5, 4: 1}],
        [(4, 1)],
        (3, 5),
    ),
    case(
        "volta",
        "Measure 3 is the second ending: the section 2-4 passes through the repeat back to measure 1.",
        DS_CODA,
        "right",
        [{3: 2}],
        [(3, 2)],
        (2, 4),
    ),
    case(
        "ds-to-coda",
        "The last measure (coda) with both hands: the section 5-6 runs through the D.S. to the coda.",
        DS_CODA,
        "both",
        [{6: 1}],
        [(6, 1)],
        (5, 6),
    ),
    case(
        "left-hand-without-first-measure",
        "The left hand has no notes in measure 1, so measure 2 is its first measure: no context before it.",
        NESTED,
        "left",
        [{2: 1}],
        [(2, 1)],
        (2, 3),
    ),
    case(
        "hotspot-without-selected-hand",
        "From History with the left hand selected, hotspot measure 1 has no left-hand note: "
        "the section switches to both hands and runs 1-3.",
        NESTED,
        "left",
        [{1: 2}, {2: 1}],
        [(1, 2), (2, 1)],
        (1, 3),
        "both",
    ),
    case(
        "pickup",
        "A pickup measure 0 is the context before measure 1.",
        SINGLE,
        "right",
        [{1: 1}],
        [(1, 1)],
        (0, 2),
    ),
    case(
        "repeated-measure",
        "Measure 3 is played three times; its occurrences add up, and the section 2-4 plays all three.",
        SINGLE,
        "right",
        [{3: 1}, {3: 2}],
        [(3, 3)],
        (2, 4),
    ),
]


def load_events(score: str, hands: HandName) -> list[Event]:
    data = json.loads((FIXTURES / score).read_text(encoding="utf-8"))
    events: list[Event] = data[hands]
    return events


def occurrence(e: Event) -> int:
    return e.get("occurrence", 1)


def hotspots(score: str, sessions: list[list[Count]]) -> list[Count]:
    piece = {e["measure"] for e in load_events(score, "both")}
    total: dict[int, int] = {}
    for session in sessions:
        for c in session:
            if c["measure"] in piece and c["count"] > 0:
                total[c["measure"]] = total.get(c["measure"], 0) + c["count"]
    ranked = sorted(total.items(), key=lambda mc: (-mc[1], mc[0]))
    return [{"measure": m, "count": c} for m, c in ranked[:MAX_HOTSPOTS]]


def span(measures: list[int], lo: int, hi: int) -> tuple[int, int, int]:
    below = [m for m in measures if m < lo]
    above = [m for m in measures if m > hi]
    first = below[-1] if below else measures[0]
    last = above[0] if above else measures[-1]
    return first, last, sum(1 for m in measures if first <= m <= last)


def select(events: list[Event], first: int, last: int) -> tuple[int, int] | None:
    """R8.10: from measure `first`, occurrence 1, to the end of the first run of `last` at or after it."""
    start = next(
        (
            i
            for i, e in enumerate(events)
            if e["measure"] == first and occurrence(e) == 1
        ),
        None,
    )
    if start is None:
        return None
    i = next(
        (j for j in range(start, len(events)) if events[j]["measure"] == last), None
    )
    if i is None:
        return None
    while i + 1 < len(events) and events[i + 1]["measure"] == last:
        i += 1
    return start, i


def section(score: str, hands: HandName, spots: list[Count]) -> Section | None:
    if not spots:
        return None
    numbers = [c["measure"] for c in spots]
    events = load_events(score, hands)
    measures = sorted({e["measure"] for e in events})
    if not set(numbers) <= set(measures):
        hands = "both"
        events = load_events(score, hands)
        measures = sorted({e["measure"] for e in events})
    first, last, length = span(measures, min(numbers), max(numbers))
    if length > MAX_LENGTH:
        first, last, _ = span(measures, numbers[0], numbers[0])
    selected = select(events, first, last)
    if selected is None:
        return None
    result: Section = {
        "hands": hands,
        "from": first,
        "fromOccurrence": 1,
        "to": last,
        "firstEvent": selected[0],
        "lastEvent": selected[1],
    }
    return result


def build(c: Case) -> OutCase:
    spots = hotspots(c["score"], c["sessions"])
    got = [(s["measure"], s["count"]) for s in spots]
    if got != c["hotspots"]:
        raise SystemExit(f"{c['id']}: hotspots {got} != {c['hotspots']}")
    sec = section(c["score"], c["hands"], spots)
    got_range = None if sec is None else (sec["from"], sec["to"])
    if got_range != c["range"]:
        raise SystemExit(f"{c['id']}: section {got_range} != {c['range']}")
    if sec is not None and sec["hands"] != c["sectionHands"]:
        raise SystemExit(f"{c['id']}: hands {sec['hands']} != {c['sectionHands']}")
    return {
        "id": c["id"],
        "description": c["description"],
        "score": c["score"],
        "hands": c["hands"],
        "sessions": c["sessions"],
        "expected": {"hotspots": spots, "section": sec},
    }


def main() -> None:
    out = {"rule": "R10", "cases": [build(c) for c in CASES]}
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(
        json.dumps(out, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
        newline="\n",
    )
    print(f"wrote {OUT.relative_to(FIXTURES)} ({len(CASES)} cases)")


if __name__ == "__main__":
    main()
