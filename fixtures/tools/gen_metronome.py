"""Generate fixtures/metronome/metronome.json for rule R14 (count-in and metronome).

Each case is written by hand with its expected count-in beats, beat length and the
quarters of its metronome clicks; the reference implementation below must agree with
them, and writes the full click schedule with song times.
"""

from __future__ import annotations

import json
import math
from pathlib import Path
from typing import Literal, TypedDict

FIXTURES = Path(__file__).resolve().parent.parent
OUT = FIXTURES / "metronome" / "metronome.json"
MIN_COUNT_IN = 2

HandName = Literal["both", "right", "left"]


class Event(TypedDict, total=False):
    measure: int
    occurrence: int
    quarter: float


class Measure(TypedDict):
    measure: int
    occurrence: int
    quarter: float
    length: float


class TempoPoint(TypedDict):
    quarter: float
    bpm: float


class CountInClick(TypedDict):
    timeMs: float
    accent: bool


class Click(TypedDict):
    measure: int
    occurrence: int
    quarter: float
    timeMs: float
    accent: bool


class Expected(TypedDict):
    countInBeats: int
    beatMs: float
    firstEventMs: float
    countIn: list[CountInClick]
    clicks: list[Click]


SectionInput = TypedDict("SectionInput", {"from": int, "to": int})


class Case(TypedDict):
    id: str
    description: str
    score: str
    hands: HandName
    section: SectionInput | None
    tempoPercent: int
    countInBeats: int
    beatMs: float
    quarters: list[float]


class OutCase(TypedDict):
    id: str
    description: str
    score: str
    hands: HandName
    section: SectionInput | None
    tempoPercent: int
    expected: Expected


DS_CODA = "complex/expected/synthetic-ds-coda.expected-events.json"
SINGLE = "complex/expected/synthetic-single-staff.expected-events.json"
NESTED = "complex/expected/synthetic-nested-repeats.expected-events.json"
SATIE = "complex/expected/satie-gymnopedie-1.expected-events.json"
FUR_ELISE = "complex/expected/fur-elise.expected-events.json"


def sec(first: int, last: int) -> SectionInput:
    return {"from": first, "to": last}


def quarters(start: float, stop: float, step: float = 1.0) -> list[float]:
    out: list[float] = []
    q = start
    while q < stop - 1e-9:
        out.append(q)
        q += step
    return out


def case(
    id_: str,
    description: str,
    score: str,
    hands: HandName,
    section: SectionInput | None,
    tempo_percent: int,
    count_in: int,
    beat_ms: float,
    clicks: list[float],
) -> Case:
    return {
        "id": id_,
        "description": description,
        "score": score,
        "hands": hands,
        "section": section,
        "tempoPercent": tempo_percent,
        "countInBeats": count_in,
        "beatMs": beat_ms,
        "quarters": clicks,
    }


CASES: list[Case] = [
    case(
        "tempo-changes",
        "Two-quarter measures through repeats, D.S. and coda; clicks follow the tempo map (100, 80, 100, 80, 120).",
        DS_CODA,
        "both",
        None,
        100,
        2,
        600.0,
        quarters(0, 20),
    ),
    case(
        "slower",
        "The same piece at 75 %: every interval is scaled by 100/75.",
        DS_CODA,
        "both",
        None,
        75,
        2,
        800.0,
        quarters(0, 20),
    ),
    case(
        "section-mid-piece",
        "Measures 4-6 start at quarter 8 (100 BPM); the tempo drops to 80 one quarter later.",
        DS_CODA,
        "both",
        sec(4, 6),
        100,
        2,
        600.0,
        quarters(8, 20),
    ),
    case(
        "pickup",
        "A one-quarter pickup: the count-in uses the next measure, three quarters.",
        SINGLE,
        "both",
        None,
        100,
        3,
        500.0,
        quarters(0, 26),
    ),
    case(
        "pickup-only-section",
        "A section of just the one-quarter pickup: the next measure lies outside it, so the count-in is the minimum, 2.",
        SINGLE,
        "both",
        sec(0, 0),
        100,
        2,
        500.0,
        [0.0],
    ),
    case(
        "three-eight",
        "Measures of 1.5 quarters: two quarter clicks each, a count-in of 2; the pickup is left out by the section.",
        FUR_ELISE,
        "both",
        sec(1, 2),
        100,
        2,
        60000 / 72,
        [0.5, 1.5, 2.0, 3.0],
    ),
    case(
        "lowest-percent",
        "Three-quarter measures at 50 %: 60 BPM, a count-in of 3.",
        SATIE,
        "both",
        sec(1, 2),
        50,
        3,
        1000.0,
        quarters(0, 6),
    ),
    case(
        "hand-starts-later",
        "The left hand's first event is in measure 2: count-in and clicks start there.",
        NESTED,
        "left",
        None,
        100,
        2,
        500.0,
        quarters(2, 34),
    ),
]


