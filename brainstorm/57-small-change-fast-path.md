# Brainstorm: Small-change fast path

**Date:** 2026-12-12
**Status:** active

## Problem Framing

A full spex run (brainstorm, specify, clarify, plan, tasks, implement, review gates) often takes an hour or more. For small changes such as a changed default, a bug fix with a known location, or a dependency bump, that cost is out of proportion. Users then either skip spex and use a free prompt, which leaves no record, or bundle unrelated chores into one spec to spread the cost.

Trigger: a spex user listed a dozen unrelated chores under one `/speckit-specify` (unify the naming case style, make `--podman metrics` default to false, bump outdated libraries in package.json) and asked whether to split them. After advice, they grouped the chores into three issues and asked for an "all-inclusive" mini process that, unlike a free prompt, leaves a small documentation trail in specs/ and keeps the commit text as the record. They also reported that their own multi-agent review skills (a two-agent sparring and an n-agent council after analyze) were very time-consuming and probably unnecessary.

Seed: inbox entry `openspec-style-proposal-short-run` (2026-10-14). Its delta half (a small change against an existing spec) already shipped with spec 059 (evolve plus `speckit-converge`). OpenSpec's apply/archive step has nothing to merge into, because spex specs are per-change records, not one living spec of the system. What remains is small changes with no spec to attach to.

Success:
- A small run takes about 10 to 15 minutes instead of an hour or more. (my call)
- No human input after the start, except on real blockers.
- The record in specs/ reads like a good commit message plus how the change was checked, and is still worth reading six months later. If it is not, the fast path failed even when the code is fine.

Anti-goals:
- The fast path becoming the default route for real features because it is quicker. That would undo the reason spex exists. (my call)
- Review overhead like a multi-agent council on a one-line change.
- Silently continuing when a change turns out bigger than expected.

## Prior Art

