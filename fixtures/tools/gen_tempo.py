"""Generate the tempo-mode fixtures (rule R6) from hand-written cases.

Usage: python fixtures/tools/gen_tempo.py
Writes fixtures/tempo/<name>.json. Each case lists its played notes with the result the author
expects ("want"); the script grades them with a small reference implementation of R6, fails if
any result differs, and writes the computed results and report.
"""

import json
from pathlib import Path

ON_TIME_MS = 100.0
ACCEPT_MS = 250.0
MAX_WRONG_RECORDS = 1000


def ev(quarter, measure, beat, pitches):
    return {"quarter": quarter, "measure": measure, "beat": beat, "pitches": pitches}


def on(t, pitch, want):
    return {"t": t, "type": "on", "pitch": pitch, "velocity": 64, "want": want}


CASES = {
    "basic-grades": {
        "description": "120 BPM, 4-beat count-in. On time, early, late at the 250 ms edge, a missed note, a note played after its window closed (wrong) and the -100 ms on-time edge.",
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
            {"t": 0, "type": "start"},
            on(2050, 60, "onTime"),
            {"t": 2100, "type": "off", "pitch": 60, "want": "ignored"},
            on(2350, 62, "early"),
            on(3250, 64, "late"),
            on(3800, 65, "wrong"),
            on(3900, 67, "onTime"),
        ],
        "reportAt": 5000,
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
            {"t": 0, "type": "start"},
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
            {"t": 500, "type": "start"},
            on(3580, 60, "onTime"),
            {"t": 4000, "type": "pause"},
            on(4100, 62, "ignored"),
            {"t": 5000, "type": "resume"},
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
            {"t": 0, "type": "start"},
            on(1300, 60, "wrong"),
            on(1700, 60, "onTime"),
            on(1720, 60, "early"),
            on(2100, 60, "onTime"),
        ],
        "reportAt": 3000,
    },
}


