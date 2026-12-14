# Repository Instructions

CentralRules is a seed and contribution repository. New projects receive a
snapshot of its generic rules and document templates during initialization.
Projects own that snapshot afterward and are not expected to pull CentralRules
throughout development. Proven generic improvements may flow back here only
after project-specific facts, names, assets, and assumptions are removed.

## Default Read

`AGENTS.md` -> `docs/BOOTSTRAP.md` -> only target-related Active/Ready/Blocked/
Review entries in `docs/TASK_STATE.md` -> exactly one `docs/workflows/` file ->
the Task contract -> its `RequiredContext` fragments. Read nothing else by
default.

Before writing or reviewing Luau, read the `FRAMEWORK` section 8 rule IDs the
Task declares. Section 8 is numbered, so fetch the declared rules by number or
line range rather than loading the whole file. With none declared, read one
matching subsection; read all of section 8 only for broad coding-policy work.
When drafting any Plan or implementation, apply FRAMEWORK Rule 42 first: keep
the solution proportional to the current task and real failure boundaries.

Before deciding a schema-version bump, persistence/economy field compatibility,
or migration policy, read the target project's
`src/ReplicatedStorage/configs/GameConfig.lua` and record the actual
`GameConfig.IsPublished` value. Also read `FRAMEWORK` rule 40; do not infer the
value from Studio, Place, task history, or repository age.

For project facts, read the relevant `PROJECT_LOGIC` section and verify it in
source. `SystemMgr.lua` is the runtime authority for active systems; directory
presence is not activation. Code describes current implementation, not intended
product behavior.

Code-only Luau changes do not require `rojo build`; reserve it for mapping,
instance-tree, asset, or Rojo-config changes.

## Workflow Router

Use this precedence so a request has one route. An explicit user mode wins.

1. Repository or documentation initialization -> `INIT`.
2. Owner-initiated autonomous feature-slice implementation using the `GOAL`
   keyword or an explicit request to implement a complete slice without
   per-task review -> `GOAL`.
3. Review, test, acceptance, or correction against existing work -> `VERIFY`.
4. Explicit documentation-only reconciliation -> `DOCS`.
5. Out-of-scope request while work is active -> `INSERT`.
6. Explicit continuation with one unambiguous Active/Ready task -> `CONTINUE`.
7. New repository-changing request with no active task -> `NEW_TASK`.
8. Discussion, questions, comparison, read-only audit, status, or ambiguity ->
   `DISCUSS`, the default route. It writes nothing.

The phrase "read docs and continue" authorizes execution only when exactly one
Active/Ready task is selectable. Otherwise stop and report the ambiguity; do not
invent the next task from README, source, archive, or Backlog. A `GOAL` request
is routed by its keyword and its Phase 0 decomposition; it never selects a task
by this phrase alone.

A generic rule change also belongs in the sibling CentralRules repository. When a
rule is not specific to the current project, edit it in CentralRules with every
project-specific fact removed, then mirror it into the project. For CentralRules
itself, project-neutral rule or template contributions use `DOCS` and never
route through `NEW_TASK`; `NEW_TASK` is seed guidance for initialized product
projects only.

## Authority

- Current user instructions and an approved Task's frozen acceptance criteria
  define authorized intent. README owns product intent and non-goals.
- Source, runtime registries, and schema define implemented state;
  `docs/PROJECT_LOGIC.md` summarizes verified implementation facts.
- `docs/TASK_STATE.md` is only a status index. `docs/tasks/<CONTRACT-ID>.md`
  owns scope, evidence, deviations, acceptance, and handoff. Use the contract
  IDs and filenames in [TASK_TEMPLATE](docs/tasks/TASK_TEMPLATE.md) for tasks,
  GOALs, and their sub-contracts. Archive is history only.
- Record discrepancies instead of silently changing intent to match code.
- One fact has one home. When a rule already lives in a workflow file, in
  `TASK_TEMPLATE`, or in `FRAMEWORK` section 8, other documents link to it
  instead of restating it.

## Evidence Anchoring

A review needs a reproducible diff, so acceptance must anchor to committed source.

- `Base Commit` is a commit hash. Never anchor it to another task's uncommitted
  checkpoint or to an unrecorded working tree.
- A Task cannot reach `accepted` while its own changed files are uncommitted. Ask
  the owner to commit, or record `Owner-Deferred` with the reason.
- When every required acceptance/review item is complete and the only remaining
  action is the owner's commit, use `commit_pending`, not `review`. This is a
  non-blocking handoff state: new Active/Ready tasks may proceed. Move the task
  to `accepted` after the owner records the commit anchor.
- If one working tree carries several tasks, resolve it before accepting any:
  commit the finished one, or record in each affected contract which files belong
  to which task.
- `Actual Changed Files` must match `git status` for the task's scope before
  Review or `commit_pending`. An unrecorded changed file is scope drift.

## Roblox Studio Tooling

- Use Roblox Studio MCP whenever it can satisfy the need. It is the normal Studio
  interface: more precise, faster, and easier to verify than Computer Use.
