# INIT Workflow

Use only for explicit repository or documentation initialization. Read the
CentralRules snapshot, product brief, existing live docs, runtime entry points,
active registries, persisted schema, and only the source needed to verify those
boundaries. Initialization establishes a trustworthy baseline; it does not
implement gameplay unless the user separately authorizes implementation.

Separate every finding into:

- approved product intent from current user instructions and README;
- verified implemented state from source, registries, and schema;
- discrepancy, inference, or unresolved decision.

Create or trim `BOOTSTRAP` to slow-changing orientation and routing. Keep
`PROJECT_LOGIC` to short verified implementation facts and `TASK_STATE` to its
declared queues. Create a decisions document only when durable approved decisions
actually exist. Preserve superseded plans intact in archive; do not delete
their original boundaries or test cases.

Seed `AGENTS.md` from CentralRules itself, never by copying a sibling project's
file: project-specific content belongs only in the file's project-local region,
and CentralRules must never inherit another project's facts.

Create Task contracts only for repository-changing or cross-session work. A
Ready contract fills every `docs/tasks/TASK_TEMPLATE.md` field under the
`AGENTS.md` Task Gates; validation follows its Validation Tiers. Reference
projects and inherited code are evidence, not automatic requirements.

Finish by reporting discrepancies, assumptions, unresolved decisions, and the
Ready queue. If intent or implementation boundaries remain ambiguous, stop at
the baseline and do not invent feature work.

Before handoff, confirm every routed path exists, no historical or assessment
file entered the default read path, and the initialized snapshot contains no
facts inherited from an unrelated project.
