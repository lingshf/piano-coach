"""Generate fixtures/chunks/chunks.json for rule R12 (practise in chunks).

Each case is written by hand with its expected chunks (written measures) and the move
after every pass; the reference implementation below must agree with them, and writes
the event ranges, steps and saved record.
"""

from __future__ import annotations

import json
from pathlib import Path
from typing import Literal, TypedDict

FIXTURES = Path(__file__).resolve().parent.parent
OUT = FIXTURES / "chunks" / "chunks.json"
CHUNK = 2
STEP_NEEDED = 2
MAX_PASSES = 100

HandName = Literal["both", "right", "left"]
Move = Literal["stay", "next", "goalReached", "passLimitReached"]
CODES: dict[str, Move] = {
    "s": "stay",
    "n": "next",
    "g": "goalReached",
    "l": "passLimitReached",
}


class Event(TypedDict, total=False):
    measure: int
    occurrence: int


Range = TypedDict(
    "Range",
    {"firstEvent": int, "lastEvent": int, "from": int, "to": int},
)

Step = TypedDict(
    "Step",
    {
        "step": int,
        "firstChunk": int,
        "lastChunk": int,
        "firstEvent": int,
        "lastEvent": int,
        "from": int,
        "to": int,
        "needed": int,
    },
)

Visit = TypedDict(
    "Visit",
    {"step": int, "from": int, "to": int, "passes": int, "cleanPasses": int},
)


class PassResult(TypedDict):
    step: int
    clean: bool
    move: Move


class Record(TypedDict):
    steps: list[Visit]
    completed: bool


class Expected(TypedDict):
    sectionEvents: int
    playedMeasures: int
    chunks: list[Range]
    steps: list[Step]
    passes: list[PassResult]
    result: Move | None
    record: Record


SectionInput = TypedDict("SectionInput", {"from": int, "to": int})


class PassInput(TypedDict):
    wrongNotes: int


class OutCase(TypedDict):
    id: str
    description: str
    score: str
    hands: HandName
    section: SectionInput | None
    goal: int
    passes: list[PassInput]
    expected: Expected


class Case(TypedDict):
    id: str
    description: str
    score: str
    hands: HandName
    section: SectionInput | None
    goal: int
    pattern: str
    chunks: list[tuple[int, int]]
    moves: str


TWINKLE = "expected/twinkle.expected-events.json"
DS_CODA = "complex/expected/synthetic-ds-coda.expected-events.json"
SINGLE = "complex/expected/synthetic-single-staff.expected-events.json"


def sec(first: int, last: int) -> SectionInput:
    return {"from": first, "to": last}


def case(
    id_: str,
    description: str,
    score: str,
    hands: HandName,
    section: SectionInput | None,
    goal: int,
    pattern: str,
    chunks: list[tuple[int, int]],
    moves: str,
) -> Case:
    return {
        "id": id_,
        "description": description,
        "score": score,
        "hands": hands,
        "section": section,
        "goal": goal,
        "pattern": pattern,
        "chunks": chunks,
        "moves": moves,
    }


def clean_steps(chunks: int, goal: int) -> tuple[str, str]:
    """Pattern and moves when every pass is clean."""
    need = min(STEP_NEEDED, goal)
    steps = 2 * chunks - 1
    pattern = "o" * (need * (steps - 1) + goal)
    moves = ("s" * (need - 1) + "n") * (steps - 1) + "s" * (goal - 1) + "g"
    return pattern, moves


TW_ALL = clean_steps(6, 3)
TW_GOAL1 = clean_steps(3, 1)
DS_ALL = clean_steps(5, 2)

CASES: list[Case] = [
    case(
        "whole-piece",
        "Twelve measures make six chunks and eleven steps; every pass clean, goal 3.",
        TWINKLE,
        "right",
        None,
        3,
        TW_ALL[0],
        [(1, 2), (3, 4), (5, 6), (7, 8), (9, 10), (11, 12)],
        TW_ALL[1],
    ),
    case(
        "odd-section",
        "Measures 1–5: the odd measure joins the last chunk (3–5). Goal 2.",
        TWINKLE,
        "right",
        sec(1, 5),
        2,
        "oooooo",
        [(1, 2), (3, 5)],
        "snsnsg",
    ),
    case(
        "three-measures",
        "A section of three measures is one chunk: plain practice to the goal.",
        TWINKLE,
        "right",
        sec(3, 5),
        3,
        "ooo",
        [(3, 5)],
        "ssg",
    ),
    case(
        "four-measures",
        "Four measures make two chunks of two.",
        TWINKLE,
        "both",
        sec(5, 8),
        3,
        "ooooooo",
        [(5, 6), (7, 8)],
        "snsnssg",
    ),
    case(
        "mistakes-reset",
        "A pass with a wrong note resets the step's count; it never moves back.",
        TWINKLE,
        "right",
        sec(1, 4),
        2,
        "oxooxooxoo",
        [(1, 2), (3, 4)],
        "sssnssnssg",
    ),
    case(
        "goal-one",
        "Goal 1: each step needs one clean pass.",
        TWINKLE,
        "right",
        sec(1, 6),
        1,
        TW_GOAL1[0],
        [(1, 2), (3, 4), (5, 6)],
        TW_GOAL1[1],
    ),
    case(
        "repeats-and-jumps",
        "D.S. al Coda: ten played measures in performance order make five chunks.",
        DS_CODA,
        "right",
        None,
        2,
        DS_ALL[0],
        [(1, 2), (1, 3), (4, 5), (1, 3), (4, 6)],
        DS_ALL[1],
    ),
    case(
        "repeated-measure",
        "Measure 3 played three times in a row is three played measures; D.C. returns to the pickup (m. 4–0).",
        SINGLE,
        "both",
        None,
        2,
        DS_ALL[0],
        [(0, 1), (2, 3), (3, 3), (4, 0), (1, 2)],
        DS_ALL[1],
    ),
    case(
        "pass-limit",
        "100 passes with a wrong note on the first step: the session ends at the pass limit.",
        TWINKLE,
        "right",
        sec(1, 4),
        3,
        "x" * 100,
        [(1, 2), (3, 4)],
        "s" * 99 + "l",
    ),
    case(
        "pass-limit-before-next",
        "98 passes with a wrong note, then 2 clean on the first step: the 100th pass would move on, but the pass limit ends the session first.",
        TWINKLE,
        "right",
        sec(1, 4),
        3,
        "x" * 98 + "oo",
        [(1, 2), (3, 4)],
        "s" * 99 + "l",
    ),
]


