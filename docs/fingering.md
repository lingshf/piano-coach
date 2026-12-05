# Fingering

Finger numbers 1–5 shown on the score as guidance. They are never graded: MIDI does not say which finger played a
key. This document is the cross-platform contract for **suggested** fingering; every platform's tests read
[`fixtures/fingering/`](../fixtures/fingering/) and must produce the same fingers.

## Sources and display

For each note, the shown finger comes from the first source that has one:

1. **The user's own marking.** The user clicks a note and picks 1–5 or Clear. Markings are saved per piece, kept
   across restarts and re-import, and override both other sources. A marking is stored with the note's index and
   pitch (below); it is ignored if the note at that index no longer has that pitch (the score was replaced).
2. **The score's fingering:** a MusicXML `<technical><fingering>` on the note (the first one if there are several).
3. **A suggestion** from the rules below, drawn in a lighter colour.

Right-hand fingers are placed above the notes, left-hand fingers below. The Display fingering setting (Settings ›
Display and the practice ⋯ menu) has three choices:

- **Off:** no finger numbers.
- **Key notes** (the default): the user's and the score's fingers on every note, and suggestions only on key notes
  (below).
- **All:** the user's and the score's fingers, and a suggestion on every other note that gets one.

The user's own marks and the score's own fingering show with Key notes and All, never with Off. An app that stored
the former on/off switch reads "on" as Key notes and "off" as Off. A note shows at most one finger: the
score's own fingering is drawn once, not again beside the app's.

**Key notes** are a display filter over the suggestions; the rules below do not change. Per hand, over the hand's
events (below) that have a suggestion, in onset order, an event is a key event when:

1. it is the first such event of the hand in its part;
2. it starts a phrase: one of its notes starts a slur (`<notations><slur type="start"/>`);
3. it follows a rest: the latest end of the hand's earlier sounding notes (tied continuations included) is earlier
   than its onset. Rests, grace notes and cue notes (pitched or not) never sound;
4. it starts a new hand position: its thumb anchor moves (a thumb under, a crossover or a shift), that is, its thumb
   position differs from the previous such event's. The thumb position is
   `T = d − (finger − 1)` of the event's lowest note in mirrored `d` (the thumb end of a chord). It changes exactly
   where the rules start a new position, where a scale run passes the thumb under or crosses over, and where a
   chord lies elsewhere.

A key event shows one suggestion, on its outer note, never on every chord tone. The outer note is the note with the
highest diatonic letter (`d`, below) for the right hand and the lowest for the left. When several notes share that
letter, as C4 and C#4 do, it is the higher-sounding key (higher MIDI pitch) for the right hand and the lower-sounding
key for the left; document order never decides this. Only notes with the same MIDI pitch fall back to the first in
note order. Fixture: `fixtures/fingering/outer/shared-letter.json` lists each event's notes and its outer note.

## Note index and pitch

- The **note index** is the 0-based position of a `<note>` element among all `<note>` elements of the document
  (`score-partwise`, every part, document order), counting rests, grace notes and every other note.
- The **pitch** is written `step`, then `#`/`##` or `b`/`bb` for `<alter>` 1/2 or −1/−2, then `octave`: `C4`,
  `F#4`, `Bb3`.

## Suggested fingering

### 1. Notes that get a finger

A note gets a suggestion when it has a `<pitch>` and is not a `<grace>` note, not a `<cue>` note and not the
continuation of a tie (it has `<tie type="stop"/>` and no `<tie type="start"/>`). Every other note gets none.

### 2. Hand

- In a part with two or more staves (`<staves>`), staff 1 is the right hand (R) and every other staff the left (L).
- In a part with one staff, the hand follows the staff's current clef: an F clef is L, any other clef is R. A part
  with no clef yet is R.

Parts are fingered independently of each other.

### 3. Events

Within a part, each note has an onset in divisions: the position is advanced by each `<note>` without `<chord/>`
(by its `<duration>`; a grace note has none), moved back by `<backup>` and forward by `<forward>`, and each measure
starts where the previous measure's furthest position was. Repeats are not unfolded.

The notes of one hand with the same onset form one **event** (a chord when they have two or more distinct
pitches). The events of a hand are ordered by onset.

### 4. Diatonic position and mirroring

Each pitch has a diatonic number `d = octave × 7 + step` with C=0, D=1, E=2, F=3, G=4, A=5, B=6; accidentals are
ignored. For the left hand every `d` is negated before the rules below and nothing else changes: the rules are
written for the right hand, and mirroring makes the left-hand thumb the highest note of a position. Steps and spans
are differences of `d`.

### 5. Chords

The distinct `d` values of a chord, ascending, are `d0 < d1 < … < dk` with span `s = dk − d0`. Notes with the same
`d` share a finger.

- `s ≤ 4`: finger = `1 + (d − d0)`.
- `s > 4`: finger = `1 + floor((8 × (d − d0) + s) / (2 × s))` (that is, `4 × (d − d0) / s` rounded half up), then,
  in ascending order, each finger is raised to at least one more than the finger below it and lowered to at most
  `5 − (number of distinct d above it)`. The lowest note is 1 and the highest 5.
- A chord with more than five distinct `d` values gets no suggestion.

A chord also ends the current melodic segment (below).

### 6. Melodic segments

A **segment** is a maximal run of consecutive single-pitch events of one hand with no chord between them. Rests do
not end a segment.

**Scale runs.** In a segment, a run is a stretch of at least six consecutive events whose every step is +1 (rising)
or every step is −1 (falling). Runs are found left to right, each as long as possible; an event belongs to at most
one run, so the note where a rising run turns to fall belongs to the rising run and the falling run starts with the
next event (if it is still six events long). A repeated pitch (step 0) ends a run.

- A rising run of `n` events gets the fingers `1 2 3 1 2 3 4`, repeated, for its first `n` events; if the last
  event's finger is 1 and the one before it is 3 or 4, the last finger becomes that one plus 1.
  (C to C one octave: `1 2 3 1 2 3 4 5`.)
- A falling run of `n` events gets the rising fingers for `n` events in reverse order.
  (C to C one octave: `5 4 3 2 1 3 2 1`.)

**Hand position.** Every other event of a segment is fingered from a hand position: the `d` of the thumb, `T`. The
position covers `T` to `T + 4`, and a note there gets finger `1 + (d − T)`.

- The first such event of the segment and an event that the current position does not cover start a **new
  position**: from that event, take following events while they are not in a run and the span
  (highest `d` − lowest `d`) of those taken stays ≤ 4; `T` is the lowest `d` taken.
- After a run, the position is the one where the run's last finger lies: `T = d_last − (finger_last − 1)`. The next
  event uses it if covered, and starts a new position otherwise.

### Limitations

The rules do not know black keys (a thumb may land on one), stretches beyond a fifth within a melody, finger
substitution, or the music's phrasing. They are meant as a calm, predictable starting point that a teacher or the
user corrects by clicking a note.

## Fixtures

`fixtures/fingering/*.json` hold, for each input score, every note that gets a suggestion:

```json
{ "score": "scores/c-major-scale.musicxml",
  "notes": [ { "index": 0, "pitch": "C4", "hand": "R", "finger": 1 } ] }
```

`score` is relative to `fixtures/`. The JSON is generated by the reference implementation
`fixtures/tools/gen_fingering.py`; the platform implementations are written from this document and must agree.
