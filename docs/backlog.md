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
| A1 | Practice core: expected events from Verovio output, wait mode, sections, passes, report | D1–D4, R1, R3–R5 | `fixtures/expected/*`, `fixtures/practice/*` | review — CI green (run 46116033022) | |
| A2 | Input: CoreMIDI (UMP) sources, explicit selection, Bluetooth pairing screen, USB, lost-device notice | D5, R2 | `fixtures/practice/chord-and-wrong-notes.json` (velocity 0) | review — builds in CI; device check pending | |
| A3 | Score: Verovio dynamic framework (LGPL), native SVG drawing, current-event highlight | R1 | `fixtures/verovio/*` | review — builds in CI; device check pending | |
| A4 | UI: iPad/iPhone layouts, score list, hand and section choice, on-screen keyboard, report | D1 | — | review — builds in CI; device check pending | |
| A5 | Playback: demo through the built-in sampler with highlight, tempo, optional output to the piano | Glossary: demo never counts as a pass | — | review — builds in CI; device check pending | |
| A6 | Delivery: CI (core tests, cached Verovio, unsigned IPA), Sideloadly guide | — | — | review — unsigned IPA artifact per push | |
| A8 | Piano SoundFont for the demo (license-safe); the sampler uses its default tone until then | — | — | todo | |
| A9 | Import your own MusicXML/MXL from the Files app (iCloud Drive and other providers): copied into the app sandbox, listed beside the bundled scores; never in the repo, CI or IPA (bundled samples stay public domain). After the review fixes. | R1 | `fixtures/scores/*` (bundled only) | todo | |
| A7 | On-device check with the FP-10 (Bluetooth and USB) | D5 | — | todo (needs the user) | |

## Windows (branch `windows-native`)

| # | Item | Rules | Fixtures | Status | Review/QA |
| --- | --- | --- | --- | --- | --- |

## Android (branch `android-native`)

| # | Item | Rules | Fixtures | Status | Review/QA |
| --- | --- | --- | --- | --- | --- |

## Later

Timing windows and tempo mode, photo score recognition, Mac build.
