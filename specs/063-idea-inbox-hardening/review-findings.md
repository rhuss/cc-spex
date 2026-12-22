# Deep Review Findings

**Date:** 2026-12-22
**Branch:** 063-idea-inbox-hardening
**Review base:** 95e01b2 (fixes: 0eaf425..HEAD)
**Rounds:** 2
**Gate Outcome:** PASS
**Invocation:** quality-gate (ship pipeline)

## Summary

| Severity | Found | Fixed | Remaining |
|----------|-------|-------|-----------|
| Critical | 0 | 0 | 0 |
| Important | 7 | 7 | 0 |
| Minor | 28 | 24 | 4 |
| Notable | 8 | 1 | 7 |
| **Total** | **43** | **32** | **11** |

**Agents completed:** 5/6 (Goal Alignment skipped: no PR found). Three more passes reviewed the fix diffs: two after round 1 (correctness and production, then security, architecture and tests), one after round 2 (all perspectives).
**Agents failed:** none
**External tools:** none (`--no-external`)

Counts are after deduplication. The reviewers reported 48 findings, 5 of them twice or more.

## Important Findings

### FINDING-1: a failed move of an exact branch name could not be repeated

- **Severity:** Important
- **Confidence:** 95
- **File:** spex/scripts/spex-worktree.sh (`finalize_from_main`, `adopt_impl`)
- **Category:** correctness
- **Source:** correctness (also reported by: production readiness)
- **Round found:** 1
- **Resolution:** fixed (round 1, f93ac41)

**What is wrong:** finalize and adopt removed the prepared worktree, and the marker with it, before the spec commit and the switch to the default branch. Both can fail (commit hook, conflict).

**Why this matters:** the marker is the only sign that `my-topic` is a branch of spex. The next attempt answered `WORKTREE_SKIPPED reason=not-on-a-feature-branch`. This is the dead end that FR-017 is meant to remove.

**How it was resolved:** the worktree is removed only after the commit and the switch went well. A failed removal puts the states and the branch back. Tests let a commit hook, a conflict and a locked worktree fail, then repeat the command.

### FINDING-2: stopping the suite runner left the suites running

- **Severity:** Important
- **Confidence:** 92
- **File:** tests/run-suites.sh (`stop_all`, `run_unit`)
- **Category:** production-readiness
- **Source:** production readiness (also reported by: correctness)
- **Round found:** 1
- **Resolution:** fixed (round 1, 2188d3c)

**What is wrong:** the signal reached only the subshells. The suites below them went on as orphans.

**Why this matters:** after an interrupted `make test`, a second run works next to the first one, against the rule of one suite at a time (FR-031).

**How it was resolved:** every unit has its own process group, and the runner stops the group, with TERM first and KILL after 5 seconds. A test checks that the suite and its child are gone.

### FINDING-3: the commit hooks ran a program from the git configuration of the target

- **Severity:** Important
- **Confidence:** 95
- **File:** spex/scripts/hooks/pretool-gate.py, spex/scripts/hooks/shared/verify-gate.sh
- **Category:** security
- **Source:** security
- **Round found:** 1
- **Resolution:** fixed (round 1, 8b091ef; hardened in round 2, cd991e3)

**What is wrong:** since FR-009 the hooks run git in the directory that the command names, before the user approves the command. A cloned repository can contain a plain directory laid out like a bare repository, with a `core.fsmonitor` program in its configuration. `git -C lib commit` then started that program from the hook.

**Why this matters:** code of a cloned repository runs without the user asking, which FR-008 forbids for the verification script.

**How it was resolved:** both hooks pass `safe.bareRepository=explicit`, `core.fsmonitor=false` and `core.hooksPath=/dev/null` to every git call, and keep the settings of the caller. Tests build such a directory and a real checkout with a file system monitor and a git hook.

**What stays possible:** a directory with a real `.git` directory, for example from an unpacked archive, can define a clean filter that `git add` runs. `git clone` cannot create one. The session's own checkout has had the same property before this feature.

### FINDING-4: after a spex update, every new verification counted as stale

- **Severity:** Important
- **Confidence:** 82
- **File:** spex/scripts/hooks/shared/verify-gate.sh, spex/scripts/hooks/pretool-gate.py, spex/scripts/spex-verify-record.sh
- **Category:** production-readiness
- **Source:** production readiness
- **Round found:** 1
- **Resolution:** fixed (round 1, 8b091ef)

**What is wrong:** the hook uses the record script of the plugin, verify uses the copy in the project. Until the project is refreshed, the old copy writes records without an algorithm version, and the hook rejects each of them.

**Why this matters:** the reminder came back right after a successful verify and advised another one, which cannot help.

**How it was resolved:** `check` returns `reason: "fingerprint-version"`, and both hooks then add that the project has to be refreshed first (`/spex:init --refresh`). Help and CHANGELOG say the same.

