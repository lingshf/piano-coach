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
| Tempo mode | The score advances on its own at a chosen tempo after a count-in, and each expected event is graded by timing. | "play-along" for this mode |
| Tempo percent | The chosen tempo as a whole percentage of the score's marked tempo, 50–120. | |
| Count-in | Metronome clicks before the first expected event in tempo mode. | |
| Metronome | Clicks on every quarter note at the chosen tempo. It is Playback and never grades. | |
| Timing grade | How a tempo-mode event was played: `onTime`, `early`, `late` or `missed`. | "score" |
| Section | A continuous range of measures chosen for practice. | |
| Pass | One play-through of a section from its first to its last expected event. A pass ends when the last event is completed, and the cursor then returns to the section's start automatically. | |
| Clean pass | A pass with zero wrong notes. | |
| Demo playback | The app plays the score itself and highlights along: on the connected piano over MIDI out, or on the device's own audio when no piano is connected (D8). Demo playback never counts as a pass. | |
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
4. **Clean pass and goal.** A section's goal is N consecutive clean passes (default 3). A pass with a wrong note resets the streak to 0. Practice stops at 100 passes. Finished practice reports may be saved to app-private local storage, never uploaded, synced or included in CI artifacts; the user can delete one entry or clear all (R4.4, all platforms).
5. **Explicit devices.** The app never opens a MIDI device by itself. The user picks it, and a lost device is reported and is never silently swapped.
6. **Same results everywhere.** For the same score and the same input, every platform must produce exactly the expected JSON in `fixtures/`. A rule change edits this document and `spec/matching-rules.md` first, then the fixtures, then each platform.

7. **Tempo mode grades timing.** In tempo mode the score advances at the chosen tempo whether or not the player keeps up. Each expected event gets one timing grade from the time of its latest matched note (a chord is graded by its last note): within ±100 ms is `onTime`, up to 250 ms early or late is `early` or `late`, and an event not completed within 250 ms after its time is `missed`. Wrong notes are still recorded (D3). The report adds timing counts and offsets. Wait mode (D2) is unchanged.

8. **Demo plays on the piano when one is connected.** With a piano connected the demo is sent to it as MIDI out (USB or BLE) and nothing sounds locally; with none it plays on the device's own audio. Routing is automatic. When the demo stops, pauses, or the piano is switched, disconnected or lost, or the app exits, every held note is released and All Notes Off (CC 123) is sent; a piano lost mid-demo gets All Notes Off first, then the demo either stops or falls back to local audio, as the platform chooses (R7).

## Where it lives in code

- **Apple:** each context is one folder under `apps/apple/` (Score, Input, Practice, Playback, UI). Practice has no imports from CoreMIDI, AVFoundation or SwiftUI.
- **Windows and Android:** the same split, added when those apps start.