Checked 2026-12-12 against spec-kit 1.5.0 and its extension catalog. Upstream treats small-task workflows as an extension concern, not core: [github/spec-kit#1174](https://github.com/github/spec-kit/issues/1174) (tinySpec proposal) was closed via the community catalog entry [#2147](https://github.com/github/spec-kit/pull/2147), and [#2673](https://github.com/github/spec-kit/issues/2673) (merged fast-path commands) was closed with a pointer to TinySpec.

- **TinySpec** ([spec-kit-tinyspec](https://github.com/Quratulain-bilal/spec-kit-tinyspec), community, v1.0.0, MIT): one file in `specs/tiny/` with What, Context (files touched), Requirements, Plan, Tasks, Done When. Commands: `tinyspec`, `tinyspec.implement`, `tinyspec.classify`, plus `tinyspec.clarify` on main but unreleased. Installs on spec-kit 1.5.0. Gaps against our needs: two or three manual steps, never commits, stays on the current branch and does not set the active feature (its issue #3), runs tests only if test tasks exist, no review, and its classifier says "default to tinyspec when in doubt". Maintenance: three commits and one release (2026-04) in eight months; the install bug report and its fix PR have had no maintainer response since 2026-04.
- **Bundled `bug` extension** (`specify extension add bug`): assess, fix, test, with one report per stage under `.specify/bugs/<slug>/`. Bugs only, three manual commands.
- **T-Shirt Sizing Gate** ([spec-kit-sizing](https://github.com/mauriziopinotti/spec-kit-sizing), community): `speckit.sizing.quick` estimates XS to XL from a description before planning.

## Approaches Considered

### A: Small mode inside ship (`/speckit-spex-ship --small "#2"`)
- Pros: one entry point; reuses ship's state file, status line, resume, and worktree handling; escalation is natural because the same run switches to the full stages.
- Cons: ship is already about 1050 lines and a second mode branches through all of it; ship's specify stage uses spec-kit's full templates, so the record comes out long.

### B: Separate command with a one-page spec.md (chosen)
- Writes `specs/NNN-slug/spec.md` from a short spex-owned template, has one fresh agent implement it, runs the project's tests, has one reviewer check it, and commits on its own branch. No plan.md, no tasks.md.
- Pros: commit-message-sized record; the full pipeline stays untouched; finish, verify, and review-code read only spec.md, so the record lands through the normal tools.
- Cons: one more command to maintain; spec-kit tools that need plan.md or tasks.md (analyze, converge) do not work on these folders.

### C: Separate command running a trimmed spec-kit sequence
- Specify, plan, tasks, implement with "keep it minimal" instructions.
- Pros: fully compatible with every spec-kit tool; can grow into a normal feature.
- Cons: the full templates are most of why a run takes an hour, so it misses the time target and the short record.

### D: Recommend TinySpec instead of building
- Pros: no build effort; already in the community catalog.
- Cons: covers only the record and an advisory size check (see Prior Art); weak maintenance record, so not a dependency or long-term recommendation. Reasonable as a stopgap for users today.

### Dropped
- OpenSpec-style propose/apply/archive: no living spec to merge into, and the delta case is covered by evolve plus converge (spec 059).
- Documenting a prompting pattern only: not one command from start to finish, and the record depends on discipline.

## Decision

B: a separate spex command that handles one small change per run and produces a one-page spec.md in a normal feature folder. Borrow three ideas from TinySpec (MIT): the Context table of files touched, the rough "1 to 5 files" size rule, and the classify signal table as a starting point for the size check.

## Key Requirements

Scope and unit
- One change per run (decided). A batch comes later as a loop over single runs, each with a fresh agent and its own commit.
- Covers small changes without an existing spec to attach to: chores, bug fixes, dependency bumps, changed defaults. Changes to features that already have a spec go through evolve. (my call, because spec 059 covers that case)

Input
- A sentence or an issue reference such as `#2`. (my call: matches how users already prepare small changes in issues) The full issue-driven brainstorm flow (inbox entry `github-issue-brainstorm-flow`) stays separate.

Size check and escalation (decided: both)
- An up-front check from the input and a quick look at the code. The run leaves the fast path on any of these signals (my call):
  - a choice between alternatives that the input does not settle (for example snake_case vs camelCase)
  - a breaking change for users of a CLI flag, an API, or a file format (flipping a default is fine)
  - more than a handful of files (TinySpec's 1 to 5 as a starting point) or several unrelated areas
  - no way to confirm it is done: no test and no visible result
  - a major dependency upgrade or a new dependency
- The same signals apply during the run.
- On escalation, the run stops and writes what it learned into a brainstorm document, so `/speckit-spex-brainstorm` or ship can continue. Code already changed stays in the working tree, uncommitted, for inspection; it is never deleted. (my call)
- When in doubt, escalate. (my call, from the anti-goal; the opposite of TinySpec's default)

Record
- `specs/NNN-slug/spec.md`, numbered in the same sequence as features, from a short spex-owned template (not under `.specify/`). Sections (my call): title, source (issue or text), Change, Why, Context (files touched), Done when, Checked (tests and review result). About commit-message size.
- The commit message is derived from the record (title, Change, Why), so the two say the same thing. (user wish)
- The run sets the active feature state (feature.json, spex state), so the status line, finish, verify, and walkthrough find it. (my call, lesson from TinySpec issue #3)

Run
- No input after the start except on real blockers (failing tests, contradictions), the same rule as `ship --ask never`. (my call)
- Implementation runs in one fresh agent. (my call, from the original wish for unbiased agents per task)
- Checks (decided): the project's tests and build must pass, then one reviewer reads the change against the record and looks for obvious bugs. No spec or plan gates, no deep review.
- Lands on its own branch like a feature, in its own worktree when spex-worktrees is enabled, and ends with one commit; landing goes through finish or submit as usual. (my call)
- Works on Claude Code and Codex. (my call)

Docs
- Update README.md (workflow section, commands table, flowchart) and spex/docs/help.md in the same change (project rule).

## Open Questions

- Command name: candidates `small` and `quick`; must fit the neutral command vocabulary (spec 038).
- Which extension owns the command: core spex or a new extension?
- Is the reviewer review-code with deep review switched off, or a new single-agent review prompt?
- What happens when the project has no detectable test command: escalate, or rely on the reviewer plus a visible result?
- Do verify, review-code, finish, walkthrough, and detach work unchanged on a spec.md-only folder? What should analyze, converge, and evolve do with one?
- How does the later batch land: one branch with N commits, or N branches?
- Should the size check borrow the sizing gate's XS to XL scale?
