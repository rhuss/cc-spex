# Brainstorm: Worktree setup detection and repair

**Date:** 2026-12-17
**Status:** active

## Problem Framing

The spex setup is gitignored per-checkout state: `.specify/extensions.yml`, `extensions/`, `templates/`, `workflows/`, and `.claude/settings.local.json` exist only where spex init has run. `spex-worktree.sh prepare` copies all of it into worktrees it creates, which is why spex-managed worktrees work. A worktree created with plain `git worktree add` gets none of it and fails in three ways at once: no status line, no spex hooks (speckit commands check for `.specify/extensions.yml`, find nothing, and skip silently), and specs resolve from the bundled template pack instead of the project's `.specify/templates/`.

Nothing repairs it. `finalize` confirms `feature.json` but never copies config for a worktree it did not prepare, `prepare` refuses when the branch or path already exists, and `adopt` only handles the main-checkout legacy path. Because the missing `extensions.yml` also disables the project hooks, nothing inside the project can surface or repair the situation: only plugin-side surfaces still work. [#74](https://github.com/rhuss/cc-spex/issues/74)

## Approaches Considered

### A. Central detection plus explicit repair

- The plugin's UserPromptSubmit context hook warns on every prompt when the tracked `.specify/spex.json` lists extensions but the gitignored `.specify/extensions.yml` is missing; a new `manage repair` action copies the setup from the main checkout.
- One check surfaces all three symptoms, works despite no project hooks firing, and the repair is explicit and guarded.

### B. Warnings at the silent-skip sites plus extended adopt

- Edit the "skip silently" guidance in the extension commands and teach `adopt` to adopt a manual linked worktree.
- Warns only where edited, so the `/speckit-specify` path stays silent (its hooks do not run), several files must stay in sync, and `adopt` acquires a second meaning.

### C. Auto-repair in finalize

- `finalize` detects an unprepared worktree and runs `copy_config`.
- `finalize` never runs in the broken scenario (no `extensions.yml` means no hooks), so it cannot fix the reported case.

## Decision

Approach A. Detection lives in the plugin context hook; repair is a new `repair` action of `spex-worktree.sh`, routed through the manage command. Detection and repair name each other: the warning names `manage repair`, and a refused repair explains the mismatch.

## Key Requirements

- **Detection**: the context hook checks, before its `/spex:` early exit, whether the tracked `.specify/spex.json` lists extensions while `.specify/extensions.yml` is missing. On mismatch it injects a warning: the checkout is not spex-initialized, hooks and the status line are inactive, and the fix follows the context: `speckit-spex-worktrees manage repair` inside a linked worktree, `/spex:init` in a plain clone. Because extension commands are gitignored per-checkout state too, the worktree warning also names the direct invocation `sh <plugin>/scripts/spex-worktree.sh repair` (the hook knows the plugin root). Two file stats decide; the worktree check runs only when the mismatch fires.
- **Repair**: `spex-worktree.sh repair` refuses unless it runs inside a linked worktree whose `.specify/spex.json` lists extensions and whose `.specify/extensions.yml` is missing (that precondition is the guard: repair never overwrites an existing local setup). It runs `copy_config` from the main checkout, preserves the worktree's own `.specify/feature.json` (unlike prepare, repair runs on a worktree that may already have run specify) and all state files, and reports what it copied plus that a new session is needed for the status line.
- **Scope**: the repair script is harness-agnostic; detection lands in the Claude Code context hook. Codex-side detection stays out of scope (`cc-spex-init` already validates `spex.json` there).
- **Docs and tests in the same change**: manage command docs, `spex/docs/help.md`, README, CHANGELOG; `test_worktree.sh` covers the repair happy path, refusal when initialized, refusal outside a worktree, and `feature.json` preservation; a hook test covers the warning on the mismatch.

## Open Questions

- Add finalize-time repair later as belt-and-braces for cases where hooks do fire (approach C as an addition, not a replacement)?
