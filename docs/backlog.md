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
| W1 | Practice core (.NET library): R1 expected events from Verovio timemap/MEI, wait mode, sections, passes, goal, report | D1–D4, D6, R1, R3–R5 | `fixtures/expected/*`, `fixtures/verovio/*`, `fixtures/practice/*` | review | CodeReview blocked: style/check evidence pending (no new logic defect in core rules). QA PASS: shared fixtures in CI and re-run by M0 with SDK 10.0.404, 32/32 (52fa294). |
| W2 | Input: MIDI 1.0/UMP decoding, BLE-MIDI packet decoder; USB via `Windows.Devices.Midi`, BLE via direct GATT, explicit pick, lost-device notice, connection gate | D5, R2, R2.3 | `fixtures/practice/chord-and-wrong-notes.json` (velocity 0), `fixtures/input/connection-switch.json` | review (fixes for M0 #1 + R2.3) | Returned (52fa294): connect cancel/old-note identity missing. QA: adapter/HW blocked. |
| W3 | Score: Verovio 6.4.1 as separate `verovio.dll` (LGPL, P/Invoke), Direct2D SVG, current-event highlight | R1 | `fixtures/verovio/*` (incl. `twinkle.page1.svg`) | review | CodeReview blocked: style gate pending. QA PASS: native layout/parser/normalizer with real Verovio; actual Direct2D rendering not independently re-checked (blocked). |
| W4 | UI (WinUI 3): score, hands, section and goal choice, on-screen keyboard, live report | D1 | — | review (fix for M0 #2) | Returned (52fa294): practice input/clock not isolated during pending demo. QA: UI/DPI not independently re-checked. |
| W5 | Playback: demo via Windows GS synth with highlight, speed, hands | Glossary: demo never counts as a pass | — | review (fixes for M0 #2, #3) | Returned (52fa294): pending start, Stop→Start release race. QA: fake-output tests missing; audio untested. |
| W6 | Delivery: CI (Verovio cached, all tests with real DLL, unpackaged app artifact); MSIX later | — | — | review (fix for M0 #4) | Returned (52fa294): format/analyzer CI gate missing. QA PASS: build/package structure (not GUI install acceptance). |
| W7 | On-device check with the FP-10 (USB and Bluetooth) | D5 | — | blocked (needs the user) | Blocked: needs the user and the FP-10; not a failure. |
| W8 | Import own MusicXML/MXL via file picker, copied into the app's local data folder; user scores never in repo or CI artifacts; bundled samples stay public domain | R1 | — | todo (after review fixes) | |

## Android (branch `android-native`)

| # | Item | Rules | Fixtures | Status | Review/QA |
| --- | --- | --- | --- | --- | --- |

## Later

Timing windows and tempo mode, photo score recognition, Mac build.