class Tempo:
    """Reference implementation of rule R6."""

    def __init__(self, case):
        self.events = case["expected"]
        bpm = case["markedBpm"] * max(50, min(120, case["tempoPercent"])) / 100
        beat_ms = 60000 / bpm
        q0 = self.events[0]["quarter"]
        self.sched = [
            (case["countInBeats"] + e["quarter"] - q0) * beat_ms for e in self.events
        ]
        self.need = [set(e["pitches"]) for e in self.events]
        self.grades = [None] * len(self.events)
        self.wrong_per_event = [0] * len(self.events)
        self.wrong = []
        self.started = None
        self.paused_at = None
        self.paused_total = 0.0
        self.finished_song = None

    def song(self, t):
        if self.started is None:
            return None
        if self.finished_song is not None:
            return self.finished_song
        end = self.paused_at if self.paused_at is not None else t
        return end - self.started - self.paused_total

    def close_windows(self, now):
        for i, s in enumerate(self.sched):
            if self.grades[i] is None and s + ACCEPT_MS < now:
                self.grade(i, "missed", None, s + ACCEPT_MS)

    def grade(self, i, grade, offset, at):
        self.grades[i] = {
            "event": i,
            "measure": self.events[i]["measure"],
            "beat": self.events[i]["beat"],
            "grade": grade,
            "offsetMs": offset,
        }
        if all(g is not None for g in self.grades):
            self.finished_song = at

    def step(self, s):
        kind, t = s["type"], s["t"]
        if kind == "start":
            self.started = t
            return None
        if self.started is None or self.finished_song is not None:
            return "ignored"
        if kind == "pause":
            if self.paused_at is None:
                self.paused_at = t
            return None
        if kind == "resume":
            if self.paused_at is not None:
                self.paused_total += t - self.paused_at
                self.paused_at = None
            return None
        if self.paused_at is not None or kind != "on" or s["velocity"] == 0:
            return "ignored"
        now = self.song(t)
        self.close_windows(now)
        if self.finished_song is not None:
            return "ignored"
        pitch = s["pitch"]
        in_window = [
            i
            for i, sc in enumerate(self.sched)
            if sc - ACCEPT_MS <= now <= sc + ACCEPT_MS
        ]
        for i in (i for i in in_window if self.grades[i] is None):
            if pitch in self.need[i]:
                self.need[i].discard(pitch)
                if self.need[i]:
                    return "match"
                offset = now - self.sched[i]
                grade = (
                    "onTime"
                    if abs(offset) <= ON_TIME_MS
                    else ("early" if offset < 0 else "late")
                )
                self.grade(i, grade, offset, now)
                return grade
        if any(pitch in self.events[i]["pitches"] for i in in_window):
            return "ignored"
        nearest = min(
            range(len(self.sched)), key=lambda i: (abs(self.sched[i] - now), i)
        )
        self.wrong_per_event[nearest] += 1
        if len(self.wrong) < MAX_WRONG_RECORDS:
            e = self.events[nearest]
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

    def report(self, t):
        now = self.song(t)
        self.close_windows(now)
        now = self.song(t)
        graded = [g for g in self.grades if g is not None]
        hit = [g for g in graded if g["grade"] != "missed"]
        first_try = sum(1 for g in hit if self.wrong_per_event[g["event"]] == 0)
        offsets = [g["offsetMs"] for g in hit]
        per_measure = {}
        for w in self.wrong:
            per_measure[w["measure"]] = per_measure.get(w["measure"], 0) + 1
        return {
            "totalEvents": len(self.events),
            "completedEvents": len(hit),
            "firstTryEvents": first_try,
            "accuracy": first_try / len(hit) if hit else 1.0,
            "wrongNoteCount": sum(self.wrong_per_event),
            "elapsedMs": now,
            "finished": self.finished_song is not None,
            "grades": graded,
            "timing": {
                "onTime": sum(1 for g in graded if g["grade"] == "onTime"),
                "early": sum(1 for g in graded if g["grade"] == "early"),
                "late": sum(1 for g in graded if g["grade"] == "late"),
                "missed": sum(1 for g in graded if g["grade"] == "missed"),
                "meanOffsetMs": sum(offsets) / len(offsets) if offsets else 0.0,
                "meanAbsOffsetMs": sum(abs(o) for o in offsets) / len(offsets)
                if offsets
                else 0.0,
            },
            "wrongNotes": self.wrong,
            "measureErrors": [
                {"measure": m, "errors": n} for m, n in sorted(per_measure.items())
            ],
        }


def num(x):
    return round(x, 6) if isinstance(x, float) else x


def nested(v):
    return isinstance(v, dict) or (
        isinstance(v, list) and any(isinstance(x, dict) for x in v)
    )


def dump(value, indent=0):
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
    return pad + json.dumps(num(value) if not isinstance(value, list) else value)


def main():
    out = Path(__file__).resolve().parent.parent / "tempo"
    out.mkdir(exist_ok=True)
    for name, case in CASES.items():
        engine = Tempo(case)
        steps = []
        for s in case["input"]:
            result = engine.step(s)
            want = s.get("want")
            if result is not None and want != result:
                raise SystemExit(f"{name} t={s['t']}: want {want}, got {result}")
            step = {k: v for k, v in s.items() if k != "want"}
            if result is not None:
                step["result"] = result
            steps.append(step)
        fixture = {
            "description": case["description"],
            "markedBpm": case["markedBpm"],
            "tempoPercent": case["tempoPercent"],
            "countInBeats": case["countInBeats"],
            "expected": case["expected"],
            "input": steps,
            "reportAt": case["reportAt"],
            "report": engine.report(case["reportAt"]),
        }
        (out / f"{name}.json").write_text(
            dump(fixture) + "\n", encoding="utf-8", newline="\n"
        )
        print(f"wrote tempo/{name}.json")


if __name__ == "__main__":
    main()
