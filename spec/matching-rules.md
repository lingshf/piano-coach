# Matching rules

Detailed rules behind the invariants in [`docs/domain.md`](../docs/domain.md) (cited as
**D1**–**D7**). Every platform implements them independently and must produce exactly the
expected JSON in [`fixtures/`](../fixtures/README.md) (D6). A rule change edits domain.md and
this file first, then the fixtures, then each platform.

## R1. Expected events (Score context)

A score becomes an ordered list of expected events. Input: Verovio's timemap
(`includeRests: false`, `includeMeasures: true`) and MEI export, both with `xmlIdSeed: 1`.

1. Each timemap entry with an `on` list is a candidate onset (`qstamp`, in quarter notes).
2. A note belongs to a hand by its MEI ancestor `<staff n>`: right = 1, left = 2.
   Keep only notes of the selected hands (right, left or both).
3. Drop notes that end a tie (the `endid` of an MEI `<tie>`): they sound but are not struck.
4. One expected event = the distinct MIDI pitches of the remaining notes at one onset
   (`getMIDIValuesForElement`). With both hands selected, both hands' notes at the same onset
   form one event. Onsets with no remaining notes are skipped.
5. `measure` is the MEI `<measure n>`; `beat` = onset − the measure's first `qstamp` + 1, in quarters.
   The event keeps its note ids so the UI can highlight them.

Fixtures: `fixtures/expected/*.expected-events.json`, generated from the score source
independently of Verovio, checked against `fixtures/verovio/*`.

## R2. Played notes (Input context)

1. A MIDI 1.0 or MIDI 2.0 (UMP) note-on with velocity > 0 is a played note. Note-off and
   velocity-0 note-on only end a note and are not graded. Channels are ignored.
2. The on-screen keyboard produces the same played notes through the same path (D1).
3. Only notes from the connection the user opened are played notes (D5). Each connect starts a new
   connection. After a disconnect, a switch to another device or a lost device, notes still queued
   from an older connection are dropped, even if they arrive later. Reconnecting the same device is a
   new connection.

Fixtures: `fixtures/practice/chord-and-wrong-notes.json` (velocity-0 note-on at t=1600);
`fixtures/input/connection-switch.json` (R2.3: `connect`, `disconnect` and `lost` steps; each `note`
names the connection it arrived on, numbered from 1 in connect order, and whether it is delivered).

## R3. Grading a played note (Practice context, D1–D3)

Checked in this order:

| Situation | Result |
| --- | --- |
| Session finished or paused | `ignored` |
| Pitch not in the current event | `wrong`: recorded, cursor does not move (D3) |
| Pitch already matched in this event | `ignored` (D2) |
| Last missing pitch of an event that is not the section's last | `eventCompleted`: cursor moves on (D2) |
| Last missing pitch of the section's last event | ends the pass, see R4 |
| Otherwise | `match`: the event keeps waiting (D2) |

- Chord pitches may be matched in any order (D2).
- Keys held from the previous event are not carried over; each event needs new presses.
- A wrong-note record holds `pass` (1-based), `event` (index in the section), `measure`, `beat`,
  `expected` (all pitches of the event) and `played` (D3). At most 1000 records are kept.

Fixtures: `chord-and-wrong-notes.json` (any order, repeat, wrong), `pause-and-partial-report.json`
(two wrong notes on one event).

## R4. Sections, passes and goal (D4)

1. A section is measures `from`–`to` inclusive (default: the whole score). Its expected events are
   the R1 events in those measures.
2. Completing the section's last event ends a pass. The pass is clean if it had zero wrong notes.
   A clean pass adds 1 to the streak; any other pass resets the streak to 0.
3. If the streak reaches the goal (default 3), the result is `goalReached` and the session finishes.
   Else, if this was pass 100, the result is `passLimitReached` and the session finishes.
   Otherwise the result is `passCompleted` and the cursor returns to the section's first event.
4. Finished practice reports may be saved to app-private local storage. They are never uploaded or synced and never included in CI artifacts. The user can delete one saved entry or clear all of them. The live in-session report is unchanged. This applies to all platforms (Android first; Windows and Apple adopt it later).

Fixtures: `section-streak.json` (section, reset, goal 2), `chord-and-wrong-notes.json` (goal 1).
The pass limit is covered by platform unit tests.

## R5. Time and report

- The clock starts at the first graded played note. Pause stops it, resume restarts it, and finishing
  stops it.
- `report(at t)` returns:
  - `totalEvents` (in the section)
  - `completedEvents` and `firstTryEvents` (completed with zero wrong notes), summed over passes
  - `accuracy = firstTryEvents / completedEvents` (1 when nothing is completed; compare within 1e-6)
  - `wrongNoteCount`, `elapsedMs` (active time only), `streak`, `goalReached`, `finished`
  - `passes`: `{wrongNotes, clean}` for each completed pass
  - `wrongNotes`: the R3 records in order
  - `measureErrors`: `{measure, errors}` for measures with at least one wrong note, ascending
- Restart clears all progress and keeps the expected events, section and goal.

Fixture: `pause-and-partial-report.json` (pause, mid-pass report), plus every practice fixture's `report`.

## R6. Tempo mode (D7)

