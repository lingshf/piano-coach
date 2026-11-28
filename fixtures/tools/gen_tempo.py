"""Generate the tempo-mode fixtures (rule R6) from hand-written cases.

Usage: python fixtures/tools/gen_tempo.py
Writes fixtures/tempo/<name>.json. Each case lists its played notes with the result the author
expects ("want"); the script grades them with a small reference implementation of R6, fails if
any result differs, and writes the computed results and report.
"""

from __future__ import annotations

import json
from pathlib import Path
from typing import Literal, NotRequired, TypedDict

ON_TIME_MS = 100.0
ACCEPT_MS = 250.0
MAX_WRONG_RECORDS = 1000

StepType = Literal["start", "pause", "resume", "on", "off"]
Grade = Literal["onTime", "early", "late", "missed"]
Result = Literal["onTime", "early", "late", "match", "wrong", "ignored"]


class Event(TypedDict):
    quarter: float
    measure: int
    beat: float
    pitches: list[int]


class Step(TypedDict):
    t: int
    type: StepType
    pitch: NotRequired[int]
    velocity: NotRequired[int]
    want: NotRequired[Result]
    result: NotRequired[Result]


class Case(TypedDict):
    description: str
    markedBpm: int
    tempoPercent: int
    countInBeats: int
    expected: list[Event]
    input: list[Step]
    reportAt: int


class GradeRecord(TypedDict):
    event: int
    measure: int
    beat: float
    grade: Grade
    offsetMs: float | None


class WrongRecord(TypedDict):
    event: int
    measure: int
    beat: float
    expected: list[int]
    played: int


class MeasureErrors(TypedDict):
    measure: int
    errors: int


class Timing(TypedDict):
    onTime: int
    early: int
    late: int
    missed: int
    meanOffsetMs: float
    meanAbsOffsetMs: float


class Report(TypedDict):
    totalEvents: int
    completedEvents: int
    firstTryEvents: int
    accuracy: float
    wrongNoteCount: int
    elapsedMs: float
    finished: bool
    grades: list[GradeRecord]
    timing: Timing
    wrongNotes: list[WrongRecord]
    measureErrors: list[MeasureErrors]


def ev(quarter: float, measure: int, beat: float, pitches: list[int]) -> Event:
    return {"quarter": quarter, "measure": measure, "beat": beat, "pitches": pitches}


def on(t: int, pitch: int, want: Result) -> Step:
    return {"t": t, "type": "on", "pitch": pitch, "velocity": 64, "want": want}


def step(t: int, kind: StepType) -> Step:
    return {"t": t, "type": kind}


def cap_input() -> list[Step]:
    # 1001 wrong notes near event 0 (measure 1), then 2 near event 1 (measure 2): only the first
    # 1000 are recorded, but every wrong note is counted, per measure too.
    steps = [step(0, "start")]
    steps += [on(1 + i, 61, "wrong") for i in range(1001)]
    steps += [on(3500, 61, "wrong"), on(3510, 61, "wrong")]
    return steps


