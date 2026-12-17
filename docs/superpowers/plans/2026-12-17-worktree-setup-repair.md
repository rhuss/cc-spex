# Worktree Setup Detection and Repair Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Surface and repair a manually created git worktree that silently lacks the gitignored spex setup (`.specify/extensions.yml`, templates, `.claude/settings.local.json`).

**Architecture:** Detection lives in the Claude Code UserPromptSubmit context hook (`context-hook.py`), the only surface that still fires when the project's own hooks cannot (the missing `extensions.yml` disables them). Repair is a new `repair` subcommand of `spex-worktree.sh` that runs the existing `copy_config` from the main checkout into the current linked worktree, guarded so it never overwrites an existing local setup. The warning names the manage command and, as a fallback because extension commands are gitignored too, the direct script path under the plugin root.

**Tech Stack:** Bash (POSIX-compatible, `set -euo pipefail`, `jq`), Python 3 for the hook, bash test harness in `tests/test_worktree.sh`, `unittest` in `tests/test_context_hook.py`.

**Spec:** `brainstorm/60-worktree-setup-repair.md` ([#74](https://github.com/rhuss/cc-spex/issues/74))

## Global Constraints

- `spex-worktree.sh` output contract (see `specs/056-worktree-with-branch/contracts/spex-worktree-cli.md`): the first stdout line is a machine-readable status (`WORKTREE_<STATUS> key=value ...`), human-readable lines follow, errors go to stderr starting with `ERROR:`, exit 0 for success and no-op `SKIPPED`, 1 for failure, 2 for usage errors.
- `repair` never writes the `spex-prepared` marker and never moves state files (`copy_config` already excludes `.*-state*`); `finalize` keeps treating a repaired worktree as user-created.
- `repair` preserves the worktree's own `.specify/feature.json` byte-for-byte (the rsync in `copy_config` would otherwise clobber it with the main checkout's).
- The canonical script is `spex/scripts/spex-worktree.sh`; after every edit run `make sync-scripts`, and `make sync-scripts-check` must pass.
- Docs updated in the same change: the CLI contract, the manage command, both `help.md` copies, `README.md`, `CHANGELOG.md` (repo rule).
- Commit subjects use conventional format; no AI attribution trailers; no em or en dashes in prose.
- `spex.json`'s `extensions` field is a JSON array of extension names (read with `jq`; empty or missing means no declaration).

## Review Focus

- **Empty declaration**: `spex.json` present with `"extensions": []` must not warn (hook) and must be refused by repair with `WORKTREE_SKIPPED reason=no-extensions-declared`, not treated as broken. Tests: Task 2 `test_no_warning_without_declared_extensions`, Task 1 `repair refuses when no extensions are declared`.
- **Invalid JSON**: an unreadable `.specify/spex.json` makes the hook silent (fail open) but repair fail with `ERROR:` and exit 1, never a jq stack trace. Tests: Task 2 `test_invalid_spex_json_is_silent`, Task 1 `repair fails on an invalid declaration`.
- **Uninitialized main checkout**: repairing from a main checkout that also lacks `extensions.yml` must fail with a remedy naming `/spex:init`, leaving the worktree untouched. Test: Task 1 `repair fails when the main checkout has no setup`.
- **Silent healthy checkout**: a healthy spex project with a non-`/spex:` prompt must keep printing nothing from the hook (regression guard for the early-exit path). Test: Task 2 `test_silent_when_healthy`.
- **No adoption marker**: a repaired worktree must not gain the `spex-prepared` marker in its git dir, so `finalize` never renames or removes it. Test: Task 1 happy path asserts the marker is absent.

---

### Task 1: the `repair` subcommand in `spex-worktree.sh`

**Files:**
- Modify: `spex/scripts/spex-worktree.sh` (usage at line 40, new `cmd_repair` after `cmd_finalize` around line 920, dispatch `case` at lines 1156-1170)
- Modify: `spex/extensions/spex-worktrees/scripts/spex-worktree.sh` (via `make sync-scripts`)
- Modify: `specs/056-worktree-with-branch/contracts/spex-worktree-cli.md` (new `## repair` section)
- Test: `tests/test_worktree.sh` (new case blocks; uses the existing `make_repo` fixture helper and `assert_*` helpers)

**Interfaces:**
- Consumes: existing `copy_config <src-root> <dst-root>`, `in_linked_worktree`, `current_root`, `main_root`, `die` from `spex-worktree.sh`.
- Produces: `spex-worktree.sh repair` (no arguments), invoked from inside the unprepared worktree. Success: first stdout line `WORKTREE_REPAIRED source=<abs-main-root>`, then `NOTICE: spex setup copied from the main checkout. Start a new session so the status line returns.`, exit 0. Refusals (exit 0): `WORKTREE_SKIPPED reason=not-a-linked-worktree`, `WORKTREE_SKIPPED reason=no-extensions-declared`, `WORKTREE_SKIPPED reason=already-initialized`, each with one `WARNING:` line naming the remedy. Failures (exit 1, stderr): `ERROR: cannot read the extension declaration from .specify/spex.json` and `ERROR: the main checkout at <main> has no spex setup either; run /spex:init there first`. Task 2's warning text and Task 3's docs reference this subcommand and its status vocabulary.

- [ ] **Step 1: Write the failing happy-path test**

Add a case to `tests/test_worktree.sh` following the existing case style:

```bash
# repair: copy the setup into a manually created worktree
make_repo
mkdir -p "$REPO/.specify"
printf '{"extensions":["spex-gates","spex-worktrees"],"security":"safe"}' > "$REPO/.specify/spex.json"
git -C "$REPO" add .specify/spex.json
git -C "$REPO" -c user.email=t@t -c user.name=t commit -qm spex-declaration
printf 'extensions-marker\n' > "$REPO/.specify/extensions.yml"
mkdir -p "$REPO/.specify/templates" "$REPO/.claude"
printf 'template-marker\n' > "$REPO/.specify/templates/spec-template.md"
printf 'settings-marker\n' > "$REPO/.claude/settings.local.json"
git -C "$REPO" worktree add -q "$TMPROOT/wt" -b 001-repair-test
mkdir -p "$TMPROOT/wt/.specify"
printf '{"feature_directory":"specs/001-repair-test"}' > "$TMPROOT/wt/.specify/feature.json"
out=$(cd "$TMPROOT/wt" && "$WT_SCRIPT" repair 2>&1) && rc=0 || rc=$?
assert_eq "repair exits 0" 0 "$rc"
assert_contains "repair status line" "WORKTREE_REPAIRED source=$REPO" "$out"
assert_eq "extensions.yml copied" "extensions-marker" "$(cat "$TMPROOT/wt/.specify/extensions.yml")"
assert_eq "template copied" "template-marker" "$(cat "$TMPROOT/wt/.specify/templates/spec-template.md")"
assert_eq "settings copied" "settings-marker" "$(cat "$TMPROOT/wt/.claude/settings.local.json")"
assert_eq "feature.json preserved" '{"feature_directory":"specs/001-repair-test"}' "$(cat "$TMPROOT/wt/.specify/feature.json")"
assert_contains "session hint" "new session" "$out"
wt_git_dir=$(cd "$TMPROOT/wt" && cd "$(git rev-parse --git-dir)" && pwd -P)
assert_eq "no prepared marker" 1 "$([ -f "$wt_git_dir/spex-prepared" ] && echo 0 || echo 1)"
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `make test-worktree`
Expected: the new case FAILS (repair hits the `*) usage; exit 2` branch of the dispatch).

- [ ] **Step 3: Write the failing refusal and failure tests**

Five more cases in the same style, each with its own `make_repo` fixture:

1. `repair refuses in the main checkout`: run `$WT_SCRIPT repair` inside `$REPO` (declaration committed, no `extensions.yml`); expect exit 0, `WORKTREE_SKIPPED reason=not-a-linked-worktree`, and no `.specify/extensions.yml` created.
2. `repair refuses when already initialized`: worktree plus a pre-existing `.specify/extensions.yml` containing `wt-marker`; expect `WORKTREE_SKIPPED reason=already-initialized` and the file still reads `wt-marker`.
3. `repair refuses when no extensions are declared`: `spex.json` with `"extensions": []` committed; expect `WORKTREE_SKIPPED reason=no-extensions-declared`. Repeat with `spex.json` absent and assert the same reason.
4. `repair fails on an invalid declaration`: invalid JSON in the worktree's `.specify/spex.json`; expect exit 1, `ERROR: cannot read the extension declaration from .specify/spex.json` on stderr, no `extensions.yml` afterwards.
5. `repair fails when the main checkout has no setup`: declaration committed in the repo, main checkout without `extensions.yml`; expect exit 1, the `ERROR:` naming `/spex:init`, and no `extensions.yml` in the worktree.

- [ ] **Step 4: Run the tests to verify they fail**

Run: `make test-worktree`
Expected: all six new cases FAIL (no `repair` subcommand exists).

- [ ] **Step 5: Implement `cmd_repair`**

Add `spex-worktree.sh repair` to `usage()` and to both `case` blocks in `main()` (`repair) ;;` in the validation case, `repair) cmd_repair "$@" ;;` in the dispatch case). `cmd_repair()` takes no arguments. Guard order, each refusing before anything is copied:
1. `current_root` or `die "not inside a git working tree"`; `in_linked_worktree` or `WORKTREE_SKIPPED reason=not-a-linked-worktree` with a `WARNING:` naming `/spex:init` for an uninitialized main checkout.
2. `.specify/spex.json` missing, unparsable by `jq`, or `jq -e '(.extensions // []) | length > 0'` fails: unparsable means `die "cannot read the extension declaration from .specify/spex.json"`; missing or empty means `WORKTREE_SKIPPED reason=no-extensions-declared` with a `WARNING:` naming the missing declaration.
3. `.specify/extensions.yml` exists: `WORKTREE_SKIPPED reason=already-initialized` with a `WARNING:` saying repair never overwrites an existing local spex setup.
4. `main_root` or `die`; main checkout's `.specify/extensions.yml` missing: `die "the main checkout at <main> has no spex setup either; run /spex:init there first"`.
5. Back up the worktree's `.specify/feature.json` to `mktemp` when present, run `copy_config "$main" "$root"`, restore `feature.json` byte-for-byte, remove the temp file, print the success lines from the Interfaces block.

- [ ] **Step 6: Run all tests and sync**

Run: `make sync-scripts && make test-worktree && make sync-scripts-check`
Expected: PASS, and the extension copy is in sync.

- [ ] **Step 7: Update the CLI contract**

In `specs/056-worktree-with-branch/contracts/spex-worktree-cli.md`, add a `## repair` section next to `finalize` and `adopt`: the invocation, the `WORKTREE_REPAIRED source=<abs>` outcome table, the three `WORKTREE_SKIPPED` reasons, the two `ERROR:` failures, the guarantees (no `spex-prepared` marker, no state files moved, `feature.json` preserved byte-for-byte, `copy_config`'s tracked-file restore still applies), and that `repair` runs from inside the unprepared worktree, unlike `prepare` and `adopt`.

