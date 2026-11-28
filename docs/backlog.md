# Backlog

Ordered by priority. Status: `todo`, `doing`, `review` (handoff sent), `accepted`, `returned`, `blocked`.
"Rules" cites [`domain.md`](domain.md) (D) and [`spec/matching-rules.md`](../spec/matching-rules.md) (R).

| # | Item | Rules | Fixtures | Status | Review/QA |
| --- | --- | --- | --- | --- | --- |
| 1 | Shared spec and fixtures: expected events for 4 built-in scores, practice fixtures | D6, R1–R5 | `fixtures/expected/*`, `fixtures/verovio/*`, `fixtures/practice/*` | doing | |
| 2 | Apple Practice core: expected events from Verovio output, wait mode, sections, passes, report | D1–D4, R1, R3–R5 | `fixtures/expected/*`, `fixtures/practice/*` | todo | |
| 3 | Apple Input: CoreMIDI (UMP) sources, explicit selection, Bluetooth pairing screen, USB, lost-device notice | D5, R2 | `fixtures/practice/chord-and-wrong-notes.json` (velocity 0) | todo | |
| 4 | Apple Score: Verovio dynamic framework (LGPL), native SVG drawing, current-event highlight | R1 | `fixtures/verovio/*` | todo | |
| 5 | Apple UI: iPad/iPhone layouts, score list, hand and section choice, on-screen keyboard, report | D1 | — | todo | |
| 6 | Apple Playback: demo through the built-in sampler with highlight, tempo, optional output to the piano | (demo never counts as a pass) | — | todo | |
| 7 | Delivery: CI (core tests, cached Verovio, unsigned IPA), Sideloadly guide | — | — | todo | |
| 8 | On-device check with the FP-10 (Bluetooth and USB) | D5 | — | todo (needs the user) | |

Later: Windows app (C# + WinUI 3), Android app (Kotlin + Compose), timing windows and tempo mode,
photo score recognition.
