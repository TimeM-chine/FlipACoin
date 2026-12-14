# DISCUSS Workflow

The default route. Use for questions, comparisons, status, read-only audits, and
any request whose classification is ambiguous.

Read only what the question needs: `BOOTSTRAP` for orientation, the relevant
`TASK_STATE` entries for status, one `PROJECT_LOGIC` section for a project fact,
and the source that actually settles the answer. Verify project facts in source
rather than repeating a document; when a document and the source disagree, trust
the source and say so.

DISCUSS writes nothing by default:

- no source edits, no task creation, no `TASK_STATE` mutation, no doc edits;
- no branch, commit, or Studio state change;
- read-only Studio/MCP inspection is fine when it answers the question.

Answer the question that was asked. If the answer implies work, name the route it
would take (`NEW_TASK`, `CONTINUE`, `INSERT`, `VERIFY`, or `DOCS`) and stop there;
the user decides whether to take it. If the request turns out to be an
implementation request in disguise, say which route applies and wait rather than
switching silently.

When a request is ambiguous between two routes, present the competing readings and
their consequences instead of picking the most convenient one.
