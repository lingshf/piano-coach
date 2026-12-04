"""Generate fixtures/hands/hands.json for rule R13 (hands in turn).

Each case is written by hand with its expected stages and the move after every pass;
the reference implementation below must agree with them, and writes the event ranges
and saved record.
"""

from __future__ import annotations

import json
from pathlib import Path
from typing import Literal, TypedDict

FIXTURES = Path(__file__).resolve().parent.parent
OUT = FIXTURES / "hands" / "hands.json"
STAGE_NEEDED = 2
MAX_PASSES = 100

HandName = Literal["both", "right", "left"]
Move = Literal["stay", "next", "goalReached", "passLimitReached"]
CODES: dict[str, Move] = {
    "s": "stay",
    "n": "next",
    "g": "goalReached",
    "l": "passLimitReached",
}
ORDER: tuple[HandName, ...] = ("right", "left", "both")


class Event(TypedDict, total=False):
    measure: int
    occurrence: int
    quarter: float


class Stage(TypedDict):
    stage: int
    hands: HandName
    firstEvent: int
    lastEvent: int
    events: int
    needed: int


class Visit(TypedDict):
    stage: int
    hands: HandName
    passes: int
    cleanPasses: int


class PassResult(TypedDict):
    stage: int
    clean: bool
    move: Move


class Record(TypedDict):
    stages: list[Visit]
    completed: bool


class Expected(TypedDict):
    stages: list[Stage]
    passes: list[PassResult]
    result: Move | None
    record: Record


SectionInput = TypedDict("SectionInput", {"from": int, "to": int})


class PassInput(TypedDict):
    wrongNotes: int


class Case(TypedDict):
    id: str
    description: str
    score: str
    section: SectionInput | None
    goal: int
    pattern: str
    stages: list[tuple[HandName, int]]
    moves: str


class OutCase(TypedDict):
    id: str
    description: str
    score: str
    section: SectionInput | None
    goal: int
    passes: list[PassInput]
    expected: Expected


TWINKLE = "expected/twinkle.expected-events.json"
DS_CODA = "complex/expected/synthetic-ds-coda.expected-events.json"
NESTED = "complex/expected/synthetic-nested-repeats.expected-events.json"
SINGLE = "complex/expected/synthetic-single-staff.expected-events.json"


def sec(first: int, last: int) -> SectionInput:
    return {"from": first, "to": last}


def case(
    id_: str,
    description: str,
    score: str,
    section: SectionInput | None,
    goal: int,
    pattern: str,
    stages: list[tuple[HandName, int]],
    moves: str,
) -> Case:
    return {
        "id": id_,
        "description": description,
        "score": score,
        "section": section,
        "goal": goal,
        "pattern": pattern,
        "stages": stages,
        "moves": moves,
    }


CASES: list[Case] = [
    case(
        "whole-piece",
        "Right hand, left hand, then both, every pass clean, goal 3.",
        DS_CODA,
        None,
        3,
        "ooooooo",
        [("right", 14), ("left", 14), ("both", 18)],
        "snsnssg",
    ),
    case(
        "section",
        "Measures 4–6 run through the D.S. to the coda; each hand covers the same span of the performance.",
        DS_CODA,
        sec(4, 6),
        2,
        "oooooo",
        [("right", 7), ("left", 9), ("both", 10)],
        "snsnsg",
    ),
    case(
        "mistakes-reset",
        "A pass with a wrong note resets the stage's count; stages never move back.",
        TWINKLE,
        sec(1, 4),
        2,
        "oxoooooxoo",
        [("right", 14), ("left", 7), ("both", 14)],
        "sssnsnsssg",
    ),
    case(
        "goal-one",
        "Goal 1: each stage needs one clean pass.",
        TWINKLE,
        None,
        1,
        "ooo",
        [("right", 42), ("left", 22), ("both", 42)],
        "nng",
    ),
    case(
        "other-hand-silent",
        "Measure 1 has no left-hand note: no one-hand stage, plain practice with both hands.",
        NESTED,
        sec(1, 1),
        2,
        "oo",
        [("both", 2)],
        "sg",
    ),
    case(
        "one-staff",
        "A one-staff piano part has no left hand: only the both-hands stage.",
        SINGLE,
        None,
        3,
        "ooo",
        [("both", 20)],
        "ssg",
    ),
    case(
        "pass-limit",
        "100 passes with a wrong note in the right-hand stage: the session ends at the pass limit.",
        TWINKLE,
        sec(1, 4),
        3,
        "x" * 100,
        [("right", 14), ("left", 7), ("both", 14)],
        "s" * 99 + "l",
    ),
    case(
        "pass-limit-before-next",
        "98 passes with a wrong note, then 2 clean in the right-hand stage: the 100th pass would move on, but the pass limit ends the session first.",
        TWINKLE,
        sec(1, 4),
        3,
        "x" * 98 + "oo",
        [("right", 14), ("left", 7), ("both", 14)],
        "s" * 99 + "l",
    ),
]