- [ ] **Step 8: Commit**

```bash
git add spex/scripts/spex-worktree.sh spex/extensions/spex-worktrees/scripts/spex-worktree.sh tests/test_worktree.sh specs/056-worktree-with-branch/contracts/spex-worktree-cli.md
git commit -m "feat(worktrees): add repair for manually created worktrees"
```

### Task 2: context-hook detection

**Files:**
- Modify: `spex/scripts/hooks/context-hook.py` (new helper plus wiring in `main()`)
- Create: `tests/test_context_hook.py`
- Modify: `Makefile` (`.PHONY` line and a new `test-context-hook` target)

**Interfaces:**
- Consumes: `.specify/spex.json` (JSON, `extensions` array) and `.specify/extensions.yml` presence; `git rev-parse --git-dir` / `--git-common-dir` for the worktree check (mirrors `in_linked_worktree()`).
- Produces: `detect_uninitialized_checkout(cwd: Path, plugin_root: Path) -> str`, returning a `<spex-warning>...</spex-warning>` block or `''`. Wiring: for non-`/spex:` prompts the hook prints a warning-only JSON response when the block is non-empty (otherwise unchanged, still prints nothing); for `/spex:` prompts the block is prepended to the existing `<spex-context>` in the same `additionalContext`. Warning text inside a linked worktree:

  ```
  <spex-warning>
  This checkout is not spex-initialized: .specify/spex.json declares spex extensions but .specify/extensions.yml is missing, so spex hooks, templates and the status line are inactive here.
  Run: speckit.spex-worktrees manage repair
  Or directly: sh <plugin_root>/scripts/spex-worktree.sh repair
  </spex-warning>
  ```

  In a plain clone the two fix lines are replaced by `Run /spex:init instead.`

- [ ] **Step 1: Write the failing tests**

Create `tests/test_context_hook.py` as a `unittest` module that runs the hook via `subprocess.run(['python3', '<repo>/spex/scripts/hooks/context-hook.py'], input=json.dumps(...), ...)` against throwaway `tempfile` fixtures (a git repo with a committed `spex.json`, a `git worktree add` sibling where needed). Prompt input is `{"prompt": "...", "session_id": "t", "cwd": "<fixture>", "hook_event_name": "UserPromptSubmit"}`. Parse stdout as JSON and inspect `additionalContext`. Cases:

- `test_warns_in_broken_worktree`: prompt `hello`, cwd = worktree without `extensions.yml`; asserts `spex-warning` present, mentions `manage repair` and `scripts/spex-worktree.sh`.
- `test_warns_in_plain_clone_naming_init`: fresh clone, prompt `hello`; asserts the warning mentions `/spex:init` and not `manage repair`.
- `test_silent_when_healthy`: `extensions.yml` present, prompt `hello`; asserts stdout is empty.
- `test_no_warning_without_declared_extensions`: `spex.json` with `"extensions": []`, prompt `hello`; asserts stdout is empty.
- `test_invalid_spex_json_is_silent`: invalid JSON in `spex.json`; asserts stdout is empty.
- `test_spex_prompt_gets_warning_and_context`: prompt `/spex:extensions` in the broken worktree; asserts `additionalContext` contains both `<spex-warning>` and `<spex-context>`.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `python3 -m unittest tests.test_context_hook -v`
Expected: FAIL (no warning is produced).

