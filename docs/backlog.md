# Backlog

One Backlog for all platforms. Each platform session edits only its own section; the shared
section is owned by the Apple session (writer of `docs/domain.md`, `spec/` and `fixtures/`).

Status: `todo`, `doing`, `review` (handoff sent), `accepted`, `returned`, `blocked`.
"Rules" cites [`domain.md`](domain.md) (D) and [`spec/matching-rules.md`](../spec/matching-rules.md) (R).
The reviewer records the verdict in the last column.

## Shared (spec and fixtures)

| # | Item | Rules | Fixtures | Status | Review/QA |
| --- | --- | --- | --- | --- | --- |
| S1 | Spec and fixtures: expected events for 4 built-in scores, practice fixtures | D6, R1–R5 | `fixtures/expected/*`, `fixtures/verovio/*`, `fixtures/practice/*` | review | |

## Apple (branch `ios-native`)

| # | Item | Rules | Fixtures | Status | Review/QA |
| --- | --- | --- | --- | --- | --- |
| A1 | Practice core: expected events from Verovio output, wait mode, sections, passes, report | D1–D4, R1, R3–R5 | `fixtures/expected/*`, `fixtures/practice/*` | doing — 14 tests pass locally; CI blocked by account billing | |
| A2 | Input: CoreMIDI (UMP) sources, explicit selection, Bluetooth pairing screen, USB, lost-device notice | D5, R2 | `fixtures/practice/chord-and-wrong-notes.json` (velocity 0) | doing — written, not yet compiled for iOS (CI blocked) | |
| A3 | Score: Verovio dynamic framework (LGPL), native SVG drawing, current-event highlight | R1 | `fixtures/verovio/*` | doing — written, not yet compiled for iOS (CI blocked) | |
| A4 | UI: iPad/iPhone layouts, score list, hand and section choice, on-screen keyboard, report | D1 | — | doing — written, not yet compiled for iOS (CI blocked) | |
| A5 | Playback: demo through the built-in sampler with highlight, tempo, optional output to the piano | Glossary: demo never counts as a pass | — | doing — written, not yet compiled for iOS (CI blocked) | |
| A6 | Delivery: CI (core tests, cached Verovio, unsigned IPA), Sideloadly guide | — | — | blocked — Actions refuses to start until the account billing is fixed | |
| A8 | Piano SoundFont for the demo (license-safe); the sampler uses its default tone until then | — | — | todo | |
| A7 | On-device check with the FP-10 (Bluetooth and USB) | D5 | — | todo (needs the user) | |

## Windows (branch `windows-native`)

| # | Item | Rules | Fixtures | Status | Review/QA |
| --- | --- | --- | --- | --- | --- |

## Android (branch `android-native`)

| # | Item | Rules | Fixtures | Status | Review/QA |
| --- | --- | --- | --- | --- | --- |
| AN1 | Practice core (pure JVM): expected events from Verovio output, wait mode, sections, passes, report | D1–D4, R1, R3–R5 | `fixtures/expected/*`, `fixtures/verovio/*`, `fixtures/practice/*` | review | |
| AN2 | Input: MIDI 1.0/UMP decoding, `MidiManager` USB, BLE scan + `openBluetoothDevice`, explicit selection, lost-device notice, old-connection notes dropped | D5, R2 | `fixtures/practice/chord-and-wrong-notes.json` (velocity 0), `fixtures/input/connection-switch.json` (R2.3) | review | |
| AN3 | Score: Verovio 6.4.1 as separate `libverovio.so` + thin JNI, SVG pages via AndroidSVG, current/matched highlight, page follow | R1 | `fixtures/verovio/twinkle.page1.svg` | review | |
| AN4 | UI: tablet side panel / phone stacked layout, score, hands, section, goal, on-screen keyboard, status, report | D1 | — | review | |
| AN5 | Playback: demo through Oboe synth with highlight and tempo; never a pass | Glossary | `fixtures/verovio/*` (schedule = expected events) | review | |
| AN6 | Delivery: CI (fixtures + app tests, cached NDK/Verovio, debug APK artifact), sideload guide, LGPL notes | — | — | review | |
| AN7 | On-device check with the FP-10 (USB OTG and Bluetooth) | D5 | — | blocked (needs the user and a device) | |
| AN8 | In-app licenses screen (Verovio LGPL notice, Oboe, AndroidSVG) | — | — | todo | |
| AN9 | Import own MusicXML/MXL via SAF (`ACTION_OPEN_DOCUMENT`), copied into app storage; user scores never in the repo or CI artifacts | — | — | todo (after review fixes) | |

## Later

Timing windows and tempo mode, photo score recognition, Mac build.
