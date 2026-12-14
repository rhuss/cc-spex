# Feature Specification: Concise PR, comment, and commit writing

**Feature Branch**: `062-concise-review-writing`

**Created**: 2026-12-14

**Status**: Draft

**Input**: [Brainstorm 59](../../brainstorm/59-concise-review-writing.md)

## User Scenarios & Testing

### User Story 1 - Understand a PR at a glance (Priority: P1)

A reviewer can tell which situations a change helps with and what is in the PR before opening the diff or review guide.

**Independent Test**: Draft descriptions for a feature with two use cases and a bug with a known trigger. Check the opening, change summary, and relevance of any extra detail.

1. **Given** a feature that solves two distinct user problems, **when** Spex writes its PR body, **then** the opening lists both use cases and a short summary describes the main additions.
2. **Given** a bug fix, **when** Spex writes its PR body, **then** the opening describes the observed and expected behavior and says what was fixed.
3. **Given** a spec-only, phased, regular, or clean-branch PR, **when** Spex drafts the description, **then** its claims match what this PR contains and applicable repository instructions are followed.

### User Story 2 - See a visual change in action (Priority: P2)

A reviewer can see a layout change or interaction demonstrated using the repository's existing capture and attachment workflow when available.

**Independent Test**: Draft a PR for a static UI change and one for an interaction in a project with a capture recipe. Check that the selected evidence would show the changed behavior and match repository instructions.

1. **Given** an applicable capture recipe and available tools, **when** Spex prepares a UI PR, **then** it captures the running change, checks the capture, and includes it using the repository's process.
2. **Given** that meaningful evidence cannot be captured or attached, **when** Spex prepares the PR, **then** it continues with the concise description and reports the limitation without claiming the evidence exists.

### User Story 3 - Read concise review updates and history (Priority: P2)

A reviewer can understand the outcome of a conversation and a maintainer can recover the reason for a change from the commit message.

**Independent Test**: Draft a PR comment for a spec revision and a commit for a change with a compatibility constraint.

1. **Given** several points of review feedback, **when** Spex authors a revision comment, **then** the comment leads with the outcome and uses short bullets for significant resolutions or follow-ups.
2. **Given** a repository subject convention and a change whose rationale is not apparent from its diff, **when** Spex writes a commit message, **then** the subject follows that convention and the short body explains the rationale.

### Edge Cases

- A PR without repository-specific instructions uses the Spex default. Mandatory repository template sections still apply when present.
- A PR covering a single use case can open with one sentence. A maintenance change without a new use case can lead with the maintenance goal.
- A phase or spec-only PR can describe intended behavior while clearly stating what is ready to review.
- A push to an existing PR can use its existing description. An explicitly requested rewrite uses the same standard.
- A detached contribution avoids mentioning private artifacts that reviewers cannot access.

## Clarifications

### Session 2026-12-14

- A feature with no spec still uses the available issue, user brief, and changes as draft inputs. If the reason is unavailable, state the observable goal without inventing motivation.
- Include compatible repository template fields around the use-case or bug opening. When an explicit repository format requires a different order, place the information in its first suitable section.
- Documented capture and attachment tooling is optional for delivery. If a valid capture cannot be attached, report the local result and use a runnable example or accessible evidence link when available.

## Requirements

### Functional Requirements

- **FR-001**: Spex-authored feature PRs MUST open with the user situation and benefit, list distinct use cases when several apply, and include a concise account of the main additions.
- **FR-002**: Spex-authored bug PRs MUST describe observed behavior, expected behavior, and the fix. Include the trigger when it helps reproduce the bug.
- **FR-003**: Spex MUST honor the target repository's applicable guidance and PR template. It MUST scope the description to the changes available for review and use headings and bullets where they improve scanning.
- **FR-004**: Spex MUST include review detail when it helps someone try the change, assess compatibility, or understand the checks that ran. It MUST link to accessible supporting material for longer explanations where available.
- **FR-005**: When preparing a PR for a change that is meaningfully demonstrated visually, Spex MUST look for applicable repository capture and attachment instructions. With suitable tooling it MUST prepare and check a real screenshot for a static change or a short recording for an interaction, then include it using the supported path. When capture or attachment is unavailable, the text PR remains usable and Spex reports any relevant limitation to the author.
- **FR-006**: Spex-authored PR comments MUST lead with the finding, decision, or resolution. Include impact, verification, or the next action when it matters. Use a short list for multiple independent points.
- **FR-007**: Spex-authored commit messages MUST follow the repository's subject conventions. A body is optional and records motivation or context unavailable from the diff. Preserve required trailers.
- **FR-008**: The default MUST apply to prose authored by Spex, including regular, detached, spec-only and phased PRs and generated squash messages. Explicit user text, existing PRs during a push-only operation, and externally generated messages are outside the rewrite scope.

## Success Criteria

- **SC-001**: A reviewer examining sample feature, bug, spec-only, and phased drafts can identify the applicable use case or misbehavior and the review scope from the opening and summary.
- **SC-002**: Sample static, interaction, and unavailable-tool scenarios yield evidence choices appropriate to each case and make no unsupported evidence claims.
- **SC-003**: A sample revision comment leads with the resolution, and a sample generated commit preserves its subject convention and only includes a body when it adds context.

## Assumptions

- Existing repository instructions and templates take precedence over default wording and layout.
- Changes to permissions and publication decisions remain governed by the workflow that requested the draft.
- Existing verification receipts, review reports, issue linkage, and externally authored feedback remain available in their existing workflows.
