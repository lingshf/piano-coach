"""Generate the complex-score fixtures (rule R8) from MusicXML, independently of Verovio.

Usage: python fixtures/tools/gen_complex.py
Reads fixtures/complex/scores/*.musicxml and writes
  fixtures/complex/expected/<name>.expected-events.json  (R8.1-R8.7: performance order, events, tempo map)
  fixtures/complex/practice/<name>.json                   (wait mode with R8.8 and sections, R8.10)
  fixtures/complex/tempo/<name>.json                      (tempo mode with R8.9)
The practice and tempo cases list the played notes with the result the author expects ("want"); the
script grades them with reference implementations, fails if any result differs, and writes the
computed results and report.
"""

from __future__ import annotations

import xml.etree.ElementTree as ET
from dataclasses import dataclass, field
from fractions import Fraction
from pathlib import Path
from typing import Literal, NotRequired, Protocol, TypedDict

from gen_tempo import (
    ACCEPT_MS,
    MAX_WRONG_RECORDS,
    ON_TIME_MS,
    GradeRecord,
    MeasureErrors,
    StepType,
    Timing,
    WrongRecord,
    dump,
)
from gen_tempo import Grade as TempoGrade
from gen_tempo import Report as TempoReport

ROOT = Path(__file__).resolve().parent.parent / "complex"
STEPS = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}
ORNAMENTS = {
    "trill-mark",
    "mordent",
    "inverted-mordent",
    "turn",
    "delayed-turn",
    "inverted-turn",
    "delayed-inverted-turn",
    "vertical-turn",
    "inverted-vertical-turn",
    "shake",
    "haydn",
}
DEFAULT_BPM = 120
MAX_MEASURES_PLAYED = 100000
ORNAMENT_RANGE = 2
SHARED_X = 0.5  # tenths: two default-x values this close are one notehead (R8.4)
GRACE_LEAD_MS = 500.0
MAX_PASSES = 100

HandName = Literal["both", "right", "left"]
Result = Literal[
    "onTime",
    "early",
    "late",
    "match",
    "wrong",
    "ignored",
    "eventCompleted",
    "passCompleted",
    "goalReached",
    "passLimitReached",
]


class Event(TypedDict):
    """An expected event (R8.4): onset in performance order with its written measure and pass."""

    quarter: float
    measure: int
    occurrence: int
    beat: float
    pitches: list[int]
    graces: NotRequired[list[int]]
    ornaments: NotRequired[list[int]]
    arpeggio: NotRequired[bool]


class TempoPoint(TypedDict):
    quarter: float
    bpm: float


class PlayedMeasure(TypedDict):
    measure: int
    occurrence: int
    quarter: float
    length: float


class Expected(TypedDict):
    tempo: float
    tempoMap: list[TempoPoint]
    measures: list[PlayedMeasure]
    both: list[Event]
    right: list[Event]
    left: list[Event]


class Step(TypedDict):
    t: int
    type: StepType
    pitch: NotRequired[int]
    velocity: NotRequired[int]
    want: NotRequired[Result]
    result: NotRequired[Result]


SectionSpec = TypedDict(
    "SectionSpec", {"from": int, "fromOccurrence": NotRequired[int], "to": int}
)


class PracticeCase(TypedDict):
    description: str
    score: str
    hands: HandName
    goal: NotRequired[int]
    section: NotRequired[SectionSpec]
    input: list[Step]
    reportAt: int


class TempoCase(TypedDict):
    description: str
    score: str
    hands: HandName
    section: NotRequired[SectionSpec]
    tempoPercent: int
    countInBeats: int
    input: list[Step]
    reportAt: int


class PassRecord(TypedDict):
    wrongNotes: int
    clean: bool


WaitWrong = TypedDict(
    "WaitWrong",
    {
        "pass": int,
        "event": int,
        "measure": int,
        "beat": float,
        "expected": list[int],
        "played": int,
    },
)


class WaitReport(TypedDict):
    totalEvents: int
    completedEvents: int
    firstTryEvents: int
    accuracy: float
    wrongNoteCount: int
    elapsedMs: int
    streak: int
    goalReached: bool
    finished: bool
    passes: list[PassRecord]
    wrongNotes: list[WaitWrong]
    measureErrors: list[MeasureErrors]


class Engine(Protocol):
    def step(self, s: Step) -> Result | None: ...


# ---------------------------------------------------------------- MusicXML reading (R8.1, R8.2)


@dataclass
class Note:
    offset: Fraction  # quarters from the start of the measure
    staff: int
    midi: int
    grace: bool
    tie_stop: bool
    ornament: bool
    arpeggio: bool
    voice: str = "1"
    hidden: bool = False  # print-object="no" or <notehead>none</notehead>
    default_x: float | None = None
    relative_x: float = 0.0


@dataclass
class Measure:
    number: int
    length: Fraction = Fraction(0)
    forward: bool = False
    backward: int | None = None  # times, 0 = not given
    ending: tuple[str, list[int]] | None = (
        None  # ("start"|"stop"|"discontinue"|..., numbers)
    )
    ending_stop: bool = False
    segno: str | None = None
    coda: str | None = None
    tocoda: str | None = None
    dacapo: bool = False
    dalsegno: str | None = None
    fine: bool = False
    tempos: list[tuple[Fraction, float]] = field(default_factory=list)
    notes: list[Note] = field(default_factory=list)


def local(tag: str) -> str:
    return tag.rsplit("}", 1)[-1]


def child(e: ET.Element, name: str) -> ET.Element | None:
    for c in e:
        if local(c.tag) == name:
            return c
    return None


