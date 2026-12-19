---
description: "Push and create PR for team review, with optional watch mode for CI monitoring"
argument-hint: "[--watch]"
---

# Submit - Push and Create PR for Team Review

## Ship Pipeline Guard

If `.specify/.spex-state` exists and its `status` is `running`, this command is part of an autonomous pipeline. Check the `ask` field:

```bash
AUTONOMOUS_MODE=false
if [ -f ".specify/.spex-state" ]; then
  STATUS=$(jq -r '.status // empty' .specify/.spex-state 2>/dev/null)
  ASK=$(jq -r '.ask // "always"' .specify/.spex-state 2>/dev/null)
  if [ "$STATUS" = "running" ] && [ "$ASK" != "always" ]; then
    AUTONOMOUS_MODE=true
  fi
fi
```

In autonomous mode: suppress all interactive prompts.

## Argument Parsing

Parse the following flags from arguments:

- If `--watch` is passed, set `WATCH_MODE=true`. After PR creation/push, enter a monitoring loop instead of exiting.

```bash
WATCH_MODE=false
for arg in "$@"; do
  case "$arg" in
    --watch) WATCH_MODE=true ;;
  esac
done
```

### Watch Mode Configuration

When `WATCH_MODE` is true, read watch configuration from `.specify/extensions/spex/spex-config.yml`:

```bash
if [ "$WATCH_MODE" = true ]; then
  SPEX_CONFIG=".specify/extensions/spex/spex-config.yml"
  WATCH_TIMEOUT=$(yq -r '.watch.timeout_minutes // 30' "$SPEX_CONFIG" 2>/dev/null)
  WATCH_TIMEOUT=${WATCH_TIMEOUT:-30}
  WATCH_INTERVAL=$(yq -r '.watch.poll_interval_seconds // 60' "$SPEX_CONFIG" 2>/dev/null)
  WATCH_INTERVAL=${WATCH_INTERVAL:-60}
fi
```

## Prerequisites

### Verify `gh` CLI

```bash
if ! command -v gh >/dev/null 2>&1; then
  echo "ERROR: The gh CLI is required for PR operations. Install it from https://cli.github.com/"
  # STOP
fi
```

### Verify not on default branch

```bash
DEFAULT_BRANCH=$(git symbolic-ref refs/remotes/origin/HEAD 2>/dev/null | sed 's@^refs/remotes/origin/@@' || echo "main")
CURRENT_BRANCH=$(git branch --show-current)
if [ "$CURRENT_BRANCH" = "$DEFAULT_BRANCH" ]; then
  echo "ERROR: Cannot submit from the default branch. Switch to a feature branch first."
  # STOP
fi
```

## Pre-Execution Hooks

**Check for extension hooks (before submit)**:
- Check if `.specify/extensions.yml` exists in the project root.
- If it exists, read it and look for entries under the `hooks.before_submit` key
- If the YAML cannot be parsed or is invalid, skip hook checking silently and continue normally
- Filter out hooks where `enabled` is explicitly `false`. Treat hooks without an `enabled` field as enabled by default.
- For each remaining hook, do **not** attempt to interpret or evaluate hook `condition` expressions:
  - If the hook has no `condition` field, or it is null/empty, treat the hook as executable
  - If the hook defines a non-empty `condition`, skip the hook and leave condition evaluation to the HookExecutor implementation
- Convert hook command names from dot notation to hyphen notation for slash command invocation (e.g., `speckit.spex.flow-state` becomes `/speckit-spex-flow-state`)
- Determine prompt behavior based on autonomous mode: when `.specify/.spex-state` exists with `ask` of `smart` or `never`, optional hooks execute without prompting (treated as mandatory). When `ask` is `"always"` or no state file exists, optional hooks prompt as normal.
- For each executable hook, output the following based on its `optional` flag:
  - **Optional hook** (`optional: true`) in interactive mode:
    ```
    ## Extension Hooks

    **Optional Pre-Hook**: {extension}
    Command: `/{command}`
    Description: {description}

    Prompt: {prompt}
    To execute: `/{command}`
    ```
  - **Optional hook** (`optional: true`) in autonomous mode (`ask` is `smart` or `never`):
    Treat as mandatory (auto-execute without prompting).
  - **Mandatory hook** (`optional: false`):
    ```
    ## Extension Hooks

    **Automatic Pre-Hook**: {extension}
    Executing: `/{command}`
    EXECUTE_COMMAND: {command}

    Wait for the result of the hook command before proceeding to Phase 1 Verification.
    ```
  - If a mandatory hook fails or is declined by the user, STOP. Output an error message indicating which hook failed and do NOT proceed to Phase 1 Verification.
