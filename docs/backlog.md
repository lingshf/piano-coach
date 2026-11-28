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
| A8 | Piano SoundFont for the demo (license-safe): FreePats Upright Piano KW small, CC0 1.0, fetched by SHA-256 in CI, license text in the app | Glossary: demo | — | blocked (device audio verification) | 15c3730: blocked (device audio verification)—CodeReview accepted（SoundFont获取/固定hash/资源集成/独立warning），无阻塞发现；QA PASS限定获取/打包（IPA artifact15274011697：Piano.sf2=9456310B、RIFF sfbk、单preset(0,0)，CC0全文与README齐全；CI46171638704 hash OK、27 core tests/10 suites、lint/build/package成功）；未设备加载/试听/音量，AVAudio/SF2实际输出BLOCKED。 |
| A10 | About/licenses screen: app version, Verovio (LGPL-3.0, source and relink instructions), piano SoundFont (CC0), music fonts (OFL), bundled scores; notices in `apps/apple/Resources/ThirdPartyNotices.txt` | Glossary: (none — app info only) | — | review | |
| A11 | Mac build (keep code Mac-compatible); CI produces an unsigned .app zip artifact | — | — | todo | |
| A9 | Import your own MusicXML/MXL from the Files app (iCloud Drive and other providers): copied into the app sandbox, listed beside the bundled scores; never in the repo, CI or IPA (bundled samples stay public domain). After the review fixes. | R1 | `fixtures/scores/*` (bundled only; import rules tested in `ScoreImportTests`) | blocked (integration/device) | f7141fa: returned—CodeReview UTF16解码契约不一致、主线程无界文件IO待修；QA PASS pure rules（独立25tests/10suites，CI46119501829），Files/iCloud/MXL集成BLOCKED。<br>992b69e—CodeReview accepted；QA PASS pure rules（独立27tests/10suites及CI46120731766），Files/iCloud/真实MXL集成BLOCKED；整体blocked（集成/设备待验）。 |
| A7 | On-device check with the FP-10 (Bluetooth and USB) | D5 | — | blocked (needs the user; not a fail) | a788514: user/device blocked非FAIL。 |

## Windows (branch `windows-native`)

| # | Item | Rules | Fixtures | Status | Review/QA |
| --- | --- | --- | --- | --- | --- |
| W1 | Practice core (.NET library): R1 expected events from Verovio timemap/MEI, wait mode, sections, passes, goal, report | D1–D4, D6, R1, R3–R5 | `fixtures/expected/*`, `fixtures/verovio/*`, `fixtures/practice/*` | accepted | 52fa294: CodeReview blocked on style evidence; QA PASS 32/32 (SDK 10.0.404). 21a520c: CodeReview accepted (style closed, no new defect in pure rules); QA PASS shared practice/score cases in independent 36-test run. |
| W2 | Input: MIDI 1.0/UMP decoding, BLE-MIDI packet decoder; USB via `Windows.Devices.Midi`, BLE via direct GATT, explicit pick, lost-device notice, connection gate | D5, R2, R2.3 | `fixtures/practice/chord-and-wrong-notes.json` (velocity 0), `fixtures/input/connection-switch.json` | blocked (user/device only) | 52fa294 returned: connect cancel/old-note identity. 21a520c returned: BLE service/callback ownership. 13186af: CodeReview accepted; QA pure gate/fixtures PASS, real USB/BLE/release blocked (user/device). |
| W3 | Score: Verovio 6.4.1 as separate `verovio.dll` (LGPL, P/Invoke), Direct2D SVG, current-event highlight | R1 | `fixtures/verovio/*` (incl. `twinkle.page1.svg`) | blocked (device/render only) | 52fa294: style gate pending. 21a520c: CodeReview accepted; QA PASS native Verovio/layout/parser/normalizer; actual Direct2D not independently re-checked. |
| W4 | UI (WinUI 3): score, hands, section and goal choice, on-screen keyboard, live report | D1 | — | blocked (UI only) | 52fa294 returned: practice not isolated during pending demo. 21a520c: CodeReview accepted (isolation for the whole pending demo, Restart reset); QA UI/DPI not independently re-checked. |
| W5 | Playback: demo via Windows GS synth with highlight, speed, hands | Glossary: demo never counts as a pass | — | blocked (native UI/audio/device) | 52fa294 returned: pending start, Stop→Start race. 21a520c returned: stale open failure, worker output failure. 13186af: CodeReview returned (repeated Stop swallows release failure); QA baseline 40 PASS, repeated-Stop fake regression FAIL. 368b81a: CodeReview accepted; QA PASS bounded lifecycle/fake + real Verovio (independent 43 tests = 42 + reviewer regression, CI 46122431561); WinUI/real audio/FP-10 BLOCKED. |
| W6 | Delivery: CI (Verovio cached, all tests with real DLL, unpackaged app artifact); MSIX later | — | — | accepted (CI scope) | 52fa294 returned: no format/analyzer gate. 21a520c: CodeReview gate closed; QA CI 46119267898 gate/36 tests/build/publish pass; not GUI install or audio acceptance. ce8d818 (publish PRI/XBF launch fix): CodeReview accepted; QA PASS packaging only (exact artifact of run 46168123934 has exe/PRI/2 XBF/verovio.dll); independent launch not verified (author launch only). |
| W7 | On-device check with the FP-10 (USB and Bluetooth) | D5 | — | blocked (needs the user) | Blocked: needs the user and the FP-10; not a failure. |
| W8 | Import own MusicXML/MXL via file picker, copied into the app's local data folder; user scores never in repo or CI artifacts; bundled samples stay public domain | R1 | — | todo (after review fixes) | |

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
| AN9 | Import own MusicXML/MXL via SAF (`ACTION_OPEN_DOCUMENT`), copied into app storage; user scores never in the repo or CI artifacts | — | — | todo (after review fixes) | e68c1fb: todo，未审/未验收。<br>2c5b4e4: todo不变。 |

## Later

Timing windows and tempo mode, photo score recognition, Mac build.