def text(e: ET.Element, name: str) -> str | None:
    c = child(e, name)
    return c.text.strip() if c is not None and c.text else None


def descendants(e: ET.Element, name: str) -> list[ET.Element]:
    return [d for d in e.iter() if local(d.tag) == name]


def measure_number(raw: str | None, previous: int) -> int:
    try:
        return int(raw or "")
    except ValueError:
        return previous


def ending_numbers(raw: str | None) -> list[int]:
    out: list[int] = []
    for token in (raw or "").replace(",", " ").split():
        try:
            out.append(int(token))
        except ValueError:
            pass
    return out


def midi_of(pitch: ET.Element) -> int:
    step = STEPS[text(pitch, "step") or "C"]
    alter = round(float(text(pitch, "alter") or "0"))
    return (int(text(pitch, "octave") or "4") + 1) * 12 + step + alter


def part_staves(part: ET.Element) -> int:
    """The most staves the part declares anywhere (a part may switch from one staff to two later)."""
    counts = [int(s.text.strip()) for s in descendants(part, "staves") if s.text]
    return max(counts, default=1)


def choose_piano(root: ET.Element) -> ET.Element:
    """R8.1: the first part with two staves, else the first part named or sounding like a piano, else the first."""
    parts = [p for p in root if local(p.tag) == "part"]
    for p in parts:
        if part_staves(p) == 2:
            return p
    names: dict[str, str] = {}
    for sp in descendants(root, "score-part"):
        label = (text(sp, "part-name") or "").lower()
        for snd in descendants(sp, "instrument-sound"):
            label += " " + (snd.text or "").lower()
        names[sp.get("id", "")] = label
    for p in parts:
        label = names.get(p.get("id", ""), "")
        if "piano" in label or "keyboard.piano" in label:
            return p
    return parts[0]


def read_part(part: ET.Element, measures: list[Measure], piano: bool) -> None:
    """Add one part's structure, marks and (for the piano) notes to the shared measure list."""
    divisions = Fraction(1)
    number = 0
    for i, m in enumerate(c for c in part if local(c.tag) == "measure"):
        number = measure_number(m.get("number"), number)
        if i == len(measures):
            measures.append(Measure(number))
        ms = measures[i]
        cursor = Fraction(0)
        last_onset = Fraction(0)
        longest = Fraction(0)
        for c in m:
            tag = local(c.tag)
            if tag == "attributes":
                d = text(c, "divisions")
                if d:
                    divisions = Fraction(d)
            elif tag == "backup":
                cursor -= Fraction(text(c, "duration") or "0") / divisions
            elif tag == "forward":
                cursor += Fraction(text(c, "duration") or "0") / divisions
            elif tag in ("direction", "sound"):
                for s in [c] if tag == "sound" else descendants(c, "sound"):
                    read_sound(s, ms, cursor)
            elif tag == "barline":
                read_barline(c, ms)
            elif tag == "note":
                grace = child(c, "grace") is not None
                chord = child(c, "chord") is not None
                onset = last_onset if chord else cursor
                last_onset = onset
                if not grace and not chord:
                    cursor += Fraction(text(c, "duration") or "0") / divisions
                if piano:
                    note = read_note(c, onset, grace)
                    if note is not None:
                        ms.notes.append(note)
            longest = max(longest, cursor)
        ms.length = max(ms.length, longest)


def read_note(c: ET.Element, onset: Fraction, grace: bool) -> Note | None:
    pitch = child(c, "pitch")
    if pitch is None or child(c, "cue") is not None:
        return None
    ties = [t.get("type") for t in c if local(t.tag) == "tie"]
    ornaments = {
        local(o.tag) for orn in descendants(c, "ornaments") for o in orn
    } & ORNAMENTS
    return Note(
        offset=onset,
        staff=int(text(c, "staff") or "1"),
        midi=midi_of(pitch),
        grace=grace,
        tie_stop="stop" in ties,
        ornament=bool(ornaments),
        arpeggio=bool(descendants(c, "arpeggiate")),
        voice=text(c, "voice") or "1",
        hidden=c.get("print-object") == "no" or text(c, "notehead") == "none",
        default_x=float(c.get("default-x", "")) if c.get("default-x") else None,
        relative_x=float(c.get("relative-x") or "0"),
    )


def read_sound(s: ET.Element, ms: Measure, cursor: Fraction) -> None:
    def mark(name: str) -> str | None:
        v = s.get(name)
        return None if v is None or v.strip().lower() == "no" else v.strip()

    tempo = s.get("tempo")
    if tempo:
        bpm = float(tempo)
        if bpm.is_integer():
            bpm = int(bpm)
        if bpm > 0 and all(t[0] != cursor for t in ms.tempos):
            ms.tempos.append((cursor, bpm))
    ms.segno = ms.segno or mark("segno")
    ms.coda = ms.coda or mark("coda")
    ms.tocoda = ms.tocoda or mark("tocoda")
    ms.dalsegno = ms.dalsegno or mark("dalsegno")
    ms.dacapo = ms.dacapo or mark("dacapo") is not None
    ms.fine = ms.fine or mark("fine") is not None


def read_barline(b: ET.Element, ms: Measure) -> None:
    rep = child(b, "repeat")
    if rep is not None:
        if rep.get("direction") == "forward":
            ms.forward = True
        elif rep.get("direction") == "backward" and ms.backward is None:
            ms.backward = int(rep.get("times") or "0")
    end = child(b, "ending")
    if end is not None:
        kind = end.get("type", "")
        if kind == "start" and ms.ending is None:
            ms.ending = ("start", ending_numbers(end.get("number")))
        elif kind in ("stop", "discontinue"):
            ms.ending_stop = True


