# Traceability: Idea Inbox Hardening

Every inbox name with its requirement, the test that fails without the change, and the commit (SC-001). "Text" marks a check of a command text, which counts for the requirements that SC-001 lists.

| Inbox name | Requirement | Test | Commit |
|---|---|---|---|
| flow-state-unconditional-update | FR-001 | `test_command_texts.sh`: the code blocks run with a failing `gate` | ffb3e4a |
| claude-statusline-arithmetic-hardening | FR-002, FR-003 | `test_ship_statusline.sh`: tampered values, baseline in `fixtures/statusline-063/` | ffb3e4a |
| fixture-start-record-atomicity | FR-004 | `test_runbook_fixture.sh`: fixtures that cannot be recorded, damaged state file | ffb3e4a, 4f4c55c |
| preserve-path-containment-guard (runbook half) | FR-005 | `test_runbook_status.sh`: locate stays inside the project | ffb3e4a |
| fingerprint-algorithm-version | FR-006 | `test_verify_record.sh`: fingerprint algorithm version, run that began with an older one | 216b328 |
| fingerprint-file-mode | FR-007 | `test_runbook_status.sh`, `test_verify_record.sh`: mode changes | 216b328 |
| hook-project-script-fallback | FR-008 | `test_verify_gate.sh`: a script of the project is never run | 216b328 |
| hook-commit-target-cwd | FR-009, FR-010 | `test_commit_target.py`, `test_verify_gate.sh`: every case through both hooks | 216b328, 4f4c55c, a263472 |
| verify-record-forgeable | FR-011 | `test_verify_record.sh`: describe; `test_command_texts.sh` (text) | 216b328 |
| test-record-survives-clear | FR-012 | `test_verify_record.sh`, `test_command_texts.sh` | 216b328 |
| submit-embedded-state-on-failure | FR-013 | `test_command_texts.sh` (text) | 216b328 |
| statusline-python-per-render | FR-014 | `test_ship_statusline.sh`: stubs for `python3`, `python` and `py` | 16e33d9, a263472 |
| shared-frontmatter-parser | FR-015 | `test_runbook_readers.sh` | 16e33d9 |
| runbook-version-unused | FR-016 | none, a comment only (no behavior changed) | 16e33d9 |
| custom-branch-repair-gap | FR-017, FR-018 | `test_worktree.sh`: exact branch names; `test_command_texts.sh` | 2f9c75c |
| operationalize-converge-hook-skip | FR-019, FR-020, FR-021 | `test_flow_state.sh`, `test_ship_state.sh`, `test_worktree.sh`; `test_command_texts.sh` (guard blocks run, text) | 632f371 |
| anchor-persistence-model-matcher | FR-022 | `test_persistence_model.sh` | 632f371, a263472 |
| readme-flowchart-closeout | FR-023 | `test_command_texts.sh`: nodes and edges | a0d154b |
| shared-harness-token-fragments | FR-024 | `test_adapt_ship_progress.sh`: byte comparison, fragments | a0d154b |
| apply-before-persist-window | FR-025 | `test_init_worktrees_git.sh`, `test_workflow_setup.sh` (git-refusal), `test_detach_config_preserve.sh` | 20c0ede |
| legacy-init-path-errors | FR-026 | `test_init_worktrees_git.sh`: five init paths; `test_workflow_setup.sh` (failed-extension); `test_init_detach.sh`: failed restore | 94f78d5, 7ed470a |
| scripts-via-interpreter | FR-027 | `test_workflow_setup.sh` (no-executable-bits) | 110404c |
| repository-source-trust | FR-028 | `test_cc_spex_codex_plugin.sh` | 8f0b4c0 |
| single-source-the-two-help-files | FR-029 | `test_command_texts.sh`: identical files, failing check | d31fecc |
| per-user-codex-progress-decline | FR-030 | `test_command_texts.sh` (text) | df5636c |
| aggregate-test-target-in-ci (local half) | FR-031, FR-032 | `test_run_suites.sh`; the `PASS` lines of `test_workflow_setup.sh` compared before and after the split | 508a598 |

FR-033 (multi-harness behavior): `test_multi_harness.sh` passed after every item of group 7. FR-034 and FR-035 are the documentation and the inbox of this branch.

## Existing tests whose asserted behavior changed

| Test | Change | Reason |
|---|---|---|
| `test_verify_record.sh`, helper `unseeded_fp` | The expected hash input has the file mode | FR-007 |
| `test_cc_spex_codex_plugin.sh`, "./spex takes precedence" | Reversed: `./spex` is used only with `SPEX_SOURCE` | FR-028 |
| `test_cc_spex_codex_plugin.sh`, git check in `setup.yml` | Reads the error text from `spex-ensure-git-extension.sh` | FR-025 |

The stub `specify` in `test_init_worktrees_git.sh` learned `version`, a failing `add` and the detach configuration. Its old cases are unchanged.

## Full test run

2026-12-22 at 0f805e2 on macOS, `make test JOBS=1`: 33 suites passed, 0 failed, about 20 minutes. These are the 28 safe suites from 95e01b2 (SC-007) and 5 new ones: `test_command_texts`, `test_commit_target`, `test_persistence_model`, `test_run_suites` and `test_runbook_readers`. `make sync-scripts-check` passed. The suites have not been run on Linux.

## Fixes of the code review

The review of the finished branch changed more code. The commits belong to these inbox names:

| Commit | Inbox names |
|---|---|
| f93ac41, 6168261, c3680c1 | custom-branch-repair-gap |
| 2188d3c | aggregate-test-target-in-ci |
| 8b091ef, cd991e3 | hook-project-script-fallback, hook-commit-target-cwd, fingerprint-algorithm-version |
| 48733e0, 942d9b8 | legacy-init-path-errors, apply-before-persist-window, operationalize-converge-hook-skip |
| 518044c, a96b976 | shared-frontmatter-parser, preserve-path-containment-guard, fixture-start-record-atomicity |

Details are in REVIEW-CODE.md and review-findings.md.

2026-12-23 at aa671b6, after the merge of origin/main (PR #60): 34 suites passed, 0 failed. The additional suite is `test_config_booleans`.
