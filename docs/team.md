# Team

The team uses `agile-ai-team`, shared operating model `unified-agile-v2`, from
`lingshf/agents` revision `c7cb3bfc7080cb2ff006253a548e069d95bdb969`.
This explicitly replaces the former lightweight `ai-dev-team` charter in place;
existing task IDs, historical evidence and stronger gates remain valid within their recorded scope.

**Product Goal:** Piano Coach helps people practise scores with MIDI input and clear score-following
and feedback on Apple iPhone/iPad/Mac Catalyst, Windows and Android. The shared Domain, matching
rules and UX define behavior; native apps implement it without sharing application code.

**Initial increment goal:** reconcile the charter, Backlog evidence and system knowledge entry
with the current multiplatform baseline. This is not a new iPad-only product goal or authority to
start another feature. A24 report completion is a refinement candidate, not an accepted code baseline.

Sprint cadence remains two weeks. Current Sprint ID, start/end dates and Retro are unknown;
historical Sprint references do not establish a current Sprint or close an old one.
Capacity is one cohesive increment, WIP = 1. Activate roles on demand, not as permanent platform teams.

## Roles

| Role | Responsibility and current capability |
| --- | --- |
| Domain decisions | The user confirms business meaning and major value/scope changes. |
| Team Leader | The unique existing native Piano Coach Project coordinator owns coordination, bounded baseline and integration decisions, execution evidence, impediments and knowledge handoff. This editing child is not the Team Leader. |
| Product/Design | `m2:product-design` owns Product Goal, Backlog order/meaning, requirements, Domain and architecture/UX facts; completed the read-only baseline refinement used by this increment. |
| Knowledge Lead | `m2:knowledge-lead` owns this documentation integration, the canonical knowledge entry, four-goal coverage, deduplication and change/Retro audits; source owners verify facts. |
| Execution session | Supplies actual editing, validation and task-scoped local commit facts to the Team Leader; cannot supply its own independent approval. |
| Software Developer | `m2:software-developer` is callable for bounded implementation, tests, change-related CI fixes and developer facts; activation awaits the first accepted code scope. |
| Code Reviewer | Parent-dispatched non-author independently reviews the exact document/code/config revision; review is not behavioral acceptance or operation permission. |
| QA | Parent-dispatched non-author supplies revision-bound behavioral and critical-guide evidence. Readiness report received; acceptance of this changed revision is pending. |
| Delivery/Release | Owns version-specific packaging, CI/CD and authorized rollout/recovery facts when activated; not activated here and delivery operations are excluded. |

The host catalog exposes callable worker roles; this does not prove a Manager2 or Team Leader
agent selector is active, replace the native coordinator, or create another team binding.
Use current user model preferences and host defaults. Combining non-conflicting duties is allowed;
an author cannot approve their own baseline, review, QA or integration.

## Canonical sources and editing ownership

| Authority | Path and ownership |
| --- | --- |
| Ordered work, exact-revision evidence and independent verdicts | [`backlog.md`](backlog.md): Product/Design owns order/meaning; Team Leader records execution evidence. Platform writers receive bounded scopes; shared edits are serialized by the Team Leader, not permanently owned by Apple. |
| Domain language, contexts and invariants | [`domain.md`](domain.md), D1–D12: Product/Design with the user as domain decision owner; the assigned platform Developer verifies realization in affected contexts. Unassigned technical stewardship blocks dependent work. |
| Matching contracts and scenarios | [`spec/matching-rules.md`](../spec/matching-rules.md), R1–R9, and [`fixtures/README.md`](../fixtures/README.md) with its fixture paths: Product/Design owns semantics; affected implementers verify producers/consumers; Reviewer and QA independently check their gates. |
| Architecture and UX | [`ux.md`](ux.md) and the existing app READMEs: Product/Design owns decisions; Developers supply actual module/data-flow facts. Do not fork the Domain or duplicate feature specifications. |
| Implementation, build, usage and safe troubleshooting | Existing [`Apple`](../apps/apple/README.md), [`Windows`](../apps/windows/README.md) and [`Android`](../apps/android/README.md) READMEs: platform Developers supply facts; QA executes critical guides. |
| System navigation and coverage | [`README.md`](README.md): Knowledge Lead integrates design, implementation, trade-offs and usage; owners verify truth and non-authors review material changes. |
| Release and operations | Existing app READMEs and CI for documented recipes; Delivery/Release owns version-specific execution records. Actual deployment record and safe local target are unknown. |

AI continuity, private role/session bindings and derived Canvas snapshots stay in session files outside
the repository. Canvas is a read-only derived view of the Backlog, never task or decision authority.
Human guides explain the system without private continuity notes or copied task narratives.

## Definition of done (per increment)

- Tests green in CI on the exact commit.
- A short independent review and QA verdict, recorded on the Backlog item.
- `docs/README.md` and usage steps updated.
- Backlog status updated.
- Applicable requirement → Domain/context → scenario → design/contract → implementation/check →
  knowledge mapping is explicit, including compatibility and invariant-enforcing write paths.