def load(path: Path) -> list[Measure]:
    root = ET.parse(path).getroot()
    if local(root.tag) != "score-partwise":
        raise SystemExit(f"{path.name}: only score-partwise is supported")
    piano = choose_piano(root)
    measures: list[Measure] = []
    for p in (p for p in root if local(p.tag) == "part"):
        read_part(p, measures, p is piano)
    return measures


# ---------------------------------------------------------------- Performance order (R8.3)


@dataclass
class Ending:
    first: int
    last: int
    numbers: list[int]
    final: bool  # last ending of its group (not directly followed by another ending)


def endings(ms: list[Measure]) -> dict[int, Ending]:
    spans: list[Ending] = []
    i = 0
    while i < len(ms):
        e = ms[i].ending
        if e is None:
            i += 1
            continue
        j = i
        while j + 1 < len(ms) and not ms[j].ending_stop and ms[j + 1].ending is None:
            j += 1
        spans.append(Ending(i, j, e[1], True))
        i = j + 1
    for a, b in zip(spans, spans[1:], strict=False):
        if b.first == a.last + 1:
            a.final = False
    return {k: s for s in spans for k in range(s.first, s.last + 1)}


class Unsupported(ValueError):
    """A repeat or jump structure that cannot be expanded unambiguously (R8.3); the score is rejected."""


@dataclass
class Group:
    """Consecutive ending spans (one volta group) and the repeat they belong to."""

    first: int
    last: int
    spans: list[Ending]


@dataclass
class Repeat:
    start: int
    extent: int  # last measure inside the repeat, including its volta group


@dataclass
class Frame:
    repeat: Repeat
    passes: int


def groups(ms: list[Measure], ends: dict[int, Ending]) -> dict[int, Group]:
    out: dict[int, Group] = {}
    i = 0
    while i < len(ms):
        if i not in ends:
            i += 1
            continue
        spans = [ends[i]]
        while spans[-1].last + 1 in ends:
            spans.append(ends[spans[-1].last + 1])
        g = Group(spans[0].first, spans[-1].last, spans)
        for k in range(g.first, g.last + 1):
            out[k] = g
        i = g.last + 1
    return out


def repeats(
    ms: list[Measure], vg: dict[int, Group]
) -> tuple[dict[int, Repeat], dict[int, Repeat]]:
    """Pair every backward repeat with its start (R8.3): the innermost open forward repeat, else the
    measure after the previous top-level repeat (its volta group included), else the first measure.
    A backward repeat in a volta group whose repeat is already known repeats that same region."""
    by_back: dict[int, Repeat] = {}
    by_group: dict[int, Repeat] = {}
    forwards: list[int] = []
    after = 0
    for i, m in enumerate(ms):
        if m.forward:
            forwards.append(i)
        if m.backward is None:
            continue
        g = vg.get(i)
        if g is not None and g.first in by_group:
            by_back[i] = by_group[g.first]
            continue
        start = forwards.pop() if forwards else after
        if g is not None and start < g.first:
            r = Repeat(start, g.last)
            by_group[g.first] = r
        else:
            r = Repeat(start, i)
        by_back[i] = r
        if not forwards:
            after = r.extent + 1
    for g in {id(g): g for g in vg.values()}.values():
        if g.first not in by_group:
            raise Unsupported(
                f"measure {ms[g.first].number}: a volta group without a backward repeat"
            )
    return by_back, by_group


def times(ms: list[Measure], ends: dict[int, Ending], i: int) -> int:
    """How often the repeat ending at backward repeat i is played."""
    given = ms[i].backward
    if given:
        return given
    return max(ends[i].numbers, default=1) + 1 if i in ends else 2


def performance_order(ms: list[Measure]) -> list[int]:
    """R8.3: expand nested repeats, voltas and D.C./D.S./Coda into the order the measures are played."""
    ends = endings(ms)
    vg = groups(ms, ends)
    by_back, by_group = repeats(ms, vg)
    starts: dict[int, list[Repeat]] = {}
    for r in {id(r): r for r in by_back.values()}.values():
        starts.setdefault(r.start, []).append(r)
    for rs in starts.values():
        rs.sort(key=lambda r: -r.extent)
    order: list[int] = []
    frames: list[Frame] = []
    jumped = False
    used: set[tuple[str, int]] = set()

    def enter(j: int) -> int:
        frames[:] = [f for f in frames if f.repeat.start <= j <= f.repeat.extent]
        if not jumped:
            active = [f.repeat for f in frames]
            for r in starts.get(j, []):
                if all(a is not r for a in active):
                    frames.append(Frame(r, 1))
        return j

    def passes(r: Repeat) -> Frame:
        f = next((f for f in frames if f.repeat is r), None)
        if f is None:
            f = Frame(r, 1)
            frames.append(f)
        return f

    i = enter(0)
    while i < len(ms):
        if i in vg and vg[i].first == i and not jumped:
            k = passes(by_group[i]).passes
            if not any(k in span.numbers for span in vg[i].spans):
                raise Unsupported(
                    f"measure {ms[i].number}: no volta for pass {k} of its repeat"
                )
        if i in ends and ends[i].first == i:
            span = ends[i]
            k = passes(by_group[vg[i].first]).passes if not jumped else 0
            if not (span.final if jumped else k in span.numbers):
                i = enter(span.last + 1)
                continue
        if len(order) == MAX_MEASURES_PLAYED:
            raise Unsupported(
                f"measure {ms[i].number}: the performance order passes"
                f" {MAX_MEASURES_PLAYED} played measures"
            )
        order.append(i)
        m = ms[i]
        if m.backward is not None and not jumped:
            r = by_back[i]
            f = passes(r)
            if f.passes < times(ms, ends, i):
                f.passes += 1
                i = enter(r.start)
                continue
        if m.fine and jumped:
            break
        if m.tocoda is not None and jumped:
            i = enter(find_mark(ms, "coda", m.tocoda, m.number))
            continue
        if m.dacapo and ("dc", i) not in used:
            used.add(("dc", i))
            jumped = True
            i = enter(0)
            continue
        if m.dalsegno is not None and ("ds", i) not in used:
            used.add(("ds", i))
            jumped = True
            i = enter(find_mark(ms, "segno", m.dalsegno, m.number))
            continue
        i = enter(i + 1)
    return order