CASES: dict[str, Case] = {
    "basic-grades": {
        "description": "120 BPM, 4-beat count-in. On time, early, late at the +250 ms edge, a missed note, a note played after its window closed (wrong) and the -100 ms on-time edge.",
        "markedBpm": 120,
        "tempoPercent": 100,
        "countInBeats": 4,
        "expected": [
            ev(0.0, 1, 1.0, [60]),
            ev(1.0, 1, 2.0, [62]),
            ev(2.0, 1, 3.0, [64]),
            ev(3.0, 1, 4.0, [65]),
            ev(4.0, 2, 1.0, [67]),
        ],
        "input": [
            step(0, "start"),
            on(2050, 60, "onTime"),
            {"t": 2100, "type": "off", "pitch": 60, "want": "ignored"},
            on(2350, 62, "early"),
            on(3250, 64, "late"),
            on(3800, 65, "wrong"),
            on(3900, 67, "onTime"),
        ],
        "reportAt": 5000,
    },
    "window-edges": {
        "description": "120 BPM, 4-beat count-in. 1 ms before the window opens is wrong, exactly -250 ms is early, 1 ms after +250 ms the event is already missed, and notes after the finish are ignored; song time stops at the finish.",
        "markedBpm": 120,
        "tempoPercent": 100,
        "countInBeats": 4,
        "expected": [
            ev(0.0, 1, 1.0, [60]),
            ev(1.0, 1, 2.0, [62]),
            ev(2.0, 1, 3.0, [64]),
        ],
        "input": [
            step(0, "start"),
            on(1749, 60, "wrong"),
            on(1750, 60, "early"),
            on(2751, 62, "wrong"),
            on(3000, 64, "onTime"),
            on(3100, 64, "ignored"),
        ],
        "reportAt": 4000,
    },
    "chord-latest-note": {
        "description": "Marked 100 BPM at 120% (120 BPM), 2-beat count-in. A chord is graded by its latest note; a repeated pitch is ignored; an unfinished chord is missed; a wrong note is recorded against the nearest event.",
        "markedBpm": 100,
        "tempoPercent": 120,
        "countInBeats": 2,
        "expected": [
            ev(0.0, 1, 1.0, [60, 64, 67]),
            ev(2.0, 1, 3.0, [62]),
            ev(4.0, 2, 1.0, [59, 62, 67]),
        ],
        "input": [
            step(0, "start"),
            on(950, 60, "match"),
            on(1000, 64, "match"),
            on(1180, 67, "late"),
            on(1190, 64, "ignored"),
            on(1980, 62, "onTime"),
            on(2800, 59, "match"),
            on(2900, 62, "match"),
            on(3000, 65, "wrong"),
        ],
        "reportAt": 3500,
    },
    "slow-tempo-pause": {
        "description": "Marked 80 BPM at 75% (60 BPM), 3-beat count-in. Notes before start and while paused are ignored; pause stops song time, so later notes are graded in song time. The report is taken mid-run.",
        "markedBpm": 80,
        "tempoPercent": 75,
        "countInBeats": 3,
        "expected": [
            ev(0.0, 1, 1.0, [60]),
            ev(1.0, 1, 2.0, [62]),
            ev(2.0, 1, 3.0, [64]),
            ev(3.0, 2, 1.0, [65]),
        ],
        "input": [
            on(100, 60, "ignored"),
            step(500, "start"),
            on(3580, 60, "onTime"),
            step(4000, "pause"),
            on(4100, 62, "ignored"),
            step(5000, "resume"),
            on(5600, 62, "onTime"),
            on(6400, 64, "onTime"),
        ],
        "reportAt": 7000,
    },
    "overlapping-windows": {
        "description": "Marked 120 BPM at 120% (144 BPM), 4-beat count-in, repeated eighth notes so windows overlap. A note before any window is wrong; each note goes to the earliest open event that still needs it.",
        "markedBpm": 120,
        "tempoPercent": 120,
        "countInBeats": 4,
        "expected": [
            ev(0.0, 1, 1.0, [60]),
            ev(0.5, 1, 1.5, [60]),
            ev(1.0, 1, 2.0, [60]),
        ],
        "input": [
            step(0, "start"),
            on(1300, 60, "wrong"),
            on(1700, 60, "onTime"),
            on(1720, 60, "early"),
            on(2100, 60, "onTime"),
        ],
        "reportAt": 3000,
    },
    "not-started": {
        "description": "Marked 90 BPM, a note before start is ignored and the report before start has zero song time and no grades.",
        "markedBpm": 90,
        "tempoPercent": 100,
        "countInBeats": 4,
        "expected": [ev(0.0, 1, 1.0, [60])],
        "input": [on(100, 60, "ignored")],
        "reportAt": 5000,
    },
    "wrong-note-cap": {
        "description": "120 BPM, 4-beat count-in, 1003 wrong notes: only the first 1000 are recorded, but wrongNoteCount and measureErrors count all of them. The events are then missed.",
        "markedBpm": 120,
        "tempoPercent": 100,
        "countInBeats": 4,
        "expected": [ev(0.0, 1, 1.0, [60]), ev(4.0, 2, 1.0, [62])],
        "input": cap_input(),
        "reportAt": 6000,
    },
}


