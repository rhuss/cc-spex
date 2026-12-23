# Code Review: Idea Inbox Hardening

**Spec:** specs/063-idea-inbox-hardening/spec.md
**Date:** 2026-12-22
**Reviewer:** Claude (speckit-spex-gates-review-code)
**Review base:** 95e01b2

## Compliance Summary

**Overall Score: 100%** after the fixes of this review (97% before: FR-015 was not met for unknown step results)

- Functional Requirements: 35/35
- Acceptance Scenarios: 28/28
- Edge Cases: 16/16
- Success Criteria: 7/7
- Spec-declared constants: none (the spec has no `## Constants` section)

## Functional Requirements

| Requirement | Implementation | Status |
|-------------|----------------|--------|
| FR-001 implemented update always runs | `{ gate ... \|\| true; implemented; }` in review-code.md and deep-review.run.md | Compliant |
| FR-002 only plain numbers in calculations | spex-ship-statusline.sh `is_num`, `state_fields`, `read_runbook` | Compliant |
| FR-003 unchanged output for valid states | baseline in tests/fixtures/statusline-063 | Compliant |
| FR-004 no unrecorded fixture | spex-runbook-fixture.sh `append_fixture`, `teardown_fixture`, `still_running` | Compliant |
| FR-005 locate stays inside the project | spex-runbook-status.py `inside_project`, also for the scratch folder since this review | Compliant |
| FR-006 algorithm version in the record | spex-verify-record.sh `fingerprint_version` | Compliant |
| FR-007 executable bit in the fingerprint | spex-runbook-status.py `fingerprint`, `_modes_are_stable` | Compliant |
| FR-008 no verification script of the project | pretool-gate.py `_verify_record_script`, verify-gate.sh `RECORD`; git settings since this review | Compliant |
| FR-009 the target of the commit decides | hooks/shared/commit_target.py | Compliant |
| FR-010 both hooks give the same answer | shared parser, same git settings and hint text, tests run every case through both | Compliant |
| FR-011 finish names the recorded pass | spex-verify-record.sh `describe`, finish.md | Compliant |
| FR-012 record survives cleanup | test_verify_record.sh, test_command_texts.sh | Compliant |
| FR-013 submit explains the state file | submit.md, Phase 1 | Compliant |
| FR-014 no Python in the status line | `read_runbook` in awk | Compliant |
| FR-015 one header rule | all three readers, test_runbook_readers.sh | Compliant (fixed in 518044c) |
| FR-016 version field explained | comment in `do_init` | Compliant |
| FR-017 exact branch names can be repaired | spex-worktree.sh `prepared_for_exact_branch`, `finalize_from_main`, `adopt_impl` | Compliant (repeatable since f93ac41) |
| FR-018 other branches stay alone | same functions | Compliant |
| FR-019 marker of the nested run | spex-flow-state.sh `nested-implement`, evolve.md | Compliant |
| FR-020 nested reviews are skipped | guard section in both review commands | Compliant |
| FR-021 the marker expires | `nested_active`; `--clear` removes it too since this review | Compliant |
| FR-022 persistence model by script | spex-persistence-model.sh | Compliant |
| FR-023 flowchart with submit and finish | README.md | Compliant |
| FR-024 shared progress text stored once | adapters/shared-fragments.json, spex-adapt-commands.sh | Compliant |
| FR-025 git check before anything changes | spex-ensure-git-extension.sh in setup.yml, spex-init.sh and the init skill | Compliant |
| FR-026 a failed extension is a failure | spex-init.sh `install_extensions`, `restore_after_failed_setup` | Compliant |
| FR-027 no executable bit needed | `python3 ...` in setup.yml | Compliant |
| FR-028 `./spex` only on request | bootstrap.sh, codex-progress.sh | Compliant |
| FR-029 one help file | Makefile `sync-scripts`, `sync-scripts-check` | Compliant |
| FR-030 declined progress applies to everyone | cc-spex-init SKILL.md, help.md, README.md | Compliant |
| FR-031 one command for all suites | tests/run-suites.sh, `make test`, `make release` | Compliant |
| FR-032 parts of the slowest suite | test_workflow_setup.sh `--list-parts` | Compliant |
| FR-033 multi-harness behavior kept | test_multi_harness.sh | Compliant |
| FR-034 README, help and CHANGELOG | see note below | Compliant |
| FR-035 inbox cleaned up | brainstorm/idea-inbox.md | Compliant |

