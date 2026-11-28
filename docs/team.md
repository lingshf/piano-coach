# Team

Lightweight `ai-dev-team` profile of the M2 plugin. Sprint: two weeks.

**Sprint goal:** an installable iPad build that displays a bundled score and practises with FP-10 MIDI.

## Roles

| Role | Who |
| --- | --- |
| Domain decisions | The user |
| Team Leader, Product/Design, Knowledge Lead | Piano Coach Project session |
| Software Developer, Delivery/Release (Apple) | `ios-native` session |
| Code Reviewer, QA (non-author) | "M0 独立审阅与验收" session |

## Definition of done (per increment)

- Tests green in CI on the exact commit.
- A short independent review and QA verdict, recorded on the Backlog item.
- `docs/README.md` and usage steps updated.
- Backlog status updated.

## Handoff packet (every review/QA request)

- [ ] Commit SHA
- [ ] Domain rules (D1–D6) and matching rules (R1–R5) touched, and the fixtures that cover them
- [ ] Tests run and their results
- [ ] CI run link
- [ ] Known gaps
- [ ] Docs updated

The reviewer records **accepted**, **returned** or **blocked** on the Backlog item.

## Permissions

Push and run Actions only on the non-main `ios-native` branch. No merge, release, TestFlight or
store publishing. No certificates or secrets in the repository.

The single Backlog is [`backlog.md`](backlog.md).