- [ ] **Step 3: Implement `detect_uninitialized_checkout` and the wiring**

In `context-hook.py`: the helper returns `''` unless `.specify/spex.json` is a file, `.specify/extensions.yml` is missing, and the JSON parses with a non-empty `extensions` list (any exception: return `''`, fail open). Only on that mismatch run the worktree check: `git -C <cwd> rev-parse --git-dir` and `--git-common-dir`, resolve each result against `cwd` to an absolute path (`Path(...).resolve()`), compare; different paths mean a linked worktree. Pick the fix lines from the Interfaces block and embed the absolute `<plugin_root>/scripts/spex-worktree.sh` path. In `main()`, call the helper after `resume-paused.sh` and before the `/spex:` early exit; non-`/spex:` prompts print the warning-only response when non-empty, `/spex:` prompts prepend the block to `ctx`.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `python3 -m unittest tests.test_context_hook -v && make test-hook`
Expected: PASS, and the existing hook smoke test stays green.

- [ ] **Step 5: Add the Makefile target**

Add `test-context-hook` to `.PHONY` and a target body `python3 -m unittest tests/test_context_hook.py`, matching the style of `test-codex-progress`.

- [ ] **Step 6: Commit**

```bash
git add spex/scripts/hooks/context-hook.py tests/test_context_hook.py Makefile
git commit -m "feat(hooks): warn when a checkout lacks the spex setup"
```

### Task 3: manage routing and documentation

**Files:**
- Modify: `spex/extensions/spex-worktrees/commands/speckit.spex-worktrees.manage.md` (argument-hint line 4, actions list around lines 13-21, action routing around lines 35-44)
- Modify: `spex/docs/help.md` and `spex/extensions/spex/docs/help.md` (worktrees manage entry)
- Modify: `README.md` (worktree section)
- Modify: `CHANGELOG.md` (new `### Added` entry under `## [Unreleased]`)

**Interfaces:**
- Consumes: Task 1's status lines (`WORKTREE_REPAIRED source=...`, the three `WORKTREE_SKIPPED` reasons, the two `ERROR:` paths) and Task 2's warning wording.
- Produces: none (user-facing documentation only).

- [ ] **Step 1: Route `repair` in the manage command**

In `speckit.spex-worktrees.manage.md`: add `repair` to the `argument-hint`; add a **repair** bullet to the actions list ("copies the gitignored spex setup from the main checkout into this worktree when the context hook warned that it is missing"); add a routing bullet (`If invoked with argument repair: the action is **repair**. Execute immediately, no confirmation needed`) invoking `"$WORKTREE_SCRIPT" repair`; add an outcome block: `WORKTREE_REPAIRED` tells the user a new session is needed for the status line, `WORKTREE_SKIPPED` shows the `WARNING:` line, and exit 1 shows the `ERROR:` remedy. No `extension.yml` change: hooks never pass arguments, and `repair` is user-invoked only.

- [ ] **Step 2: Update help, README, and changelog**

In both `help.md` copies, extend the spex-worktrees manage entry with the repair action in the same style as the existing actions. In `README.md`, find the spex-worktrees worktree workflow description and add two sentences: the context hook warns about a manually created worktree that lacks the setup, and `speckit-spex-worktrees manage repair` copies it from the main checkout. In `CHANGELOG.md` under `## [Unreleased]`, add an `### Added` heading (before `### Changed`) with one entry following the 6.3.0 style: `**Repair the spex setup in a manually created worktree.** ...` naming the three silent symptoms, the context-hook warning with the manage command and the direct script fallback, the guards (never overwrites, preserves `feature.json`, no state moved), and `([#74](https://github.com/rhuss/cc-spex/issues/74))`.

- [ ] **Step 3: Verify**

Run: `make validate && make test-worktree && python3 -m unittest tests.test_context_hook -v`
Expected: PASS.

- [ ] **Step 4: Commit**

```bash
git add spex/extensions/spex-worktrees/commands/speckit.spex-worktrees.manage.md spex/docs/help.md spex/extensions/spex/docs/help.md README.md CHANGELOG.md
git commit -m "docs(worktrees): route and document the repair action"
```