def find_mark(ms: list[Measure], kind: str, value: str, at: int) -> int:
    """The segno/coda a jump goes to: the mark with the same value, else the only such mark."""
    marks = [(j, getattr(m, kind)) for j, m in enumerate(ms) if getattr(m, kind)]
    exact = [j for j, v in marks if v == value]
    if len(exact) == 1 or (not exact and len(marks) == 1):
        return exact[0] if exact else marks[0][0]
    raise Unsupported(
        f"measure {at}: no unambiguous {kind} for '{value}' ({len(marks)} {kind} marks)"
    )


# ---------------------------------------------------------------- Expected events (R8.4-R8.7)


def build(ms: list[Measure], two_staves: bool) -> Expected:
    order = performance_order(ms)
    seen: dict[int, int] = {}
    measures: list[PlayedMeasure] = []
    tempo_changes: list[tuple[Fraction, float]] = []
    notes: list[
        tuple[Fraction, int, Note]
    ] = []  # (performance quarter, measures index, note)
    starts: list[Fraction] = []
    q = Fraction(0)
    for i in order:
        m = ms[i]
        seen[i] = seen.get(i, 0) + 1
        starts.append(q)
        measures.append(
            {
                "measure": m.number,
                "occurrence": seen[i],
                "quarter": float(q),
                "length": float(m.length),
            }
        )
        tempo_changes += [(q + off, bpm) for off, bpm in sorted(m.tempos)]
        notes += [(q + n.offset, len(measures) - 1, n) for n in m.notes]
        q += m.length
    marked = tempo_changes[0][1] if tempo_changes else DEFAULT_BPM
    tempo_map: list[TempoPoint] = [{"quarter": 0.0, "bpm": marked}]
    for at, bpm in tempo_changes:
        if bpm == tempo_map[-1]["bpm"]:
            continue
        if tempo_map[-1]["quarter"] == float(at):
            tempo_map[-1]["bpm"] = bpm
        else:
            tempo_map.append({"quarter": float(at), "bpm": bpm})

    def select(staves: set[int]) -> list[Event]:
        return events(
            [(pq, mi, n) for pq, mi, n in notes if hand(n, two_staves) in staves],
            measures,
            starts,
        )

    return {
        "tempo": marked,
        "tempoMap": tempo_map,
        "measures": measures,
        "both": select({1, 2}),
        "right": select({1}),
        "left": select({2}),
    }


def hand(n: Note, two_staves: bool) -> int:
    return n.staff if two_staves else 1


def events(
    notes: list[tuple[Fraction, int, Note]],
    measures: list[PlayedMeasure],
    starts: list[Fraction],
) -> list[Event]:
    tie_ends: dict[Fraction, list[Note]] = {}
    for pq, _, n in notes:
        if n.tie_stop and not n.grace:
            tie_ends.setdefault(pq, []).append(n)
    by_onset: dict[Fraction, list[tuple[int, Note]]] = {}
    for pq, mi, n in notes:
        if n.grace or n.tie_stop:
            continue
        if any(held_by(n, t) for t in tie_ends.get(pq, [])):
            continue
        by_onset.setdefault(pq, []).append((mi, n))
    out: list[Event] = []
    onsets = sorted(by_onset)
    for pq in onsets:
        group = by_onset[pq]
        m = measures[group[0][0]]
        e: Event = {
            "quarter": float(pq),
            "measure": m["measure"],
            "occurrence": m["occurrence"],
            "beat": float(pq - starts[group[0][0]] + 1),
            "pitches": sorted({n.midi for _, n in group}),
        }
        orn = sorted({n.midi for _, n in group if n.ornament})
        if orn:
            e["ornaments"] = orn
        if any(n.arpeggio for _, n in group):
            e["arpeggio"] = True
        out.append(e)
    for pq, _, n in notes:
        if not n.grace:
            continue
        target = next((k for k, o in enumerate(onsets) if o >= pq), None)
        if target is None:
            continue
        graces = out[target].setdefault("graces", [])
        if n.midi not in graces:
            graces.append(n.midi)
            graces.sort()
    return [order_keys(e) for e in out]


def held_by(n: Note, tie_end: Note) -> bool:
    """R8.4: a note of another voice on the tie end's staff and pitch that shows no notehead of its own."""
    if (tie_end.staff, tie_end.midi) != (n.staff, n.midi) or tie_end.voice == n.voice:
        return False
    if n.hidden:
        return True
    if (n.default_x is None) != (tie_end.default_x is None):
        return False
    # Without default-x on either note, only relative-x places the heads (a heuristic: no layout to contradict it).
    x = (n.default_x or 0.0) + n.relative_x
    tie_x = (tie_end.default_x or 0.0) + tie_end.relative_x
    return abs(x - tie_x) <= SHARED_X