R1–R5 describe wait mode, which tempo mode does not change. Tempo mode is a separate session over
the same section events (R4.1). It has no streak or goal and plays the section once.

1. **Tempo.** `bpm = markedBpm × tempoPercent / 100`, in quarter notes per minute. `markedBpm` is the
   score's first marked tempo (120 if none). `tempoPercent` is a whole number clamped to 50–120.
   `beatMs = 60000 / bpm`.
2. **Song time.** `start` sets song time to 0. Song time runs only while not paused and stops when the
   session finishes. Played notes before `start`, while paused or after finishing are `ignored`.
3. **Count-in and schedule.** The count-in is `countInBeats` quarter clicks at song time
   `k × beatMs` (k = 0…countInBeats−1; default: the quarters in the section's first measure; the
   first click is accented). Event *i* is due at
   `due(i) = (countInBeats + quarter(i) − quarter(first)) × beatMs`, where `quarter` is the R1 onset.
   The metronome may keep clicking every `beatMs`; it never affects grading.
4. **Windows.** Event *i* is open while `due(i) − 250 ≤ songTime ≤ due(i) + 250` (inclusive) and
   it is not graded yet.
5. **Grading a played note,** at song time `now`, after step 6 has closed expired windows. Checked in order:

   | Situation | Result |
   | --- | --- |
   | Ignored by R6.2 | `ignored` |
   | The earliest open event that still needs the pitch | the pitch is matched; `match` if the event still needs other pitches, otherwise the event is graded and the result is its grade |
   | The pitch belongs to an event whose window contains `now` (already matched or graded) | `ignored` |
   | Otherwise | `wrong` |

   - Grade = from `offset = now − due(i)` of the note that completes the event (its latest note):
     `|offset| ≤ 100` → `onTime`; `offset < −100` → `early`; `offset > 100` → `late`.
   - A wrong note is counted against the event whose `due` is nearest to `now` (the earlier event on
     a tie) and that event's measure. A record with the same fields as R3 except `pass` is kept for the
     first 1000 wrong notes only; the counts include every wrong note.
6. **Missed.** Whenever song time passes `due(i) + 250` (strictly) while event *i* is ungraded, it is
   graded `missed` (`offsetMs: null`) at song time `due(i) + 250`. This is checked before each played
   note and each report.
7. **Finish.** The session finishes when every event is graded, at the song time of the last grade.
8. **Report** (`report(at t)`, allowed at any time; before `start` song time is 0 and nothing is graded):
   - `totalEvents`, `completedEvents` (graded other than `missed`), `firstTryEvents` (completed with no
     wrong note counted against it), `accuracy` as in R5, `elapsedMs` (song time),
     `finished`, `wrongNotes` (the kept records)
   - `wrongNoteCount` and `measureErrors` (`{measure, errors}`, ascending) count all wrong notes,
     including those beyond the record cap
   - `grades`: `{event, measure, beat, grade, offsetMs}` for each graded event, in event order
   - `timing`: `{onTime, early, late, missed, meanOffsetMs, meanAbsOffsetMs}`; the means are over
     non-missed grades (0 when none)
   - Times and means compare within 1e-6.

Fixtures: `fixtures/tempo/*.json` — `basic-grades` (each grade, +250 and −100 edges, a note after its
window), `window-edges` (1 ms before the window is wrong, exactly −250 is early, 1 ms after +250 is
already missed, notes after the finish are ignored and song time stops), `not-started` (report before
start), `wrong-note-cap` (1003 wrong notes, 1000 records, counts and measureErrors complete), `chord-latest-note` (chord by latest note, ignored repeat, missed chord, nearest-event wrong
note, 120 %), `slow-tempo-pause` (75 %, before-start and paused notes, pause shifts song time, mid-run
report), `overlapping-windows` (144 BPM eighths, earliest-open assignment, wrong note before any window).
Each step is `start`, `pause`, `resume`, `on` or `off` with the expected `result` for `on`/`off`.

## R7. Demo output (D8)

Demo playback is not graded and has no fixtures; this section fixes where it sounds so every platform behaves the same.

1. **Routing is automatic.** When the demo starts with a piano connected (a device the user opened under D5 that has
   MIDI in: USB MIDI out or a BLE-MIDI characteristic write), the demo plays on that piano as MIDI note-on/note-off
   messages and nothing sounds on the device running the app. With no piano connected, it plays on the device's own
   audio (built-in sampler or synth). There is no output choice to make.
2. **Releasing notes.** Whenever the demo stops (end, Stop, pause, switching or disconnecting the device, app exit),
   every note the app is still holding on the piano gets a note-off, then All Notes Off (CC 123, value 0) is sent on
   each channel used. The same happens when the device is disconnected or the app exits without a demo running.
3. **Lost piano.** If the piano is lost during a demo, the app first sends note-offs and All Notes Off best effort,
   then either stops the demo or continues it on the device's own audio; each platform chooses one and documents it.
   The loss is reported under D5.
4. **Tests.** Platforms test this with their fake piano's recorder of received MIDI: a demo with the fake piano
   connected sends only to it and ends with All Notes Off; disconnecting mid-demo releases held notes and sends All
   Notes Off.