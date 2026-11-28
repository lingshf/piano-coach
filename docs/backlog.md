# Backlog

One Backlog for all platforms. Each platform session edits only its own section; the shared
section is owned by the Apple session (writer of `docs/domain.md`, `spec/` and `fixtures/`).

Status: `todo`, `doing`, `review` (handoff sent), `accepted`, `returned`, `blocked`.
"Rules" cites [`domain.md`](domain.md) (D) and [`spec/matching-rules.md`](../spec/matching-rules.md) (R).
The reviewer records the verdict in the last column.

## Shared (spec and fixtures)

| # | Item | Rules | Fixtures | Status | Review/QA |
| --- | --- | --- | --- | --- | --- |
| S1 | Spec and fixtures: expected events for 4 built-in scores, practice fixtures | D6, R1–R5 | `fixtures/expected/*`, `fixtures/verovio/*`, `fixtures/practice/*` | accepted | 51e591f: blocked — CodeReview: Python format/lint evidence pending; QA PASS: R1–R5 shared-fixture replay.<br>a788514: accepted—CodeReview格式/lint门与R2.3新增fixture通过；QA PASS共享fixture replay，旧expected/practice/verovio产物与51e591f不变。 |

## Apple (branch `ios-native`)

| # | Item | Rules | Fixtures | Status | Review/QA |
| --- | --- | --- | --- | --- | --- |
| A1 | Practice core: expected events from Verovio output, wait mode, sections, passes, report | D1–D4, R1, R3–R5 | `fixtures/expected/*`, `fixtures/practice/*` | accepted | 51e591f: blocked — CodeReview: Swift style/check evidence pending, no core logic finding; QA PASS: shared fixtures, limits/restart (14-suite-run total:14 tests/6 suites).<br>a788514: accepted—CodeReview style blocker闭合；QA PASS核心fixtures/limits/restart。 |
| A2 | Input: CoreMIDI (UMP) sources, explicit selection, Bluetooth pairing screen, USB, lost-device notice | D5, R2 (R2.3) | `fixtures/practice/chord-and-wrong-notes.json` (velocity 0), `fixtures/input/connection-switch.json` | blocked (CoreMIDI/USB/BLE on device needs the user) | 51e591f: returned — CodeReview: stale MIDI callbacks/unchecked OSStatus; QA BLOCKED: D5 adapter fixture and runtime not verified.<br>a788514: blocked—CodeReview accepted连接refCon gate/OSStatus修订；QA PASS pure ConnectionGate共享fixture，真实CoreMIDI回调/USB/BLE仍user/device blocked，非FAIL。 |
| A3 | Score: Verovio dynamic framework (LGPL), native SVG drawing, current-event highlight | R1 | `fixtures/verovio/*` | blocked (iOS drawing on device) | 51e591f: blocked — CodeReview: Swift style/check evidence pending; QA: SVG/parser fixtures PASS, actual iOS drawing/highlight BLOCKED.<br>a788514: blocked—CodeReview accepted（本增量仅格式调整）；QA PASS SVG/parser，实际iOS绘制/highlight仍blocked。 |
| A4 | UI: iPad/iPhone layouts, score list, hand and section choice, on-screen keyboard, report | D1, R4 | — | blocked (UI/End journey on device) | 51e591f: returned — CodeReview: End keeps grading/timing; QA BLOCKED: UI not exercised.<br>a788514: blocked—CodeReview accepted End先pause/snapshot/stop、报告快照；QA真实UI/End旅程未执行，blocked。 |
| A5 | Playback: demo through the built-in sampler with highlight, tempo, optional output to the piano | Glossary: demo never counts as a pass | `fixtures/verovio/*` (demo cursor tests) | blocked (device/user only) | 51e591f: returned — CodeReview: resume drops active notes, audio errors hidden; QA BLOCKED: runtime/fake-output cases missing (schedule tests PASS).<br>a788514: returned—CodeReview exact-onset resume掉音、已选MIDI目标缺失却静默切speaker；QA原19tests通过，reviewer新增起音边界1case FAIL，native音频仍blocked。<br>62d922a: blocked (device/user only)—CodeReview accepted，exact-onset resume与missing selected MIDI route两项已闭合；QA PASS pure cursor/route（独立22tests/9suites及CI46118906865）；UI/AVAudio/CoreMIDI输出/FP10仍BLOCKED，非FAIL。 |
| A6 | Delivery: CI (core tests, cached Verovio, unsigned IPA), Sideloadly guide | — | — | accepted (CI/packaging only) | 51e591f: returned — CodeReview: format/lint CI gate missing; QA PASS: exact CI build and IPA structure only; Sideloadly/device BLOCKED on user.<br>a788514: accepted（CI/打包限定）—CodeReview format+lint gate及构建配置通过；QA PASS CI三job/新IPA结构核验（7,605,316B、arm64 app+5动态framework、4谱、GPL/LGPL文本、iOS17/iPhone+iPad），不等于已侧载、法律完整认证或设备验收。 |
| A8 | Piano SoundFont for the demo (license-safe); the sampler uses its default tone until then | — | — | todo | |
| A9 | Import your own MusicXML/MXL from the Files app (iCloud Drive and other providers): copied into the app sandbox, listed beside the bundled scores; never in the repo, CI or IPA (bundled samples stay public domain). After the review fixes. | R1 | `fixtures/scores/*` (bundled only; import rules tested in `ScoreImportTests`) | blocked (integration/device) | f7141fa: returned—CodeReview UTF16解码契约不一致、主线程无界文件IO待修；QA PASS pure rules（独立25tests/10suites，CI46119501829），Files/iCloud/MXL集成BLOCKED。<br>992b69e—CodeReview accepted；QA PASS pure rules（独立27tests/10suites及CI46120731766），Files/iCloud/真实MXL集成BLOCKED；整体blocked（集成/设备待验）。 |
| A7 | On-device check with the FP-10 (Bluetooth and USB) | D5 | — | blocked (needs the user; not a fail) | a788514: user/device blocked非FAIL。 |

## Windows (branch `windows-native`)

| # | Item | Rules | Fixtures | Status | Review/QA |
| --- | --- | --- | --- | --- | --- |

## Android (branch `android-native`)

| # | Item | Rules | Fixtures | Status | Review/QA |
| --- | --- | --- | --- | --- | --- |

## Later

Timing windows and tempo mode, photo score recognition, Mac build.