def order_keys(e: Event) -> Event:
    out: Event = {
        "quarter": e["quarter"],
        "measure": e["measure"],
        "occurrence": e["occurrence"],
        "beat": e["beat"],
        "pitches": e["pitches"],
    }
    if "graces" in e:
        out["graces"] = e["graces"]
    if "ornaments" in e:
        out["ornaments"] = e["ornaments"]
    if "arpeggio" in e:
        out["arpeggio"] = e["arpeggio"]
    return out


def near_ornament(pitch: int, ornaments: list[int] | set[int]) -> bool:
    return any(abs(pitch - o) <= ORNAMENT_RANGE for o in ornaments)


# ---------------------------------------------------------------- Sections (R8.10)


def section(events_: list[Event], spec: SectionSpec | None) -> list[Event]:
    if spec is None:
        return events_
    occ = spec.get("fromOccurrence", 1)
    start = next(
        k
        for k, e in enumerate(events_)
        if e["measure"] == spec["from"] and e["occurrence"] == occ
    )
    first_to = next(
        k for k in range(start, len(events_)) if events_[k]["measure"] == spec["to"]
    )
    end = first_to
    while end + 1 < len(events_) and events_[end + 1]["measure"] == spec["to"]:
        end += 1
    return events_[start : end + 1]


# ---------------------------------------------------------------- Wait mode (R3-R5 + R8.8)


class Wait:
    """Reference implementation of wait mode (R3-R5) with R8.8 grace and ornament notes."""

    def __init__(self, events_: list[Event], goal: int) -> None:
        self.events = events_
        self.goal = goal
        self.cursor = 0
        self.matched: set[int] = set()
        self.carry: set[int] = set()
        self.pass_no = 1
        self.pass_wrong = 0
        self.event_wrong = 0
        self.passes: list[PassRecord] = []
        self.streak = 0
        self.completed = 0
        self.first_try = 0
        self.wrong: list[WaitWrong] = []
        self.wrong_count = 0
        self.per_measure: dict[int, int] = {}
        self.finished = False
        self.goal_reached = False
        self.paused = False
        self.clock_from: int | None = None
        self.elapsed = 0
        self.started = False

    def run_clock(self, t: int) -> None:
        if self.clock_from is None and not self.paused and not self.finished:
            self.clock_from = t

    def stop_clock(self, t: int) -> None:
        if self.clock_from is not None:
            self.elapsed += t - self.clock_from
            self.clock_from = None

    def step(self, s: Step) -> Result | None:
        kind, t = s["type"], s["t"]
        if kind == "pause":
            if not self.paused:
                self.paused = True
                self.stop_clock(t)
            return None
        if kind == "resume":
            if self.paused:
                self.paused = False
                if self.started:
                    self.run_clock(t)
            return None
        if kind != "on" or s.get("velocity", 0) == 0:
            return None
        if self.finished or self.paused:
            return "ignored"
        result = self.play(s["pitch"])
        if result != "ignored":
            if not self.started:
                self.started = True
                self.run_clock(t)
            if self.finished:
                self.stop_clock(t)
        return result

    def play(self, pitch: int) -> Result:
        e = self.events[self.cursor]
        if pitch in e["pitches"]:
            if pitch in self.matched:
                return "ignored"
            self.matched.add(pitch)
            if not near_ornament(pitch, self.carry):
                self.carry = set()
            if len(self.matched) < len(e["pitches"]):
                return "match"
            return self.complete()
        if pitch in e.get("graces", []):
            return "ignored"
        if near_ornament(pitch, set(e.get("ornaments", [])) | self.carry):
            return "ignored"
        self.wrong_count += 1
        self.pass_wrong += 1
        self.event_wrong += 1
        self.per_measure[e["measure"]] = self.per_measure.get(e["measure"], 0) + 1
        if len(self.wrong) < MAX_WRONG_RECORDS:
            self.wrong.append(
                {
                    "pass": self.pass_no,
                    "event": self.cursor,
                    "measure": e["measure"],
                    "beat": e["beat"],
                    "expected": e["pitches"],
                    "played": pitch,
                }
            )
        return "wrong"

    def complete(self) -> Result:
        e = self.events[self.cursor]
        self.completed += 1
        if self.event_wrong == 0:
            self.first_try += 1
        self.event_wrong = 0
        self.matched = set()
        if e.get("ornaments"):
            self.carry = set(e["ornaments"])
        if self.cursor + 1 < len(self.events):
            self.cursor += 1
            return "eventCompleted"
        clean = self.pass_wrong == 0
        self.passes.append({"wrongNotes": self.pass_wrong, "clean": clean})
        self.streak = self.streak + 1 if clean else 0
        self.pass_wrong = 0
        self.cursor = 0
        self.carry = set()
        self.pass_no += 1
        if self.streak >= self.goal:
            self.finished = self.goal_reached = True
            return "goalReached"
        if len(self.passes) >= MAX_PASSES:
            self.finished = True
            return "passLimitReached"
        return "passCompleted"

    def report(self, t: int) -> WaitReport:
        elapsed = self.elapsed + (
            t - self.clock_from if self.clock_from is not None else 0
        )
        return {
            "totalEvents": len(self.events),
            "completedEvents": self.completed,
            "firstTryEvents": self.first_try,
            "accuracy": self.first_try / self.completed if self.completed else 1.0,
            "wrongNoteCount": self.wrong_count,
            "elapsedMs": elapsed,
            "streak": self.streak,
            "goalReached": self.goal_reached,
            "finished": self.finished,
            "passes": self.passes,
            "wrongNotes": self.wrong,
            "measureErrors": [
                {"measure": m, "errors": n} for m, n in sorted(self.per_measure.items())
            ],
        }


