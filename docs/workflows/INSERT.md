# INSERT Workflow

Use when a task is Active and a new request falls outside its frozen Scope.
Read the active contract, current working tree, dependencies, file ownership,
and only the context needed to classify the insertion. Do not implement the new
request before classification.

Create a separate Task ID when the insertion will be retained, then choose one:

- `preempt`: checkpoint and pause the current task before starting the new one;
- `parallel`: keep both tasks active with distinct owner/branch and non-overlap;
- `backlog`: record one line and do not implement.

A preemption checkpoint records branch and commit, modified files, completed
acceptance criteria, unfinished work, known risks, restore steps, and one unique
Next action. Parallel work requires explicit dependency and conflict checks;
one writable file has one owner. The primary agent continues to own shared task
state and integration.

Never merge the insertion silently into the old task or rewrite old acceptance
criteria to fit it. When the new task replaces old intent, record
`supersedes`/`superseded-by` and preserve the old contract. Classification alone
does not authorize implementation: move the inserted task to `in_progress`
only when the user clearly requests immediate work and its Ready fields are
complete. Otherwise leave it Ready or Backlog with a concrete next action.

Keep a Backlog insertion to one line until it is promoted through `NEW_TASK`.
If classification itself is ambiguous, present the competing classifications
and their impact rather than selecting the most convenient implementation path.
