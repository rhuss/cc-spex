# Implementation Plan: Concise PR, comment, and commit writing

**Branch**: `062-concise-review-writing` | **Date**: 2026-12-14 | **Spec**: [spec.md](spec.md)

## Summary

Apply a concise writing default when Spex authors review text. Draft descriptions from the delivered changes and the target repository's instructions. Use the existing PR and commit execution paths and load capture instructions only when a visual would help.

## Technical Context

Markdown extension commands drive the behavior. Existing Spec Kit extension installation distributes command Markdown and extension documents. Git and `gh` handle commits and PR operations. Repository tooling owns optional screenshot and video capture. The change needs no new runtime, flags, settings, or state.

## Constitution Check

- Keep the authoring guidance portable and the optional collaboration extension usable without a new dependency.
- Keep existing hooks, permissions, verification, release conventions, and generated-tree rules in place.
- Edit canonical extension files and exercise installed command generation.

## Project Structure

| File | Responsibility |
| --- | --- |
| `spex/extensions/spex/docs/review-writing.md` | Shared drafting guidance and examples, including repository-specific visual evidence |
| `spex/extensions/spex/commands/speckit.spex.submit.md` | Draft from the correct review scope and pass a prepared body to both PR creation paths |
| `spex/extensions/spex/commands/speckit.spex.finish.md` | Draft concise commits from the delivered or staged change and repository conventions |
| `spex/extensions/spex-collab/commands/speckit.spex-collab.reviewers.md` | Draft a spec-only PR after approval |
| `spex/extensions/spex-collab/commands/speckit.spex-collab.phase-manager.md` | Draft a phase-scoped PR after approval |
| `spex/extensions/spex-collab/commands/speckit.spex-collab.revise.md` | Report the revision outcome and create a meaningful commit |
| `spex/extensions/spex-gates/commands/speckit.spex-gates.review-{spec,plan}.md` | Name the decision or gap addressed by an automatic review-fix commit |
| `spex/extensions/spex-teams/commands/speckit.spex-teams.orchestrate.md` | Apply repository conventions to teammate-authored commit messages |
| `README.md` | Document the drafting default at the workflow entry point |

## Design

1. Embed the short required opening and summary at each PR authoring point. Put examples and details in the core reference, with optional use by collaboration. Place an accessible review guide after the opening or where the target template puts it.
2. Build the literal body as a temporary Markdown file and pass it to the existing create command with `--body-file`. Retain the same draft on missing-label retries and preserve fork/target and phase selection. Existing push-only actions keep their earlier behavior.
3. Check project capture and attachment instructions as part of drafting. Use an existing supported fixture when practical. Review the capture, use only a supported publication path with the authorized PR operation, and continue with usable text on failure or unavailability.
4. Ask each dynamic commit authoring point to use the staged or squash diff and repository conventions. Use the optional body to explain reason or constraints and respect existing approvals and trailers.

## Validation

Review each creation route with feature and bug scenarios and project-template overrides. Check spec-only and phased scope, detached privacy, reuse of the body on retry, and opt-in media handling. Run the existing generated-tree, setup, and Codex plugin checks. See [quickstart.md](quickstart.md).
