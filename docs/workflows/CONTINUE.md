# CONTINUE Workflow

Use only when an explicit continuation request selects exactly one unambiguous
Active or Ready task. If there is no candidate, several candidates, or unclear
ownership, stop and report it; do not choose from README, source, archive, or
Backlog.

## Before editing

Confirm, in this order:

1. `git status` and `git log -1` — repository HEAD, branch, and working tree. If a
   `commit_pending` task's `Actual Changed Files` are already clean in HEAD, tell
   the owner which commit contains them so they can record `AcceptedCommit` and
   move it to `accepted`; do not do it for them.
2. That the Task's `Base Commit` still describes that state. If the tree carries
   another task's uncommitted changes, resolve the overlap under the
   `AGENTS.md` evidence-anchoring rules before editing.
3. Scope, frozen acceptance criteria, dependencies, validation environment, and
   file ownership or conflicts.

Preserve unrelated user changes. A Ready task enters `in_progress` only when its
contract is still complete and the request authorizes implementation.

## While working

Execute only the target contract. Do not claim a Backlog item, expand Scope, or
rewrite acceptance criteria around the implementation. Route a new out-of-scope
request through `INSERT`. Record material deviations, and stop when one changes
authorized intent.

## Finishing

Run the required cheap checks, then only the conditional or exceptional checks the
task's budgets authorize, recording reproducible evidence. List unsupported
required coverage as `Not Verified`. When the owner explicitly defers an item,
record `Owner-Deferred` and stop that test path immediately.

Close under the `AGENTS.md` Risk and Acceptance and Evidence Anchoring rules:
accept only when authorized, otherwise move to Review, `commit_pending`, or leave
it Active. Update `Actual Changed Files` from `git status` before Review or
`commit_pending`, and update the index only at meaningful transitions, leaving
one unique Next action.

If validation exposes a product decision, an incompatible dependency, an unsafe
assumption, or an unauthorized environment need, record the blocker and stop. Do
not improvise a broader implementation to make progress.
