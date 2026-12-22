# Script Contracts

## `spex-verify-record.sh`

- `check` returns the existing JSON plus `head` and `fingerprint_version` (as recorded, `null` when missing).
- `describe` prints one line for a verified record and exits 0: `Recorded <verified_at> at commit <head> for <feature>.` Missing values print as `unknown`. In any other state it prints nothing and exits 1.

Finish prints, when it accepts a recorded pass:

```text
Verification already passed for this code.
Recorded 2026-12-22T13:18:15Z at commit 95e01b2 for specs/063-idea-inbox-hardening.
```

## `spex-runbook-status.sh`

- `fingerprint-version` prints the algorithm version (`2`).
- `locate <spec-dir> [--create]` exits 1 with `locate: <spec-dir> is outside the project` when the resolved path is not inside the resolved project root. Nothing is created. The project root is the git top level, or the current directory outside of git.

## `spex-runbook-fixture.sh start`

When recording fails: the fixture is stopped, then checked. A fixture that is no longer running counts as stopped, also when it had already exited. Stderr says `start: could not record fixture '<name>'; it was stopped again`, exit 1. When stopping fails too: `start: fixture '<name>' is still running and not recorded; stop it with: <teardown>`.

## `spex-flow-state.sh nested-implement <begin|active|end>`

- `begin`: writes the marker, no output, exit 0.
- `active`: exit 0 when active, and prints `Review skipped: evolve is running an implementation inside a code review. If that run was interrupted, clear the marker with /speckit-spex-clear or: bash <path of this script> nested-implement end`. Exit 1 without output otherwise.
- `end`: removes the marker, exit 0, also when there is none.

## `spex/scripts/hooks/shared/commit_target.py <session-dir>`

Reads the command from stdin. Prints exactly three lines and exits 0: kind, directory (empty unless `target`), `stages` as `true` or `false`.

| Command (session in `/p`) | kind | directory |
|---|---|---|
| `git commit -m x` | session | |
| `git -C ../wt commit -m x` | target | top level of `/wt` |
| `git -C a -C b commit` | target | top level of `/p/a/b` |
| `cd "/my dir" && git add -A && git commit` | target, stages | top level of `/my dir` |
| `cd a && git -C b commit` | target | top level of `/p/a/b` |
| `cd a && cd b && git commit` | session | |
| `cd "$X" && git commit` | session | |
| `git -C "$X" commit` | none | |
| `git -C /missing commit` | none | |
| `echo "git commit"` | session (as today) | |
| `git status` | none | |
| `git commit-graph write` | none | |
| `git commit -C HEAD` | session (`-C` after `commit` is an option of commit) | |

## `spex-ensure-git-extension.sh <comma-separated selection>`

Exit 0 when the selection has no `spex-worktrees`, or when `git` is or could be enabled (prints `Enabled git extension (required by spex-worktrees for branch creation)` when it changed something). Exit 1 with `ERROR: spex-worktrees requires the spec-kit git extension` and the fixes otherwise. Changes nothing but the `git` extension.

## `spex-detach-config.sh discard-unchanged`

Deletes the saved configuration copy when it is identical to the current configuration file. Keeps it otherwise. Exit 0 in both cases and when there is no copy.

## `spex-worktree.sh finalize | adopt`

In the main checkout only, on a branch with a worktree prepared for exactly that name: hand back the state, remove the unused worktree, move the branch into a new one. `finalize` prints `WORKTREE_ADOPTED`, `adopt` prints `WORKTREE_CREATED`. With changes in the prepared worktree: `WORKTREE_SKIPPED reason=prepared-worktree-exists`, nothing changes.

## `spex-persistence-model.sh [constitution-file]`

Prints one of `flow-back`, `flow-forward`, `living-spec`, `not-declared`. Default file: `.specify/memory/constitution.md`. Exit 0 always, also when the file is missing.

## `bootstrap.sh` and `codex-progress.sh`

Source order: `SPEX_SOURCE`, then the bundled tree. When `./spex/setup.yml` and `./spex/extensions/spex` exist and `SPEX_SOURCE` is unset, `bootstrap.sh` prints on stderr: `NOTE: ./spex looks like a Spex source but is not used. To set up from it, run again with SPEX_SOURCE=./spex.` The note is not printed when the bundled source is that same directory.

## `tests/run-suites.sh [-j N] [--list] [name ...]`

- `--list` prints the suites, one per line, and runs nothing.
- `name` is a suite file name with or without `tests/` and extension. An unknown name exits 2. `test_marketplace_install` is refused with exit 2.
- Prints one line per suite (`PASS|FAIL <name> <seconds>s`), the output of each failed suite, and a summary with the names of the failed ones. Exit 1 when any failed.
- `make test [JOBS=N]` runs all of them.

## `tests/test_workflow_setup.sh [--list-parts | part ...]`

No argument runs all parts in order. An unknown part exits 2.
