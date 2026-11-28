# Piano Coach domain

This document defines what the app's words mean and which rules every platform must keep. The Apple, Windows and Android apps share no code, so this document, `spec/matching-rules.md` and the `fixtures/` dataset are what keeps their behaviour the same.

- **Product decisions:** the user (the domain decision owner), represented by the Project's Product/Design role.
- **Technical owner per platform:** the developer of that platform.

## Glossary

| Term | Meaning | Avoid |
| --- | --- | --- |
| Score | A piece of music in MusicXML, engraved by Verovio. | "sheet" for the data model |
| Part / hand | The right-hand (treble) or left-hand (bass) staff of a piano score. | "track" |
| Expected event | All notes the player must play at one onset in the selected hand(s), with their pitches, measure and beat. Beat is counted in quarter notes from 1. When both hands are selected, both hands' notes at the same onset form one expected event. | |
| Chord | An expected event with more than one pitch. | |
| Played note | One MIDI note-on (velocity > 0) from the piano or the on-screen keyboard. Note-off and velocity-0 note-on only end a note. | "input" for both |
| Match | A played note that equals a pitch the current expected event still needs. | |
| Wrong note | A played note that matches no pitch the current expected event still needs. | "mistake" |
| Wait mode | The score does not advance until the current expected event is fully matched. | |
| Section | A continuous range of measures chosen for practice. | |
| Pass | One play-through of a section from its first to its last expected event. A pass ends when the last event is completed, and the cursor then returns to the section's start automatically. | |
| Clean pass | A pass with zero wrong notes. | |
| Demo playback | The app plays the score itself (built-in sampler, later the piano) and highlights along. Demo playback never counts as a pass. | |
| Input source | The selected MIDI device (USB or Bluetooth) or the on-screen keyboard. | |

## Contexts

| Context | Owns | Must not |
| --- | --- | --- |
| Score | Loading MusicXML, the Verovio layout, the ordered list of expected events, and the link from an event to its drawn element. | Know about MIDI devices. |
| Input | Device discovery, explicit connection and reconnection, and turning raw MIDI or UMP into played notes with timestamps. | Judge right or wrong. |
| Practice | Matching, wait mode, sections, passes and the error report. It is the only place that decides right or wrong. | Talk to devices or draw. |
| Playback | Demo audio and the metronome. | Change practice state. |
| UI | Showing state and sending user commands. | Hold its own copy of a matching rule. |

Data flows one way only: Score and Input feed Practice, and Practice feeds the UI.

## Rules (invariants)

1. **Single judge.** Only Practice decides whether a played note is a match or a wrong note. The MIDI keyboard and the on-screen keyboard go through the same path.
2. **Wait mode advances only on completion.** The cursor moves to the next expected event only after every pitch of the current event has been matched. The order within a chord does not matter, and repeating an already-matched pitch is neither a match nor a wrong note.
3. **Wrong notes are recorded, not skipped.** A wrong note never advances the cursor. It is recorded with its measure, beat, the expected pitches and the played pitch.
4. **Clean pass and goal.** A section's goal is N consecutive clean passes (default 3). A pass with a wrong note resets the streak to 0. Practice stops at 100 passes. Practice history is kept in memory only in slice 1.
5. **Explicit devices.** The app never opens a MIDI device by itself. The user picks it, and a lost device is reported and is never silently swapped.
6. **Same results everywhere.** For the same score and the same input, every platform must produce exactly the expected JSON in `fixtures/`. A rule change edits this document and `spec/matching-rules.md` first, then the fixtures, then each platform.

Time windows, early and late notes, and tempo mode are not in slice 1; they will be added to `spec/matching-rules.md` with new fixtures when they are introduced.

## Where it lives in code

- **Apple:** each context is one folder under `apps/apple/` (Score, Input, Practice, Playback, UI). Practice has no imports from CoreMIDI, AVFoundation or SwiftUI.
- **Windows and Android:** the same split, added when those apps start.
