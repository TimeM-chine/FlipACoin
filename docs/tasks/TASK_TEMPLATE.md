# [CONTRACT-ID] Title

**Contract IDs and filenames** (remove this guidance when filling the template)

| Contract | Filename | Example | Sequence |
|---|---|---|---|
| Ordinary task | `TASK-NNN.md` | `TASK-001.md` | Three digits, tasks only |
| GOAL parent | `GOAL-NNN.md` | `GOAL-001.md` | Three digits, parents only |
| GOAL sub-contract | `GOAL-NNN-SS.md` | `GOAL-001-01.md` | Parent's NNN plus two digits starting at 01 within that parent |

Before assigning an ID, check both `docs/tasks/` and `docs/archive/tasks/`.
Each sequence starts at 1 and advances past its own highest assigned number.
Sub-contracts do not advance either top-level sequence. See the
[GOAL workflow](../workflows/GOAL.md#phase-0--decompose-and-show-the-plan)
for which subtasks require a file. Keep the same ID in the filename, heading,
index and references, including after archival.

- Status: idea | ready | in_progress | review | commit_pending | accepted | paused | blocked | superseded
- Priority: P0 | P1 | P2
- Source: user | backlog | defect | audit
- Owner / Session:
- Branch: current branch (record only; new branches need explicit owner approval per `AGENTS.md`)
- Base Commit: commit hash; never another task's uncommitted checkpoint
- Depends On:
- Conflicts With:
- AcceptanceMode: ai | hybrid | owner
- Risk: low | medium | high (see the `AGENTS.md` matrix; `high` is for persistence, purchases, economy, security, or shared lifecycle)
- Verifier: implementer | independent_ai | owner
- ReviewFocus: the one or two boundaries the verifier must attack for this task
- RequiredEnvironment: source by default; add runtime environments only for justified checks
- RequiredContext: specific headings, rule IDs, or narrow ranges only
- ValidationBudget: one pass of each declared cheap-check family + declared conditional checks
- OwnerInteractionBudget: 15 minutes by default for owner-run checks
- RuntimeRounds: 1 owner-run round by default; agent-controlled Studio/MCP rounds are uncapped

## Goal

One observable outcome.

## Scope

- Authorized change.

## Out Of Scope

- Explicit boundary.

## Acceptance Criteria

- [ ] AC-1: Observable pass condition.

## Validation

Tiers, budgets, escalation, and the owner-run policy live in `AGENTS.md`; probe
rules live in `docs/workflows/VERIFY.md`. Record here only what this task did.

### Required Cheap Checks

- [ ] Command or scenario.
  - Result:
  - Evidence:

### Conditional Runtime Checks

- None unless a named risk cannot be covered by cheap checks.

### Exceptional Owner-Run Checks

- None unless justified and approved. When one is needed, record the owner's
  approval plus the six items `AGENTS.md` requires before asking.

Evidence records the commit, exact environment, client count, source/place
synchronization method, steps, observed result, and logs where relevant. Record
stable environment and sync facts before testing so later runs need not restate
them.

Classify each AC as `Pass`, `Fail`, `Not Verified`, or `Owner-Deferred`, recording
residual risk for deferrals.

## Actual Changed Files

- None yet. Must match `git status` for this task's scope before Review.

## Decisions / Deviations

- None.

## Handoff / Next

- Unique next action or `None`.

## Review / Acceptance

- AcceptedBy:
- AcceptedCommit: commit containing this task's changes
- AcceptanceDisposition: accepted | accepted-with-owner-deferred
- Owner-Deferred Items: None | validation/deviation + owner decision date + existing evidence + residual risk
- Evidence:
