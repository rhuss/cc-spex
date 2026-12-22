# Research: Idea Inbox Hardening

Every decision below was checked against the code at 95e01b2.

## R1. Status line reads the runbook without Python (FR-002, FR-014, FR-015)

- **Decision**: a shell function in `spex-ship-statusline.sh` reads the header with one `awk` call and returns status, total and pending count. It looks for `RUNBOOK.md`, then `.walkthrough/RUNBOOK.md`, like `resolve_runbook`.
- **Rationale**: the segment needs three values from a flat `key: value` header. `awk` is already used in spex and starts in a few milliseconds.
- **Rules it has to share with the Python readers**: the first line is `---`; the header ends at the next line that starts with `---`; blank lines are skipped; every other line matches `^[A-Za-z0-9_]+:`; the keys `status`, `mode`, `steps_total`, `step_results` exist; `steps_total` is `0` or has no leading zero and at most 6 digits; a trailing carriage return is dropped, because Python's text mode does that too; when a key appears twice, the last one wins; spaces around a value are removed before it is checked; the file is read byte by byte (`LC_ALL=C` in `awk`, `errors="surrogateescape"` in Python, for reading and for writing), so invalid UTF-8 never crashes a reader and `step`, `mode` and `reset` write the body back byte for byte.
- **Added during the implementation**: the status line also hides the segment when `step_results` holds an entry that is not a known result, or more open steps than steps (FR-002: a count that cannot be right is not shown). The header itself stays valid for the other readers. `init` and `steps` refuse a step count outside 0 to 999999, so they cannot write a header that no reader accepts.
- **Alternatives**: a cache keyed by file time (still needs Python once, plus cache cleanup); `jq` (cannot parse the header without the same amount of code).

## R2. Per-field number checks (FR-002, FR-003)

- **Decision**: one helper `is_num <value> <max-digits>` (accepts `0` or `[1-9][0-9]*`). `render_ship` checks index and total with 2 digits, `total >= 1` and `index <= total`, in all modes. `render_watch` checks the timeout with 6 digits and only drops the timeout warning when it is invalid. The walkthrough reader does its own check (R1).
- **Rationale**: the banner check already exists for ship. `$((...))` evaluates `a[$(cmd)]`, `[ ... -ge ... ]` does not, so only arithmetic inputs need the check.
- **Missing values**: `jq`'s `//` defaults (8 stages, 30 minutes) stay as they are.

## R3. Fingerprint version (FR-006, FR-007)

- **Decision**: `FINGERPRINT_VERSION = 2` in `spex-runbook-status.py`, printed by a new subcommand `fingerprint-version`. The hash input per file becomes `<mode> <sha> <path>`. `spex-verify-record.sh` stores the number as `fingerprint_version` and compares it before it compares the fingerprint. The record's `version` stays 1.
- **Rationale**: `cmd_check` calls any other `version` unreadable, in old copies too. `git ls-tree` already prints the mode, so no extra git call is needed.
- **`core.fileMode=false`**: git then reports modes from the index, and `code_tree()` switches between a copied and an empty index, so the mode is not stable. In that case the mode is left out of the hash input.
- **Added during the implementation**: `begin` stores the algorithm version in the second line of the start file, and `record` refuses a start file with another or no version. With `core.fileMode=false` both algorithms give the same fingerprint, so the fingerprint alone would not notice an update during a run.
- **Consequence**: after a plugin update without a project refresh, the project's old writer produces records without the field, and the hook reports them as stale. That is the safe direction, and `/spex:init --refresh` ends it.

## R4. Which checkout does a commit target? (FR-008 to FR-010)

- **Decision**: one Python helper, `spex/scripts/hooks/shared/commit_target.py`. `pretool-gate.py` imports it. `verify-gate.sh` runs it through `python-resolve.sh`, but only for commands that contain both `git` and `commit`.
- **Rationale**: quoting, spaces and command chains cannot be parsed reliably in POSIX `sh`. Two implementations of the parser would drift, which FR-010 forbids.
- **How it parses**: `shlex` with `commenters=''` and newline as a punctuation character (the defaults would swallow newlines and everything after `#`) splits the command into segments at `&&`, `||`, `;`, `|`, `&` and newlines. In each segment it finds a `git` word, skips git's global options and collects `-C` values.
- **Added during the implementation**: here document bodies and shell comments are removed before the command is parsed. Both are text, and an apostrophe in them would count as an open quote.
- **Fallbacks**: if `shlex` cannot parse the command, or finds no commit although today's pattern matches, the result is the session's directory. If a `-C` value holds `$`, a backtick or a glob, or if `--git-dir` or `--work-tree` is used, the result is "no reminder". Without Python, `verify-gate.sh` keeps today's check for plain `git commit`. When the result is `session` because the command could not be parsed, `stages` comes from today's two patterns. `git commit-graph` and `git commit-tree` are not commits in either hook.
- **Alternatives**: calling `verify-gate.sh` from `pretool-gate.py` (loses the process-group timeout that exists there).

## R5. Nested implementation marker (FR-019 to FR-021)

- **Decision**: a file `.specify/.spex-nested-state` that holds the start time in epoch seconds, managed by `spex-flow-state.sh nested-implement begin|active|end`.
- **Rationale**: the script is already installed in the spex, gates and deep-review extensions. The main state file does not fit: evolve can run without one, and `spex-ship-state.py` rewrites it as a whole on every stage change. The file name matches the `/.*-state*` pattern that `spex-worktree.sh` excludes when it copies the configuration, so the marker never reaches another worktree.
- **Clearing**: `nested-implement end`, `spex-flow-state.sh cleanup` and `/speckit-spex-clear` remove it.
- **Ship must not lose its review**: `spex-ship-state.py create` removes the marker next to the state file. Ship clears it in its `--resume` steps and right before stage 7. `spex-ship-state.py resume` does not clear it: the prompt hook calls that on every reply to a paused pipeline, and clearing there would restart the nested review. Ship treats a "Review skipped" answer in stage 7 as "not reviewed": it clears the marker and runs the stage again. Without this, a pipeline that is interrupted during evolve and resumed within 2 hours would finish without a review.

## R6. Git extension check before reinstalling (FR-025)

- **Decision**: a new script `spex-ensure-git-extension.sh <selection>` holds the check, the attempt to enable or add the extension, and the error text. `setup.yml` calls it after `init-project` and before `snapshot-before-install`. `spex-init.sh` calls it at the start of `install_extensions`. The init skill calls it before `spex-apply-extensions.sh`.
- **Rationale**: the same check exists three times today, in the wrong place. On a first setup the check cannot run before `specify init`, because there is no project yet.
- **Without a declaration**: `spex-init.sh` passes `spex-worktrees` when the registry has it enabled or does not know it yet (it would then be installed as enabled).
- **Saved spex-detach configuration**: a refusal now happens before `install-ext-spex-detach` restores the saved copy. `spex-detach-config.sh save` keeps an old copy when the current file equals the template, so a user who resets the file to the template after a refusal would get the old one back. On refusal, `setup.yml` and `spex-init.sh` call a new subcommand `spex-detach-config.sh discard-unchanged`, which deletes the saved copy when it is identical to the current file. `spex-ensure-git-extension.sh` itself changes nothing but the `git` extension.
- **Step id**: the `setup.yml` step keeps the id `enforce-git-extension`, because `test_workflow_setup.sh` and `spex-setup-report.sh` refer to it.
- **Fast path**: it recognizes a refusal through the registry, which no longer works when the check runs before the install. It has to stop on every non-zero result of `install_extensions` and print the captured output. This part of FR-026 therefore belongs to the same commit.
- **Fourth place**: `spex-apply-extensions.sh` enables git as well and points to a later check in its comment and warning. The text changes, the behavior stays.

## R7. A failed extension in `spex-init.sh` (FR-026)

- **Decision**: `install_extensions` keeps going, applies the selection without the extensions that failed to install, renders, and then returns 1. Every caller stops with the error. The fast path prints the captured output on failure.
- **Default init path**: without flags, `spex-init.sh` runs `setup.yml`, which stops at the failed `install-ext-*` step. After a failed run, `spex-init.sh` compares the registry with `.specify/extensions/.registry.before` and disables every optional extension that was disabled or absent there. Then it removes the snapshot and exits with the workflow's code. `spex-init.sh` deletes an old snapshot before it starts the workflow, so one from an earlier failed run is never applied. When there is no registry yet (first setup), the snapshot step records that, so everything outside the selection is disabled after a failure. The extension report of a successful first setup must not change.
- **Rationale**: `spex-apply-extensions.sh` refuses a selection with a missing extension before it changes anything, so passing the full selection would leave re-added extensions enabled.

## R8. Shared text for harness tokens (FR-024)

- **Decision**: `spex/scripts/adapters/shared-fragments.json` maps fragment names to text. A token value in a `command-map.json` may contain `{shared:<name>}`. `spex-adapt-commands.sh` expands it when it reads the tokens. An unknown name is an error.
- **Rationale**: the command line stays the same because the adapters directory is already an argument. The file is optional, so the test fixtures with their own adapters keep working.

## R9. Persistence model reader (FR-022)

- **Decision**: a script `spex-persistence-model.sh [constitution]` in the core extension prints `flow-back`, `flow-forward`, `living-spec` or `not-declared`. Evolve calls it.
- **Rationale**: the rule is only prose today, so it cannot be tested (Constitution VII).

## R10. One command for all suites (FR-031, FR-032)

- **Decision**: `tests/run-suites.sh [-j N] [--list] [name ...]` finds `tests/test_*.sh` and `tests/test_*.py`. `make test` calls it with `JOBS` (default 1). `test_workflow_setup.sh` becomes a list of named parts and gets `--list-parts` and part names as arguments. With `-j` above 1, the runner schedules the parts separately.
- **Rationale**: the suite takes about 10 minutes and dominates any parallel run. The name `run-suites.sh` does not match the pattern, so the runner does not find itself.
- **Excluded**: `test_marketplace_install.sh`, by a fixed name in the runner. `make test-install` still runs it.

## R11. One source for the help text (FR-029)

- **Decision**: `spex/docs/help.md` is the source. `make sync-scripts` copies it to `spex/extensions/spex/docs/help.md`, and `make sync-scripts-check` compares the two.
- **Content check**: lines that exist only in the extension copy are compared with the current commands before they are dropped. The copy still mentions commands that moved to cc-review, so most of its extra lines are outdated.

## R12. Exact branch names in finalize and adopt (FR-017, FR-018)

- **Decision**: a helper `prepared_for_exact_branch <branch>` looks up the prepared worktree markers. `cmd_finalize` and `cmd_adopt` go to `finalize_from_main` when it finds one. `adopt_impl` skips its name check in that case.
- **Guard**: this route is taken only in the main checkout. Inside the worktree prepared for the branch, `adopt` answers `WORKTREE_READY` (today it answers `WORKTREE_SKIPPED` for a name like `my-topic`). Every other case inside a linked worktree stays as today. The guard is needed because `finalize_from_main` ends in `git worktree remove --force`.
- **Caller**: the `ensure` action in `speckit.spex-worktrees.manage.md` skips branch names that do not follow the pattern, and stops when a worktree path contains the branch name. Both rules need the exception for a worktree prepared under exactly that name.
- **Rationale**: the hand-over logic, with its checks for unused worktrees and two states, already exists in `finalize_from_main`.
