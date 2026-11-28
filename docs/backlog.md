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
| AN1 | Practice core (pure JVM): expected events from Verovio output, wait mode, sections, passes, report | D1–D4, R1, R3–R5 | `fixtures/expected/*`, `fixtures/verovio/*`, `fixtures/practice/*` | accepted (pure JVM core) | e68c1fb: blocked—CodeReview pure judge/fixtures逻辑可接受，缺format/lint门；QA PASS bounded JVM规则（独立全套21tests），非完整UI验收。<br>2c5b4e4: accepted—CodeReview accepted；QA pure PASS。 |
| AN2 | Input: MIDI 1.0/UMP decoding, `MidiManager` USB, BLE scan + `openBluetoothDevice`, explicit selection, lost-device notice, old-connection notes dropped | D5, R2 | `fixtures/practice/chord-and-wrong-notes.json` (velocity 0), `fixtures/input/connection-switch.json` (R2.3) | blocked (user/device) | e68c1fb: returned—CodeReview Main/handler连接提交竞态、扫描/权限错误不可见；QA PASS decoder/gate fixture，实际USB/BLE BLOCKED(user/device)。<br>2c5b4e4: returned—CodeReview stale失败消息覆盖disconnect；QA原31 PASS＋adapter回归FAIL，USB/BLE仍user/device BLOCKED。<br>201cc0f: blocked(user/device)—CodeReview accepted；QA PASS bounded lifecycle/real-adapter Robolectric（独立34项结果，含300轮race；CI46126796555），实际USB/BLE/FP-10仍BLOCKED(user/device)。 |
| AN3 | Score: Verovio 6.4.1 as separate `libverovio.so` + thin JNI, SVG pages via AndroidSVG, current/matched highlight, page follow | R1 | `fixtures/verovio/twinkle.page1.svg` | blocked (native rendering on device) | e68c1fb: returned—CodeReview切谱/重排缺当前load/render身份门；QA PASS parser/SVG限定测试及APK双ABI动态库结构，实际渲染/页跟随未独立执行。<br>2c5b4e4: CodeReview accepted；QA仅有限fake/controller/parser/Robolectric PASS，native rendering仍BLOCKED。 |
| AN4 | UI: tablet side panel / phone stacked layout, score, hands, section, goal, on-screen keyboard, status, report | D1 | — | blocked (UI journey on device) | e68c1fb: returned—CodeReview Demo期间重建Practice可恢复评分、单event终局report被distinct过滤；QA PASS现有Robolectric组件测试，不等于上述journey通过。<br>2c5b4e4: CodeReview accepted；QA仅有限fake/controller/Robolectric PASS，UI旅程仍BLOCKED。 |
| AN5 | Playback: demo through Oboe synth with highlight and tempo; never a pass | Glossary | `fixtures/verovio/*` (schedule = expected events) | blocked (audio on device) | e68c1fb: returned—CodeReview Demo隔离及音频不可用假成功待修；QA PASS现有纯schedule/helper，真实声音/输出 BLOCKED。<br>2c5b4e4: CodeReview accepted；QA仅有限fake/schedule PASS，audio仍BLOCKED。 |
| AN6 | Delivery: CI (fixtures + app tests, cached NDK/Verovio, debug APK artifact), sideload guide, LGPL notes | — | — | accepted (CI/packaging only) | e68c1fb: returned—CodeReview缺质量门、实际APK分发无GPL/LGPL/notice且README随包声明不实；QA PASS CI46118856933精确head/21tests与APK静态结构，侧载未执行。<br>2c5b4e4: accepted（CI/打包限定，质量门/随包文本已核），侧载BLOCKED。 |
| AN7 | On-device check with the FP-10 (USB OTG and Bluetooth) | D5 | — | blocked (needs the user and a device) | e68c1fb: blocked(user/device)，非FAIL。<br>2c5b4e4: user/device blocked非FAIL。 |
| AN8 | In-app licenses screen (Verovio LGPL notice, Oboe, AndroidSVG) | — | — | todo | e68c1fb: todo，未审/未验收。<br>2c5b4e4: todo不变。 |
| AN9 | Import own MusicXML/MXL via SAF (`ACTION_OPEN_DOCUMENT`), copied into app storage; user scores never in the repo or CI artifacts | — | — | blocked (user/device) | e68c1fb: todo，未审/未验收。<br>2c5b4e4: todo不变。<br>d8e15b5: CodeReview returned（root/全ZIP限额/Main metadata IO/删除失败/使用文档）；QA限定原44结果PASS＋reviewer 2 case FAIL，SAF/providers/真机MXL/UI BLOCKED。<br>08fe9b5: CodeReview accepted；QA bounded 46结果＋reviewer 2回归PASS（CI 46171961085），SAF/providers/真机MXL/UI BLOCKED。 |

## Later

Timing windows and tempo mode, photo score recognition, Mac build.
