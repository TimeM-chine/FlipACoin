# DOCS Workflow

Use only when the user explicitly requests documentation-only reconciliation.
Do not modify product or framework code. Read the relevant docs, their Last
Verified Commit or task Base Commit, the current HEAD/diff, active registries,
schema, and only enough source to verify the facts being documented.

Apply `AGENTS.md` Authority (including recording code-vs-design discrepancies
instead of making design silently follow code; decisions docs own durable
approved constraints when present). Delete stale and duplicated facts rather
than appending corrections. Keep `BOOTSTRAP` to slow-changing orientation and
routes, workflow files focused on their single mode, and task detail out of
`TASK_STATE`.

Validate every edited Markdown path and local link, headings used by
`RequiredContext`, formatting, and `git diff --check`. Report the verified commit
or source boundary and any facts that could not be verified. If reconciliation
requires a code change or product decision, stop and route that work separately.

Do not create another product, roadmap, changelog, current-state, or agent-policy
document when an existing authority can hold the fact. New document tiers need
explicit scope and must remain outside the default path unless essential.