def load(score: str) -> dict[HandName, list[Event]]:
    data: dict[HandName, list[Event]] = json.loads(
        (FIXTURES / score).read_text(encoding="utf-8")
    )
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


def hand_range(events: list[Event], q0: float, q1: float) -> tuple[int, int] | None:
    inside = [i for i, e in enumerate(events) if q0 - 1e-6 <= e["quarter"] <= q1 + 1e-6]
    return (inside[0], inside[-1]) if inside else None


def make_stages(
    data: dict[HandName, list[Event]], section: SectionInput | None, goal: int
) -> list[Stage]:
    both = data["both"]
    if section is None:
        first, last = 0, len(both) - 1
    else:
        first, last = select(both, section["from"], section["to"])
    q0, q1 = both[first]["quarter"], both[last]["quarter"]
    ranges: dict[HandName, tuple[int, int] | None] = {
        "right": hand_range(data["right"], q0, q1),
        "left": hand_range(data["left"], q0, q1),
        "both": (first, last),
    }
    split = ranges["right"] is not None and ranges["left"] is not None
    hands = ORDER if split else ("both",)
    stages: list[Stage] = []
    for n, h in enumerate(hands):
        r = ranges[h]
        assert r is not None
        stages.append(
            {
                "stage": n + 1,
                "hands": h,
                "firstEvent": r[0],
                "lastEvent": r[1],
                "events": r[1] - r[0] + 1,
                "needed": goal if h == "both" else min(STAGE_NEEDED, goal),
            }
        )
    return stages


def run(
    stages: list[Stage], pattern: str
) -> tuple[list[PassResult], Move | None, Record]:
    k = 0
    streak = 0
    results: list[PassResult] = []
    visits: list[Visit] = []
    result: Move | None = None
    for ch in pattern:
        if result is not None:
            raise SystemExit("input continues after the session finished")
        stage = stages[k]
        if not visits or visits[-1]["stage"] != stage["stage"]:
            visits.append(
                {
                    "stage": stage["stage"],
                    "hands": stage["hands"],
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
        done = streak >= stage["needed"]
        if done and k == len(stages) - 1:
            move = "goalReached"
        elif len(results) + 1 == MAX_PASSES:
            move = "passLimitReached"
        elif done:
            move = "next"
            k += 1
            streak = 0
        if move in ("goalReached", "passLimitReached"):
            result = move
        results.append({"stage": stage["stage"], "clean": clean, "move": move})
    return results, result, {"stages": visits, "completed": result == "goalReached"}


def build(c: Case) -> OutCase:
    stages = make_stages(load(c["score"]), c["section"], c["goal"])
    got = [(s["hands"], s["events"]) for s in stages]
    if got != c["stages"]:
        raise SystemExit(f"{c['id']}: stages {got} != {c['stages']}")
    passes, result, record = run(stages, c["pattern"])
    got_moves = "".join(
        next(k for k, v in CODES.items() if v == p["move"]) for p in passes
    )
    if got_moves != c["moves"]:
        raise SystemExit(f"{c['id']}: moves {got_moves} != {c['moves']}")
    return {
        "id": c["id"],
        "description": c["description"],
        "score": c["score"],
        "section": c["section"],
        "goal": c["goal"],
        "passes": [{"wrongNotes": 0 if ch == "o" else 1} for ch in c["pattern"]],
        "expected": {
            "stages": stages,
            "passes": passes,
            "result": result,
            "record": record,
        },
    }


def main() -> None:
    out = {"rule": "R13", "cases": [build(c) for c in CASES]}
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(
        json.dumps(out, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
        newline="\n",
    )
    print(f"wrote {OUT.relative_to(FIXTURES)} ({len(CASES)} cases)")


if __name__ == "__main__":
    main()