### FINDING-5: no test for the order in the init command

- **Severity:** Important
- **Confidence:** 90
- **File:** spex/skills/init/SKILL.md, tests/test_command_texts.sh
- **Category:** test-quality
- **Source:** test quality
- **Round found:** 1
- **Resolution:** fixed (round 1, 48733e0)

**What is wrong:** FR-025 and SC-005 name the init command, but swapping the git check and the apply step in its code block failed no test.

**Why this matters:** SC-001 asks for a test that fails without the change.

**How it was resolved:** the test extracts the block, runs it with a `specify` stub that has no git extension, and compares the registry. It fails when the two lines are swapped.

### FINDING-6: a repeated move could name another feature

- **Severity:** Important
- **Confidence:** 85
- **File:** spex/scripts/spex-worktree.sh (`adopt_impl`)
- **Category:** correctness
- **Source:** re-review of round 1
- **Round found:** 2
- **Resolution:** fixed (round 2, 6168261)

**What is wrong:** in a project that tracks `.specify/feature.json`, the pointer was reset before the steps that can fail. The repeated move then read the pointer of an earlier feature.

**Why this matters:** the new worktree and its state named the wrong feature, and the command reported success.

**How it was resolved:** both failure paths write the pointer back. Tests track the file and repeat the move.

### FINDING-7: a new spex-detach that cannot be disabled was only a warning

- **Severity:** Important
- **Confidence:** 80
- **File:** spex/scripts/spex-init.sh (`install_extensions`)
- **Category:** correctness
- **Source:** re-review of round 1
- **Round found:** 2
- **Resolution:** fixed (round 2, 942d9b8)

**What is wrong:** without a declaration, a refresh that installs spex-detach for the first time and cannot disable it reported success, with stealth mode on.

**Why this matters:** `specs/` and `brainstorm/` disappear from git although nobody asked for that. FR-026 forbids extensions that stay enabled by accident.

**How it was resolved:** it is an error with exit code 1 now, and nothing is hidden. A test covers it.

## Minor Findings, Fixed

| # | File | Finding | Source | Commit |
|---|------|---------|--------|--------|
| 8 | spex-ship-statusline.sh | Deviation from FR-015: the status line rejected headers with unknown step results, the other two readers accept them | correctness, architecture | 518044c |
| 9 | commit_target.py | Quoted `[`, `*`, `?`, `{`, `~` and `$` in a path were treated as unexpanded | correctness | 8b091ef |
| 10 | spex-init.sh | A disabled extension that could not be disabled again was only a warning | correctness | 48733e0 |
| 11 | spex-init.sh, spex-flow-state.sh | `--clear` left the nested implementation marker, and nothing named the places that remove it | architecture | 48733e0 |
| 12 | spex-init.sh | The message after a failed detach restore said that the selection was not applied | architecture | 48733e0 |
| 13 | spex-init.sh | Second hand-written list of the extensions | architecture | 48733e0 |
| 14 | pretool-gate.py | The fallback pattern for `commit -a` differed from the other two | architecture | 8b091ef |
| 15 | speckit.spex-gates.verify.md | `RECORD_EXIT=1` was explained with one of its two reasons | architecture | 8b091ef |
| 16 | speckit.spex.flow-state.md | "All commands are silent" did not match `gate` and `nested-implement active` | architecture | 48733e0 |
| 17 | spex-runbook-status.py | `locate` accepted a `.walkthrough` or `RUNBOOK.md` symlink that leaves the project | security | 518044c |
| 18 | verify-gate.sh | `sed 's/\r$//'` is not portable | production readiness | 8b091ef |
| 19 | test_ship_statusline.sh | No test for 3-digit counts and for a chained status line with an invalid value | test quality | 518044c |
| 20 | test_worktree.sh | No test for two worktrees prepared for the same name | test quality | f93ac41 |
| 21 | test_command_texts.sh | The developer's git configuration could break the suite | test quality | 48733e0 |
| 22 | test_run_suites.sh | `make test`, the release dependency and the list of parts were not tested | test quality | 2188d3c |
| 23 | pretool-gate.py, verify-gate.sh | With the monitor off, `git status` rewrote the user's index | re-review of round 1 | cd991e3 |
| 24 | spex-runbook-status.py | Symlinks one level below `.walkthrough` were not checked | re-review of round 1 | a96b976 |
| 25 | pretool-gate.py, verify-gate.sh | git before 2.38 does not know `safe.bareRepository` and still ran git hooks | re-review of round 1 | cd991e3 |
| 26 | spex-worktree.sh | No way forward was named when `git worktree add` fails | re-review of round 1 | 6168261 |
| 27 | test_init_detach.sh | No test for finding 10 | re-review of round 1 | 942d9b8 |
| 28 | test_worktree.sh | No test for a prepared worktree that cannot be removed | re-review of round 1 | 6168261 |
| 29 | test_verify_gate.sh | No test with git settings in the caller's environment | re-review of round 1 | cd991e3 |
| 30 | spex-worktree.sh | The printed steps did not set the feature pointer | re-review of round 2 | c3680c1 |
| 31 | test_worktree.sh | The locked worktree test did not track `feature.json` | re-review of round 2 | c3680c1 |

