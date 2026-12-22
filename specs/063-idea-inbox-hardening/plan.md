# Implementation Plan: Idea Inbox Hardening

**Branch**: `063-idea-inbox-hardening` | **Date**: 2026-12-22 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `/specs/063-idea-inbox-hardening/spec.md`

## Summary

Close 26 deep-review findings in spex's own scripts, hooks, command texts and docs. The work is grouped by the file it touches. Groups 1 to 6 come first. Group 7 builds on the multi-harness change (95e01b2) and comes last with one commit per item. Four small new scripts replace logic that is duplicated or exists only as prose today. Decisions are in [research.md](research.md), interfaces in [contracts/scripts.md](contracts/scripts.md).

## Technical Context

**Language/Version**: POSIX `sh` and Bash 3.2 (macOS default), Python 3.9+ (standard library only), Markdown

**Primary Dependencies**: `jq`, `git`, `awk`; optional `yq`, `podman`; the `specify` CLI (>= 1.0.0, 1.5.0 installed) for setup

**Storage**: files: `.specify/.spex-state`, `<git-dir>/spex-verified.json`, `.specify/.spex-nested-state` (new)

**Testing**: shell suites `tests/test_*.sh`, `unittest` suites `tests/test_*.py`

**Target Platform**: macOS and Linux; Windows through Git Bash where it works today

**Project Type**: CLI plugin (Claude Code, Codex, OpenCode)

**Performance Goals**: no Python start for a status line refresh; no extra process in the commit hook for commands without `git ... commit`

**Constraints**: byte-identical status line for valid states; at most one full test suite at a time; no GitHub writes; never run the marketplace suite

**Scale/Scope**: 26 findings, 35 requirements, about 25 source files, 4 new scripts, 1 new helper module

## Constitution Check

| Principle | Result |
|---|---|
| I. Spec-guided | Pass: tracked feature with spec, plan and tasks |
| II, III. Extensions self-contained and independent | Pass: extensions get their own script copies through `make sync-scripts`; no extension edits another one's files |
| IV. Quality gates | Pass: strengthens the verification gate |
| V. Naming | Pass: new scripts use the `spex-` prefix; no new commands |
| VI. Skill autonomy | Pass: no logic moves between skills |
| VII. State as scripts | Pass: the new marker, the persistence model and the git check move from prose or inline shell into scripts |
| No dependencies beyond `jq` and `specify` | Pass: Python is already required by setup and hooks, only the standard library is used |
| Documentation in the same change | Pass: README and help change with the behavior; the CHANGELOG has its own last commit on the same branch |

Re-checked after the design: no change.

## Project Structure

### Documentation (this feature)

```text
specs/063-idea-inbox-hardening/
├── spec.md
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/scripts.md
├── checklists/requirements.md
└── tasks.md
```

### Source Code (repository root)

```text
spex/
├── setup.yml                              # group 7
├── docs/help.md                           # source of the help text
├── scripts/                               # canonical scripts, copied by make sync-scripts
│   ├── spex-ship-statusline.sh            # groups 1, 3
│   ├── spex-runbook-status.py             # groups 1, 2, 3
│   ├── spex-runbook-check.py              # group 3
│   ├── spex-runbook-fixture.sh            # group 1
│   ├── spex-verify-record.sh              # group 2
│   ├── spex-worktree.sh                   # group 4
│   ├── spex-flow-state.sh                 # group 5
│   ├── spex-ship-state.py                 # group 5
│   ├── spex-persistence-model.sh          # new, group 5
│   ├── spex-adapt-commands.sh             # group 6
│   ├── spex-ensure-git-extension.sh       # new, group 7
│   ├── spex-apply-extensions.sh           # group 7, texts only
│   ├── spex-detach-config.sh              # group 7
│   ├── spex-init.sh                       # group 7
│   ├── adapters/shared-fragments.json     # new, group 6
│   └── hooks/
│       ├── pretool-gate.py                # group 2
│       └── shared/
│           ├── verify-gate.sh             # group 2
│           └── commit_target.py           # new, group 2
├── codex/skills/cc-spex-init/             # group 7
├── skills/init/SKILL.md                   # group 7
└── extensions/*/commands/*.md             # groups 1, 2, 5
tests/
├── run-suites.sh                          # new, group 7
└── test_*.sh, test_*.py                   # one suite per script, extended in place
```

**Structure Decision**: keep the existing layout. New suites: `test_commit_target.py`, `test_persistence_model.sh`, `test_runbook_readers.sh`, `test_command_texts.sh` (checks of command and doc text) and `test_run_suites.sh`. Everything else extends the suite of the script it changes.

## Order and commits

1. **Group 1** (FR-001 to FR-005), **group 2** (FR-006 to FR-013), **group 3** (FR-014 to FR-016), **group 4** (FR-017, FR-018), **group 5** (FR-019 to FR-022), **group 6** (FR-023, FR-024): one or more commits per group. The commit body lists the inbox names it closes.
2. **Group 7** (FR-025 to FR-033): one commit per item. `tests/test_multi_harness.sh` runs after each.
3. **Inbox cleanup** (FR-035), one full test run with its fixes, then the **CHANGELOG** (FR-034) as the last commit.

Per change: write the failing test, make the change in `spex/scripts/`, run `make sync-scripts`, run only the affected suites. One full run happens at the end.

## Risks

| Risk | Handling |
|---|---|
| Status line output changes for valid states | record the output for all states in the existing fixtures before the change and compare bytes |
| A leftover marker lets ship skip its review | ship clears the marker on create, in its `--resume` steps and before stage 7, and repeats a skipped review |
| The commit parser changes behavior for unusual commands | everything it cannot parse falls back to today's result; table-driven tests |
| Moving the git check breaks first-time setup | multi-harness and workflow suites cover a first setup; the check runs after `specify init` |
| Splitting the slowest suite drops cases | compare the list of `PASS` lines before and after |
| Later merge with `origin/main` (PR #60) | small edits in `review-code.md`, `deep-review.run.md`, `submit.md`, `Makefile`; conflicts are named in the report |

## Complexity Tracking

No violations.