- Applicable visual, functional-boundary, performance and critical-guide evidence is current;
  justified inapplicability and unexecuted/unknown checks stay visible, not silently passed.
- Package/restore/recovery readiness is evidenced where relevant; deployment itself remains separate.
- Required knowledge gaps or material fact/safety conflicts block the affected handoff/Done.

Preserve stronger existing gates. Record `implementation_complete`, `merged`, `accepted`, `done`,
`released` and `deployed` as independent facts, with exact revision/artifact, environment when relevant,
observer, date, evidence and limitations. A merge, green PR or received handoff does not imply the others.
New revisions require affected evidence to be refreshed or explicitly retained with an equivalence rationale.

## Handoff packet (every review/QA request)

- [ ] Commit SHA
- [ ] For uncommitted inputs, stable content/diff digest covering every reviewed input instead
- [ ] Named sender/receiver, requested next action, scope, dependencies and protected paths
- [ ] Requirement, Domain (D1–D12), matching (R1–R9), UX/contract and policy baseline revisions
- [ ] Rules, contexts, scenarios and fixtures touched or deliberately preserved; applicable
      write paths, producer/consumer contracts and compatibility/retirement decisions
- [ ] Tests run and their results
- [ ] CI run link
- [ ] Known gaps
- [ ] Docs updated
- [ ] Current mode/selection revision and separately permitted next operation

The named receiver records **accepted for the named next action**, **returned** or **blocked**
on the same Backlog item, with baseline/artifact, reason, date and next owner. Receipt is not product
acceptance, delivery approval or permission. Review and QA retain distinct independent verdicts.

## Sprint update and closure

At real Sprint updates and before closure the Team Leader checks dates/state. A due or closing Sprint
requires a current Retro on the existing records, with owned improvement IDs on the same Backlog
or an evidenced reason for none. Do not equate Sprint, milestone, version, release or deployment.

Knowledge Lead owns the Sprint-wide audit of actual code/design/config diffs against canonical
documents, including obsolete/conflicting guides, no-change rationales, deliberate compatibility
and omissions. Source owners clarify facts; preserve current independent review and QA guide-execution
receipts. Unknown/unexecuted coverage and residual cleanup use the same affected Backlog IDs;
material current acceptance/Domain/safety gaps block delivery, not merely future debt.

Before closure invoke the actual bound `check_close` action or installed closure CLI against the
mapped Sprint and current snapshot digest, then verify the real sources and current mode-bound decision.
No current Sprint/snapshot/Retro mapping is verified, so closure is blocked. No schedule, automatic
scan or timer enforcement is established by this charter.

## development_mode

| Field | Current selection |
| --- | --- |
| Mode / selection revision | `auto` / `auto-2026-11-30-r2` |
| Policy revision | Installed `agile-ai-team/references/runtime-modes.md` at `c7cb3bfc7080cb2ff006253a548e069d95bdb969` |
| Scope / target | Piano Coach Project, `lingwindstudio/piano-coach`; working branch `lingshf-team-adoption-next-increment`; this accepted three-file reconciliation at base `931427bd1c31650e5035f33c9d4507450521369c` |
| Decision source | Explicit user auto selection conveyed by the unique coordinator: “you run the team with auto mode. explain what you will do”, followed by “go on the work”. The Team Leader confirmed the task-scoped commit/push/PR scope with the existing remote limits preserved. Installation alone was not a selection. |
| Leader / executor | Existing native Piano Coach Project coordinator is the unique Team Leader; its assigned execution session edits and commits this scoped increment locally. Knowledge Lead supplies documentation integration facts. |
| Baseline authority | Non-author Team Leader may accept routine scoped baselines after applicable independent design review and domain-owner confirmation. Major scope/meaning changes return to the user/owner. |
| Allowed actions / host boundary | Task-scoped commit, push and PR actions remain subject to current assignment, existing branch restrictions and real tool approvals. This increment permits the three documentation edits and their local commit. The current working branch has no push/PR grant; auto does not erase the `ios-native`-only remote limit. |
| Local deployment | No safe target, recipe, startup/update/recovery or availability check is configured. Local deployment is blocked alone; do not invent a target or block unrelated approved documentation work. |

Recheck mode, selection revision, target and live authority immediately before side effects.
A switch stops new effects under the old approval; preserve valid historical quality evidence and
reconcile in-flight effects without inventing retrospective permission.
Selection r2 supersedes r1's edit-only execution wording; it preserves the same baseline, independent
quality evidence and remote restrictions. No external operation was started under r1.

## Permissions

Push and run Actions only on the non-main `ios-native` branch. No merge, release, TestFlight or
store publishing. No certificates or secrets in the repository.

That is the only existing remote grant; it does not apply to the current working branch.
No PR is requested for this increment. This increment excludes all remote writes, app code,
deployment, settings, credentials, schedules and Agent merge changes. Host approvals remain
required; auto does not bypass a denied operation. Windows workflow verification remains unknown.

The single Backlog is [`backlog.md`](backlog.md).
