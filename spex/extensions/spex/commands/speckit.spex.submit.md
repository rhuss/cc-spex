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

```bash
FORGE=".specify/extensions/spex/scripts/spex-forge.sh"
FORGE_CONTEXT=$("$FORGE" context) || exit 1
PROVIDER=$(jq -r '.provider' <<<"$FORGE_CONTEXT")
REMOTE=$(jq -r '.push_remote' <<<"$FORGE_CONTEXT")
TARGET_REMOTE=$(jq -r '.remote' <<<"$FORGE_CONTEXT")
DEFAULT_BRANCH=$(jq -r '.default_branch' <<<"$FORGE_CONTEXT")
CURRENT_BRANCH=$(jq -r '.branch' <<<"$FORGE_CONTEXT")
COLLAB_CONFIG=".specify/extensions/spex-collab/collab-config.yml"
PR_BASE=$(yq -r '.pr_base_branch // ""' "$COLLAB_CONFIG" 2>/dev/null || true)
PR_BASE=${PR_BASE:-$DEFAULT_BRANCH}
if [ -z "$CURRENT_BRANCH" ] || [ "$CURRENT_BRANCH" = "$DEFAULT_BRANCH" ]; then
  echo "Switch to a feature branch before submitting."
  exit 1
fi
if [ -z "$PR_BASE" ]; then
  echo "Could not detect the default branch. Set pr_base_branch in collab-config.yml."
  exit 1
fi
if [ "$WATCH_MODE" = true ] && [ "$PROVIDER" != "github" ]; then
  echo "Watch mode is available for GitHub PRs. Continuing with submit."
  WATCH_MODE=false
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

Stage and commit ALL changes, including untracked new files created during implementation:

```bash
# IMPORTANT: Use git add -A (not -u) to catch untracked files.
git add -A
if ! git diff --cached --quiet; then
  git commit -m "chore: final changes before submit

Assisted-By: 🤖 Claude Code"
fi
```

If the working tree is clean (no staged or untracked changes), skip this step.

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

Find any open review request for the current branch. Skip the lookup when
detach mode will publish a separate clean branch.

```bash
if [ "$DETACH_ENABLED" != true ]; then
  EXISTING_PR=$("$FORGE" find --head "$CURRENT_BRANCH" --base "$PR_BASE") || exit 1
  EXISTING_PR_NUMBER=$(jq -r '.number // empty' <<<"$EXISTING_PR")
  EXISTING_PR_URL=$(jq -r '.url // empty' <<<"$EXISTING_PR")
fi
```

## Phase 4: PR Action

Before running a PR action, read the implementation label configuration.

```bash
COLLAB_CONFIG=".specify/extensions/spex-collab/collab-config.yml"
if [ -f "$COLLAB_CONFIG" ] && ! command -v yq >/dev/null 2>&1; then
  echo "spex: yq not found; $COLLAB_CONFIG ignored, using defaults (install: brew install yq | winget install MikeFarah.yq | https://github.com/mikefarah/yq)" >&2
fi
LABELS_ENABLED=$(yq -r '.labels.enabled' "$COLLAB_CONFIG" 2>/dev/null | tr '[:upper:]' '[:lower:]' || true)
case "$LABELS_ENABLED" in
  true|yes|on) LABELS_ENABLED=true ;;
  false|no|off) LABELS_ENABLED=false ;;
  *) LABELS_ENABLED=true ;;
esac
LABEL_ARGS=()
if [ "$LABELS_ENABLED" = "true" ]; then
  IMPL_LABEL=$(yq -r '.labels.implement // "spex/implement"' "$COLLAB_CONFIG" 2>/dev/null || echo "spex/implement")
  LABEL_ARGS+=(--label "$IMPL_LABEL")
fi
```

### Option D: Push Clean PR Branch to Upstream (spex-detach)

Only available when `DETACH_ENABLED` is true.

```bash
FEATURE_BRANCH=$(git branch --show-current)
SPEC_DIR="specs/${FEATURE_BRANCH}"
FEATURE_NAME=$(head -1 "$SPEC_DIR/spec.md" 2>/dev/null | sed 's/^# Feature Specification: //' || echo "$FEATURE_BRANCH")

PR_BODY=$(mktemp) || exit 1
cat > "$PR_BODY" <<PR_BODY_EOF
## Summary

$FEATURE_NAME

> Spec artifacts are preserved on the \`$FEATURE_BRANCH\` feature branch.

Assisted-By: 🤖 Claude Code
PR_BODY_EOF
PR_RESULT=$("$FORGE" publish --head "$DETACH_PR_BRANCH" --base "$PR_BASE" --title "$FEATURE_NAME" --body-file "$PR_BODY" "${LABEL_ARGS[@]}")
PR_STATUS=$?
rm -f -- "$PR_BODY"
if [ "$PR_STATUS" -ne 0 ]; then
  # Report the error and stop this workflow.
  exit "$PR_STATUS"
fi
PR_URL=$(jq -r '.url // empty' <<<"$PR_RESULT")
ACTION_TAKEN=$(jq -r 'if .action == "manual" then "push" else "pr" end' <<<"$PR_RESULT")
PR_NUMBER=$(jq -r '.number // empty' <<<"$PR_RESULT")
PR_HEAD_BRANCH="$DETACH_PR_BRANCH"
```

If the result has a URL, report it. If its action is `manual`, report the
pushed branch, target base, and suggested title and body for manual review.

Report that spec artifacts were preserved on the feature branch.

### Option B1: Push to Existing PR

