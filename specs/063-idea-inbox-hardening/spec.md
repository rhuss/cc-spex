# Feature Specification: Idea Inbox Hardening

**Feature Branch**: `063-idea-inbox-hardening`

**Created**: 2026-12-22

**Status**: Draft

**Input**: User description: "Idea inbox hardening: implement the 26 in-scope deep-review findings from brainstorm/61-idea-inbox-hardening.md, grouped by the script they touch, with the items that overlap the multi-harness change (95e01b2) last."

## Overview

Earlier deep reviews left 33 small findings in `brainstorm/idea-inbox.md`. 26 of them are still open and do not collide with open contributor PRs. This feature closes them. Each finding keeps its inbox name in this spec, so a reviewer can trace it from inbox entry to requirement to commit.

"User" below means a developer who runs spex in a project. "Maintainer" means someone who works on spex itself.

## Clarifications

### Session 2026-12-22

- Q: Which reviews may the nested implementation marker suppress? → A: Only a review that starts while evolve's own implementation run is active. The marker is removed when that run ends. After an interrupted run it can suppress reviews until it is cleared or expires after 2 hours.
- Q: What does the status line show when a progress value is invalid? → A: Nothing for that segment. All other parts, a chained earlier status line included, behave as they do today for a missing value.
- Q: Which commands count as a leading `cd`? → A: Only a command that starts with `cd <literal dir> &&` and contains no other `cd`. Further commands may stand between it and `git commit`, for example `cd <dir> && git add -A && git commit`.
- Q: What happens to help text that differs between the two help files? → A: `spex/docs/help.md` is the source. A line that exists only in the other copy moves over only when it matches the current behavior.
- Q: Should the branch take in the commits that are on `origin/main` but not on local `main` (PR #60)? → A: No. The branch starts from local `main` as agreed. Edits in the files that PR #60 also changes stay small, and the report names the expected conflicts.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - A recorded verification can be trusted (Priority: P1)

A user lands a feature with `/speckit-spex-finish`. When finish relies on an earlier verification, the user sees which one it was, and that record is only accepted for exactly the code that was verified.

**Why this priority**: The verification record decides whether code lands without another check. A record that is accepted wrongly defeats the gate.

**Independent Test**: Record a pass in a test repository, then change file content, a file mode, or the algorithm version, and check the state each time. Commit from another checkout and check which checkout the reminder looked at.

**Acceptance Scenarios**:

1. **Given** a recorded pass, **When** a tracked file only gains or loses its executable bit, **Then** the record is reported as stale.
2. **Given** a record written by an older spex version, **When** it is checked, **Then** it is reported as stale, not as verified and not as an error.
3. **Given** a valid recorded pass, **When** finish skips verification because of it, **Then** finish prints the time, commit and feature of that pass.
4. **Given** the spex plugin copy of the record script is missing and the project ships its own copy, **When** the user commits in Claude Code or Codex, **Then** the project's copy is not run and the code counts as not verified.
5. **Given** a session in the main checkout, **When** the user commits into a feature worktree with `git -C <worktree> commit` or `cd <worktree> && git commit`, **Then** the reminder is decided by the worktree's branch, changes and record. (Today the `git -C` form gives no reminder at all.)
6. **Given** a recorded pass, **When** the spex state file is created and removed or cleared, **Then** the record is still valid.

---

### User Story 2 - Bad state never runs code or leaks resources (Priority: P1)

A user works in a project whose spex state file or runbook is damaged or was tampered with. The status line stays harmless, fixtures do not leak, and a runbook path cannot point outside the project.

**Why this priority**: The status line runs on every refresh without the user asking. Executing text from a state file is the most serious finding in the inbox.

**Independent Test**: Feed prepared state files, runbooks and paths to the scripts and check output, exit code and side effects.

**Acceptance Scenarios**:

1. **Given** a state file whose numeric fields hold a shell expression, **When** the status line renders in any mode, **Then** nothing is executed and the segment that depends on the value is hidden.
2. **Given** a valid state file, **When** the status line renders, **Then** its output is byte-identical to the output before this feature.
3. **Given** a fixture that starts but cannot be recorded, **When** the start command ends, **Then** the fixture is stopped again and the command fails with a message.
4. **Given** a spec directory argument that resolves outside the project, **When** the runbook location is requested, **Then** the command fails and creates nothing.
5. **Given** the review-code gate update fails, **When** the review ends, **Then** the feature is still marked as implemented.

---

### User Story 3 - The status line stays cheap and the runbook format stays consistent (Priority: P2)

A user has an active feature with a walkthrough. The status line shows its progress without starting an extra interpreter on each refresh.

**Why this priority**: It affects every refresh in every session, but it is a cost, not a defect.

**Independent Test**: Render the status line for runbooks in every state with a stub interpreter that logs its calls. Compare the output with the output before this feature.

**Acceptance Scenarios**:

1. **Given** an active feature with a runbook in any status, **When** the status line renders, **Then** the walkthrough segment is unchanged and no Python process was started for it.
2. **Given** an unreadable runbook, **When** the status line renders, **Then** the segment is hidden, as before.
3. **Given** one set of valid and invalid runbooks, **When** every runbook reader (status command, checker, status line) reads them, **Then** they agree on whether the header is valid and on the step count. (Today the checker accepts headers that the status command calls unreadable.)

---

### User Story 4 - Setup fails cleanly and only runs trusted sources (Priority: P2)

A user runs init or setup. When it is refused, the previous selection still applies. When something fails, it says so. A cloned repository cannot substitute its own setup code.

**Why this priority**: Setup runs rarely, but a half-applied setup or untrusted setup code is hard to notice.

**Independent Test**: Run setup in temporary projects with the git extension unavailable, with an extension that cannot be installed, with scripts that lost their executable bit, and with a look-alike `./spex` directory.

**Acceptance Scenarios**:

1. **Given** a selection that needs the git extension and no way to enable it, **When** setup is refused, **Then** the enabled extensions and the stored selection are the ones from before, and the setup workflow and the init script have not reinstalled any extension.
2. **Given** any init path of the init script, **When** installing or rendering an extension fails, **Then** the error is shown, the exit code is not 0, neither `READY` nor `RESTART_REQUIRED` is printed, and no extension outside the selection stays enabled.
3. **Given** the setup's Python scripts have no executable bit, **When** setup runs, **Then** it completes.
4. **Given** a repository with its own `./spex` directory, **When** the user runs `$cc-spex-init` without `SPEX_SOURCE`, **Then** the bundled source is used and one line explains how to opt in to `./spex`.
5. **Given** `SPEX_SOURCE=./spex`, **When** the maintainer runs `$cc-spex-init` in the spex repository, **Then** the repository source is used.

---

### User Story 5 - Repair and evolve flows do not get stuck or loop (Priority: P2)

A user who chose an exact branch name can repair a misplaced worktree. A user whose review leads to an evolve step does not get a second, nested review.

**Why this priority**: Both cases are rare, but the user has no clear way out of them today.

**Independent Test**: Reproduce the wrong working directory with an exact branch name in a temporary repository. Exercise the nested-review guard through its script.

**Acceptance Scenarios**:

1. **Given** a worktree prepared for the exact branch `my-topic` and that branch checked out in the main checkout, **When** finalize or adopt runs in the main checkout and the prepared worktree is unused, **Then** the branch moves into its own worktree and the main checkout returns to the default branch.
2. **Given** a branch that does not follow the feature naming pattern and has no prepared worktree, **When** finalize or adopt runs, **Then** nothing changes, as before.
3. **Given** evolve started an implementation run from inside a code review, **When** that run reaches its review hook, **Then** the review is skipped with a visible message, no gate is marked as passed, and the outer review continues.
4. **Given** a marker left behind by an interrupted evolve run, **When** a review starts after the marker is older than 2 hours or was cleared, **Then** the review runs. **When** it starts earlier, **Then** the skip message names the command that clears the marker.
5. **Given** a constitution that mentions a persistence model in prose or in a code block before the real declaration, **When** evolve reads it, **Then** only the real declaration counts.

---

### User Story 6 - Maintainers can check and document spex in one place (Priority: P3)

A maintainer runs all suites with one command, edits help text once, and sees the close-out step in the README flowchart.

**Why this priority**: It protects later changes, but users do not see it directly.

**Independent Test**: List the suites the command would run, change one help file and run the sync check, and render the flowchart.

**Acceptance Scenarios**:

1. **Given** a new suite file that follows the naming scheme, **When** the maintainer runs the test command, **Then** the suite is included without another edit.
2. **Given** the test command, **When** it runs, **Then** the suite that uninstalls the real plugin is not run, suites run one at a time, and the command fails when any suite fails.
3. **Given** the two help files differ, **When** the sync check runs, **Then** it fails and names the file.
4. **Given** the Codex and OpenCode progress instructions, **When** their common text is edited, **Then** the edit is made in one place and both outputs change.

### Edge Cases

- `08`, `-1`, `1+1` or a value above its field's range is not valid: the affected segment is hidden and no error text appears. A missing value keeps its current default (8 stages, 30 minutes).
- A watch timeout of 120 minutes, a pull request number such as 1234 and a runbook with 100 or more steps are valid.
- `git -C` with a relative path, a quoted path or a path with spaces is resolved. With several `-C` options, git's own rule applies: each is relative to the one before.
- A `cd` whose target cannot be determined (a variable, a command substitution, more than one `cd`) keeps today's behavior: the session's directory decides.
- A `git -C` whose target cannot be determined gives no reminder, as today.
- `cd src && git commit` inside a spex project still gives a reminder: the target is resolved to the top level of its checkout first.
- `cd a && git -C b commit` targets `a/b`.
- The commit target does not exist, or its checkout is not a spex project: no reminder.
- A container command that succeeds but prints no id: the start fails and says that a container may still be running, with the command that was used.
- A fixture that already exited before recording failed: teardown reports success and no error hides the original one.
- Compose fixtures are torn down with the same file they were started with.
- The spec directory is a symlink inside the project that points outside it: rejected. The project itself is reached through a symlink: accepted.
- A verification that began before an update and is recorded after it: not recorded, and verify has to run again.
- The worktree prepared for an exact branch name has changes: finalize and adopt change nothing and say where the work is, as finalize does today.
- Two worktrees are prepared for the same exact branch name: git itself prevents the branch from being checked out twice. The first matching marker decides, as today.
- `SPEX_SOURCE` points to a directory without a spex source: setup stops with today's error.

## Requirements *(mandatory)*

### Functional Requirements

**Group 1: State and shell safety**

- **FR-001** (flow-state-unconditional-update): At the end of review-code and of deep review, the "implemented" update MUST run whether or not the review-code gate update succeeded.
- **FR-002** (claude-statusline-arithmetic-hardening): The status line MUST use a value from a state file or runbook in a calculation only when it is a plain decimal number without a leading zero (except `0`) and within its field's range: ship stage index and stage count at most 2 digits, count at least 1, index not above count; watch timeout and runbook step counts at most 6 digits. A present but invalid value MUST NOT be evaluated and MUST hide the affected segment: the ship line for index and count, the walkthrough segment for step counts, and the timeout warning for the watch timeout. A missing value MUST keep its current default. Values that are only displayed, such as the pull request number, are not restricted by this rule.
- **FR-003** (claude-statusline-arithmetic-hardening): For valid state files the status line output MUST be byte-identical to the output before this feature, in ship, flow, watch and banner mode.
- **FR-004** (fixture-start-record-atomicity): When a fixture was started but cannot be recorded, the start command MUST stop exactly that fixture, print an error that names it, and exit non-zero. If stopping fails too, the message MUST contain the manual teardown command. When a container command succeeds without printing an id, the message MUST say that a container may still be running.
- **FR-005** (preserve-path-containment-guard): The runbook `locate` command MUST reject a spec directory whose resolved path is not inside the project, with a non-zero exit code and without creating anything.

**Group 2: Verification record and commit reminder**

- **FR-006** (fingerprint-algorithm-version): The verification record MUST store the version of the fingerprint algorithm in its own field, separate from the record format version, which stays unchanged. A record with a missing or different algorithm version MUST be reported as `stale`.
- **FR-007** (fingerprint-file-mode): The code fingerprint MUST change when a file's executable bit changes. When git is configured to ignore file modes (`core.fileMode=false`), the bit MUST be left out, because git reports no reliable value for it. FR-006 and FR-007 MUST ship together, so existing records and runbooks turn stale only once.
- **FR-008** (hook-project-script-fallback): The commit hooks of Claude Code and Codex, and the shared gate script, MUST NOT run a verification script that the project provides. Without the copy that is installed next to the hook, the code MUST count as not verified.
- **FR-009** (hook-commit-target-cwd): The commit reminder MUST recognize `git -C <dir> commit` and `git -C <dir> add` like the forms without `-C`. It MUST evaluate the checkout that the commit targets when the command uses `git -C <dir>`, or starts with `cd <dir> &&` and contains no other `cd`. Further commands may stand between the `cd` and the commit. With several commits in one command, the first one decides, and only a `git add` for the same checkout counts as staging for it. The target MUST be resolved to the top level of its checkout. This covers the branch, the feature, the changed files and the record. For a `cd` target that cannot be determined, the session's directory decides. For a `git -C` target that cannot be determined, there is no reminder.
- **FR-010** (hook-commit-target-cwd): The Claude Code hook and the shared gate script, which Codex and OpenCode call, MUST give the same answer for the same command and directory.
- **FR-011** (verify-record-forgeable): When finish accepts a recorded pass instead of verifying, it MUST print when the pass was recorded, at which commit, and for which feature. The record check MUST return all three. A missing value MUST be shown as unknown.
- **FR-012** (test-record-survives-clear): An automated test MUST prove that a recorded pass is still valid after the spex state file was created, changed and removed, and after both cleanup commands (`spex-init.sh --clear` and `spex-flow-state.sh cleanup`) ran. It MUST also check that the clear command's text removes nothing in the git directory.
- **FR-013** (submit-embedded-state-on-failure): The submit command's text MUST state that the spex state file stays in place when submit stops after verification, why, and how to remove it.

**Group 3: Walkthrough runbook**

- **FR-014** (statusline-python-per-render): Rendering the status line in Claude Code MUST NOT start a Python interpreter. The walkthrough segment MUST stay byte-identical for every runbook status.
- **FR-015** (shared-frontmatter-parser): All readers of the runbook header MUST apply one validity rule: every non-blank line is `key:` with an optional value, the keys `status`, `mode`, `steps_total` and `step_results` exist, and `steps_total` follows the number format of FR-002. The checker and the status command MUST change to match it. Every reader MUST name the canonical writer in a comment, and one automated test MUST run all readers against the same valid and invalid runbooks.
- **FR-016** (runbook-version-unused): The runbook version field MUST stay in the header. The code that writes it MUST say that nothing reads it yet and what it is for.

**Group 4: Worktree repair**

- **FR-017** (custom-branch-repair-gap): When finalize or adopt runs in the main checkout on a branch for which a worktree was prepared under exactly that name, whatever the name looks like, it MUST hand back the state, remove the unused prepared worktree, and move the branch into a new one, as finalize does today for branches that follow the naming pattern. When the prepared worktree has changes, it MUST change nothing and say so.
- **FR-018** (custom-branch-repair-gap): For any other branch that does not follow the naming pattern, finalize and adopt MUST change nothing. Adopt on a branch that follows the pattern MUST behave as before when no worktree was prepared for exactly that name, also when a worktree with a provisional name exists.

**Group 5: Evolve and converge**

- **FR-019** (operationalize-converge-hook-skip): The implementation run that evolve starts from inside a code review MUST be marked through a script. Evolve's instructions MUST remove the marker when that run ends, also when it fails. Expiry (FR-021) covers the case that evolve itself was interrupted.
- **FR-020** (operationalize-converge-hook-skip): While the marker is active, the review-code and deep-review commands MUST stop before any review work and before any flow state update, and print one line that says why and names the command that clears the marker. A skipped review MUST NOT mark a gate as passed.
- **FR-021** (operationalize-converge-hook-skip): The marker MUST NOT suppress a review once it is older than 2 hours, once it was cleared, or when its start time is missing or lies in the future.
- **FR-022** (anchor-persistence-model-matcher): A script MUST read the persistence model. A declaration counts only when it is the whole line, apart from a leading list marker, emphasis marks and surrounding whitespace, and only outside of code blocks. The first such line wins. When its value is not a recognized model, the result is "not declared", as today.

**Group 6: Docs and shared text**

- **FR-023** (readme-flowchart-closeout): The README workflow flowchart MUST show both ways out of a finished implementation, step by step or through ship: submit, which leads to a pull request, and finish, which lands the code.
- **FR-024** (shared-harness-token-fragments): Text that the Codex and OpenCode progress instructions have in common MUST be stored once. The rendered instructions MUST be byte-identical to the current ones, and the adaptation script's command line MUST NOT change.

**Group 7: Items that build on the multi-harness change (last, one commit each)**

- **FR-025** (apply-before-persist-window): In the setup workflow and in the init script (also with `--refresh` and `--update`), the git extension check MUST run after the selection is known and before the first extension is reinstalled. In the init command it MUST run before the selection is applied; there, "before" means the state when that step starts. A refusal MUST leave the enabled extensions and the stored selection as they were. The existing one-time cleanup of an outdated spex-detach entry in the stored selection may still happen.
- **FR-026** (legacy-init-path-errors): Every init path of the init script MUST treat a single extension that fails to install or render as a failure: show the error, exit with an error code, and not print `READY` or `RESTART_REQUIRED`. Before it exits, it MUST still apply the selection, or restore the earlier disabled state, so no extension stays enabled by accident.
- **FR-027** (scripts-via-interpreter): Setup MUST NOT depend on the executable bit of its own Python scripts.
- **FR-028** (repository-source-trust): `$cc-spex-init`, including its progress display helper, MUST use a project's `./spex` directory only when `SPEX_SOURCE` names it. When such a directory exists and `SPEX_SOURCE` is not set, init MUST use the bundled source and print one line that names the opt-in.
- **FR-029** (single-source-the-two-help-files): The two help files MUST be identical, with one of them as the source, a sync command and a check that fails when they differ. Content that exists only in the older copy and is still correct MUST be kept.
- **FR-030** (per-user-codex-progress-decline): The Codex init instructions and the help MUST say that declining the progress display is stored in the project and applies to everyone who uses it, and how to undo it.
- **FR-031** (aggregate-test-target-in-ci): One command MUST run every suite found by its file name, one at a time by default, with an option to run several at once. It MUST exclude the suite that uninstalls the real plugin, list failed suites at the end, and fail when any suite fails. The release command MUST run it first.
- **FR-032** (aggregate-test-target-in-ci): `tests/test_workflow_setup.sh`, the slowest suite, MUST offer a way to run selected parts. Running it without a selection MUST cover the same cases as today, and all parts together MUST cover the same cases as the whole suite.
- **FR-033**: The behavior of the multi-harness change MUST be kept. Its test suite MUST pass after each item of this group.

**Close-out**

- **FR-034**: README and help MUST describe every user-visible change of this feature. The CHANGELOG entries MUST be added in one separate last commit.
- **FR-035**: The 26 finished entries and the already fixed entry `id-less-supersede-in-contract-and-converge-guidance` MUST be removed from the inbox. For `preserve-path-containment-guard` and `aggregate-test-target-in-ci`, a short entry MUST remain for the part that is not covered here. One new entry MUST describe the OpenCode gap (see Out of Scope).

### Key Entities

- **Verification record**: evidence that verification passed for one code state. Holds the fingerprint, the fingerprint algorithm version, the commit, the feature and the time. Lives in the worktree's git directory.
- **Code fingerprint**: a hash over path, content and executable bit of all files outside `specs/` and `brainstorm/`. Used by verification records and runbooks.
- **Nested implementation marker**: says that evolve is running an implementation inside a code review. Has a start time and expires.
- **Prepared worktree marker**: existing data that names the branch a worktree was prepared for.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: All 26 findings can be traced from the inbox name to a requirement and to at least one commit, and every changed behavior has at least one automated test that fails without the change. For requirements that only change command text (FR-001, FR-011, FR-013, FR-019, FR-020, FR-030), a check of that text counts.
- **SC-002**: 0 commands from tampered state files or runbooks are executed by the status line in all tested modes.
- **SC-003**: For every valid state covered by the existing tests, 100% of the status line output is unchanged.
- **SC-004**: Rendering the status line for a feature with a walkthrough starts 0 Python processes, down from 1 per refresh.
- **SC-005**: After a refused setup, the list of enabled extensions is the same as before in the setup workflow, the init script and the init command.
- **SC-006**: A maintainer needs 1 command instead of 20 or more to run every safe suite.
- **SC-007**: All 28 safe suites that exist at 95e01b2 still pass, `tests/test_multi_harness.sh` included. The baseline: 27 passed at ce66926, and the 4 suites affected by 95e01b2 passed on that commit's content.

## Assumptions

- Roland decided on 2026-12-22 that existing records and walkthroughs may turn stale once, and that `$cc-spex-init` requires an explicit `SPEX_SOURCE=./spex`.
- Making a forged record impossible is not a goal. FR-011 only makes a used record visible. Brainstorm #46 covers enforcement.
- The brainstorm document stays uncommitted in the main checkout. This spec contains everything needed from it.
- The commit reminder stays a reminder. It never blocks a commit.
- Items of group 7 are committed last and separately, so each can be reverted on its own.
- Scripts are edited in `spex/scripts/` and copied to the extensions with the existing sync command.
- Local `main` and `origin/main` had diverged when this feature started: PR #60 was merged only on `origin/main`. On 2026-12-23, `origin/main` was merged into this branch. PR #60 also changes the review-code, deep-review and submit commands, the `Makefile` and the CHANGELOG, so a later merge needs care there.
- Development constraints for this run: at most one full test suite at a time, and never run `tests/test_marketplace_install.sh`, `make test-install` or `make release`.

## Out of Scope

- `preserve-detach-error-handling` and the `spex-finish-preserve-specs.sh` half of `preserve-path-containment-guard`: covered by PR #75.
- `permission-presets-in-script`, `settings-write-concurrency`, `settings-check-then-act`: PR #66 rewrites that script.
- `single-selection-orchestrator`: collides with PRs #66 and #76.
- `upstream-hook-priority-order`: waits for spec-kit.
- Running more suites in GitHub CI. Today it runs only `make test-generated-trees` and, since the merge of PR #60, `make test-config-booleans`. The other suites have not been run on Linux, and that cannot be checked without pushing.
- The way the OpenCode plugin finds its gate scripts. It looks for a `plugin_root` setting that nothing writes, then for `./spex` or `../spex` in the project. It therefore finds nothing in a normal project, and runs the repository's own scripts in a repository with a `spex/` directory. This is a new finding and goes to the inbox.
- The 7 inbox entries that are feature ideas.