# ---------------------------------------------------------------- Tempo mode (R6 + R8.9)


def map_ms(tempo_map: list[TempoPoint], q: float) -> float:
    """Milliseconds from quarter 0 to quarter q at 100 %, following the tempo map."""
    ms = 0.0
    for k, entry in enumerate(tempo_map):
        start = entry["quarter"]
        end = tempo_map[k + 1]["quarter"] if k + 1 < len(tempo_map) else float("inf")
        if q <= start:
            break
        ms += (min(q, end) - start) * 60000 / entry["bpm"]
    return ms


def bpm_at(tempo_map: list[TempoPoint], q: float) -> float:
    return [e["bpm"] for e in tempo_map if e["quarter"] <= q][-1]


class Tempo:
    """Reference implementation of tempo mode (R6) with the tempo map, graces, ornaments and arpeggios (R8.9)."""

    def __init__(
        self,
        events_: list[Event],
        tmap: list[TempoPoint],
        tempo_percent: int,
        count_in: int,
    ) -> None:
        self.events = events_
        p = max(50, min(120, tempo_percent)) / 100
        q0 = self.events[0]["quarter"]
        beat_ms = 60000 / (bpm_at(tmap, q0) * p)
        base = map_ms(tmap, q0)
        self.due = [
            count_in * beat_ms + (map_ms(tmap, e["quarter"]) - base) / p
            for e in self.events
        ]
        self.need = [set(e["pitches"]) for e in self.events]
        self.first_offset: list[float | None] = [None] * len(self.events)
        self.grades: list[GradeRecord | None] = [None] * len(self.events)
        self.wrong_per_event = [0] * len(self.events)
        self.wrong_per_measure: dict[int, int] = {}
        self.wrong: list[WrongRecord] = []
        self.started: int | None = None
        self.paused_at: int | None = None
        self.paused_total = 0
        self.finished_song: float | None = None

    def song(self, t: int) -> float | None:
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

    def grade(self, i: int, grade: TempoGrade, offset: float | None, at: float) -> None:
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

    def is_open(self, i: int, now: float) -> bool:
        return self.due[i] - ACCEPT_MS <= now <= self.due[i] + ACCEPT_MS

    def play(self, pitch: int, now: float) -> Result:
        n = len(self.events)
        for i in range(n):
            if (
                self.is_open(i, now)
                and self.grades[i] is None
                and pitch in self.need[i]
            ):
                self.need[i].discard(pitch)
                offset = now - self.due[i]
                if self.first_offset[i] is None:
                    self.first_offset[i] = offset
                if self.need[i]:
                    return "match"
                if self.events[i].get("arpeggio"):
                    offset = self.first_offset[i] or 0.0
                g: Literal["onTime", "early", "late"] = (
                    "onTime"
                    if abs(offset) <= ON_TIME_MS
                    else ("early" if offset < 0 else "late")
                )
                self.grade(i, g, offset, now)
                return g
        if any(
            self.is_open(i, now) and pitch in self.events[i]["pitches"]
            for i in range(n)
        ):
            return "ignored"
        for i, e in enumerate(self.events):
            if pitch in e.get("graces", []) and (
                self.due[i] - GRACE_LEAD_MS <= now <= self.due[i] + ACCEPT_MS
            ):
                return "ignored"
            later = self.due[i + 1] if i + 1 < n else self.due[i]
            if near_ornament(pitch, e.get("ornaments", [])) and (
                self.due[i] - ACCEPT_MS <= now <= max(self.due[i] + ACCEPT_MS, later)
            ):
                return "ignored"
        nearest = min(range(n), key=lambda i: (abs(self.due[i] - now), i))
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

    def report(self, t: int) -> TempoReport:
        now = self.song(t)
        if now is not None:
            self.close_windows(now)
            now = self.song(t)
        graded = [g for g in self.grades if g is not None]
        offsets = [g["offsetMs"] for g in graded if g["offsetMs"] is not None]
        hit = [g for g in graded if g["grade"] != "missed"]
        first_try = sum(1 for g in hit if self.wrong_per_event[g["event"]] == 0)

        def count(k: TempoGrade) -> int:
            return sum(1 for g in graded if g["grade"] == k)

        timing: Timing = {
            "onTime": count("onTime"),
            "early": count("early"),
            "late": count("late"),
            "missed": count("missed"),
            "meanOffsetMs": sum(offsets) / len(offsets) if offsets else 0.0,
            "meanAbsOffsetMs": sum(abs(o) for o in offsets) / len(offsets)
            if offsets
            else 0.0,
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
            "timing": timing,
            "wrongNotes": self.wrong,
            "measureErrors": [
                {"measure": m, "errors": c}
                for m, c in sorted(self.wrong_per_measure.items())
            ],
        }


# ---------------------------------------------------------------- Cases


def on(t: int, pitch: int, want: Result) -> Step:
    return {"t": t, "type": "on", "pitch": pitch, "velocity": 64, "want": want}


def step(t: int, kind: StepType) -> Step:
    return {"t": t, "type": kind}


def seq(t0: int, notes: list[tuple[int, Result]], gap: int = 100) -> list[Step]:
    return [on(t0 + k * gap, p, w) for k, (p, w) in enumerate(notes)]


