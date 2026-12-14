# Tasks: Concise PR, comment, and commit writing

**Input**: [spec.md](spec.md), [plan.md](plan.md), and [quickstart.md](quickstart.md)

## Foundation

- [x] T001 Write the shared PR, comment, and commit guidance and short examples in `spex/extensions/spex/docs/review-writing.md` (FR-001–FR-008).

## User Story 1 - Understand a PR at a glance

**Independent test**: Trace a feature and bug draft through the regular, detached, spec-only and phased creation paths.

- [x] T002 [US1] Draft literal Markdown bodies from the visible change in both creation paths in `spex/extensions/spex/commands/speckit.spex.submit.md` (FR-001–FR-004, FR-008).
- [x] T003 [P] [US1] Draft a scoped, concise body in `spex/extensions/spex-collab/commands/speckit.spex-collab.reviewers.md` and `spex/extensions/spex-collab/commands/speckit.spex-collab.phase-manager.md` (FR-001–FR-004, FR-008).

## User Story 2 - See a visual change in action

**Independent test**: Trace static, interaction, and unavailable-evidence scenarios through draft preparation.

- [x] T004 [US2] Connect the shared evidence instructions to implementation PR creation in the core submit and collaboration phase-manager commands. Bound spec-only evidence to relevant existing material in the collaboration reviewers command (FR-005).

## User Story 3 - Read concise review updates and history

**Independent test**: Trace a feedback resolution and generated commit through their core and collaboration commands.

- [x] T005 [P] [US3] Write concise generated commit messages in the core submit and finish commands, the spec and plan gate commands, and the teams orchestrator, preserving repository trailers and approval points (FR-007, FR-008).
- [x] T006 [P] [US3] Write resolution-first comments and concise revision commits in `spex/extensions/spex-collab/commands/speckit.spex-collab.revise.md` (FR-006–FR-008).

## Polish and verification

- [x] T007 Update the workflow description in `README.md` and check source and installed prompts against the scenarios in `quickstart.md` (FR-001–FR-008).

## Dependencies and implementation strategy

T001 defines the playbook for T002–T006. T002 and T003 can be reviewed independently at the core and collaboration boundaries. T004 uses their respective body files and create commands. T005 and T006 can be reviewed as separate authoring paths. T007 follows all authoring edits. Ship serially in the feature worktree.
