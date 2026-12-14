# Brainstorm: Codex init asks like Claude

**Date:** 2026-12-14
**Status:** active
**Size:** small change

## Problem Framing

`$cc-spex-init` in Codex never asks which extensions to enable or which security level to use. Without `.specify/spex.json` it silently applies `recommended` and `safe`. With a declaration it silently re-applies the stored selection. This was deliberate (spec 057, FR-011), but it differs from Claude, where every plain `/spex:init` asks three questions (quality extensions, workflow extensions, permissions) and only `--refresh` / `--update` skip them.

The user wants Codex to behave the same as Claude.

The setup workflow cannot collect the answer itself: spec-kit's workflow `prompt` step does not return the reply, so `setup.yml`'s `interactive` mode falls back to `recommended` and `safe`. The question has to be asked by the Codex skill, which then passes an explicit `--extensions` and `--security` to `bootstrap.sh`.

## Goals

- A plain `$cc-spex-init` asks about quality extensions, workflow extensions and security in one message, on every run, whether or not `.specify/spex.json` exists.
- `$cc-spex-init --refresh` and `$cc-spex-init --update` ask nothing and re-apply the stored selection (today's silent behavior; no declaration means the `recommended` / `safe` defaults, as today).
- An explicit `--extensions` or `--security` answers its question, which is then skipped. `--extensions interactive` and `--security interactive` mean "ask".
- The selection is exact, as today: chosen extensions enabled, all other optional ones disabled. Choosing none leaves only `spex`.

## Non-goals

- No change to the Claude init skill, `setup.yml`, or (unless the "none" case needs it) `bootstrap.sh`.
- No upgrade of the `specify` CLI from Codex: `--update` only skips the questions there. (my call)
- No port of Claude's Step 3 companion-plugin detection (superpowers recommendation). (my call)

## Anti-goals

- A refresh that turns into a survey.
- The Codex question list drifting from Claude's without anyone noticing.

## Approaches

1. **Codex skill only, plus a drift test** (chosen). The Codex `SKILL.md` gets the three questions as numbered lists with the same extensions, grouping and option set as the Claude init skill. A test compares the extension names and their grouping in both skills. Claude init stays untouched.
2. **Shared question file.** Both skills read the questions from one data file. Removes the duplication, but changes the working Claude init and adds a file read before the question.
3. **Codex's built-in question tool** (`request_user_input`). Ruled out: not available in every Codex mode and no multi-select.

Picked by the user: approach 1.

## Design

### Asking (Codex `SKILL.md`)

A new section "Ask about extensions and security", placed before "Run the bootstrap". It replaces the "Do not conduct a survey" sentence and the paragraph saying the `interactive` values apply `recommended` and `safe`.

When neither `--refresh` nor `--update` was passed, the skill asks every question the user's flags did not answer, in one message, then waits for the reply. Proposed format (my call):

```text
Quality & review extensions (any, or "none"):
  1. spex-gates: Quality gates on speckit commands (review-spec, review-code, verification)
  2. spex-deep-review: Multi-perspective code review with autonomous fix loop (5 agents)
  3. spex-teams: Parallel implementation with spec guardian review (experimental, requires spex-gates; runs sequentially in Codex)
Workflow extensions (any, or "none"):
  4. spex-worktrees: Git worktree isolation before the feature branch (requires the git extension)
  5. spex-collab: Phase-split collaboration with REVIEWERS.md for team PRs
  6. spex-detach: Strip spec artifacts at PR time for repos that don't use SDD
Security (one):
  a. Safe: leave Codex permissions as configured
  b. Autonomous (Recommended): spex-project permission profile (workspace and git dir writable, no network, auto-reviewed approvals)
  c. YOLO: full access, no approval prompts (needs a Git repository)
Stored now: spex-gates, spex-worktrees, spex-deep-review; security safe
Reply like "1 2 4 b".
```

- Extension texts follow the Claude skill, adjusted only where Codex differs (spex-teams falls back to sequential; the worktree location). (my call)
- "Autonomous" is marked recommended because it corresponds to Claude's recommended "Standard". Mapping: Safe to `safe`, Autonomous to `autonomous`, YOLO to `yolo`. (my call)
- The "Stored now" line appears only when `.specify/spex.json` exists. Claude doesn't show it, but a text list has no preselection, so this is the cheapest way to see what a "keep" answer is. (my call)
- Answers by number or by name are accepted. If a part of the reply is unclear, ask again for that part only.

### Applying the answer

- Pass the chosen extensions as `--extensions NAME,NAME` and the level as `--security LEVEL`. "None" passes `--extensions spex` (the builder checks that `bootstrap.sh` and `setup.yml` handle it; if not, that is the one allowed bootstrap change).
- If `spex-deep-review`, `spex-teams` or `spex-collab` is chosen without `spex-gates`, setup adds `spex-gates`. The report says: "spex-gates was auto-enabled because <extension> depends on it."
- `--refresh` / `--update` are never passed to `bootstrap.sh`. The current "flag is unnecessary in Codex" note is replaced by the new meaning.
- Everything after the bootstrap (git-extension error, progress-display question, stealth lines, report) stays as it is.

### Tests

In `tests/test_cc_spex_codex_plugin.sh`:

- The Codex skill has the ask section, and no longer says "Do not conduct a survey".
- Drift check: the extension names under the quality and workflow questions in `spex/skills/init/SKILL.md` (Step 2) equal those in the Codex skill, group by group.
- The Codex skill says `--refresh` / `--update` skip the questions.
- If not already covered: a bootstrap run with `--extensions spex` leaves only `spex` enabled.

### Docs

README (Codex init section, overrides table, Codex examples) and `spex/docs/help.md` describe the new behavior: plain run asks, `--refresh` / `--update` re-apply silently, flags skip their question.

## Left to the builder

- Exact wording of the skill section and the reply parsing rules.
- How the drift test extracts names from the two skill files.
- Whether the README's per-mode table needs a new row or only new prose.
