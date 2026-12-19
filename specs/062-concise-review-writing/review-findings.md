# Review findings

**Date**: 2026-12-14

**Branch**: `062-concise-review-writing`

**Gate outcome**: Pass

**Review method**: In-session spec, correctness, architecture, safety, operational, and test review using the built-in perspectives.

| Requirement | Evidence |
| --- | --- |
| FR-001, FR-002 | Core submit and the collaboration PR creation paths ask for a feature use case and key additions or a bug's observed and expected behavior and fix. The feature example lists two distinct cases. |
| FR-003, FR-004 | Drafting reads repository guidance and scope, and includes only review-relevant detail and accessible links. |
| FR-005 | Implementation PR prompts choose evidence based on the change, use repository tooling, and handle unavailable capture or attachment. |
| FR-006 | The revision comment begins with the outcome and passes the draft by file. |
| FR-007 | Finish, submit, revise, review gates, and teams prefer repository conventions and retain only useful commit context. |
| FR-008 | Submit's existing-PR path still only pushes. Detached and collaboration drafts use the content visible to the target reviewer. Explicit user text is preserved. |

## Findings addressed

- Changed the shared two-use-case example to a bullet list so it demonstrates the default it describes.
- Made collaboration review-guide links conditional on reviewer access.
- Applied the commit default to messages written by the spec and plan gates and the teams orchestrator.

## Verification

- `make test-generated-trees test-codex-plugin test-workflow-setup sync-scripts-check` passed.
- `make validate` passed with existing warnings for Claude hook path quoting and the listing icon.
- An isolated Codex install generated the core and collaboration skills and installed the shared guide.
- A local mock of `gh` read the exact body file on all four creation routes and the revision comment route. The checks did not post to a live PR or upload media.
