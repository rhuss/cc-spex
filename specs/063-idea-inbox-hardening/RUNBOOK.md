---
runbook_version: 1
feature: 063-idea-inbox-hardening
status: drafted
mode: light
steps_total: 9
step_results: pending,pending,pending,pending,pending,pending,pending,pending,pending
drafted_at: 6429bbb
drafted_fingerprint: f3ed34f1a6fef56a4d20e523e85374f1f0415b714415cc47e02adcb34e1a4733
tested_at:
tested_fingerprint:
updated: 2026-12-23
---

# Try it: Idea Inbox Hardening

<!-- runbook-status -->
> **Status:** drafted · 0 of 9 steps · Mode: light · Drafted at 6429bbb · 2026-12-23
<!-- /runbook-status -->


## What you're testing

This feature makes spex more robust against damaged state, stale checks and untrusted repositories. The journey uses a throwaway project in `/tmp/spex-try-063`. You first create it, then attack the status line, record a verification and make it stale, look at how the commit reminder finds the right checkout, and try the new guards. At the end you see the setup protection and the new test command.

Run step 1 from the root of the checkout that contains this feature. All later steps work from any directory.

## Test environment

No fixtures. Steps 1 to 7 use `/tmp/spex-try-063` and `/tmp/spex-try-063.src`, step 8 uses `/tmp/spex-try-063-codex`. Delete these three yourself when you are done. Your own project, your settings and your plugins are not touched.

## Steps

### Step 1 of 9: Create a throwaway project (US1)

**Why this step:** All later steps need a small git repository that looks like a spex project. The command also remembers where the spex source is.

**Run:**

```
mkdir -p /tmp/spex-try-063/.specify /tmp/spex-try-063/specs/001-demo && git rev-parse --show-toplevel > /tmp/spex-try-063.src && cd /tmp/spex-try-063 && git init -q -b main . && printf 'echo hello\n' > hello.sh && printf '.specify/\n' > .gitignore && git add -A && git -c user.name=Demo -c user.email=demo@example.com commit -q -m demo && git log --oneline
```

**What you should see:** One line with a short commit hash and the word `demo`.

**If you see something else:** "not a git repository" means you did not start in the spex checkout. "nothing to commit" means the folder already exists from an earlier try.

**Result:**

### Step 2 of 9: Attack the status line with a tampered state file (US2)

**Why this step:** The status line runs on every refresh. Before this feature, a state file could make it run a command. Here the stage number is a command that would create a file named `owned`.

**Needs:** Step 1.

**Run:**

```
printf '%s' '{"mode":"ship","stage":"plan","stage_index":"a[$(touch /tmp/spex-try-063/owned)]","total_stages":8}' > /tmp/spex-try-063/.specify/.spex-state; cd /tmp/spex-try-063; echo '{}' | bash "$(cat /tmp/spex-try-063.src)/spex/scripts/spex-ship-statusline.sh"; echo "[end of status line]"; ls owned
```

**What you should see:** Only `[end of status line]`, without a ship line before it, and then a message that `owned` does not exist.

**If you see something else:** If `owned` is listed, the command in the state file was run. That is the bug this feature fixes.

**Result:**

### Step 3 of 9: Record a verification and see its details (US1)

**Why this step:** Finish can skip verification when a pass is recorded for the current code. It now says which pass it relies on.

**Needs:** Step 1.

**Run:**

```
cd /tmp/spex-try-063 && sh "$(cat /tmp/spex-try-063.src)/spex/scripts/spex-verify-record.sh" record --feature specs/001-demo && sh "$(cat /tmp/spex-try-063.src)/spex/scripts/spex-verify-record.sh" describe
```

**What you should see:** A line that starts with `VERIFY_RECORDED`, then `Recorded`, today's date and time in UTC, the commit from step 1 and `specs/001-demo`.

**If you see something else:** `unknown` for a value means that the record does not hold it.

**Result:**

### Step 4 of 9: Change only the executable bit (US1)

**Why this step:** Before this feature, `chmod +x` did not count as a change, so an old pass stayed valid.

**Needs:** Step 3.

**Run:**

```
cd /tmp/spex-try-063 && chmod +x hello.sh && sh "$(cat /tmp/spex-try-063.src)/spex/scripts/spex-verify-record.sh" check | jq -r .state; chmod -x hello.sh; sh "$(cat /tmp/spex-try-063.src)/spex/scripts/spex-verify-record.sh" check | jq -r .state
```

**What you should see:** `stale`, then `verified` after the bit is removed again.

**If you see something else:** `verified` twice means that git ignores file modes in this repository (`core.fileMode` is false).

**Result:**

### Step 5 of 9: Find the checkout a commit goes to (US1)

**Why this step:** The commit reminder used to look at the session's directory, even when the commit went to another worktree. This is the helper that both commit hooks use now. It is started from `/` on purpose.

**Needs:** Step 1.

**Run:**