class Tempo:
    """Reference implementation of rule R6."""

    def __init__(self, case: Case) -> None:
        self.events = case["expected"]
        bpm = case["markedBpm"] * max(50, min(120, case["tempoPercent"])) / 100
        beat_ms = 60000 / bpm
        q0 = self.events[0]["quarter"]
        self.due = [
            (case["countInBeats"] + e["quarter"] - q0) * beat_ms for e in self.events
        ]
        self.need = [set(e["pitches"]) for e in self.events]
        self.grades: list[GradeRecord | None] = [None] * len(self.events)
        self.wrong_per_event = [0] * len(self.events)
        self.wrong_per_measure: dict[int, int] = {}
        self.wrong: list[WrongRecord] = []
        self.started: int | None = None
        self.paused_at: int | None = None
        self.paused_total = 0
        self.finished_song: float | None = None

    def song(self, t: int) -> float | None:
        """Song time at real time t, or None before start."""
        if self.started is None:
            return None
        if self.finished_song is not None:
            return self.finished_song
        end = self.paused_at if self.paused_at is not None else t
        return float(end - self.started - self.paused_total)

    def close_windows(self, now: float) -> None:
        for i, due in enumerate(self.due):
            if self.grades[i] is None and due + ACCEPT_MS < now:
                self.grade(i, "missed", None, due + ACCEPT_MS)

    def grade(self, i: int, grade: Grade, offset: float | None, at: float) -> None:
        e = self.events[i]
        self.grades[i] = {
            "event": i,
            "measure": e["measure"],
            "beat": e["beat"],
            "grade": grade,
            "offsetMs": offset,
        }
        if all(g is not None for g in self.grades):
            self.finished_song = at

    def step(self, s: Step) -> Result | None:
        kind, t = s["type"], s["t"]
        if kind == "start":
            self.started = t
            return None
        if kind in ("pause", "resume"):
            if kind == "pause" and self.paused_at is None and self.started is not None:
                self.paused_at = t
            elif kind == "resume" and self.paused_at is not None:
                self.paused_total += t - self.paused_at
                self.paused_at = None
            return None
        now = self.song(t)
        if now is None or self.paused_at is not None or self.finished_song is not None:
            return "ignored"
        if kind != "on" or s.get("velocity", 0) == 0:
            return "ignored"
        self.close_windows(now)
        if self.finished_song is not None:
            return "ignored"
        return self.play(s["pitch"], now)

    def play(self, pitch: int, now: float) -> Result:
        in_window = [
            i
            for i, due in enumerate(self.due)
            if due - ACCEPT_MS <= now <= due + ACCEPT_MS
        ]
        for i in in_window:
            if self.grades[i] is None and pitch in self.need[i]:
                self.need[i].discard(pitch)
                if self.need[i]:
                    return "match"
                offset = now - self.due[i]
                grade: Grade = (
                    "onTime"
                    if abs(offset) <= ON_TIME_MS
                    else ("early" if offset < 0 else "late")
                )
                self.grade(i, grade, offset, now)
                return grade
        if any(pitch in self.events[i]["pitches"] for i in in_window):
            return "ignored"
        nearest = min(range(len(self.due)), key=lambda i: (abs(self.due[i] - now), i))
        e = self.events[nearest]
        self.wrong_per_event[nearest] += 1
        self.wrong_per_measure[e["measure"]] = (
            self.wrong_per_measure.get(e["measure"], 0) + 1
        )
        if len(self.wrong) < MAX_WRONG_RECORDS:
            self.wrong.append(
                {
                    "event": nearest,
                    "measure": e["measure"],
                    "beat": e["beat"],
                    "expected": e["pitches"],
                    "played": pitch,
                }
            )
        return "wrong"

    def report(self, t: int) -> Report:
        now = self.song(t)
        if now is not None:
            self.close_windows(now)
            now = self.song(t)
        graded = [g for g in self.grades if g is not None]
        offsets = [g["offsetMs"] for g in graded if g["offsetMs"] is not None]
        hit = [g for g in graded if g["grade"] != "missed"]
        first_try = sum(1 for g in hit if self.wrong_per_event[g["event"]] == 0)
        count = {
            grade: sum(1 for g in graded if g["grade"] == grade)
            for grade in ("onTime", "early", "late", "missed")
        }
        return {
            "totalEvents": len(self.events),
            "completedEvents": len(hit),
            "firstTryEvents": first_try,
            "accuracy": first_try / len(hit) if hit else 1.0,
            "wrongNoteCount": sum(self.wrong_per_event),
            "elapsedMs": now if now is not None else 0.0,
            "finished": self.finished_song is not None,
            "grades": graded,
            "timing": {
                "onTime": count["onTime"],
                "early": count["early"],
                "late": count["late"],
                "missed": count["missed"],
                "meanOffsetMs": sum(offsets) / len(offsets) if offsets else 0.0,
                "meanAbsOffsetMs": sum(abs(o) for o in offsets) / len(offsets)
                if offsets
                else 0.0,
            },
            "wrongNotes": self.wrong,
            "measureErrors": [
                {"measure": m, "errors": n}
                for m, n in sorted(self.wrong_per_measure.items())
            ],
        }


