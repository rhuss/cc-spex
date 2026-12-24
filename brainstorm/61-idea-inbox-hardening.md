# Brainstorm: Idea inbox hardening

**Date:** 2026-12-22
**Status:** active

## Problem Framing

`brainstorm/idea-inbox.md` holds 40 entries. 33 of them come from deep reviews: small, known weaknesses that were out of scope for the feature under review. Each is minor alone, but together they leave gaps in the places spex relies on most: the verification record, the commit reminder, the status line, the setup workflow and the walkthrough fixtures.

All 33 entries were checked against `main` at ce66926:

| Result | Count |
|---|---|
| Still open, in scope here | 26 |
| Already fixed, drop from the inbox | 1 |
| Covered or blocked by an open PR | 5 |
| Waiting on spec-kit upstream | 1 |

The remaining 7 entries are feature ideas or come from conversations. They stay in the inbox.

## Approaches Considered

### A. One feature, batched by script

- One spec with the findings grouped by the script they touch, one commit per group.
- Shared files (`spex-verify-record.sh`, `setup.yml`, `spex-runbook-status.py`) are opened once and tested once.
- The diff is wide, so the commits have to stay separate for review.

### B. One small change per finding

- Easy to review, but 26 runs of the pipeline, with repeated edits to the same files.

### C. Only the findings with a security or data-loss angle

- About 8 findings. The rest stays in the inbox and has to be re-checked again later.

## Decision

Approach A. Findings that an open contributor PR already rewrites are left out, so this feature does not compete with that work.

Items that touch the same places as the multi-harness change (95e01b2, see group 7) come last, one commit per item, so each can be dropped on its own.

## Key Requirements

### 1. State and shell safety

- **flow-state-unconditional-update**: in `speckit.spex-deep-review.run.md` and `speckit.spex-gates.review-code.md`, `implemented` runs even when `gate review-code` fails.
- **claude-statusline-arithmetic-hardening**: `render_ship` checks `stage_index` and `total_stages` for plain digits in normal mode too, not only with `--banner`. The same check covers every other state or runbook value used in arithmetic. Output for valid states stays byte-identical.
- **fixture-start-record-atomicity**: when `append_fixture` fails in `cmd_start`, the process, container or compose project that was just started is torn down, and the command exits non-zero.
- **preserve-path-containment-guard** (runbook half only): `do_locate` in `spex-runbook-status.py` rejects a spec dir that resolves outside the repository. The `spex-finish-preserve-specs.sh` half is part of PR #75.

### 2. Verification record and commit reminder

- **fingerprint-algorithm-version**: the record stores the algorithm version. A mismatch reads as `stale`.
- **fingerprint-file-mode**: the fingerprint includes the file mode, so `chmod +x` invalidates a pass. Existing records and runbook fingerprints show as stale once. This ships together with the algorithm version, so there is only one such change.
- **hook-project-script-fallback**: `pretool-gate.py` and `verify-gate.sh` no longer run a project-provided `spex-verify-record.sh`. A missing plugin copy means "not verified".
- **hook-commit-target-cwd**: both hooks resolve the checkout from `git -C <dir>` or a leading `cd <dir> &&`. Anything they cannot parse keeps today's behavior.
- **verify-record-forgeable**: when finish uses a recorded pass, it prints when, at which commit and for which feature it was recorded. Preventing forged records is left to brainstorm #46.
- **test-record-survives-clear**: a test pins that the record survives `/speckit-spex-clear` and state cleanup.
- **submit-embedded-state-on-failure**: the submit command documents that `.specify/.spex-state` stays after a failure so that a retry can continue.

### 3. Walkthrough runbook

- **statusline-python-per-render**: the status line reads the walkthrough status without starting Python on every render.
- **shared-frontmatter-parser**: both parsers carry a comment that names `serialize_frontmatter` as the format owner, and one test runs both against the same runbook. No shared module, because of the whole-file script sync.
- **runbook-version-unused**: keep the field and mark it in the code as a forward-compatibility marker without a reader.

### 4. Worktree repair

- **custom-branch-repair-gap**: finalize and adopt in the main checkout match the prepared worktree's planned branch, so an exact `--branch` name can be repaired too.

### 5. Evolve and converge

- **operationalize-converge-hook-skip**: the implement run that evolve starts sets a concrete marker that the review-code hook checks, and review-code refuses to re-enter itself.
- **anchor-persistence-model-matcher**: the `Persistence model:` line counts only as a line of its own, not inside prose or code.

### 6. Docs and shared text

- **readme-flowchart-closeout**: the README flowchart shows finish and submit after the implementation PR and after ship.
- **shared-harness-token-fragments**: the Codex and OpenCode progress tokens take their common text from one place. The command line of `spex-adapt-commands.sh` stays the same, because the new `spex-harnesses.sh` calls it.

### 7. Last: items that build on the multi-harness change