When `EXISTING_PR_NUMBER` is set and `DETACH_ENABLED` is false:

```bash
git push -- "$REMOTE" "refs/heads/$CURRENT_BRANCH:refs/heads/$CURRENT_BRANCH" || exit 1
if [ "${#LABEL_ARGS[@]}" -gt 0 ]; then
  "$FORGE" edit --number "$EXISTING_PR_NUMBER" "${LABEL_ARGS[@]}" ||
    printf 'WARNING: Branch pushed, but implementation labels could not be updated.\n' >&2
fi
ACTION_TAKEN="pr"
PR_NUMBER="$EXISTING_PR_NUMBER"
PR_URL="$EXISTING_PR_URL"
PR_HEAD_BRANCH="$CURRENT_BRANCH"
```

Report:
```
Pushed to PR #<number>: <EXISTING_PR_URL>
```

### Option B2: Push and Create PR

When no existing PR and `DETACH_ENABLED` is false:

```bash
BRANCH=$CURRENT_BRANCH
SPEC_DIR="specs/${BRANCH}"
FEATURE_NAME=$(head -1 "$SPEC_DIR/spec.md" | sed 's/^# Feature Specification: //')

REVIEWERS_PATH="$SPEC_DIR/REVIEWERS.md"
REVIEWERS_LINK=""
if [ -f "$REVIEWERS_PATH" ]; then
  REVIEWERS_URL=$("$FORGE" link --head "$BRANCH" "$REVIEWERS_PATH") || exit 1
  if [ -n "$REVIEWERS_URL" ]; then
    REVIEWERS_LINK="> **[Review Guide](${REVIEWERS_URL})** for full review context."
  else
    REVIEWERS_LINK="> See ${REVIEWERS_PATH} for full review context."
  fi
fi

# Exclude brainstorm files from the PR branch.
BASE_COMMIT=$("$FORGE" --remote "$TARGET_REMOTE" base-ref --base "$PR_BASE") || exit 1
BRAINSTORM_FILES=$(git diff --name-only "$BASE_COMMIT...$BRANCH" -- brainstorm/) || exit 1
if [ -n "$BRAINSTORM_FILES" ]; then
  git reset HEAD -- brainstorm/ >/dev/null 2>&1 || true
  git checkout -- brainstorm/ >/dev/null 2>&1 || true
  if ! git diff --cached --quiet 2>/dev/null; then
    git commit -m "chore: exclude brainstorm files from PR branch

Assisted-By: 🤖 Claude Code"
  fi
fi

PR_BODY=$(mktemp) || exit 1
cat > "$PR_BODY" <<PR_BODY_EOF
$REVIEWERS_LINK

## Summary

Implementation of $FEATURE_NAME.

## Artifacts

- Spec: \`$SPEC_DIR/spec.md\`
- Plan: \`$SPEC_DIR/plan.md\`
- Tasks: \`$SPEC_DIR/tasks.md\`

Assisted-By: 🤖 Claude Code
PR_BODY_EOF
PR_RESULT=$("$FORGE" publish --head "$BRANCH" --base "$PR_BASE" --title "$FEATURE_NAME [Spec + Impl]" --body-file "$PR_BODY" "${LABEL_ARGS[@]}")
PR_STATUS=$?
rm -f -- "$PR_BODY"
if [ "$PR_STATUS" -ne 0 ]; then
  # Report the error and stop this workflow.
  exit "$PR_STATUS"
fi
PR_URL=$(jq -r '.url // empty' <<<"$PR_RESULT")
ACTION_TAKEN=$(jq -r 'if .action == "manual" then "push" else "pr" end' <<<"$PR_RESULT")
PR_NUMBER=$(jq -r '.number // empty' <<<"$PR_RESULT")
PR_HEAD_BRANCH="$BRANCH"
```

If the result has a URL, report it. If its action is `manual`, report the
pushed branch, target base, and suggested title and body for manual review.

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

This phase only executes when `WATCH_MODE` is true and a GitHub PR was created or pushed to.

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

# Use the PR and source branch recorded during publication.
"$SHIP_STATE" watch-start \
  --pr-number "$PR_NUMBER" \
  --pr-url "$PR_URL" \
  --timeout "$WATCH_TIMEOUT" \
  --interval "$WATCH_INTERVAL"
```

Retain `REMOTE` from the forge context and `PR_HEAD_BRANCH` from the chosen PR action for every CI retry.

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
   - Switch to the PR's source branch before editing:
     ```bash
     if ! git switch -- "$PR_HEAD_BRANCH"; then
       "$SHIP_STATE" watch-cleanup
       exit 1
     fi
     ```
   - Attempt to fix the issue based on the failure log, restricted to the PR's changed files
   - If a fix is made, commit and push:
     ```bash
     retry_ci_fix() {
       if [ "$(git branch --show-current)" != "$PR_HEAD_BRANCH" ]; then
         echo "ERROR: The current branch is not the PR source branch." >&2
         return 1
       fi
       git add -u || return 1
       git commit -m "fix: address CI failure (watch mode attempt $((FIX_ATTEMPTS + 1)))

       Assisted-By: 🤖 Claude Code" || return 1
       git push -- "$REMOTE" "refs/heads/$PR_HEAD_BRANCH:refs/heads/$PR_HEAD_BRANCH" || return 1
       "$SHIP_STATE" watch-update ci_fix_attempts "$((FIX_ATTEMPTS + 1))"
     }
     if ! retry_ci_fix; then
       "$SHIP_STATE" watch-cleanup
       exit 1
     fi
     ```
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