def load(score: str) -> dict[str, object]:
    data: dict[str, object] = json.loads((FIXTURES / score).read_text(encoding="utf-8"))
    return data


def occurrence(e: Event) -> int:
    return e.get("occurrence", 1)


def select(events: list[Event], first: int, last: int) -> tuple[int, int]:
    """R8.10 with fromOccurrence 1."""
    start = next(
        i for i, e in enumerate(events) if e["measure"] == first and occurrence(e) == 1
    )
    i = next(j for j in range(start, len(events)) if events[j]["measure"] == last)
    while i + 1 < len(events) and events[i + 1]["measure"] == last:
        i += 1
    return start, i


def bpm_at(tempo_map: list[TempoPoint], q: float) -> float:
    return [p for p in tempo_map if p["quarter"] <= q + 1e-9][-1]["bpm"]


def time_at(tempo_map: list[TempoPoint], q: float) -> float:
    """R8.7: ms from quarter 0 at 100 %."""
    ms = 0.0
    for i, p in enumerate(tempo_map):
        end = tempo_map[i + 1]["quarter"] if i + 1 < len(tempo_map) else math.inf
        if q <= p["quarter"]:
            break
        ms += (min(q, end) - p["quarter"]) * 60000 / p["bpm"]
    return ms


def schedule(c: Case) -> Expected:
    data = load(c["score"])
    events: list[Event] = data[c["hands"]]  # type: ignore[assignment]
    measures: list[Measure] = data["measures"]  # type: ignore[assignment]
    tempo_map: list[TempoPoint] = data["tempoMap"]  # type: ignore[assignment]
    if c["section"] is None:
        first, last = 0, len(events) - 1
    else:
        first, last = select(events, c["section"]["from"], c["section"]["to"])
    q_first = events[first]["quarter"]
    q_last = events[last]["quarter"]
    i0 = max(i for i, m in enumerate(measures) if m["quarter"] <= q_first + 1e-9)
    i1 = max(i for i, m in enumerate(measures) if m["quarter"] <= q_last + 1e-9)
    played = measures[i0 : i1 + 1]
    length = played[0]["length"]
    if len(played) > 1 and length < played[1]["length"]:
        length = played[1]["length"]
    beats = max(MIN_COUNT_IN, math.ceil(length - 1e-9))
    pct = c["tempoPercent"]
    beat_ms = 60000 * 100 / (bpm_at(tempo_map, q_first) * pct)
    lead = beats * beat_ms
    t0 = time_at(tempo_map, q_first)

    def song(q: float) -> float:
        return round(lead + (time_at(tempo_map, q) - t0) * 100 / pct, 6)

    clicks: list[Click] = []
    for m in played:
        for k in range(math.ceil(m["length"] - 1e-9)):
            q = m["quarter"] + k
            if q < q_first - 1e-9:
                continue
            clicks.append(
                {
                    "measure": m["measure"],
                    "occurrence": m["occurrence"],
                    "quarter": q,
                    "timeMs": song(q),
                    "accent": k == 0,
                }
            )
    return {
        "countInBeats": beats,
        "beatMs": round(beat_ms, 6),
        "firstEventMs": round(lead, 6),
        "countIn": [
            {"timeMs": round(k * beat_ms, 6), "accent": k == 0} for k in range(beats)
        ],
        "clicks": clicks,
    }


def build(c: Case) -> OutCase:
    expected = schedule(c)
    if expected["countInBeats"] != c["countInBeats"]:
        raise SystemExit(f"{c['id']}: count-in {expected['countInBeats']}")
    if abs(expected["beatMs"] - c["beatMs"]) > 1e-6:
        raise SystemExit(f"{c['id']}: beatMs {expected['beatMs']}")
    got = [k["quarter"] for k in expected["clicks"]]
    if got != c["quarters"]:
        raise SystemExit(f"{c['id']}: click quarters {got}")
    return {
        "id": c["id"],
        "description": c["description"],
        "score": c["score"],
        "hands": c["hands"],
        "section": c["section"],
        "tempoPercent": c["tempoPercent"],
        "expected": expected,
    }


def main() -> None:
    out = {"rule": "R14", "cases": [build(c) for c in CASES]}
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(
        json.dumps(out, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
        newline="\n",
    )
    print(f"wrote {OUT.relative_to(FIXTURES)} ({len(CASES)} cases)")


if __name__ == "__main__":
    main()
