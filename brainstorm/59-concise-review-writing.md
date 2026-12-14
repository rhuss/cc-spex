# Brainstorm: Concise PR, comment, and commit writing

**Date:** 2026-12-14
**Status:** active

## Problem Framing

Reviewers should be able to skim a PR and tell who needs the change, what it delivers, and how to see it work. In Corgi #212, readers have to pick the main additions out of paragraphs on timing, ordering, and saved state. Spex's normal submit path can give reviewers little more than the feature name. A collaboration PR can pull several sections out of the review guide. Each path should give reviewers a short, useful opening. [Corgi PR #212](https://github.com/tals/corgi/pull/212)

The same principle applies to comments and commit messages. Comments help someone resolve a finding or make a decision. A commit subject states the change, and its body preserves reasoning or context someone reading the diff would otherwise miss.

## Approaches Considered

### A. Shared default in Spex

- Gives PRs, comments, and commits a consistent style in every repository that uses Spex, with project-specific templates and evidence tooling where available.
- Requires applying the same standard at each authoring point, including detached and phased PRs and squash commits.

### B. Repository guidance only

- Gives maintainers full control and is easy to adopt in repositories that already keep writing guidance alongside their tooling.
- Requires every repository to opt in and leaves Spex's existing authoring prompts as they are.

## Decision

Adopt a Spex-wide default. Start with the reader's use case or problem, give the information needed for review, and follow the target repository's templates, writing guidance, and capture and attachment instructions. Apply it when Spex authors a PR description, comment, or commit message. Spec-only and phased PRs should say what is ready to review at that stage.

## Key Requirements

- **Feature PRs** open with the situation in which someone needs the change and what they can do now. Use one bullet per distinct use case when several apply. Follow with a short list of key additions stated in terms a reviewer can recognize or try.
- **Bug PRs** briefly state the observed behavior, the expected behavior, and the fix. Include the trigger when it helps reproduce the problem.
- **PR comments** lead with the finding, decision, or resolution. Give the impact, requested action, or verification when useful. Use bullets for multiple findings or follow-ups.
- **Commit messages** follow the repository's subject conventions. Add a body when it records motivation, a constraint, or a trade-off a future reader would miss in the diff.
- **Review detail** earns its space when it helps someone try the change, judge compatibility, or understand the verification. Link to the spec, review guide, or docs for depth. Use headings when they help scanning and omit unused sections.
- **Visual evidence** comes from the running change when it helps review and the repository's tooling and environment support it. Use a screenshot for a static change and a short recording when interaction or motion is the point. Look for an existing sandbox, fixture, walkthrough, or capture recipe and follow the repository's attachment instructions. Corgi documents a capture tool and its PR attachment workflow. [Corgi capture guidance](https://github.com/rhuss/corgi/blob/a84d445a80b290b787722e8decbc9d0861655f81/AGENTS.md#L198-L225)

### Example opening for Corgi #212

**Use cases**

- When you switch between many workspaces, keep active work within reach as idle work moves down the sidebar.
- When you work across several machines, see active workspaces together without opening every machine group.

**Key additions**

- Opt-in sidebar ordering keeps active workspaces in place and moves idle ones below them.
- Optional auto-archiving clears long-idle workspaces.
- A separate setting groups active workspaces across machines.

A short clip from the `auto_order` sandbox could show a workspace moving into the idle group and returning when used. Link to the workspace docs for timing and archiving rules. [Corgi PR #212](https://github.com/tals/corgi/pull/212) · [Workspace documentation](https://github.com/rhuss/corgi/blob/a84d445a80b290b787722e8decbc9d0861655f81/docs/workspaces.md#order-workspaces-by-activity)

## Open Questions

- Which existing authoring points are owned by Spex, and which pass through text from spec-kit, cc-review, or the repository?
