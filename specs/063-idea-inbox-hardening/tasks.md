# Tasks: Idea Inbox Hardening

**Input**: Design documents from `/specs/063-idea-inbox-hardening/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/scripts.md, quickstart.md

**Tests**: Required (SC-001: every changed behavior has a test that fails without the change). Write the test first and see it fail.

**Organization**: One phase per user story. The order follows the groups of the plan: items that build on the multi-harness change (95e01b2) come last. User story 6 is therefore split over two phases.

## Rules for every task

- Edit canonical scripts in `spex/scripts/` only, then run `make sync-scripts`. Never edit the copies in `spex/extensions/*/scripts/` by hand.
- Run only the suites of the scripts you touched. Never run the whole set before T052. Never run two suites at once.
- Never run `tests/test_marketplace_install.sh`, `make test-install`, `make install`, `make reinstall`, `make uninstall` or `make release`.
- Never push, and never write to GitHub.
- Commit after each group, or after each item in phases 8 and 9. The commit body lists the inbox names it closes. No AI attribution trailers.
- Do not use em dashes or en dashes in new prose.

## Phase 1: Setup

- [X] T001 Record the baseline: save the status line output for every state in `tests/test_ship_statusline.sh` (ship: all stages and statuses; flow with runbooks in each status; watch; banner) with the script at 95e01b2 into `tests/fixtures/statusline-063/`, together with the generator script `tests/fixtures/statusline-063/generate.sh`. The watch line depends on the current time, so the generator and the comparison put a `date` stub with a fixed time on the PATH.
- [X] T002 Create `tests/test_command_texts.sh` with the helper functions for text checks of command files and docs. It starts with one check that passes today (each command file in `spex/extensions/*/commands/` has a frontmatter block).

---

## Phase 2: Foundational

None. The shared fingerprint change belongs to phase 4, because FR-006 and FR-007 have to ship in one commit.


---

## Phase 3: User Story 2 - Bad state never runs code or leaks resources (P1, group 1)

**Goal**: damaged or tampered state is harmless, fixtures do not leak, runbook paths stay inside the project.

**Independent Test**: prepared state files, runbooks and paths; check output, exit code and side effects.

- [X] T003 [US2] Add tests to `tests/test_ship_statusline.sh`: for ship index and count and for the watch timeout, the values `a[$(touch FILE)]`, `08`, `-1`, `1+1` and an oversized number run nothing, print no error text, and hide only the segment named in FR-002. Valid: timeout 120, PR 1234. The cases for runbook step counts follow in T020 and T022, because the status line gets them from Python until then. Missing count and missing timeout keep their defaults. All baseline outputs of T001 stay byte-identical (FR-003).
- [X] T004 [US2] Implement `is_num` and the per-field checks in `spex/scripts/spex-ship-statusline.sh` (FR-002, research R2). Replace the banner-only check with the shared one without changing the banner output.
- [X] T005 [US2] Add tests to `tests/test_runbook_fixture.sh` for a fixture that starts but cannot be recorded (make the scratch directory read-only after the start through a stub, not a corrupt state file), for process, container (stub `podman`) and compose; for a teardown that fails (stub `podman stop` fails and the container is still running); for a fixture that had already exited, also a `--rm` container that is gone; and for a container command without an id.
- [X] T006 [US2] Implement the teardown on a failed record in `cmd_start` of `spex/scripts/spex-runbook-fixture.sh` with the messages from contracts/scripts.md (FR-004). Reuse the stop logic without needing a record in the state file. `stop_one` hides every error, so check afterwards whether the fixture is still running.
- [X] T007 [P] [US2] Reject spec directories outside the project in `do_locate` of `spex/scripts/spex-runbook-status.py` (FR-005). Tests in `tests/test_runbook_status.sh`: `../x`, an absolute path elsewhere, a symlink inside the project that points outside, and an accepted project that is itself reached through a symlink. Nothing is created on rejection.
- [X] T008 [P] [US2] In `spex/extensions/spex-deep-review/commands/speckit.spex-deep-review.run.md` (Step 10) and `spex/extensions/spex-gates/commands/speckit.spex-gates.review-code.md` ("Update Flow State"), run `implemented` whether or not `gate review-code` succeeded, and still skip both when the script is missing (FR-001). Test in `tests/test_command_texts.sh`: extract the block, run it with a stub script whose `gate` call fails, and check that `implemented` was called.
- [X] T009 [US2] Run `make sync-scripts`, the suites `test_ship_statusline`, `test_runbook_fixture`, `test_runbook_status`, `test_command_texts`, and commit group 1.

**Checkpoint**: group 1 is complete and testable alone.

---

## Phase 4: User Story 1 - A recorded verification can be trusted (P1, group 2)

**Goal**: a record is accepted only for exactly the verified code, its use is visible, and the reminder looks at the right checkout.

**Independent Test**: record a pass, change content, mode or version; commit from another checkout.

- [X] T010 [US1] Extend `spex-runbook-status.py` in `spex/scripts/` with `FINGERPRINT_VERSION = 2`, the subcommand `fingerprint-version`, and file modes in the fingerprint input (FR-007, research R3). Tests in `tests/test_runbook_status.sh`: the version is printed; `chmod +x` on a tracked file changes the fingerprint; undoing it restores the old value; a content change still changes it; with `core.fileMode=false` the result is the same with a copied and with an empty index. Do not commit this alone: it ships with T011.
- [X] T011 [US1] Extend `spex/scripts/spex-verify-record.sh` (FR-006, FR-011): write `fingerprint_version` (data-model.md `Verification record.fingerprint_version`), report `stale` when it is missing or different, return `head` and `fingerprint_version` from `check`, and add `describe`. Keep data-model.md `Verification record.version` as it is. Tests in `tests/test_verify_record.sh`: an old record without the field, a different version with the same fingerprint, a mode change, a run that began with the old algorithm (start file with an old fingerprint) is not recorded, `describe` with all values, with missing values, and for a stale record.
- [X] T012 [US1] Add the FR-012 test to `tests/test_verify_record.sh`: apply the exclude patterns of `configure_git_exclude`, record a pass, then create, change and remove `.specify/.spex-state`, run `spex-init.sh --clear` and `spex-flow-state.sh cleanup`, and check that the record is still `verified`. In `tests/test_command_texts.sh`, check that `speckit.spex.clear.md` removes nothing in the git directory.
- [X] T013 [P] [US1] Write `tests/test_commit_target.py`: a table test with every row of the contract, plus `git -c k=v commit`, `git --no-pager commit`, `git --git-dir=x commit`, `git commit -C HEAD`, `git commit-graph write`, `git add -A # note` followed by a newline and `git commit`, `rtk git commit`, quoted and escaped paths with spaces, `~`, a heredoc commit message that contains `cd x &&` or `git commit`, unbalanced quotes, two commits in one command, `git -C a add . && git commit` (does not stage for the session's checkout), `commit -am`, `commit --all`.
- [X] T014 [US1] Implement `spex/scripts/hooks/shared/commit_target.py` (FR-009, research R4, contract, data-model.md `Commit target.kind`, `Commit target.dir`, `Commit target.stages`). It is importable and runnable.
- [X] T015 [US1] Extend `tests/test_verify_gate.sh` first, before the hooks change: a commit into a worktree from the main checkout with `git -C` and with `cd ... &&` (verified there: no reminder; not verified there: reminder with that worktree's feature); `cd src && git commit` still reminds; a missing target and a target without `.specify` do not; a project copy of the record script is not run (stub that writes a file) and the code counts as not verified. Run every case through both hooks and compare the answers.
- [X] T016 [US1] Use `commit_target.py` in `spex/scripts/hooks/pretool-gate.py` and `spex/scripts/hooks/shared/verify-gate.sh` for branch, feature, changed files and record (FR-009, FR-010), and drop the project fallback for `spex-verify-record.sh` in both (FR-008). `verify-gate.sh` starts Python only for commands with `git` and `commit`, and keeps today's check when no Python is available. A failing helper must never block or crash the hook.
- [X] T017 [P] [US1] In `spex/extensions/spex/commands/speckit.spex.finish.md`, print the `describe` line below `Verification already passed for this code.` (FR-011). In `spex/extensions/spex/commands/speckit.spex.submit.md`, say that `.specify/.spex-state` stays when submit stops after verification, why, and how to remove it (FR-013). Text checks in `tests/test_command_texts.sh`.
- [X] T018 [US1] Update the commit reminder and finish paragraphs in `README.md` and `spex/docs/help.md` where they describe this behavior.
- [X] T019 [US1] Run `make sync-scripts`, the suites `test_verify_record`, `test_commit_target`, `test_verify_gate`, `test_context_hook`, `test_command_texts`, and commit group 2.

**Checkpoint**: both P1 stories are complete.

---

## Phase 5: User Story 3 - Cheap status line, consistent runbook format (P2, group 3)

**Goal**: no Python per refresh; every reader applies the same rule.

**Independent Test**: render with a `python3` stub that logs calls; compare with the baseline.

- [X] T020 [US3] Write `tests/test_runbook_readers.sh`: one table of headers (valid: drafted, in progress, passed, failed, stale, 100 steps, CRLF, blank lines, a duplicate key where the last one wins, spaces around the number, invalid UTF-8 in the header and in the body; invalid: no header, missing key, line without a colon, `08`, `+3`, `1_0`, `-1`, empty `steps_total`, seven digits) run through the status command, the checker and the status line. All three must agree on valid or invalid and on the step count (FR-015, data-model.md `Runbook header.steps_total`).
- [X] T021 [US3] Read and write runbooks with `errors="surrogateescape"` (test in `tests/test_runbook_status.sh`: `step` keeps invalid bytes in the body). Apply the common rule in `spex/scripts/spex-runbook-status.py` and `spex/scripts/spex-runbook-check.py`, and name `serialize_frontmatter` as the format owner in a comment in every reader (FR-015). Mark `runbook_version` where it is written as a forward-compatibility field without a reader (FR-016).
- [X] T022 [US3] Replace the `spex-runbook-status.sh show` call in `render_flow` of `spex/scripts/spex-ship-statusline.sh` with the `awk` reader (FR-014, research R1). Tests in `tests/test_ship_statusline.sh`: no Python process in ship, flow and watch mode (stubs for `python3`, `python`, `py` that log); a tampered or oversized `steps_total` or `step_results` runs nothing and hides only the walkthrough segment; 100 steps are shown; the runbook in `.walkthrough/` is found; all baseline outputs of T001 stay byte-identical.
- [X] T023 [US3] Run `make sync-scripts`, the suites `test_runbook_readers`, `test_runbook_status`, `test_runbook_check`, `test_ship_statusline`, and commit group 3.

---

## Phase 6: User Story 5 - Repair and evolve do not get stuck or loop (P2, groups 4 and 5)

**Goal**: exact branch names can be repaired; nested reviews are skipped, real ones never.

**Independent Test**: temporary repositories for the worktree cases; the marker script for the guard.

- [X] T024 [US5] Add tests to `tests/test_worktree.sh`: prepare with `--branch my-topic`, check that branch out in the main checkout, then `finalize` and, separately, `adopt`: both move the branch and hand back the state. The same for `adopt` with a branch that follows the pattern. A prepared worktree with changes: nothing changes. An unrelated branch without a prepared worktree: nothing changes. A provisional `.pending-*` worktree does not change `adopt`. `adopt` run inside the prepared worktree answers `WORKTREE_READY` and removes nothing.
- [X] T025 [US5] Implement it in `spex/scripts/spex-worktree.sh` (FR-017, FR-018, research R12) for the main checkout only. Update the finalize, adopt and ensure sections in `spex/extensions/spex-worktrees/commands/speckit.spex-worktrees.manage.md`: ensure must not skip or stop on a branch with a worktree prepared for exactly that name. Text check in `tests/test_command_texts.sh`.
- [X] T026 [US5] Run `make sync-scripts`, the suites `test_worktree`, `test_init_worktrees_git` and `test_command_texts`, and commit group 4.
- [X] T027 [P] [US5] Add tests to `tests/test_flow_state.sh` for `nested-implement`: begin, active, end; every row of the table in data-model.md for `Nested implementation marker`; `cleanup` removes it; ship and flow state files stay untouched. In `tests/test_worktree.sh`, check that `prepare` does not copy the marker.
- [X] T028 [US5] Implement `nested-implement begin|active|end` in `spex/scripts/spex-flow-state.sh` (FR-019, FR-021) and remove the marker in `spex/extensions/spex/commands/speckit.spex.clear.md`.
- [X] T029 [US5] Use the marker in the command texts: `speckit.spex.evolve.md` (begin before and end after the implementation run that starts from a code review, also when it fails), `speckit.spex-gates.review-code.md` and `speckit.spex-deep-review.run.md` (check it before any other step, so no flow state changes and no gate passes; print the message and stop) (FR-019, FR-020). Text checks in `tests/test_command_texts.sh`, including the position of the check before the first flow state call.
- [X] T030 [US5] Keep ship from finishing without a review: remove the marker in `create` of `spex/scripts/spex-ship-state.py`, and in `spex/extensions/spex/commands/speckit.spex.ship.md` clear it in the `--resume` steps and before stage 7 and treat a "Review skipped" answer as not reviewed (clear and run the stage again, within the retry limit). Tests in `tests/test_ship_state.sh` (a fresh marker is gone after `create`; a plain `resume`, as the prompt hook calls it, keeps it) and `tests/test_command_texts.sh`.
- [X] T031 [P] [US5] Write `tests/test_persistence_model.sh` and `spex/scripts/spex-persistence-model.sh` (FR-022, research R9): each model in all spellings the evolve text allows today; list marker and emphasis; a mention in prose, in inline code and in a fenced block before the real line; an unrecognized first value; no line; no file; this repository's own constitution gives `flow-back`. Add it to `SCRIPTS_spex` in the `Makefile` and call it from `speckit.spex.evolve.md`.
- [X] T032 [US5] Run `make sync-scripts`, the suites `test_flow_state`, `test_ship_state`, `test_persistence_model`, `test_command_texts`, `test_worktree`, and commit group 5.

---

## Phase 7: User Story 6, part 1 - Docs and shared text (P3, group 6)

- [X] T033 [P] [US6] Update the workflow flowchart in `README.md` (FR-023): from the finished implementation and from ship, submit leads to a pull request and finish lands the code. Check in `tests/test_command_texts.sh` that both commands are nodes with incoming edges.
- [X] T034 [US6] Save the current expanded `ship-progress` section (not the whole ship command) for Codex and OpenCode as fixtures in `tests/fixtures/ship-progress/` and add a byte comparison to `tests/test_adapt_ship_progress.sh` (FR-024). It must pass before and after T035.
- [X] T035 [US6] Move the common text to `spex/scripts/adapters/shared-fragments.json` and expand `{shared:<name>}` in `spex/scripts/spex-adapt-commands.sh` (research R8). Tests: an unknown fragment is an error; an adapters directory without the file still works.
- [X] T036 [US6] Run the suites `test_adapt_ship_progress`, `test_command_texts` and `test_multi_harness`, and commit group 6.

---

## Phase 8: User Story 4 - Setup fails cleanly and only runs trusted sources (P2, group 7)

**Goal**: a refused or failed setup changes nothing silently; no repository can replace the setup code.

**Independent Test**: temporary projects with a missing git extension, an extension that cannot be installed, scripts without executable bits and a look-alike `./spex`.

One commit per item. After each: `tests/test_multi_harness.sh` (FR-033) plus the suites named in the task.

- [X] T037 [US4] Write the tests for T038 first, in `tests/test_init_worktrees_git.sh` and `tests/test_workflow_setup.sh`: after a refusal the registry's enabled set and `.specify/spex.json` are unchanged and no `specify extension remove` was called; a first setup with a working git extension still succeeds; after a refusal the user resets the spex-detach configuration to the template, and the next run keeps the template; on the legacy fast path, a declaration that adds `spex-worktrees` while the registry has it disabled prints the git error and not `READY`.
- [X] T038 [US4] Write `spex/scripts/spex-ensure-git-extension.sh` (FR-025, research R6, contract) and call it in `spex/setup.yml` after `init-project` and before `snapshot-before-install` (moving the step `enforce-git-extension` there), at the start of `install_extensions` in `spex/scripts/spex-init.sh`, and before `spex-apply-extensions.sh` in the Step 2 block of `spex/skills/init/SKILL.md`. Keep the step id `enforce-git-extension` and the wording of the error, and keep it visible through `spex-setup-report.sh`. In the same change: the fast path stops on every non-zero result of `install_extensions` and prints its output; a refusal calls the new `spex-detach-config.sh discard-unchanged` from `setup.yml` and `spex-init.sh`; the comment and warning in `spex/scripts/spex-apply-extensions.sh` name the new script; the text check in `tests/test_cc_spex_codex_plugin.sh` (around line 384) reads the new script. Run `test_init_worktrees_git`, `test_init_detach`, `test_cc_spex_codex_plugin`, `test_workflow_setup` and `test_detach_config_preserve`. Commit `apply-before-persist-window`.
- [X] T039 [US4] Make every init path of `spex/scripts/spex-init.sh` fail when one extension cannot be installed or rendered (FR-026, research R7): the rest of the selection, or the earlier disabled state, is still applied, the error is shown, and neither `READY` nor `RESTART_REQUIRED` is printed. This includes the default path through `setup.yml`: after a failed workflow run, `spex-init.sh` restores the earlier disabled state from `.specify/extensions/.registry.before`. Tests with a `specify` stub in `tests/test_init_worktrees_git.sh` for the fast path, `--refresh`, `--update` and the slow path, and in `tests/test_workflow_setup.sh` for the default path with a middle extension that fails to install: with an existing registry, on a first setup without one, and with an old snapshot from an earlier failed run. Also run `test_init_detach`. Commit `legacy-init-path-errors`.
- [X] T040 [US4] Call `spex-setup-profile.py` and `configure-codex-project.py` through `python3` in `spex/setup.yml`, and test for a readable file instead of the executable bit (FR-027). Check all other script calls in the file as well. Test in `tests/test_workflow_setup.sh`: a source copy whose scripts have no executable bit completes setup. Commit `scripts-via-interpreter`.
- [X] T041 [US4] Stop using `./spex` without `SPEX_SOURCE` in `spex/codex/skills/cc-spex-init/scripts/bootstrap.sh` and `codex-progress.sh`, and print the note from the contract (FR-028). Update the skill text `spex/codex/skills/cc-spex-init/SKILL.md`, the README paragraph on the spex source, and `spex/docs/help.md`. Tests in `tests/test_cc_spex_codex_plugin.sh`: look-alike directory without and with `SPEX_SOURCE`, for both scripts; no note when the bundled source is `./spex` itself. The existing test around line 224 asserts the old behavior and has to be reversed. Commit `repository-source-trust`.

---

## Phase 9: User Story 6, part 2 - One place to check and document (P3, group 7)

One commit per item. After each: `tests/test_multi_harness.sh`.

- [X] T042 [US6] Compare `spex/docs/help.md` with `spex/extensions/spex/docs/help.md` line by line and move lines that exist only in the extension copy and are still correct into `spex/docs/help.md` (FR-029, research R11). List what was dropped and why in the commit body.
- [X] T043 [US6] Add the help file to `sync-scripts` and `sync-scripts-check` in the `Makefile`, and sync it. Test in `tests/test_command_texts.sh`: the two files are identical, and the check fails and names the file when they differ (in a temporary copy). Commit `single-source-the-two-help-files`.
- [X] T044 [US6] Say in `spex/codex/skills/cc-spex-init/SKILL.md` and `spex/docs/help.md` that a declined progress display is stored in `.specify/spex.json` and applies to everyone in the project, and how to undo it (FR-030). Text check in `tests/test_command_texts.sh`. Commit `per-user-codex-progress-decline`.
- [ ] T045 [US6] Turn `tests/test_workflow_setup.sh` into named parts with `--list-parts` and part arguments (FR-032). Save the list of `PASS` lines before and after and compare them: a run without arguments and the sum of all single parts must both give the same list.
- [ ] T046 [US6] Write `tests/run-suites.sh` (FR-031, contract) and `tests/test_run_suites.sh`, which tests it with a temporary directory of small fake suites: discovery by name, one at a time by default, `-j`, `--list`, unknown name, refusal of the marketplace suite, a failing suite, the summary, and parts.
- [ ] T047 [US6] Add `make test` (with `JOBS`) to the `Makefile`, add it to the `release` prerequisites before `test-install`, and describe it in `README.md`, `TESTING.md` and `make help`. Commit `aggregate-test-target-in-ci`.

---

## Phase 10: Close-out

- [ ] T048 Check README and `spex/docs/help.md` against every user-visible change (FR-034) and fix gaps.
- [ ] T049 Update `brainstorm/idea-inbox.md` (FR-035): remove the 26 entries and `id-less-supersede-in-contract-and-converge-guidance`; shorten `preserve-path-containment-guard` to the half that PR #75 covers; shorten `aggregate-test-target-in-ci` to "run the suites in GitHub CI"; add `opencode-gate-script-lookup`. Commit.
- [ ] T050 Check SC-001: list every inbox name with its requirement, test and commit in `specs/063-idea-inbox-hardening/traceability.md`. Fix gaps.
- [ ] T051 Walk through `specs/063-idea-inbox-hardening/quickstart.md` sections 1 to 3 in a temporary directory.
- [ ] T052 Run `make sync-scripts-check` and `make test` once (JOBS=1), fix what fails with narrow runs, record the result in `specs/063-idea-inbox-hardening/traceability.md`, and commit it.
- [ ] T053 Add the CHANGELOG entries in `CHANGELOG.md` under Unreleased as the last commit of the implementation (FR-034).

---

## Dependencies & Execution Order

- T001 before T003, T004 and T022. T002 before every task that uses `tests/test_command_texts.sh`.
- T010 and T011 are committed together. T011 before T016 and T017. T013 before T014 before T015 before T016.
- T020 before T021 before T022.
- T024 to T026 are independent of T027 to T032. T028 before T029 and T030.
- Phases 8 and 9 come after phases 3 to 7. T037 before T038 before T039. T042 before T043 before T044. T045 before T046 before T047.
- Phase 10 runs in order, after everything else.

### Parallel opportunities

Tasks marked [P] touch different files and can be prepared side by side, for example T007 and T008, T013 and T017, T031 and T027. Test runs stay sequential.

## Implementation Strategy

The first shippable part is phases 1 to 4: both P1 stories. Each later phase adds one story and can be dropped without breaking the earlier ones. In phases 8 and 9 each commit can be reverted on its own.