PRACTICE: dict[str, PracticeCase] = {
    "ds-coda-ornaments": {
        "description": "synthetic-ds-coda, both hands, goal 1, in performance order (repeat, volta, D.S. al Coda). Trill and mordent neighbours within 2 semitones are ignored while the ornament event is current and after it until a note outside that range matches; a grace note of the current event is ignored; a later non-neighbour is wrong. The pass has a wrong note, so it is not clean.",
        "score": "synthetic-ds-coda",
        "hands": "both",
        "goal": 1,
        "input": seq(
            1000,
            [
                (72, "match"),
                (48, "eventCompleted"),
                (74, "eventCompleted"),
                (76, "match"),
                (77, "ignored"),
                (76, "ignored"),
                (75, "ignored"),
                (43, "eventCompleted"),
                (79, "ignored"),
                (78, "ignored"),
                (77, "eventCompleted"),
                (76, "ignored"),
                (72, "match"),
                (77, "wrong"),
                (48, "eventCompleted"),
                (74, "eventCompleted"),
                (74, "match"),
                (43, "eventCompleted"),
                (47, "eventCompleted"),
                (67, "match"),
                (60, "match"),
                (48, "match"),
                (64, "eventCompleted"),
                (55, "eventCompleted"),
                (79, "match"),
                (41, "ignored"),
                (45, "ignored"),
                (43, "eventCompleted"),
                (44, "ignored"),
                (48, "match"),
                (44, "wrong"),
                (72, "eventCompleted"),
                (74, "eventCompleted"),
                (43, "match"),
                (74, "eventCompleted"),
                (47, "eventCompleted"),
                (48, "match"),
                (60, "match"),
                (64, "match"),
                (67, "eventCompleted"),
                (55, "eventCompleted"),
                (72, "match"),
                (55, "match"),
                (48, "passCompleted"),
                (72, "match"),
            ],
        ),
        "reportAt": 6000,
    },
    "section-occurrence": {
        "description": "synthetic-ds-coda, right hand, a section from measure 1's 2nd time to measure 4 in performance order (1, 3, 4), goal 2. A wrong note resets the streak; the tied-over D5 is not struck.",
        "score": "synthetic-ds-coda",
        "hands": "right",
        "goal": 2,
        "section": {"from": 1, "fromOccurrence": 2, "to": 4},
        "input": seq(
            100,
            [
                (72, "eventCompleted"),
                (74, "eventCompleted"),
                (74, "eventCompleted"),
                (60, "match"),
                (64, "match"),
                (67, "passCompleted"),
                (72, "eventCompleted"),
                (76, "wrong"),
                (74, "eventCompleted"),
                (74, "eventCompleted"),
                (67, "match"),
                (64, "match"),
                (60, "passCompleted"),
                (72, "eventCompleted"),
                (74, "eventCompleted"),
                (74, "eventCompleted"),
                (64, "match"),
                (60, "match"),
                (67, "passCompleted"),
                (72, "eventCompleted"),
                (74, "eventCompleted"),
                (74, "eventCompleted"),
                (60, "match"),
                (67, "match"),
                (64, "goalReached"),
            ],
        ),
        "reportAt": 5000,
    },
    "nested-grace-chord": {
        "description": "synthetic-nested-repeats, right hand, goal 1, section from measure 1 to measure 2 (C4, D4, E4). A grace note and a grace chord before D4 both belong to D4 and are ignored while it is current; they are not wrong for C4.",
        "score": "synthetic-nested-repeats",
        "hands": "right",
        "goal": 1,
        "section": {"from": 1, "to": 2},
        "input": seq(
            500,
            [
                (60, "eventCompleted"),
                (76, "ignored"),
                (79, "ignored"),
                (62, "eventCompleted"),
                (64, "goalReached"),
            ],
        ),
        "reportAt": 2000,
    },
    "single-staff-dc": {
        "description": "synthetic-single-staff, right hand (the one-staff piano part), default goal 3: D.C. al Fine with a pickup and a repeat played 3 times; pause stops the clock; mid-pass report.",
        "score": "synthetic-single-staff",
        "hands": "right",
        "input": [
            *seq(1000, [(62, "eventCompleted"), (60, "eventCompleted")]),
            step(1250, "pause"),
            on(1300, 64, "ignored"),
            step(2000, "resume"),
            *seq(
                2100,
                [
                    (64, "eventCompleted"),
                    (67, "eventCompleted"),
                    (65, "eventCompleted"),
                    (69, "eventCompleted"),
                    (70, "ignored"),
                    (71, "eventCompleted"),
                    (72, "eventCompleted"),
                    (69, "eventCompleted"),
                    (66, "wrong"),
                ],
            ),
        ],
        "reportAt": 4000,
    },
}

