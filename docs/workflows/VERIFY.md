# VERIFY Workflow

Use for review, testing, acceptance, or correction against existing work. Read the
target Task contract, its `Base Commit` and actual diff, its recorded validation
evidence, and only its `RequiredContext`. Do not start by adopting the
implementer's reasoning.

## Anchor the diff first

Confirm what you are reviewing before judging it:

- The diff resolves against the recorded `Base Commit`. If the task's changes are
  uncommitted, review the working tree but say so, and apply the `AGENTS.md`
  evidence-anchoring rules before allowing acceptance.
- `Actual Changed Files` matches `git status` for the task's scope. An unrecorded
  changed file is a finding.
- If one working tree carries several tasks, state which files you attributed to
  this task and on what basis.

## Judge each criterion

Evaluate every frozen AC as `Pass`, `Fail`, `Not Verified`, or `Owner-Deferred`
under `AGENTS.md`. Confirm Risk, `AcceptanceMode`, verifier identity, and required
environment before judging results. Enforce the matrix's independent-verifier and
Review paths; never lower Risk because a verifier or environment is unavailable.

Attack the task's `ReviewFocus` boundaries first, then the standing checks: scope
drift, unrecorded files, documentation contradiction, cleanup and lifecycle
regressions, and client-authority or input-validation failures. A finding must be
reachable from a real producer/consumer path — do not report an impossible state
as an actionable defect unless code, version skew, or an external boundary can
actually produce it.

Never edit criteria, README, or intended behavior merely to make the current
implementation pass.

## Evidence standards

Attach reproducible evidence: file and line, command output, environment, client
count, Studio steps, logs, or observed state. For Studio evidence, record the
source commit/worktree, Place identity, and how the Place was built or
synchronized; an unidentified already-open Place is not evidence for the target
source. When the Task's `RequiredEnvironment` already records those facts and a
returned log carries the matching revision, PlaceId, client identities, and
result, do not ask the owner to restate them. Ask only when metadata is absent,
stale, or contradictory.

Review source and cheap deterministic evidence before proposing runtime work; the
tiers and budgets in `AGENTS.md` govern escalation. Use an MCP-enabled tester for
Studio evidence when available.

## Studio evidence

Run this before writing any probe or drawing any conclusion from a Studio round,
MCP `execute_luau`, or Command Bar run:

- A `require` from the Command Bar or MCP gets a separate module instance from the
  one the running game scripts already executed. Reading `IsLoaded`, a system
  registry, a module's local cache, or `ClientData.IsInitialized()` there describes
  a fresh copy, not the live game: expect empty registries, `nil` player instances,
  and unchanged state while the game itself works. Never let such a copy decide a
  lifecycle or readiness question.
- Read state the game itself left behind: the `IsLoaded` readiness marker under
  `ReplicatedStorage.Systems`, `PlayerGui` as the real UI built it, and runtime
  player attributes. If logic must execute in the live VM, put a temporary
  `task.delay` probe on the real `Script`/`LocalScript` path, or invoke a system
  method through `StudioTestBridge` (`PROJECT_LOGIC`), which is the project's
  Studio-only test entry point and requires a ready system. These temporary
  observation probes and bridge calls are agent-controlled runtime checks under
  `AGENTS.md` Validation Tiers and need no owner approval.
- Before an agent-run Studio/MCP check, read the project's MCP testing guide
  when `BOOTSTRAP` lists one. It owns the bridge request formats and helpers,
  known MCP tool quirks, test-data snapshot/restore, and the cleanup checklist;
  this workflow keeps only the evidence rules.
- Confirm the supplied source matches the Place (Rojo sync or a direct check)
  before treating an observation as evidence for a commit.

An unexplained empty or lifecycle-shaped reading is a module-isolation candidate,
not a product defect, until it is reproduced on one of the live paths above.

## Probes

A task-specific probe is a new test harness — a `TestSystem`, new bridge
methods, or hooks that drive a scenario tooling cannot run — not the temporary
observation probes above. It is a last resort requiring owner approval before
implementation. Do not build one whose complexity is disproportionate or whose
output cannot be interpreted. Approved probes may use the current Studio owner
account's data per `AGENTS.md` Validation Tiers, never other players' data or
real purchases, and include revision, environment, participant, and PASS/FAIL
metadata. After a failed round, diagnose first; a new revision must state what
new information it adds. Never iterate without bound.

Every runtime round, agent- or owner-run, ends with its probe removed or fully
disabled before handoff, Review, or acceptance, regardless of the result. Another
owner-run round needs fresh approval; agent-controlled rounds do not.

## Closing

Close under the `AGENTS.md` Risk and Acceptance and Evidence Anchoring rules
(`accepted` needs committed changes; otherwise `commit_pending` or Review). Record
verifier, commit, environment, results, deferred residual risks, and evidence in
the contract.

When canonical or compressed rule files change, apply `AGENTS.md` Rule Ownership
and run the repository's rule-sync check when one is configured.

Verification is read-only by default. Do not repair findings in the same pass
unless the user authorizes a correction; route authorized fixes back to Active and
preserve the original failed evidence for the next verification.