- When creating or updating Universe-scoped Roblox products or other resources,
  if the user has not explicitly named a target Universe or Place, use the
  UniverseId of the Place currently open in Roblox Studio as the authority,
  obtained through Studio MCP. Do not infer the target from `GameConfig`, tool
  defaults, or historical mappings when they disagree; if the current Studio
  Place cannot be inspected, stop and request an explicit target.
- For Roblox Developer Product and Game Pass creation, when the repository
  provides `tools/products/create_product.py`, use it with an explicit
  `--universe-id` resolved by the target-selection rule above. CentralRules does
  not ship this utility; this rule does not require installing it in projects
  that lack it. Record API results and returned IDs in the product catalog or
  result artifact, replace placeholder IDs after successful creation, and
  synchronize the canonical runtime configuration under FRAMEWORK rule 39.
  Use Creator Dashboard for creation only if the utility is unavailable or
  fails, recording the reason before changing interfaces.
- If `BOOTSTRAP` records MCP as installed but no MCP tools are present, stop
  before Computer Use and report the registration problem. Restarting the session
  commonly restores the tool list; check again before proceeding.
- Use Computer Use for Studio only after MCP is shown unable to do the operation,
  or after the owner knowingly proceeds without it. State the reason, keep it
  narrow, and prefer read-only inspection.
- Assume Rojo live sync when the owner normally runs the editor extension with
  the Studio plugin; to prove it, add a temporary behavior-neutral comment to a
  short mapped script, confirm the change through Studio MCP, then remove it and
  confirm again. Never leave the probe in the worktree.
- Read the Studio state before writing to the Edit DataModel. If Studio is in
  Play and this session did not start it, do not stop it: another task may be
  testing. Prepare the work offline and wait for the owner to return Studio to
  Edit.
- The owner's Studio auto-saves the open Place. Record Studio-owned edits in the
  Task contract, since git does not hold them, but never list "save the Place" as
  an owner action.
- Studio's Edit `MaxPlayers` is not the production server size. Production server
  settings live in Creator Dashboard; read them from project docs or ask the
  owner instead of inferring capacity from Studio.

## Git Branch Policy

Stay on the current branch. Do not run `git switch -c`, `git checkout -b`, create
a branch-backed worktree, or equivalent unless the owner explicitly asks; if a
branch seems necessary, explain why and wait for approval. A Task's `Branch`
field records existing state only — promotion, task start, `TBD`, or a suggested
name never authorizes branch creation.

Commit and push directly to the default branch. Unless the owner explicitly asks
for a new branch, do not create one, do not open a pull request, and do not route
work through a feature branch — this overrides any general convention against
committing to the default branch. Only the owner decides when to commit; agents
never commit or push unless asked.

## Task Gates

Create a Task contract only when work changes the repository, can span sessions,
has multiple acceptance criteria, crosses systems or risk boundaries, or needs
pause, insertion, handoff, or independent verification. Discussion, questions,
read-only audits, and status checks do not create or mutate task records unless
the user asks to preserve them. `docs/tasks/TASK_TEMPLATE.md` owns the field list
and its own recording rules.

A Task is Ready only when every template field is filled, acceptance criteria are
observable, and validation is proportionate. Freeze criteria at Ready. Validation
evidence may be empty before execution; the environment, client count, and
source/place synchronization method needed to reproduce it may not be.

Two fields carry most of the cost and most of the value:

- `RequiredContext` names specific headings, rule IDs, or narrow ranges — never a
  whole document.
- `ReviewFocus` names the one or two boundaries the independent verifier must
  attack, such as an authority boundary, an atomic mutation, or an idempotency
  path, so a mandatory review targets real risk instead of restating criteria.

An out-of-scope request during active work is classified `preempt`, `parallel`, or
`backlog` per `docs/workflows/INSERT.md`.

## Risk And Acceptance

The following matrix is authoritative:

| Risk | Default acceptance authority |
|---|---|
| `low` | Default `AcceptanceMode: ai`. The implementer may accept once every AC is `Pass` or explicitly `Owner-Deferred`. |
| `medium` | An `independent_ai` verifier is mandatory. If unavailable, move to Review. `hybrid` or `owner` may change acceptance authority, never this required verifier. |
| `high` | An `independent_ai` verifier is mandatory and the implementer cannot accept alone. Verifier unavailable or unresolved required coverage means Review. Never lower Risk because tooling is insufficient. |

`high` is reserved for irreversible or value-bearing boundaries, so that the
label keeps its signal:

- persistence schema, DataStore/Profile mutation, or migration;
- purchases, receipts, Game Passes, Developer Products;
- currency, rewards, or any economy balance mutation;
- authentication, permission, or other security boundaries;
- framework lifecycle or startup orchestration shared by every system.

Default `medium` for ordinary client/server work that adds or moves remotes,
input validation, or presentation without mutating persisted or economic state.
When a task's risk classification is arguable, record the reason in Decisions
rather than defaulting upward.

Review classifies each AC as `Pass`, `Fail`, `Not Verified`, or `Owner-Deferred`.
A `Fail` or a required `Not Verified` blocks acceptance. `Owner-Deferred` is an
explicit owner decision to stop a validation or accept a known deviation: record
the skipped coverage, the evidence already observed, and the residual risk, then
stop requesting more evidence. It does not block `accepted` or downstream work,
is never reported as `Pass`, is never used by an AI alone to hide a source
defect, and never waives a matrix-required independent review.