def load_events(score: str, hands: HandName) -> list[Event]:
    data = json.loads((FIXTURES / score).read_text(encoding="utf-8"))
    events: list[Event] = data[hands]
    return events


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


def played_measures(events: list[Event]) -> list[tuple[int, int]]:
    """Runs of consecutive events with the same measure and occurrence, as index ranges."""
    runs: list[tuple[int, int]] = []
    for i, e in enumerate(events):
        if i and (e["measure"], occurrence(e)) == (
            events[i - 1]["measure"],
            occurrence(events[i - 1]),
        ):
            runs[-1] = (runs[-1][0], i)
        else:
            runs.append((i, i))
    return runs


def make_chunks(events: list[Event], runs: list[tuple[int, int]]) -> list[Range]:
    if len(runs) <= CHUNK + 1:
        groups = [runs]
    else:
        groups = [runs[i : i + CHUNK] for i in range(0, len(runs), CHUNK)]
        if len(groups[-1]) < CHUNK:
            tail = groups.pop()
            groups[-1] = groups[-1] + tail
    return [
        {
            "firstEvent": g[0][0],
            "lastEvent": g[-1][1],
            "from": events[g[0][0]]["measure"],
            "to": events[g[-1][1]]["measure"],
        }
        for g in groups
    ]


def make_steps(chunks: list[Range], goal: int) -> list[Step]:
    order: list[tuple[int, int]] = [(0, 0)]
    for k in range(1, len(chunks)):
        order += [(k, k), (0, k)]
    steps: list[Step] = []
    for n, (a, b) in enumerate(order):
        steps.append(
            {
                "step": n + 1,
                "firstChunk": a + 1,
                "lastChunk": b + 1,
                "firstEvent": chunks[a]["firstEvent"],
                "lastEvent": chunks[b]["lastEvent"],
                "from": chunks[a]["from"],
                "to": chunks[b]["to"],
                "needed": goal if n == len(order) - 1 else min(STEP_NEEDED, goal),
            }
        )
    return steps


def run(
    steps: list[Step], pattern: str
) -> tuple[list[PassResult], Move | None, Record]:
    k = 0
    streak = 0
    results: list[PassResult] = []
    visits: list[Visit] = []
    result: Move | None = None
    for ch in pattern:
        if result is not None:
            raise SystemExit("input continues after the session finished")
        step = steps[k]
        if not visits or visits[-1]["step"] != step["step"]:
            visits.append(
                {
                    "step": step["step"],
                    "from": step["from"],
                    "to": step["to"],
                    "passes": 0,
                    "cleanPasses": 0,
                }
            )
        clean = ch == "o"
        visits[-1]["passes"] += 1
        if clean:
            visits[-1]["cleanPasses"] += 1
            streak += 1
        else:
            streak = 0
        move: Move = "stay"
        done = streak >= step["needed"]
        if done and k == len(steps) - 1:
            move = "goalReached"
        elif len(results) + 1 == MAX_PASSES:
            move = "passLimitReached"
        elif done:
            move = "next"
            k += 1
            streak = 0
        if move in ("goalReached", "passLimitReached"):
            result = move
        results.append({"step": step["step"], "clean": clean, "move": move})
    return results, result, {"steps": visits, "completed": result == "goalReached"}


def build(c: Case) -> OutCase:
    events = load_events(c["score"], c["hands"])
    if c["section"] is None:
        first, last = 0, len(events) - 1
    else:
        first, last = select(events, c["section"]["from"], c["section"]["to"])
    events = events[first : last + 1]
    runs = played_measures(events)
    chunks = make_chunks(events, runs)
    got_chunks = [(ch["from"], ch["to"]) for ch in chunks]
    if got_chunks != c["chunks"]:
        raise SystemExit(f"{c['id']}: chunks {got_chunks} != {c['chunks']}")
    steps = make_steps(chunks, c["goal"])
    passes, result, record = run(steps, c["pattern"])
    got_moves = "".join(
        next(k for k, v in CODES.items() if v == p["move"]) for p in passes
    )
    if got_moves != c["moves"]:
        raise SystemExit(f"{c['id']}: moves {got_moves} != {c['moves']}")
    return {
        "id": c["id"],
        "description": c["description"],
        "score": c["score"],
        "hands": c["hands"],
        "section": c["section"],
        "goal": c["goal"],
        "passes": [{"wrongNotes": 0 if ch == "o" else 1} for ch in c["pattern"]],
        "expected": {
            "sectionEvents": len(events),
            "playedMeasures": len(runs),
            "chunks": chunks,
            "steps": steps,
            "passes": passes,
            "result": result,
            "record": record,
        },
    }


def main() -> None:
    out = {"rule": "R12", "cases": [build(c) for c in CASES]}
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(
        json.dumps(out, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
        newline="\n",
    )
    print(f"wrote {OUT.relative_to(FIXTURES)} ({len(CASES)} cases)")


if __name__ == "__main__":
    main()