Commit 95e01b2 on local `main` makes init and setup keep every installed harness (Claude Code, Codex, OpenCode). It added `spex-harnesses.sh` and `tests/test_multi_harness.sh` and changed `spex-init.sh`, `setup.yml`, both init skills, `Makefile`, README, CHANGELOG and both help files. The items below touch the same places. They build on that commit and must keep its behavior: `tests/test_multi_harness.sh` has to pass after each of them. "The change" below means this commit. They still come last, one commit per item, so each is easy to drop.

- **apply-before-persist-window**: the git extension check runs before the extension selection is applied, so a refused setup leaves the previous selection in place. Applies to `setup.yml`, `install_extensions` in `spex-init.sh` and the Step 2 block of the init skill. Overlap: the change adds a `render` step right after the git check in the last two. Rendering stays after apply.
- **legacy-init-path-errors**: the legacy fast path in `spex-init.sh` reports every `install_extensions` failure and does not print `READY` after one. Still needed: the change adds one more way for `install_extensions` to fail (rendering), which the fast path would hide too.
- **scripts-via-interpreter**: `setup.yml` calls `spex-setup-profile.py` and `configure-codex-project.py` through `python3`, and no longer tests them for the executable bit. The change already covers the adapter script, so that part is dropped here.
- **repository-source-trust**: `$cc-spex-init` no longer picks `./spex` on its own. It uses the bundled source unless `SPEX_SOURCE` is set, so working on cc-spex itself needs `SPEX_SOURCE=./spex`. When `./spex` looks like a spex source and `SPEX_SOURCE` is unset, bootstrap prints a one-line hint. Overlap: the Codex init skill, the README paragraph about the spex source, and `test_cc_spex_codex_plugin.sh`.
- **single-source-the-two-help-files**: `spex/docs/help.md` is the source, and `make sync-scripts` copies it to `spex/extensions/spex/docs/help.md`. `sync-scripts-check` covers the pair. Overlap: the change adds the same paragraph to both files, so it must still be there afterwards.
- **per-user-codex-progress-decline**: the docs say that a "no" is stored in `.specify/spex.json` and applies to the whole team. Overlap: help file and Codex init skill.
- **aggregate-test-target-in-ci**: `make test` runs every `tests/test_*` suite except `test_marketplace_install.sh` (it uninstalls the real plugin), and `make release` depends on it. Suites are found by file name, so `test_multi_harness.sh` is included without another edit. They run one after the other by default; running them in parallel is opt-in. `test_workflow_setup.sh` took 587 s in a parallel run on 2026-12-22, so its cases can also be run in separate parts. Overlap: the `.PHONY` line of the `Makefile`.
- **CHANGELOG**: all entries of this feature go into one last commit, because the change edits the same Unreleased section.

### Inbox cleanup

- Remove the 26 entries above when they are done.
- Remove **id-less-supersede-in-contract-and-converge-guidance**. It is already fixed: contract section 4 and the evolve guidance both name the ID-less form since 8be8b8c.
- For **preserve-path-containment-guard**, keep a short note until PR #75 is merged.

### Constraints

- Scripts are edited in `spex/scripts/` and copied with `make sync-scripts`.
- Every behavior change gets a test in the matching suite.
- README and help files change in the same commits as the behavior. The CHANGELOG follows in the last commit (group 7).
- Run at most one full test suite at a time. The machine is shared with other sessions.
- Never run `test_marketplace_install.sh`, `make test-install` or `make release`.

## Left out

| Entry | Reason |
|---|---|
| preserve-detach-error-handling | PR #75 rewrites `spex-finish-preserve-specs.sh` and covers it |
| permission-presets-in-script | PR #66 rewrites `spex-permissions.sh` and both callers |
| settings-write-concurrency | same file, PR #66 |
| settings-check-then-act | same file, PR #66 |
| single-selection-orchestrator | refactors `setup.yml`, `spex-init.sh` and the init skill, which PRs #66 and #76 change |
| upstream-hook-priority-order | needs an answer from spec-kit upstream |

Not from deep review, unchanged in the inbox: github-issue-brainstorm-flow, deep-review-trigger-hardening, parallel-ship-stage0-state-collision, codex-claude-shared-worktrees, finish-worktree-awareness, extension-skill-resources, workflow-step-reasoning-effort.

Also left out: `spex-init.sh --refresh` and `--update` ignoring the declared harness. The multi-harness change (95e01b2) fixes it.

## Answered Questions

Roland's answers from 2026-12-22, passed on by the coordinator session:

- The five findings that overlap with PRs #66, #75 and #76 stay with those PRs.
- Existing verification records and walkthroughs may show as stale once after the fingerprint change.
- `$cc-spex-init` requires an explicit `SPEX_SOURCE=./spex`.
- The harness fix for `--refresh` and `--update` is not part of this run.