`Review` is reserved for unresolved evidence, a required independent review that
has not passed, a `Fail`, required `Not Verified` coverage, or scope/authority
defects. A task that is otherwise complete but uncommitted belongs in
`commit_pending` and must not block unrelated new work.

## Validation Tiers

Validation has three tiers. Escalate only when the cheaper tier cannot answer the
named risk.

1. **Cheap — always required.** Source review, static/format/lint checks,
   deterministic transition matrices, `git diff --check`. These are the default
   and need no approval.
2. **Conditional — agent-controlled runtime.** Agent-started Studio/MCP rounds.
   Allowed whenever a named runtime risk needs them. These do not consume
   `RuntimeRounds` and do not require owner approval, so they may repeat as
   needed. Tell the owner before any run that needs their hands.
   Agents may set `IsDebug`, edit `DebugData`, and read, change, or wipe the
   current Studio owner account's data without asking, even in a published
   project; never touch other players' data. Verify persistence, reconcile, or
   rejoin risks with a real Studio DataStore round trip on that account: seed,
   Stop, Play again. A mock or in-memory profile store proves logic only, never
   persistence or rejoin. If Studio API access is disabled, ask the owner to
   enable it instead of substituting a mock. Temporary live-VM observation
   probes and Studio test-bridge calls belong to this tier (`VERIFY`).
3. **Exceptional — owner-run.** Multi-client, performance, or manual checks.
   Default limit is 15 minutes of owner interaction and one round.

Rules that apply across tiers:

- The default `ValidationBudget` is one pass of each declared cheap-check family
  plus the declared conditional checks. A new check family requires an owner
  choice or a contract update.
- Before requesting an exceptional check, record all six: the named risk, why
  cheaper evidence cannot cover it, the minimum environment and client count, the
  exact owner actions, the consumable output, and the success/stop conditions.
- At an owner-run limit, the owner chooses: continue, reduce coverage, or defer.
  Do not silently request another round.
- Cross-client code does not by itself require multi-client testing. Require it
  only for material isolation, replication, contention, or network-ordering risk
  that cannot be established otherwise.
- Performance is a gate only when it is a task goal or a concrete risk. Freeze
  only metrics the available tools can both collect and interpret.
- For a runtime check whose visual or transient result may expire before the
  agent can inspect it due to tool latency, have the owner trigger the scenario
  and report or capture the result. The agent may prepare the scenario and run
  follow-up checks that do not depend on the short-lived observation.
- Task-specific probes are an owner-approved last resort, governed by
  `docs/workflows/VERIFY.md`. Tool inability alone does not authorize one.

For format, lint, and static checks, try the current-platform tools recorded in
`BOOTSTRAP` first. If one is absent or unusable, do not spend material time
installing or hunting for it: ask the owner to run it in their IDE/toolchain and
record the platform, action, scope, and reported result. An explicit owner-
reported pass is verified evidence for that check and does not by itself hold the
task in Review; it waives no other gate and no required independent review. A
game run proves parse/runtime behavior, not formatting or static diagnostics.

## Context Budget

An ordinary CONTINUE targets at most **9,000 estimated tokens** across the
Default Read path above, plus the `RequiredContext` fragments. Source files read
for the Task are excluded. Measure the largest candidate before marking a
continuation route Ready.

Over budget means narrowing `RequiredContext` to tighter ranges. Never drop a
safety rule, an acceptance criterion, or a required contract to make the number
pass, and never widen a `RequiredContext` entry to a whole document. If a route
genuinely needs more, record why in the Task and proceed rather than stopping.

Document size is a recurring per-conversation cost: delete a stale sentence
rather than appending a correction beside it.

## Agents

Default to one agent. Add sub-agents only for independent bounded work, material
latency reduction, or risk-based review; not because slots are free. One writer
owns each file; the primary agent owns shared task state, integration, final
verification, and final output. Prefer an independent read-only verifier for
remote, persistence, economy, purchase, security, or cross-system changes. User
limits take precedence. Describe capability roles (fast, standard, strongest
reasoning, MCP-enabled); do not encode model names in repository rules.

## Rule Ownership

`docs/FRAMEWORK.md` section 8 is the only authority for Luau coding rules; this
file owns process rules. `.cursor/rules/*.mdc` is a compressed subset of section
8 and of this file: it must point back to them and must never introduce a rule
neither contains. When revising a
rule, edit the canonical document first, then shrink the subset. When either
changes, confirm every compressed statement is still supported by its canonical
rule.

<!-- project-local:begin -->
## Flip A Coin

- 产品范围与长期项目决策见 [README](README.md) 和 [DECISIONS](docs/DECISIONS.md)。
- 项目启动入口、运行权威与已核实的代码事实见 [BOOTSTRAP](docs/BOOTSTRAP.md) 与 [PROJECT_LOGIC](docs/PROJECT_LOGIC.md)。
<!-- project-local:end -->