**Note on FR-034:** the CHANGELOG entries are in one separate commit (a27e69c). The review fixes came after it, and 8b091ef extends two of the entries. FR-034 wants the entries last, so that a merge with PR #60 stays easy. When the branch is merged, look at both commits.

**Success criteria:** SC-007 rests on the full run at 0f805e2 (33 suites) and on the runs after the fixes, which cover all 33 suites again.

## Extra Features (Not in Spec)

- `spex-verify-record.sh describe` and `fingerprint-version` in the runbook script: the mechanism of FR-011 and FR-006.
- `reason` in the output of `spex-verify-record.sh check`, and a hint in the commit reminder about records of another spex version. Added in this review, because a project that was not refreshed after an update would get the reminder again and again.
- `spex-detach-config.sh discard-unchanged`: needed so that a refused setup leaves no saved copy.

All of them serve a requirement. No scope creep was found.

## Spec Evolution Candidates

- FR-008 could say that the hooks also ignore programs in the git configuration of the target directory. The code does it now, the spec names only the verification script.
- FR-005 could name the scratch folder and the runbook next to the spec directory.

## Deep Review Report

**Gate:** PASS (after fix round 2)

| Severity | Found | Fixed | Remaining |
|----------|-------|-------|-----------|
| Critical | 0 | 0 | 0 |
| Important | 7 | 7 | 0 |
| Minor | 28 | 24 | 4 |
| Notable | 8 | 1 | 7 |

| Agent | Found | Fixed | Remaining | Status |
|-------|-------|-------|-----------|--------|
| Correctness | 7 | 5 | 2 Notable | completed |
| Architecture & Idioms | 10 | 7 | 1 Minor, 2 Notable | completed |
| Security | 5 | 2 | 3 Notable | completed |
| Production Readiness | 8 | 4 | 2 Minor, 2 Notable | completed |
| Test Quality | 6 | 5 | 1 Minor | completed |
| Goal Alignment | 0 | 0 | 0 | skipped (no PR found) |
| Re-review (rounds 1 and 2) | 12 | 12 | 0 | completed |
| CodeRabbit, Copilot, Codex (external) | 0 | 0 | 0 | skipped (`--no-external`) |
| Test Suite (regression) | 0 | 0 | 0 | passed |

These are raw counts per reviewer. The severity table is after deduplication. Details are in review-findings.md.

**MVP:** Architecture & Idioms (10 findings). The most severe one came from the security reviewer.

**Key fixes:**

1. The commit hooks no longer start a program from the git configuration of the directory that a command names (security).
2. A failed move of a misplaced branch can be repeated, and keeps its feature (correctness, production readiness).
3. Stopping `make test` stops the running suites (production readiness).
4. The commit reminder says when a project has to be refreshed after a spex update (production readiness).
5. `/spex:init` fails when a disabled extension, or a new spex-detach, stays enabled (correctness).
6. All readers of the runbook header follow the same rule again (correctness, architecture).
7. The order of the git check in the init command has a test (test quality).

**Remaining (Minor):**

- `$cc-spex-init` does not disable extensions again after a failed install (spex/codex/skills/cc-spex-init/scripts/bootstrap.sh:162). Older than this feature, FR-026 names the init script only. In the inbox.
- A signal between the start and the record of a fixture leaks it (spex/scripts/spex-runbook-fixture.sh:153).
- The ensure action reads the marker file by itself (speckit.spex-worktrees.manage.md:216).
- A failed rendering has no test of its own for `--refresh`, `--update` and the step in setup.yml (tests/test_init_worktrees_git.sh:461).

**Notable observations:** 7, captured in brainstorm/idea-inbox.md.

**Post-fix spec coverage:** 35/35 requirements verified.

**Tests after the fixes:** all 33 suites passed, one at a time, spread over the fix rounds (table in review-findings.md). After the review, `make test JOBS=1` ran as a whole on 71357ee, the last commit with code before the merge: 33 suites passed, 0 failed.

**Merge of origin/main (PR #60), 2026-12-23:** `make test JOBS=1` on the merge commit aa671b6: 34 suites passed, 0 failed (`test_config_booleans` is new). A separate review of the merge found nothing lost or duplicated and no requirement contradicted. Its points about wording are fixed, the rest is in brainstorm/idea-inbox.md. `make sync-scripts-check` passed.
