"""Generate fixtures/ladder/ladder.json for rule R11 (tempo ladder).

Each case is written by hand with its expected moves and record; the reference
implementation below must agree with them, and writes the full expected output.
"""

from __future__ import annotations

import json
from pathlib import Path
from typing import Literal, TypedDict

OUT = Path(__file__).resolve().parent.parent / "ladder" / "ladder.json"
STEPS = (60, 70, 80, 90, 100)
NEEDED = 2
MAX_PASSES = 100

Move = Literal["stay", "up", "down", "complete"]


class Pass(TypedDict):
    wrongNotes: int
    missed: int


class PassResult(TypedDict):
    step: int
    percent: int
    clean: bool
    move: Move


class Visit(TypedDict):
    step: int
    percent: int
    passes: int
    cleanPasses: int


class Record(TypedDict):
    target: int
    steps: list[Visit]
    reached: int | None
    complete: bool
    endStep: int


class Expected(TypedDict):
    passes: list[PassResult]
    finished: bool
    ladder: Record


class Case(TypedDict):
    id: str
    description: str
    target: int
    input: list[Pass]
    moves: str
    reached: int | None
    endStep: int


class OutCase(TypedDict):
    id: str
    description: str
    target: int
    passes: list[Pass]
    expected: Expected


CODES: dict[str, Move] = {"s": "stay", "u": "up", "d": "down", "c": "complete"}
CLEAN: Pass = {"wrongNotes": 0, "missed": 0}
WRONG: Pass = {"wrongNotes": 1, "missed": 0}
MISSED: Pass = {"wrongNotes": 0, "missed": 1}


def passes(pattern: str) -> list[Pass]:
    """`o` is a clean pass, `x` one with a wrong note, `m` one with a missed event."""
    return [{"o": CLEAN, "x": WRONG, "m": MISSED}[ch] for ch in pattern]


def case(
    id_: str,
    description: str,
    target: int,
    pattern: str,
    moves: str,
    reached: int | None,
    end_step: int,
) -> Case:
    return {
        "id": id_,
        "description": description,
        "target": target,
        "input": passes(pattern),
        "moves": moves,
        "reached": reached,
        "endStep": end_step,
    }


CASES: list[Case] = [
    case(
        "straight-up",
        "Ten clean passes at target 100 %: up every two passes, complete on the last step.",
        100,
        "oooooooooo",
        "sususususc",
        100,
        5,
    ),
    case(
        "rounding",
        "Target 75 %: steps 45, 53, 60, 68 and 75 % (half up). Stopped on step 4 after one clean pass.",
        75,
        "ooooooo",
        "sususus",
        60,
        4,
    ),
    case(
        "lowest-target",
        "Target 50 %: steps 30, 35, 40, 45 and 50 %, below the 50 % setting minimum.",
        50,
        "oooooooooo",
        "sususususc",
        50,
        5,
    ),
    case(
        "highest-target",
        "Target 120 %: steps 72, 84, 96, 108 and 120 %.",
        120,
        "oooooooooo",
        "sususususc",
        120,
        5,
    ),
    case(
        "drop-back",
        "Up to step 2, two passes with mistakes drop back to step 1, then up again twice.",
        100,
        "ooxxoooo",
        "susdsusu",
        70,
        3,
    ),
    case(
        "alternating-stays",
        "Clean and unclean passes alternate: neither count reaches 2, so the step stays.",
        100,
        "ooxoxoxo",
        "sussssss",
        60,
        2,
    ),
    case(
        "first-step-holds",
        "Unclean passes on the first step never move down; reached stays null.",
        80,
        "xxxxx",
        "sssss",
        None,
        1,
    ),
    case(
        "missed-is-not-clean",
        "A missed event makes a pass unclean like a wrong note does.",
        100,
        "oommm",
        "susds",
        60,
        1,
    ),
    case(
        "down-from-top",
        "On the last step two unclean passes drop to step 4; two clean passes there go back up.",
        100,
        "ooooooooxxoo",
        "susususus" + "dsu",
        90,
        5,
    ),
    case(
        "pass-limit",
        "100 unclean passes on the first step: the session finishes at the pass limit.",
        100,
        "x" * 100,
        "s" * 100,
        None,
        1,
    ),
    case(
        "ends-after-drop",
        "Clean, clean, clean, unclean, unclean: up to step 2, then down. The saved record ends on step 1.",
        100,
        "oooxx",
        "sussd",
        60,
        1,
    ),
    case(
        "ends-without-drop",
        "Clean, clean, unclean, clean, unclean: the same visits as ends-after-drop, but it ends on step 2.",
        100,
        "ooxox",
        "susss",
        60,
        2,
    ),
    case(
        "pass-limit-moves-up",
        "98 unclean passes, then 2 clean: pass 100 moves up and the session ends on step 2.",
        100,
        "x" * 98 + "oo",
        "s" * 99 + "u",
        60,
        2,
    ),
]


