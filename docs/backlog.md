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
| W1 | Practice core (.NET library): R1 expected events from Verovio timemap/MEI, wait mode, sections, passes, goal, report | D1–D4, D6, R1, R3–R5 | `fixtures/expected/*`, `fixtures/verovio/*`, `fixtures/practice/*` | accepted | 52fa294: CodeReview blocked on style evidence; QA PASS 32/32 (SDK 10.0.404). 21a520c: CodeReview accepted (style closed, no new defect in pure rules); QA PASS shared practice/score cases in independent 36-test run. |
| W2 | Input: MIDI 1.0/UMP decoding, BLE-MIDI packet decoder; USB via `Windows.Devices.Midi`, BLE via direct GATT, explicit pick, lost-device notice, connection gate | D5, R2, R2.3 | `fixtures/practice/chord-and-wrong-notes.json` (velocity 0), `fixtures/input/connection-switch.json` | blocked (user/device only) | 52fa294 returned: connect cancel/old-note identity. 21a520c returned: BLE service/callback ownership. 13186af: CodeReview accepted; QA pure gate/fixtures PASS, real USB/BLE/release blocked (user/device). |
| W3 | Score: Verovio 6.4.1 as separate `verovio.dll` (LGPL, P/Invoke), Direct2D SVG, current-event highlight | R1 | `fixtures/verovio/*` (incl. `twinkle.page1.svg`) | blocked (device/render only) | 52fa294: style gate pending. 21a520c: CodeReview accepted; QA PASS native Verovio/layout/parser/normalizer; actual Direct2D not independently re-checked. |
| W4 | UI (WinUI 3): score, hands, section and goal choice, on-screen keyboard, live report | D1 | — | blocked (UI only) | 52fa294 returned: practice not isolated during pending demo. 21a520c: CodeReview accepted (isolation for the whole pending demo, Restart reset); QA UI/DPI not independently re-checked. |
| W5 | Playback: demo via Windows GS synth with highlight, speed, hands | Glossary: demo never counts as a pass | — | blocked (native UI/audio/device) | 52fa294 returned: pending start, Stop→Start race. 21a520c returned: stale open failure, worker output failure. 13186af: CodeReview returned (repeated Stop swallows release failure); QA baseline 40 PASS, repeated-Stop fake regression FAIL. 368b81a: CodeReview accepted; QA PASS bounded lifecycle/fake + real Verovio (independent 43 tests = 42 + reviewer regression, CI 46122431561); WinUI/real audio/FP-10 BLOCKED. |
| W6 | Delivery: CI (Verovio cached, all tests with real DLL, unpackaged app artifact); MSIX later | — | — | accepted (CI scope) | 52fa294 returned: no format/analyzer gate. 21a520c: CodeReview gate closed; QA CI 46119267898 gate/36 tests/build/publish pass; not GUI install or audio acceptance. |
| W7 | On-device check with the FP-10 (USB and Bluetooth) | D5 | — | blocked (needs the user) | Blocked: needs the user and the FP-10; not a failure. |
| W8 | Import own MusicXML/MXL via file picker, copied into the app's local data folder; user scores never in repo or CI artifacts; bundled samples stay public domain | R1 | — | todo (after review fixes) | |

## Android (branch `android-native`)

| # | Item | Rules | Fixtures | Status | Review/QA |
| --- | --- | --- | --- | --- | --- |

## Later

Timing windows and tempo mode, photo score recognition, Mac build.