TEMPO: dict[str, TempoCase] = {
    "tempo-map-ornaments": {
        "description": "synthetic-ds-coda, right hand, 100 %, 2-beat count-in at the start tempo (100 BPM). Dues follow the tempo map (100, 80 from m4 beat 2, 100 after the D.S., 80, then 120 in the coda). Trill neighbours and a grace note are ignored; an arpeggio is graded by its earliest note; a missed event; a wrong note against the nearest event.",
        "score": "synthetic-ds-coda",
        "hands": "right",
        "tempoPercent": 100,
        "countInBeats": 2,
        "input": [
            step(0, "start"),
            on(1200, 72, "onTime"),
            on(1810, 74, "onTime"),
            on(2400, 76, "onTime"),
            on(2450, 77, "ignored"),
            on(2500, 76, "ignored"),
            on(2550, 78, "ignored"),
            on(2700, 79, "ignored"),
            on(3000, 77, "onTime"),
            on(3700, 72, "onTime"),
            on(4900, 74, "onTime"),
            on(5900, 60, "match"),
            on(6100, 64, "match"),
            on(6240, 67, "onTime"),
            on(7600, 79, "late"),
            on(8700, 72, "early"),
            on(9300, 61, "wrong"),
            on(9450, 74, "onTime"),
            on(11400, 67, "match"),
            on(11450, 60, "match"),
            on(11480, 64, "late"),
            on(12650, 72, "onTime"),
        ],
        "reportAt": 13000,
    },
    "section-slow-start-tempo": {
        "description": "synthetic-ds-coda, right hand, section from measure 5 to the coda (5, 1, 3, 4, 6) at 50 %. The count-in uses the tempo at the section start (80 BPM x 50 % = 1500 ms per beat); later dues follow the scaled tempo map. An event is missed and an arpeggio is graded by its earliest note.",
        "score": "synthetic-ds-coda",
        "hands": "right",
        "section": {"from": 5, "to": 6},
        "tempoPercent": 50,
        "countInBeats": 2,
        "input": [
            step(1000, "start"),
            on(4000, 79, "onTime"),
            on(8200, 74, "onTime"),
            on(9450, 74, "onTime"),
            on(11750, 67, "match"),
            on(11900, 64, "match"),
            on(12000, 60, "onTime"),
            on(14600, 72, "onTime"),
        ],
        "reportAt": 15000,
    },
}


def run(engine: Engine, name: str, steps: list[Step]) -> list[Step]:
    """Grade the steps; every step's result must equal its "want" (both absent for controls)."""
    out: list[Step] = []
    for s in steps:
        result = engine.step(s)
        want = s.get("want")
        if want != result:
            raise SystemExit(f"{name} t={s['t']}: want {want}, got {result}")
        o: Step = {"t": s["t"], "type": s["type"]}
        if "pitch" in s:
            o["pitch"] = s["pitch"]
        if "velocity" in s:
            o["velocity"] = s["velocity"]
        if result is not None:
            o["result"] = result
        out.append(o)
    return out


def write(path: Path, value: object) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(dump(value) + "\n", encoding="utf-8", newline="\n")
    print(f"wrote {path.relative_to(ROOT.parent).as_posix()}")


class PracticeFile(TypedDict):
    description: str
    score: str
    hands: HandName
    goal: NotRequired[int]
    section: NotRequired[SectionSpec]
    expected: list[Event]
    input: list[Step]
    reportAt: int
    report: WaitReport


class TempoFile(TypedDict):
    description: str
    score: str
    hands: HandName
    section: NotRequired[SectionSpec]
    tempoMap: list[TempoPoint]
    tempoPercent: int
    countInBeats: int
    expected: list[Event]
    input: list[Step]
    reportAt: int
    report: TempoReport


def main() -> None:
    expected: dict[str, Expected] = {}
    for score in sorted((ROOT / "scores").glob("*.musicxml")):
        ms = load(score)
        root = ET.parse(score).getroot()
        two = part_staves(choose_piano(root)) == 2
        expected[score.stem] = build(ms, two)
        write(
            ROOT / "expected" / f"{score.stem}.expected-events.json",
            expected[score.stem],
        )
    rejected: dict[str, str] = {}
    for score in sorted((ROOT / "ties").glob("*.musicxml")):
        write(
            ROOT / "ties" / f"{score.stem}.expected-events.json",
            build(load(score), True),
        )
    for score in sorted((ROOT / "rejected").glob("*.musicxml")):
        try:
            build(load(score), False)
        except Unsupported as e:
            rejected[score.stem] = str(e)
            continue
        raise SystemExit(f"{score.name}: expected an R8.3 rejection")
    write(ROOT / "rejected" / "rejected.json", rejected)
    for name, case in PRACTICE.items():
        evs = expected[case["score"]][case["hands"]]
        engine = Wait(section(evs, case.get("section")), case.get("goal", 3))
        steps = run(engine, name, case["input"])
        practice: PracticeFile = {
            "description": case["description"],
            "score": case["score"],
            "hands": case["hands"],
            "expected": evs,
            "input": steps,
            "reportAt": case["reportAt"],
            "report": engine.report(case["reportAt"]),
        }
        if "goal" in case:
            practice["goal"] = case["goal"]
        if "section" in case:
            practice["section"] = case["section"]
        write(ROOT / "practice" / f"{name}.json", ordered(practice, PracticeFile))
    for name, tcase in TEMPO.items():
        exp = expected[tcase["score"]]
        tempo = Tempo(
            section(exp[tcase["hands"]], tcase.get("section")),
            exp["tempoMap"],
            tcase["tempoPercent"],
            tcase["countInBeats"],
        )
        steps = run(tempo, name, tcase["input"])
        out: TempoFile = {
            "description": tcase["description"],
            "score": tcase["score"],
            "hands": tcase["hands"],
            "tempoMap": exp["tempoMap"],
            "tempoPercent": tcase["tempoPercent"],
            "countInBeats": tcase["countInBeats"],
            "expected": exp[tcase["hands"]],
            "input": steps,
            "reportAt": tcase["reportAt"],
            "report": tempo.report(tcase["reportAt"]),
        }
        if "section" in tcase:
            out["section"] = tcase["section"]
        write(ROOT / "tempo" / f"{name}.json", ordered(out, TempoFile))


def ordered(value: PracticeFile | TempoFile, shape: type) -> dict[str, object]:
    """The file's keys in the order its TypedDict declares them."""
    return {k: value[k] for k in shape.__annotations__ if k in value}  # type: ignore[literal-required]


if __name__ == "__main__":
    main()