def percent(target: int, step: int) -> int:
    return (target * STEPS[step] + 50) // 100


def run(target: int, input_: list[Pass]) -> Expected:
    step = 0
    clean_run = 0
    bad_run = 0
    reached: int | None = None
    complete = False
    results: list[PassResult] = []
    visits: list[Visit] = [
        {"step": 1, "percent": percent(target, 0), "passes": 0, "cleanPasses": 0}
    ]
    for p in input_:
        if complete or len(results) == MAX_PASSES:
            raise SystemExit("input continues after the session finished")
        clean = p["wrongNotes"] == 0 and p["missed"] == 0
        visit = visits[-1]
        visit["passes"] += 1
        if clean:
            visit["cleanPasses"] += 1
            clean_run, bad_run = clean_run + 1, 0
        else:
            clean_run, bad_run = 0, bad_run + 1
        move: Move = "stay"
        if clean_run >= NEEDED:
            reached = max(reached or 0, percent(target, step))
            move = "complete" if step == len(STEPS) - 1 else "up"
        elif bad_run >= NEEDED and step > 0:
            move = "down"
        results.append(
            {
                "step": step + 1,
                "percent": percent(target, step),
                "clean": clean,
                "move": move,
            }
        )
        if move == "complete":
            complete = True
        elif move in ("up", "down"):
            step += 1 if move == "up" else -1
            clean_run = bad_run = 0
            visits.append(
                {
                    "step": step + 1,
                    "percent": percent(target, step),
                    "passes": 0,
                    "cleanPasses": 0,
                }
            )
    if visits[-1]["passes"] == 0:
        visits.pop()
    return {
        "passes": results,
        "finished": complete or len(results) == MAX_PASSES,
        "ladder": {
            "target": target,
            "steps": visits,
            "reached": reached,
            "complete": complete,
            "endStep": step + 1,
        },
    }


def build(c: Case) -> OutCase:
    expected = run(c["target"], c["input"])
    moves = "".join(
        next(k for k, v in CODES.items() if v == r["move"]) for r in expected["passes"]
    )
    if moves != c["moves"]:
        raise SystemExit(f"{c['id']}: moves {moves} != {c['moves']}")
    if expected["ladder"]["reached"] != c["reached"]:
        raise SystemExit(
            f"{c['id']}: reached {expected['ladder']['reached']} != {c['reached']}"
        )
    if expected["ladder"]["endStep"] != c["endStep"]:
        raise SystemExit(
            f"{c['id']}: endStep {expected['ladder']['endStep']} != {c['endStep']}"
        )
    return {
        "id": c["id"],
        "description": c["description"],
        "target": c["target"],
        "passes": c["input"],
        "expected": expected,
    }


def main() -> None:
    out = {"rule": "R11", "steps": list(STEPS), "cases": [build(c) for c in CASES]}
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(f"wrote ladder/ladder.json ({len(CASES)} cases)")


if __name__ == "__main__":
    main()