## Remaining Findings

None of these blocks the gate.

### FINDING-32: a failed `$cc-spex-init` does not disable extensions again (Minor)

- **File:** spex/codex/skills/cc-spex-init/scripts/bootstrap.sh:162
- **Source:** production readiness (also reported by: correctness, architecture)
- **Why it stays:** FR-026 names the init script only, and the problem is older than this feature. The restore function has to move into a script of its own first. In the idea inbox.

### FINDING-33: a signal during the start leaks a fixture (Minor, partly fixed)

- **File:** spex/scripts/spex-runbook-fixture.sh:153
- **Source:** production readiness
- **Why it stays:** the first half is fixed: a compose project that starts only in part is reported with the command that stops it (518044c). A signal between start and record still leaves a fixture without a record. The window is a few milliseconds for processes, and FR-004 does not name signals.

### FINDING-34: the ensure action reads the marker file by itself (Minor)

- **File:** spex/extensions/spex-worktrees/commands/speckit.spex-worktrees.manage.md:216
- **Source:** architecture
- **Why it stays:** it gives the right answer for all markers of this version, and `tests/test_command_texts.sh` runs the block. A subcommand of `spex-worktree.sh` would be cleaner but is a new interface.

### FINDING-35: a failed rendering is not tested on every init path (Minor)

- **File:** tests/test_init_worktrees_git.sh:461
- **Source:** test quality
- **Why it stays:** the fast, slow and first-setup paths are tested. `--refresh` and `--update` share the function and the exit code check, which the install failures cover. Only the step in setup.yml has no test of its own.

## Notable Observations

| # | File | Observation | Source |
|---|------|-------------|--------|
| N1 | spex/setup.yml:465 | `persist-request` reports success although `persist` failed | correctness |
| N2 | spex/scripts/spex-ship-statusline.sh:213 | Flow mode reads its state fields in another way than ship and watch mode | architecture |
| N3 | spex/scripts/spex-ship-statusline.sh:53 | The status line runs `.claude/.spex-previous-statusline`, which a repository can bring along | security |
| N4 | spex/scripts/spex-runbook-fixture.sh:76 | `pid` and `id` from `fixtures.json` are used without a check (`-1`, `--all`) | security |
| N5 | spex/scripts/spex-ship-statusline.sh:405 | The stage name is part of a printf format string | security |
| N6 | spex/scripts/adapters/codex/pretool-gate.py:48 | The adapters allow 5 seconds for the whole gate and stay silent after that, Claude Code reminds | production readiness |
| N7 | spex/scripts/spex-runbook-fixture.sh:208 | `stop` records `stopped` even when the fixture still runs | production readiness |

The problems behind all seven are older than this feature. They are in `brainstorm/idea-inbox.md`. The eighth one, about the state handover in `spex-worktree.sh`, was settled in round 2.

## Post-Fix Spec Coverage

The fix loop removed code in `spex-worktree.sh`, `spex-ship-statusline.sh`, `spex-init.sh` and `pretool-gate.py`. All 35 requirements were checked again after it, and none was dropped. The table is in REVIEW-CODE.md.

## Test Suite Results

The suites of the changed files ran with `tests/run-suites.sh`, one at a time. `make test` was not run as a whole in this stage.

| Round | Suites | Failures | Status |
|-------|--------|----------|--------|
| 1 | command_texts, commit_target, runbook_readers, runbook_status, runbook_fixture, run_suites, flow_state, verify_record, verify_gate, ship_statusline, worktree, init_worktrees_git, init_detach, detach_config_preserve, apply_extensions, ship_state, context_hook, permissions, preserve_templates, cc_spex_codex_plugin, multi_harness, runbook_check, workflow_setup | verify_gate once (a fix needed `tr`, which the test's minimal PATH does not have; changed the fix) | passed |
| 2 | runbook_status, verify_gate, init_detach, init_worktrees_git, worktree, command_texts | 0 | passed |
| final code | multi_harness, cc_spex_codex_plugin, verify_record, adapt_ship_progress, codex_progress, codex_project, finish_preserve_specs, generated_trees, persistence_model, resume_paused, runbook_clip, setup_profile, spex_detach, workflow_setup | 0 | passed |

The new tests were also run against the older scripts. Every one that covers an Important finding fails there. Together, the runs cover all 33 suites. No script changed after the last run of a suite that tests its changed part.
