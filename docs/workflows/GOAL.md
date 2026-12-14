# GOAL Workflow

Use when the owner explicitly requests autonomous implementation of a complete
feature slice — a cohesive set of interacting systems described in README — without
task-by-task review. GOAL is never auto-routed; the trigger must include the
keyword `GOAL` or an explicit request for autonomous slice implementation.

Use [TASK_TEMPLATE](../tasks/TASK_TEMPLATE.md) for contract IDs and filenames.
For an explicitly numbered GOAL, resolve the exact parent first. For example,
`Goal1`, `GOAL 1`, and `GOAL-001` select `docs/tasks/GOAL-001.md` in an
implementation request. Reuse an existing draft in place, preserving Phase 0
approval. Never substitute an ordinary task, a sub-contract, or queue order.

Before starting, confirm no Active task exists that touches any file in the
target slice. If one does, classify the request as `INSERT`.

## Phase 0 — Decompose and show the plan

Before writing any code or generating any Studio asset:

1. Read README for the named slice and `docs/PROJECT_LOGIC.md` for the systems
   it touches. Do not read FRAMEWORK in full; read only the rule IDs relevant to
   the highest-risk subtask.
2. Decompose the slice into an ordered list of subtasks. For each subtask, record:
   - Goal (one sentence).
   - Files it will own (no overlaps across subtasks).
   - Risk classification under AGENTS.md Risk and Acceptance.
   - The observable signal that allows the next subtask to start.
3. Present the decomposition to the owner. Wait for explicit approval before
   Phase 1. Questions re-route to DISCUSS; return here on re-approval. When the
   slice adds or restyles UI or art, the same approval fixes the art direction,
   display language, scope against README non-goals, and whether generated
   assets are uploaded or left as local files.
4. Create or finalize one parent contract in `docs/tasks/` using TASK_TEMPLATE
   fields. Link each `medium` or `high` subtask to its own abbreviated
   sub-contract from the parent. Low-risk subtasks stay in the parent and
   consume no sub-contract number.
5. Add the GOAL entry to the Active queue in TASK_STATE.

Frozen acceptance criteria for the GOAL are set at the end of Phase 0 and
reflect the Phase 3 play-session form plus the independent review pass.

## Phase 1 — Implement subtasks in order

For each subtask:

- Implement the subtask's scope only. Do not touch files another subtask owns.
- Run the static and format checkers recorded in BOOTSTRAP on changed files.
  Static failures block advancement to the next subtask; they are not deferred
  to Phase 2.
- For Studio assets (meshes, textures, materials, animations): generate through
  MCP, verify placement via Studio MCP inspection, and confirm Rojo live sync
  carries the reference before treating the asset as integrated. Record every
  Studio-side edit in the GOAL contract — git does not hold Studio-only state
  until a Rojo build captures it. Inside every AI-generated Studio asset,
  create a child Folder named exactly `Temporary Build By AI`; it marks the
  asset for review, and removing it signals owner approval. Never add it to
  assets the owner built manually.
- A UI subtask also completes the UI_ARCHITECTURE AI Workflow checks before the
  next subtask starts. Layout, stroke, and overflow defects are not left for the
  Phase 3 play-session.
- Record the subtask's changed files under Actual Changed Files in the contract.
- A `high`-risk subtask must complete its independent review (see Phase 4 rules)
  before the next subtask starts. High-risk subtasks are not batched with
  medium or low risk for the final review pass.

## Phase 2 — Self-review

After all subtasks pass static checks:

1. Re-run the BOOTSTRAP static and format checkers across the full diff since
   Base Commit.
2. Read the GOAL contract's ReviewFocus. Attack each named boundary: authority
   checks, persistence mutations, economy writes, player-lifecycle edges
   (join, leave, disconnect, respawn, idle kick).
3. Record findings and fixes in the contract. This is a filter pass — it does
   not replace the owner play-session or the independent review.

## Phase 3 — Owner play-session

The agent does not advance to independent review until the owner returns the
completed feedback form below. Apply all concrete changes from the form, re-run
static checks on changed files, and re-run the Phase 2 self-review for those
files before proceeding.

**Structured feedback form** — the owner fills this after playing the slice:

```
# GOAL Play-Session Feedback — [GOAL-ID]

## Does the core loop work?
(yes / no / partial — if partial, describe which steps break)

## Balance and pacing
[balance dimension 1]:  too fast/high / ok / too slow/low
[balance dimension 2]:  too fast/high / ok / too slow/low
(list the balance axes that matter for this slice)

## Bugs observed
(describe with reproduction steps; "it felt wrong" is not actionable)

## Missing from the README design
(features or behaviors the README specifies that are absent or wrong)

## Changes to make before independent review
(concrete target states only — not vague impressions)
```

The balance dimensions in the form are project- and slice-specific. Define them
in the GOAL contract at Phase 0 so the form is ready before play-session begins;
start from this file's project-local defaults when the project records any.

## Phase 4 — Independent review

Apply the AGENTS.md Risk and Acceptance matrix to the highest risk class across
all subtasks.

The independent verifier reads the GOAL contract, the full diff against
Base Commit, and the Phase 3 play-session feedback. It attacks the GOAL's
ReviewFocus boundaries first. Verifier findings return to the implementer;
apply fixes, re-run static checks, and return to the verifier.

**Convergence criterion**: the verifier explicitly confirms that every
previously raised item is `Closed` or `Owner-Deferred` in the latest diff.
"No new issues found" is not convergence. The final verifier turn must include
a closed/deferred status for each prior item by name. This criterion applies to
every review loop, including iterative verifier ↔ implementer exchanges.

## Phase 5 — Commit

Move the GOAL contract to `commit_pending`. After the owner records the commit
hash:

- Record it in the GOAL contract as the acceptance commit.
- Move the GOAL and all sub-contracts to `accepted` in TASK_STATE.

## Constraints

- GOAL does not lower subtask Risk, with one exception: when
  `GameConfig.IsPublished` is false (FRAMEWORK rule 40), persistence schema
  mutations, DataStore writes, and economy balance changes that affect only the
  owner account are reversible by data wipe. Such subtasks may be classified
  `medium` instead of `high`; record the justification in the GOAL contract's
  Decisions field. This exception does not apply once `IsPublished` is true.
- The structured play-session form is the only mechanism for subjective balance
  feedback. Do not infer balance intent from prior task history or git log.

<!-- project-local:begin -->
## Flip A Coin 平衡维度默认值

Phase 0 以下列维度起草试玩反馈表，GOAL contract 可按切片增删：

```
Flip rhythm / cooldown:  too fast / ok / too slow
Heads / streak feel:     too lucky / ok / too punishing
Upgrade pacing:          too fast / ok / too slow
Rebirth timing:          too early / ok / too grindy
Multi-coin excitement:   too weak / ok / too noisy
```
<!-- project-local:end -->
