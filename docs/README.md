# Piano Coach knowledge

The single entry point for how the apps are designed, built and used.

## Design

- [Domain](domain.md): glossary, contexts (Score, Input, Practice, Playback, UI, Profile) and invariants D1–D11.
- [Matching rules](../spec/matching-rules.md): detailed rules R1–R9.
- [UX](ux.md): profiles, kid and adult modes, feedback wording and the shared visual style.
- [Fixtures](../fixtures/README.md): the cross-platform contract every platform's tests must pass.
- Architecture: three native apps with no shared code (Apple, Windows, Android). Each splits code
  into the domain contexts; data flows Score/Input → Practice → UI. The domain model has six logical
  contexts (Profile was added with D11); the current implementation modules still follow the original
  five (Score, Input, Practice, Playback, UI); where an app implements profiles, their rules sit in its
  Practice module (Windows `PianoCoach.Practice`, Android `core/practice`).

## Implementation

| Part | Where | Status |
| --- | --- | --- |
| Apple app (iPhone, iPad, Mac via Catalyst) | [`apps/apple`](../apps/apple/README.md) | In progress |
| Windows app | [`apps/windows`](../apps/windows/README.md) | In progress |
| Android app (tablets, phones) | [`apps/android`](../apps/android/README.md) | In progress |
| Web prototype (TypeScript) | Branch `lingshf-m0-score-practice-design`, `web/` | Frozen reference |

Build and test commands are in each app's README.

## Trade-offs

- **Native per platform.** Each platform uses its strongest native stack; behaviour stays the same
  through the shared rules and fixtures (D6), not shared code.
- **Verovio for engraving.** Best open-source layout quality and runs everywhere. It is LGPL-3.0, so
  the Apple app links it as a separate dynamic framework built from unmodified source; see the
  Apple README for relinking; the Apple app's About screen shows all licences and notices. The Android app ships it as a separate `libverovio.so` behind a thin
  JNI library; see [Android THIRD_PARTY.md](../apps/android/THIRD_PARTY.md).
- **No Mac.** Apple builds run on GitHub Actions macOS runners. The app is installed unsigned via
  Sideloadly with a free Apple ID (re-sign every 7 days).

## Usage

- Install on iPhone/iPad: [Apple README → Install](../apps/apple/README.md#install-with-sideloadly).
- Install on a Mac: [Apple README → Install on a Mac](../apps/apple/README.md#install-on-a-mac-apple-silicon-macos-14).
- Connect the Roland FP-10: [Apple README → Connect the piano](../apps/apple/README.md#connect-the-piano).
- Install on Android: [Android README → Install](../apps/android/README.md#install-sideload);
  connect the FP-10: [Android README → Connect the piano](../apps/android/README.md#connect-the-piano-roland-fp-10).
- Practise: pick a score, choose hands, press **Practice** and play; the report appears at the end.
- Your own scores: [Apple README → Your own scores](../apps/apple/README.md#your-own-scores) (kept on the device only).

## Team

[Team, DoD and handoff](team.md) · [Backlog](backlog.md)