def num(x: object) -> object:
    return round(x, 6) if isinstance(x, float) else x


def nested(v: object) -> bool:
    return isinstance(v, dict) or (
        isinstance(v, list) and any(isinstance(x, dict) for x in v)
    )


def dump(value: object, indent: int = 0) -> str:
    """JSON in the fixtures' style: one-space indent, leaf objects and lists on one line."""
    pad = " " * indent
    if isinstance(value, dict) and any(nested(v) for v in value.values()):
        items = [
            f"{pad} {json.dumps(k)}: {dump(v, indent + 1).lstrip()}"
            for k, v in value.items()
        ]
        return pad + "{\n" + ",\n".join(items) + "\n" + pad + "}"
    if isinstance(value, list) and value and all(isinstance(v, dict) for v in value):
        return (
            pad
            + "[\n"
            + ",\n".join(dump(v, indent + 1) for v in value)
            + "\n"
            + pad
            + "]"
        )
    if isinstance(value, dict):
        return (
            pad
            + "{"
            + ", ".join(
                f"{json.dumps(k)}: {json.dumps(num(v))}" for k, v in value.items()
            )
            + "}"
        )
    return pad + json.dumps(num(value))


def generate(name: str, case: Case) -> dict[str, object]:
    engine = Tempo(case)
    steps: list[Step] = []
    for s in case["input"]:
        result = engine.step(s)
        want = s.get("want")
        if result is not None and want != result:
            raise SystemExit(f"{name} t={s['t']}: want {want}, got {result}")
        out: Step = {"t": s["t"], "type": s["type"]}
        if "pitch" in s:
            out["pitch"] = s["pitch"]
        if "velocity" in s:
            out["velocity"] = s["velocity"]
        if result is not None:
            out["result"] = result
        steps.append(out)
    return {
        "description": case["description"],
        "markedBpm": case["markedBpm"],
        "tempoPercent": case["tempoPercent"],
        "countInBeats": case["countInBeats"],
        "expected": case["expected"],
        "input": steps,
        "reportAt": case["reportAt"],
        "report": engine.report(case["reportAt"]),
    }


def main() -> None:
    out = Path(__file__).resolve().parent.parent / "tempo"
    out.mkdir(exist_ok=True)
    for name, case in CASES.items():
        (out / f"{name}.json").write_text(
            dump(generate(name, case)) + "\n", encoding="utf-8", newline="\n"
        )
        print(f"wrote tempo/{name}.json")


if __name__ == "__main__":
    main()
