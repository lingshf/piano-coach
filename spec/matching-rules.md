# Matching rules (slice 1, wait mode)

Detailed rules behind the invariants in [`docs/domain.md`](../docs/domain.md) (cited as
**D1**–**D6**). Every platform implements them independently and must produce exactly the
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
4. History lives in memory only.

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