```
printf '%s' 'git -C /tmp/spex-try-063 commit -m x' | python3 "$(cat /tmp/spex-try-063.src)/spex/scripts/hooks/shared/commit_target.py" /; printf '%s' 'cd /tmp/spex-try-063/specs && git add -A && git commit -m x' | python3 "$(cat /tmp/spex-try-063.src)/spex/scripts/hooks/shared/commit_target.py" /
```

**What you should see:** Two groups of three lines. Both name `target` and the path of the throwaway project (on macOS with `/private` in front). The last line is `false` for the first command and `true` for the second, because the second one also runs `git add`. Nothing is committed.

**If you see something else:** `session` or `none` means that the target was not recognized.

**Result:**

### Step 6 of 9: Ask for a runbook outside of the project (US2)

**Why this step:** A path with `..` could make the runbook script create folders in another place.

**Needs:** Step 1.

**Run:**

```
cd /tmp/spex-try-063; sh "$(cat /tmp/spex-try-063.src)/spex/scripts/spex-runbook-status.sh" locate ../spex-try-outside --create; echo "exit $?"; ls -d ../spex-try-outside
```

**What you should see:** `locate: ../spex-try-outside is outside the project`, `exit 1`, and a message that the folder does not exist.

**If you see something else:** A path in JSON form means that the folder was accepted.

**Result:**

### Step 7 of 9: Mark a nested run and clear it (US5)

**Why this step:** When evolve builds something in the middle of a code review, a second review must not start inside the first one. A marker controls this, and it must be easy to clear.

**Needs:** Step 1.

**Run:**

```
cd /tmp/spex-try-063; bash "$(cat /tmp/spex-try-063.src)/spex/scripts/spex-flow-state.sh" nested-implement begin; bash "$(cat /tmp/spex-try-063.src)/spex/scripts/spex-flow-state.sh" nested-implement active; echo "exit $?"; bash "$(cat /tmp/spex-try-063.src)/spex/scripts/spex-flow-state.sh" nested-implement end; bash "$(cat /tmp/spex-try-063.src)/spex/scripts/spex-flow-state.sh" nested-implement active; echo "exit $?"
```

**What you should see:** A line that starts with `Review skipped:` and says how to clear the marker, then `exit 0`. After the marker is cleared, only `exit 1`.

**If you see something else:** A second `Review skipped:` line means that the marker was not removed.

**Result:**

### Step 8 of 9: Set up a repository that brings its own spex folder (US4)

**Why this step:** The Codex setup used to run the code in `./spex` of any repository that looked like spex. This creates such a repository and runs the setup in it.

**Needs:** Step 1. The `specify` CLI. The step takes up to a minute and asks GitHub for the latest spex version.

**Run:**

```
mkdir -p /tmp/spex-try-063-codex/spex/extensions/spex && cd /tmp/spex-try-063-codex && git init -q . && touch spex/setup.yml && env -u SPEX_SOURCE sh "$(cat /tmp/spex-try-063.src)/spex/codex/skills/cc-spex-init/scripts/bootstrap.sh" --extensions spex-gates --security safe 2>&1 | grep -E '^(NOTE|Initializing|ERROR)'; jq -c .extensions .specify/spex.json
```

**What you should see:** A `NOTE` that `./spex` is not used and how to opt in, a line `Initializing Spex from bundled source` with the path of your spex checkout, and `["spex","spex-gates"]`.

**If you see something else:** `repository source` instead of `bundled source` means that the code of the repository was used.

**Result:**

### Step 9 of 9: List all safe suites with one command (US6)

**Why this step:** There was no command that runs all tests. The new one finds them by name and leaves out the one that uninstalls your plugin. This step only lists them. `make test` runs them all and takes about 20 minutes.

**Needs:** Step 1.

**Run:**

```
cd "$(cat /tmp/spex-try-063.src)" && tests/run-suites.sh --list; make -s sync-scripts-check
```

**What you should see:** 33 or more suites, none of them `test_marketplace_install`, and at the end that all extension scripts and the help file are in sync.

**If you see something else:** A line with `STALE` names a file that `make sync-scripts` has to copy again.

**Result:**

## Not covered here

- **Status line without Python (US3):** the result looks the same as before. The suites `test_ship_statusline` and `test_runbook_readers` check it.
- **Failed and refused setups in `/spex:init` (US4):** they need a `specify` CLI that fails on purpose. The suites `test_init_worktrees_git` and `test_workflow_setup` do that with a stub.
- **Repair of a branch with an exact name (US5):** it needs a worktree setup with a deliberate mistake. The suite `test_worktree` builds it.
- **Fixtures that cannot be recorded (US2):** the error has to be forced. The suite `test_runbook_fixture` does that.

## Coverage

- US1 (trusted verification): steps 1, 3, 4 and 5.
- US2 (bad state): steps 2 and 6. Fixtures are not covered, see above.
- US3 (status line and runbook format): not covered, no visible difference.
- US4 (setup): step 8 for untrusted sources. Failed setups are not covered.
- US5 (repair and evolve): step 7 for the marker. Worktree repair is not covered.
- US6 (maintainers): step 9.

## Results
