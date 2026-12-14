# NEW_TASK Workflow

Use for a new repository-changing request when no task is Active. Read
`BOOTSTRAP`, the short `TASK_STATE` queues, and only the project facts directly
needed to classify the request. Do not read full framework, decisions,
assessment, or archive unless the task declares that context.

Create a stable Task ID and a contract from `docs/tasks/TASK_TEMPLATE.md` when
the `AGENTS.md` Task Gates require one; otherwise the request stays `DISCUSS`.
A Ready contract follows the same Task Gates, with Validation proportionate to
named risks under the `AGENTS.md` Validation Tiers.

If the user requested implementation and every Ready field is complete, move
the contract to `in_progress`, add its one-line entry to Active, and implement.
Otherwise leave it in Ready or idea with one concrete next decision. If an
Active task is discovered or the request falls outside its scope, reclassify
the turn as `INSERT` before any implementation.

Update `TASK_STATE` only when the contract enters a queue or changes state.
Keep the index entry to its ID, title, owner/session, and one unique next action;
all working detail stays in the contract.