- If no hooks are registered or `.specify/extensions.yml` does not exist, skip silently

## Phase 1: Verification

Invoke `/speckit-spex-gates-verify --embedded` (the full verification gate). The `--embedded` flag keeps `.specify/.spex-state` in place (submit's later watch phase still needs it) and suppresses verify's completion banner; submit owns state cleanup. Submit always runs verification (it does not skip on a recorded pass); a passing run records the pass for the current code state, so a later `/speckit-spex-finish` on unchanged code does not verify again. This runs:
1. Full test suite
2. Code hygiene review
3. Spec compliance validation (100% required)
4. Spec drift check
5. Success criteria verification

**If verification fails:** STOP. Display the verification report with blocking issues. Do not proceed to PR creation. The user must fix the issues and re-run `/speckit-spex-submit`.

**If verification passes:** Continue to Phase 2.

## Phase 2: Commit Outstanding Changes

Stage and commit all changes, including new files created during implementation:

```bash
# IMPORTANT: Use git add -A (not -u) to catch untracked files.
git add -A
```

If the index is nonempty, use the staged diff and repository conventions to write
a short commit subject that describes the change. Add a body only for context the
diff cannot supply and preserve applicable trailers. Commit that message. Skip
the commit when the index is empty.

## Phase 2b: Detach Detection (spex-detach)

If the `spex-detach` extension is installed, create the clean PR branch now (after all changes are committed):

```bash
DETACH_ENABLED=false
DETACH_RESULT=""
DETACH_PR_BRANCH=""
if [ -d ".specify/extensions/spex-detach" ]; then
  DETACH_SCRIPT=".specify/extensions/spex/scripts/spex-detach.sh"
  if [ -n "$DETACH_SCRIPT" ] && [ -x "$DETACH_SCRIPT" ]; then
    DETACH_ENABLED=true
    DETACH_RESULT=$("$DETACH_SCRIPT" detach 2>&1) || {
      DETACH_EXIT=$?
      if [ "$DETACH_EXIT" -eq 2 ]; then
        echo "WARNING: All changes are spec-only. The clean PR branch would be empty."
        echo "No clean PR branch was created."
        DETACH_ENABLED=false
      else
        echo "ERROR: spex-detach failed: $DETACH_RESULT"
        DETACH_ENABLED=false
      fi
    }
    if [ "$DETACH_ENABLED" = true ]; then
      DETACH_PR_BRANCH=$(echo "$DETACH_RESULT" | jq -r '.pr_branch')
      DETACH_FILES=$(echo "$DETACH_RESULT" | jq -r '.files_changed')
      echo "Created clean PR branch: $DETACH_PR_BRANCH ($DETACH_FILES files)"
    fi
  fi
fi
```

If detach was successful, verify the clean branch contains no spec directories:

```bash
if [ "$DETACH_ENABLED" = true ] && [ -n "$DETACH_PR_BRANCH" ]; then
  SPEC_DIRS_FOUND=false
  for check_dir in .specify specs brainstorm; do
    if git ls-tree -d "$DETACH_PR_BRANCH" "$check_dir" >/dev/null 2>&1; then
      SPEC_DIRS_FOUND=true
      echo "ERROR: Clean branch still contains '$check_dir' directory"
    fi
  done
  if [ "$SPEC_DIRS_FOUND" = true ]; then
    echo "ERROR: Clean branch verification failed. Spec artifacts were not properly stripped."
    DETACH_ENABLED=false
  fi
fi
```

## Phase 3: Context Detection

Detect the current environment by running the context detection script:

```bash
FINISH_CONTEXT=".specify/extensions/spex/scripts/spex-finish-context.sh"
CTX=$("$FINISH_CONTEXT")
```

Parse the JSON output to extract context variables:

- `IN_WORKTREE`: boolean, whether the current directory is a git worktree
- `CURRENT_BRANCH`: the current branch name
- `DEFAULT_BRANCH`: the default branch (main/master)
- `MAIN_WORKTREE`: path to the main worktree (only set when `IN_WORKTREE` is true)
- `EXISTING_PR_NUMBER`: PR number if one exists for this branch (empty if none)
- `EXISTING_PR_URL`: PR URL if one exists

**If already on the default branch:** Report "You are already on the default branch; nothing to submit." STOP.

## Phase 4: PR Action

Determine the PR action based on context:

### Drafting a new PR body

For either creation path, read `.specify/extensions/spex/docs/review-writing.md`
when available and follow the target repository's contributor guidance and PR
template. Use the user brief, issue or spec when available, and the diff against
the intended base. For a feature, open with the use case and a short list of key
additions. List distinct use cases when more than one applies. For a bug, state
the observed behavior, expected behavior, and fix up front. Put that opening in
the first suitable section of any required template. Keep verification and links
when they help the reviewer try or assess the change.

For a change that benefits from visual evidence, look for a repository capture
recipe or runnable fixture. Use a screenshot for a static change and a short
recording for an interaction. Check the real capture and follow the repository's
supported attachment process with the authorized PR operation. Report any
capture or attachment limitation and continue with usable text. Use a short
try-it command or accessible evidence link if available.

Write the complete Markdown draft as a literal temporary file outside the
checkout, referred to below as `PR_BODY_FILE`. Keep it for any retry. Append
attachment flags only if the repository's process and the available tool support
them. Keep explicit user-provided text and any applicable attribution intact.
These drafting steps apply when creating a PR. Option B1 only pushes.

### Option D: Push Clean PR Branch to Upstream (spex-detach)

Only available when `DETACH_ENABLED` is true.

```bash
REMOTE=$(git remote | grep -x upstream 2>/dev/null || echo origin)
git push -u "$REMOTE" "$DETACH_PR_BRANCH"

FEATURE_BRANCH=$(git branch --show-current)

# Determine target repo for PR
REPO_FLAG=""
if git remote | grep -qx upstream 2>/dev/null; then
  UPSTREAM_REPO=$(git remote get-url upstream 2>/dev/null | sed 's|.*github\.com[:/]||; s|\.git$||')
  [ -n "$UPSTREAM_REPO" ] && REPO_FLAG="--repo $UPSTREAM_REPO"
fi
```

Draft the title and body from the clean branch's visible changes. Use any local
spec for context and keep private artifact paths and branches out of the
description. Set `PR_TITLE` and prepare `PR_BODY_FILE` as described above.

```bash
gh pr create ${REPO_FLAG} \
  --head "$DETACH_PR_BRANCH" \
  --title "$PR_TITLE" \
  --body-file "$PR_BODY_FILE"
```

After PR creation:
```bash
ACTION_TAKEN="pr"
PR_URL=$(gh pr view "$DETACH_PR_BRANCH" --json url -q '.url' 2>/dev/null || true)
PR_NUMBER=$(gh pr view "$DETACH_PR_BRANCH" --json number -q '.number' 2>/dev/null || true)
```

Report:
```
Created PR from clean branch $DETACH_PR_BRANCH: <PR_URL>
Spec artifacts preserved on feature branch $FEATURE_BRANCH.
```

### Option B1: Push to Existing PR

When `EXISTING_PR_NUMBER` is set and `DETACH_ENABLED` is false:

```bash
REMOTE=$(git remote | grep -x upstream 2>/dev/null || echo origin)
git push "$REMOTE" "$CURRENT_BRANCH"
ACTION_TAKEN="pr"
PR_NUMBER="$EXISTING_PR_NUMBER"
PR_URL="$EXISTING_PR_URL"
```

Report:
```
Pushed to PR #<number>: <EXISTING_PR_URL>
```

### Option B2: Push and Create PR

When no existing PR and `DETACH_ENABLED` is false:

```bash
REMOTE=$(git remote | grep -x upstream 2>/dev/null || echo origin)
BRANCH=$(git branch --show-current)
SPEC_DIR="specs/${BRANCH}"

# When working in a fork, target PRs against the upstream repository
REPO_FLAG=""
if git remote | grep -qx upstream 2>/dev/null; then
  UPSTREAM_REPO=$(git remote get-url upstream 2>/dev/null | sed 's|.*github\.com[:/]||; s|\.git$||')
  [ -n "$UPSTREAM_REPO" ] && REPO_FLAG="--repo $UPSTREAM_REPO"
fi

REVIEWERS_REL="$SPEC_DIR/REVIEWERS.md"
REVIEWERS_URL=""
if [ -f "$REVIEWERS_REL" ]; then
  REMOTE_URL=$(git remote get-url "$REMOTE" 2>/dev/null | sed 's/\.git$//' | sed 's|git@github.com:|https://github.com/|')
  REVIEWERS_URL="${REMOTE_URL}/blob/${BRANCH}/${REVIEWERS_REL}"
fi

COLLAB_CONFIG=".specify/extensions/spex-collab/collab-config.yml"
if [ -f "$COLLAB_CONFIG" ] && ! command -v yq >/dev/null 2>&1; then
  echo "spex: yq not found; $COLLAB_CONFIG ignored, using defaults (install: brew install yq | winget install MikeFarah.yq | https://github.com/mikefarah/yq)" >&2
fi
LABELS_ENABLED=$(yq -r '.labels.enabled' "$COLLAB_CONFIG" 2>/dev/null | tr '[:upper:]' '[:lower:]')
case "$LABELS_ENABLED" in
  true|yes|on) LABELS_ENABLED=true ;;
  false|no|off) LABELS_ENABLED=false ;;
  *) LABELS_ENABLED=true ;;
esac
IMPL_LABEL=$(yq -r '.labels.implement // "spex/implement"' "$COLLAB_CONFIG" 2>/dev/null || echo "spex/implement")
LABEL_FLAG=""
if [ "$LABELS_ENABLED" = "true" ]; then
  LABEL_FLAG="--label ${IMPL_LABEL}"
fi

# Exclude brainstorm files from the PR branch.
BRAINSTORM_FILES=$(git diff "$DEFAULT_BRANCH"..."$BRANCH" --name-only | grep '^brainstorm/' || true)
if [ -n "$BRAINSTORM_FILES" ]; then
  git reset HEAD -- brainstorm/ >/dev/null 2>&1 || true
  git checkout -- brainstorm/ >/dev/null 2>&1 || true
  if ! git diff --cached --quiet 2>/dev/null; then
    git commit -m "chore: exclude brainstorm files from PR branch

Assisted-By: 🤖 Claude Code"
  fi
fi

git push -u "$REMOTE" "$BRANCH"
```

Draft a concise title and body. Follow the repository's title format. If it has
none and the diff contains both the spec and implementation, use the existing
`[Spec + Impl]` suffix. Set `PR_TITLE` and prepare `PR_BODY_FILE` as described
above. Include a spec or review guide link after the opening when it is
accessible to reviewers and adds context.

```bash
gh pr create ${REPO_FLAG} \
  --title "$PR_TITLE" ${LABEL_FLAG} \
  --body-file "$PR_BODY_FILE"
```

If the label doesn't exist in the repo, retry without the label using the same
title, body file, and supported attachment arguments. Warn:
```
Warning: Label "${IMPL_LABEL}" not found in this repo. PR created without label.
To create it: gh label create "${IMPL_LABEL}" --color 0e8a16 --description "Implementation PR"
Or disable labels: set labels.enabled to false in .specify/extensions/spex-collab/collab-config.yml
```

After PR creation, capture the PR number and URL:
```bash
ACTION_TAKEN="pr"
PR_URL=$(gh pr view "$BRANCH" --json url -q '.url' 2>/dev/null || true)
PR_NUMBER=$(gh pr view "$BRANCH" --json number -q '.number' 2>/dev/null || true)
```

Report the PR URL.

## Post-Execution Hooks

**Check for extension hooks (after submit)**:

This section runs after Phase 4 completes, but only when watch mode is NOT active. When watch mode IS active (`WATCH_MODE` is true), skip this section entirely; the after_submit hooks fire during the watch cleanup paths instead.

- Check if `.specify/extensions.yml` exists in the project root.
- If it exists, read it and look for entries under the `hooks.after_submit` key
- If the YAML cannot be parsed or is invalid, skip hook checking silently and continue normally
- Filter out hooks where `enabled` is explicitly `false`. Treat hooks without an `enabled` field as enabled by default.
- For each remaining hook, do **not** attempt to interpret or evaluate hook `condition` expressions:
  - If the hook has no `condition` field, or it is null/empty, treat the hook as executable
  - If the hook defines a non-empty `condition`, skip the hook and leave condition evaluation to the HookExecutor implementation
- Convert hook command names from dot notation to hyphen notation for slash command invocation
- For each executable hook, output the following based on its `optional` flag:
  - **Optional hook** (`optional: true`) in interactive mode:
    ```
    ## Extension Hooks

    **Optional Post-Hook**: {extension}
    Command: `/{command}`
    Description: {description}

    Prompt: {prompt}
    To execute: `/{command}`
    ```
  - **Optional hook** (`optional: true`) in autonomous mode (`ask` is `smart` or `never`):
    Treat as mandatory (auto-execute without prompting).
  - **Mandatory hook** (`optional: false`):
    ```
    ## Extension Hooks

    **Automatic Post-Hook**: {extension}
    Executing: `/{command}`
    EXECUTE_COMMAND: {command}

    Wait for the result of the hook command before proceeding.
    ```
- If no hooks are registered or `.specify/extensions.yml` does not exist, skip silently

**State cleanup (watch mode NOT active):** verify ran with `--embedded`, so it left `.specify/.spex-state` in place. Submit owns the cleanup; remove the state file now (watch mode removes it through `watch-cleanup` instead):

```bash
if [ "$WATCH_MODE" != true ]; then
  rm -f .specify/.spex-state
fi
```

**After post-execution hooks execute (or are skipped), and watch mode is NOT active, the command is complete. STOP here.**

If in a worktree, also report: "Run `/speckit-spex-finish` after the PR is reviewed and approved to squash, merge, and clean up."

## Phase 5: Watch Mode (Post-PR Monitoring Loop)

This phase only executes when `WATCH_MODE` is true and a PR was created or pushed to.

### Watch Mode Guard

```bash
if [ "$WATCH_MODE" = true ] && ! command -v gh >/dev/null 2>&1; then
  echo "Watch mode requires the gh CLI. Falling back to normal submit."
  WATCH_MODE=false
  # Phase 4 skipped state cleanup because watch mode was still on; do it now
  # (verify ran with --embedded and left the state file in place).
  rm -f .specify/.spex-state
fi
```

### Step 1: Initialize Watch State

Locate the state script and create the watch state:

```bash
SHIP_STATE=".specify/extensions/spex/scripts/spex-ship-state.sh"

# PR_NUMBER and PR_URL come from Option B1 (existing PR) or B2 (newly created PR)
"$SHIP_STATE" watch-start \
  --pr-number "$PR_NUMBER" \
  --pr-url "$PR_URL" \
  --timeout "$WATCH_TIMEOUT" \
  --interval "$WATCH_INTERVAL"
```

Where `PR_NUMBER` is set during Option B1 (`EXISTING_PR_NUMBER`) or Option B2 (extracted from `gh pr create` output), and `PR_URL` is the corresponding URL.

### Step 2: Initial CI Wait

CI checks may not appear immediately after push. Wait up to 5 polling cycles for checks to appear:

```bash
INITIAL_WAIT_POLLS=0
MAX_INITIAL_POLLS=5
while [ "$INITIAL_WAIT_POLLS" -lt "$MAX_INITIAL_POLLS" ]; do
  CHECK_OUTPUT=$(gh pr checks "$PR_NUMBER" 2>&1 || true)
  if [ -n "$CHECK_OUTPUT" ] && ! echo "$CHECK_OUTPUT" | grep -q "no checks"; then
    break
  fi
  INITIAL_WAIT_POLLS=$((INITIAL_WAIT_POLLS + 1))
  if [ "$INITIAL_WAIT_POLLS" -ge "$MAX_INITIAL_POLLS" ]; then
    echo "No CI checks detected after 5 minutes. Exiting watch mode."
    "$SHIP_STATE" watch-cleanup
    exit 0
  fi
  sleep "$WATCH_INTERVAL"
done
```

### Step 3: Watch Loop

Each iteration of the watch loop performs these checks in order:

```
LOOP:
  (a) Check timeout
  (b) Check PR state (closed/merged externally)
  (c) Poll CI status
  (d) If all checks pass → check for review comments → possibly exit
  (e) If checks failing → attempt fix
  (f) Schedule next poll
```

#### (a) Timeout Check

```bash
WATCH_STATE=$(cat .specify/.spex-state 2>/dev/null)
STARTED_AT=$(echo "$WATCH_STATE" | jq -r '.watch_started_at')
TIMEOUT_MIN=$(echo "$WATCH_STATE" | jq -r '.watch_timeout_minutes')

# Calculate elapsed time
NOW_EPOCH=$(date -u +%s)
STARTED_EPOCH=$(date -u -j -f "%Y-%m-%dT%H:%M:%SZ" "$STARTED_AT" +%s 2>/dev/null || date -u -d "$STARTED_AT" +%s 2>/dev/null)
ELAPSED_SEC=$((NOW_EPOCH - STARTED_EPOCH))
TIMEOUT_SEC=$((TIMEOUT_MIN * 60))

if [ "$ELAPSED_SEC" -ge "$TIMEOUT_SEC" ]; then
  FINAL_CI=$(gh pr checks "$PR_NUMBER" 2>&1 || true)
  echo "Watch timeout reached (${TIMEOUT_MIN}m). Final CI status:"
  echo "$FINAL_CI"
  "$SHIP_STATE" watch-cleanup
  # STOP - timeout reached
fi
```

#### (b) PR State Check

```bash
PR_STATE=$(gh pr view "$PR_NUMBER" --json state -q '.state' 2>/dev/null || echo "UNKNOWN")
if [ "$PR_STATE" = "CLOSED" ] || [ "$PR_STATE" = "MERGED" ]; then
  echo "PR #$PR_NUMBER has been ${PR_STATE,,} externally. Exiting watch mode."
  "$SHIP_STATE" watch-cleanup
  # STOP - PR no longer active
fi
```

#### (c) CI Status Poll

```bash
CHECK_OUTPUT=$(gh pr checks "$PR_NUMBER" 2>&1 || true)
"$SHIP_STATE" watch-update last_ci_check_at "$(date -u +%Y-%m-%dT%H:%M:%SZ)"

# Determine overall CI status
if echo "$CHECK_OUTPUT" | grep -qi "fail\|error"; then
  CI_STATUS="failing"
elif echo "$CHECK_OUTPUT" | grep -qi "pending\|queued\|in_progress\|waiting"; then
  CI_STATUS="pending"
elif echo "$CHECK_OUTPUT" | grep -qi "pass\|success"; then
  CI_STATUS="passing"
else
  CI_STATUS="pending"
fi

"$SHIP_STATE" watch-update last_ci_status "$CI_STATUS"
```

#### (d) All Checks Passing

When `CI_STATUS` is `"passing"`:

1. Check if spex-collab is enabled:
   ```bash
   COLLAB_ENABLED=$(jq -r '.extensions["spex-collab"].enabled // false' .specify/extensions/.registry 2>/dev/null)
   ```

2. **If spex-collab is enabled**: Check for new review comments since last triage:
   ```bash
   LAST_TRIAGE=$(echo "$WATCH_STATE" | jq -r '.last_triage_at // empty')
   REPO_INFO=$(gh repo view --json nameWithOwner -q '.nameWithOwner' 2>/dev/null)

   if [ -n "$LAST_TRIAGE" ]; then
     NEW_COMMENTS=$(gh api "repos/$REPO_INFO/pulls/$PR_NUMBER/comments" --jq "[.[] | select(.created_at > \"$LAST_TRIAGE\")] | length" 2>/dev/null || echo "0")
     NEW_REVIEW_COMMENTS=$(gh api "repos/$REPO_INFO/pulls/$PR_NUMBER/reviews" --jq "[.[] | select(.submitted_at > \"$LAST_TRIAGE\" and .state != \"APPROVED\")] | length" 2>/dev/null || echo "0")
   else
     NEW_COMMENTS=$(gh api "repos/$REPO_INFO/pulls/$PR_NUMBER/comments" --jq 'length' 2>/dev/null || echo "0")
     NEW_REVIEW_COMMENTS=$(gh api "repos/$REPO_INFO/pulls/$PR_NUMBER/reviews" --jq '[.[] | select(.state != "APPROVED")] | length' 2>/dev/null || echo "0")
   fi

   TOTAL_NEW=$((NEW_COMMENTS + NEW_REVIEW_COMMENTS))
   ```

   If `TOTAL_NEW` > 0: Invoke `/speckit-spex-collab-triage --pr $PR_NUMBER`. The triage command inherits the current `ask` level from the ship pipeline state to control triage autonomy. After triage completes, update state:
   ```bash
   "$SHIP_STATE" watch-update last_triage_at "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
   CURRENT_TRIAGE=$(echo "$WATCH_STATE" | jq -r '.triage_count // 0')
   "$SHIP_STATE" watch-update triage_count "$((CURRENT_TRIAGE + 1))"
   ```
   Then continue the loop (schedule next poll).

   If `TOTAL_NEW` is 0: CI passing and no new comments. Watch is complete:
   ```bash
   echo "CI passing, no pending review comments. Watch complete."
   echo "PR: $PR_URL"
   "$SHIP_STATE" watch-cleanup
   # STOP - success
   ```

3. **If spex-collab is NOT enabled**: Check for review comments but do not triage:
   ```bash
   COMMENT_COUNT=$(gh api "repos/$REPO_INFO/pulls/$PR_NUMBER/comments" --jq 'length' 2>/dev/null || echo "0")
   REVIEW_COUNT=$(gh api "repos/$REPO_INFO/pulls/$PR_NUMBER/reviews" --jq '[.[] | select(.state != "APPROVED")] | length' 2>/dev/null || echo "0")
   TOTAL_COMMENTS=$((COMMENT_COUNT + REVIEW_COUNT))

   if [ "$TOTAL_COMMENTS" -gt 0 ]; then
     echo "CI passing. $TOTAL_COMMENTS review comment(s) found but spex-collab is not enabled."
     echo "Enable spex-collab for automated comment triage: specify extension enable spex-collab"
   fi

   echo "CI passing. Watch complete."
   echo "PR: $PR_URL"
   "$SHIP_STATE" watch-cleanup
   # STOP - success (without triage)
   ```

#### (e) CI Failing

When `CI_STATUS` is `"failing"`:

1. Read current fix attempts:
   ```bash
   FIX_ATTEMPTS=$(echo "$WATCH_STATE" | jq -r '.ci_fix_attempts // 0')
   ```

2. If `FIX_ATTEMPTS` >= 2: Pause and report:
   ```bash
   echo "CI has failed after 2 fix attempts. Manual intervention required."
   echo "Failing checks:"
   gh pr checks "$PR_NUMBER" 2>&1 | grep -i "fail\|error" || true
   echo ""
   echo "PR: $PR_URL"
   "$SHIP_STATE" watch-cleanup
   # STOP - unresolvable failure
   ```

3. If `FIX_ATTEMPTS` < 2: Attempt a fix:
   - Get the failing run ID: `gh pr checks "$PR_NUMBER" --json name,state,detailsUrl --jq '.[] | select(.state == "FAILURE") | .detailsUrl' 2>/dev/null`
   - Extract the run ID from the URL and read the failure log: `gh run view <RUN_ID> --log-failed 2>/dev/null`
   - Scope the fix to files in the PR diff: `gh pr diff "$PR_NUMBER" --name-only 2>/dev/null`
   - Attempt to fix the issue based on the failure log, restricted to the PR's changed files
   - If a fix is made, stage the tracked changes with `git add -u`, write a
     concise commit message naming the fix, and commit and push to the same
     branch and remote. Keep the attempt count in the watch state.
   - Update fix attempts: `"$SHIP_STATE" watch-update ci_fix_attempts "$((FIX_ATTEMPTS + 1))"`
   - Continue the loop (schedule next poll)

#### (f) CI Pending

When `CI_STATUS` is `"pending"`: No action needed. Schedule next poll.

#### Schedule Next Poll

At the end of each iteration (unless the loop exited), wait for the configured interval before the next iteration:

```bash
sleep "$WATCH_INTERVAL"
# Then go back to LOOP
```

The watch loop continues until one of the exit conditions is met: success, timeout, PR closed/merged, or unresolvable failure.
