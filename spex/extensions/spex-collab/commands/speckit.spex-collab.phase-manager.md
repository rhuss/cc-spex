---
description: "Manage phase boundaries, PR creation, and REVIEWERS.md updates between implementation phases"
---

# Phase Manager

Coordinates the boundary between implementation phases: runs code review, updates REVIEWERS.md with code-specific guidance, offers PR creation, and manages phase state for cross-session continuity.

## Script References

```bash
FLOW_STATE=".specify/extensions/spex-collab/scripts/spex-flow-state.sh"
```

## Ship Pipeline Guard

```bash
if [ -f ".specify/.spex-state" ]; then
  MODE=$(jq -r '.mode // empty' .specify/.spex-state 2>/dev/null)
  STATUS=$(jq -r '.status // empty' .specify/.spex-state 2>/dev/null)
  if [ "$MODE" = "ship" ] || [ "$STATUS" = "running" ]; then
    echo "Ship mode active, skipping phase manager"
  fi
fi
```

If ship mode is detected, return immediately.

## Extension Enabled Check

```bash
if [ ! -f ".specify/extensions/spex-collab/extension.yml" ]; then
  echo "spex-collab extension not found, skipping"
fi
```

If the extension is not found, return without action.

## Read Phase State

Load the phase plan and completion state from `.specify/.spex-state`:

```bash
PHASE_PLAN=$(jq -r '.collab.phase_plan // empty' .specify/.spex-state 2>/dev/null)
COMPLETED=$(jq -r '.collab.completed_phases // []' .specify/.spex-state 2>/dev/null)
FORGE=".specify/extensions/spex/scripts/spex-forge.sh"
FORGE_CONTEXT=$("$FORGE" context) || exit 1
PROVIDER=$(jq -r '.provider' <<<"$FORGE_CONTEXT")
TARGET_REMOTE=$(jq -r '.remote' <<<"$FORGE_CONTEXT")
PR_BASE=$(jq -r '.collab.pr_base_branch // empty' .specify/.spex-state 2>/dev/null)
PR_BASE=${PR_BASE:-$(jq -r '.default_branch' <<<"$FORGE_CONTEXT")}
```

If no phase plan exists (`collab.phase_plan` is empty or missing):
- Output: "No phase plan found. Run the phase-split command first, or invoke `/speckit.spex-collab.phase-split` to create one."
- Return.

## Single-Phase Detection

Check if the phase plan contains exactly one entry, indicating single-phase mode (either threshold-defaulted or user-selected):

```bash
PHASE_COUNT=$(jq '.collab.phase_plan | length' .specify/.spex-state 2>/dev/null || echo "0")
```

If `PHASE_COUNT` equals 1, this is a single-phase implementation. In single-phase mode:
- This invocation is the **final and only** phase-manager call
- It happens after all tasks have been completed
- Skip any "next phase" logic; proceed directly to the review gate, REVIEWERS.md update, and PR offer
- When displaying the phase, indicate single-phase mode: "Phase 1: Full Implementation (single phase)"

The rest of the phase-manager flow (review gate, REVIEWERS.md update, PR offer) proceeds normally for this single phase. The key behavioral difference is that this call should never have been made during implementation (the phase-split single-phase instructions ensure it is only called once at the end).

## Determine Current Phase

Find the next phase to process:
- Get the list of phase numbers from `phase_plan`
- Filter out any phase numbers present in `completed_phases`
- The current phase is the lowest remaining phase number

If all phases are in `completed_phases`:
- Output: "All phases complete. Implementation is finished."
- List each phase with its PR status if available
- Return.

Display the current phase:
```
## Phase [N]: [Phase Name]

Tasks in this phase: [task IDs]
Previously completed phases: [list or "none"]
```

## Resolve Spec Directory

```bash
PREREQ=$(.specify/scripts/bash/check-prerequisites.sh --json --paths-only 2>/dev/null)
FEATURE_DIR=$(echo "$PREREQ" | jq -r '.FEATURE_DIR')
```

## Invoke Code Review Gate

Before updating REVIEWERS.md, ensure the code review gate has run for this phase's changes.

Check if `REVIEW-CODE.md` exists in FEATURE_DIR:

```bash
if [ ! -f "${FEATURE_DIR}/REVIEW-CODE.md" ]; then
  echo "REVIEW-CODE.md not found, invoking code review gate"
fi
```

If REVIEW-CODE.md does not exist, invoke the code review gate:
- Execute `speckit.spex-gates.review-code` (the review-code skill/command)
- Wait for it to complete before proceeding

If REVIEW-CODE.md exists, read its findings for use in the REVIEWERS.md update.

## Update REVIEWERS.md with Code Phase Section

After the code review gate passes, update REVIEWERS.md with a code-specific phase section.

### Gather Phase Information

1. **What Changed**: Run `git diff --stat` against the PR base branch to get a summary of changed files:
   ```bash
   BASE_COMMIT=$("$FORGE" --remote "$TARGET_REMOTE" base-ref --base "$PR_BASE") || exit 1
   git diff --stat "$BASE_COMMIT..HEAD" || exit 1
   ```

2. **Spec Compliance**: Extract findings from REVIEW-CODE.md (compliance score, deviations, covered requirements)

3. **Focus Areas**: Identify where the reviewer should concentrate:
   - Files with the most changes
   - Areas flagged by the code review gate
   - Complex logic or non-obvious patterns

4. **AI Assumptions**: Decisions made during implementation that were not explicitly specified in spec.md. Look for:
   - Implementation choices not dictated by the spec
   - Default values or behaviors chosen by the AI
   - Error handling approaches not specified

### Compose Phase Section

Create a new section following this structure:

```markdown
## Phase [N]: [Phase Name] (YYYY-MM-DD)

### What Changed

[Summary of files and functionality added/modified, based on git diff --stat]

### Spec Compliance

[Which requirements this phase addresses, compliance findings from REVIEW-CODE.md]

### Focus Areas for Review

[Where the reviewer should concentrate, based on complexity and review gate findings]

### AI Assumptions

[Decisions made during implementation that were not in the spec]
```

### Append to REVIEWERS.md

Read the existing REVIEWERS.md from FEATURE_DIR.

Append the new phase section at the end of the file. Ensure:
- A `---` separator precedes the phase section (if not already present)
- The phase number matches the current phase from the phase plan
- Existing phase sections are never overwritten or modified

If REVIEWERS.md does not exist:
- Warn: "REVIEWERS.md not found. It should have been created by the reviewers command after task generation. Creating a minimal version."
- Create a minimal REVIEWERS.md with just the phase section

## Offer PR Creation

Construct PR details:

**Title format**: `[Feature Name] [Spec + Impl (N/T)]` where N is the current phase and T is the total number of phases.

```bash
FEATURE_NAME=$(head -1 "$FEATURE_DIR/spec.md" | sed 's/^# Feature Specification: //')
TOTAL_PHASES=$(jq '.collab.phase_plan | length' .specify/.spex-state 2>/dev/null || echo 1)
CURRENT_PHASE_NUM=[N]  # current phase number

if [ "$TOTAL_PHASES" -gt 1 ]; then
  PR_TITLE="${FEATURE_NAME} [Spec + Impl (${CURRENT_PHASE_NUM}/${TOTAL_PHASES})]"
else
  PR_TITLE="${FEATURE_NAME} [Spec + Impl]"
fi
```

The same open review request is updated when implementation follows a spec-only PR.
Start the body with the review guide, then include What Changed, Spec Compliance, Focus Areas, and AI Assumptions.

```bash
BRANCH=$(git branch --show-current)
REVIEWERS_PATH="$FEATURE_DIR/REVIEWERS.md"
REVIEWERS_URL=$("$FORGE" link --head "$BRANCH" "$REVIEWERS_PATH") || exit 1
if [ -n "$REVIEWERS_URL" ]; then
  REVIEWERS_LINK="> **[Review Guide](${REVIEWERS_URL})** for full review context."
else
  REVIEWERS_LINK="> See ${REVIEWERS_PATH} for full review context."
fi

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
  SPEC_LABEL=$(yq -r '.labels.spec // "spex/spec"' "$COLLAB_CONFIG" 2>/dev/null || echo "spex/spec")
  SPEC_APPROVED_LABEL=$(yq -r '.labels.spec_approved // "spex/spec-approved"' "$COLLAB_CONFIG" 2>/dev/null || echo "spex/spec-approved")
  LABEL_ARGS+=(--replace-label "$SPEC_LABEL" "$SPEC_APPROVED_LABEL")
fi
```

{harness:interactive-choice}:

**Question**: "Phase [N] is ready. What would you like to do?"
**Options**:
- "Create PR" - push the branch, open or update the review request, and pause
- "Skip PR, continue to next phase" - mark complete, proceed
- "Pause here" - mark current phase, stop for manual action

**If "Create PR"**:

Ensure the changes for this phase, including the updated `REVIEWERS.md`, are committed before publishing.

```bash
PR_BODY=$(mktemp) || exit 1
cat > "$PR_BODY" <<PR_BODY_EOF
$REVIEWERS_LINK

[PR body content from REVIEWERS.md phase section]
PR_BODY_EOF
PR_RESULT=$("$FORGE" publish --head "$BRANCH" --base "$PR_BASE" --title "$PR_TITLE" --update --body-file "$PR_BODY" "${LABEL_ARGS[@]}")
PR_STATUS=$?
rm -f -- "$PR_BODY"
if [ "$PR_STATUS" -ne 0 ]; then
  # Report the error and stop this workflow.
  exit "$PR_STATUS"
fi
PR_URL=$(jq -r '.url // empty' <<<"$PR_RESULT")
```

If the result has a URL, report it. If its action is `manual`, report the
pushed branch, target base, and suggested title and body for manual review.

After publication, mark the phase completed (see below). Pause for review
and tell the user to invoke `/speckit.spex-collab.phase-manager` after merging
to continue to Phase [N+1].

**If "Skip PR, continue to next phase"**:
- Mark the phase as completed
- Output: "Phase [N] complete (no PR created). Continuing to Phase [N+1]..."
- Do NOT stop execution, the implementation command can continue

**If "Pause here"**:
- Set `current_phase` to N in `.spex-state`
- Output: "Paused at Phase [N]. Invoke `/speckit.spex-collab.phase-manager` when ready to continue."
- Stop execution

## Update Phase State

When marking a phase as completed:

```bash
tmp=$(mktemp) && jq \
  --argjson phase_num [N] \
  '.collab.completed_phases += [$phase_num] | .collab.completed_phases |= unique | .collab.current_phase = null' \
  .specify/.spex-state > "$tmp" && mv "$tmp" .specify/.spex-state
```

When setting current phase (for pause):

```bash
tmp=$(mktemp) && jq \
  --argjson phase_num [N] \
  '.collab.current_phase = $phase_num' \
  .specify/.spex-state > "$tmp" && mv "$tmp" .specify/.spex-state
```

## Triage Suggestion (after PR creation or push)

Run this section only for GitHub when the forge returned a PR URL.

After a PR is created or implementation is pushed, check if triage should be suggested.

### Spec Triage Suggestion

When a spec PR has just been created (Phase 1 or spec-only PR), display the triage suggestion:

```bash
COLLAB_CONFIG=".specify/extensions/spex-collab/collab-config.yml"
LOOP_INTERVAL=$(yq -r '.triage.loop_interval // "5m"' "$COLLAB_CONFIG" 2>/dev/null || echo "5m")
```

Output the suggest-with-delay message:

```
Bot reviewers typically need 1-2 minutes to post comments.
When ready, run:  /loop ${LOOP_INTERVAL} /speckit-spex-collab-triage
```

Then set the flow state to triage-spec:

```bash
"$FLOW_STATE" running triage-spec
```

### Implementation Triage Suggestion

When implementation has been pushed to a PR (after an implementation phase completes and PR is created), display the triage suggestion:

First, check if the deep-review extension is enabled:

```bash
DEEP_REVIEW_ENABLED=$(jq -r '.extensions["spex-deep-review"].enabled // false' .specify/extensions/.registry 2>/dev/null || echo "false")
```

If deep-review is enabled, show the deep review suggestion first:

```
Deep review is available. Consider running /speckit-spex-deep-review-run before triaging review comments.
```

Then show the triage suggestion:

```bash
COLLAB_CONFIG=".specify/extensions/spex-collab/collab-config.yml"
LOOP_INTERVAL=$(yq -r '.triage.loop_interval // "5m"' "$COLLAB_CONFIG" 2>/dev/null || echo "5m")
```

```
Bot reviewers typically need 1-2 minutes to post comments.
When ready, run:  /loop ${LOOP_INTERVAL} /speckit-spex-collab-triage
```

Then set the flow state to triage-impl:

```bash
"$FLOW_STATE" running triage-impl
```

### Determining Which Suggestion to Show

- If this is the **first phase** and the PR is a spec-only PR (title contains `[Spec]`), show the **spec triage suggestion**.
- If this is an **implementation phase** (not spec-only), show the **implementation triage suggestion**.
- The suggestion is only shown when a PR was actually created (not when the user chose "Skip PR" or "Pause here").

## Triage Gate Check (after triage-spec completes)

Run this section only for GitHub.

When the phase-manager is invoked and `triage_spec_passed` is true in the flow state, run the gate check before proceeding to the next phase.

### Read Triage State

```bash
TRIAGE_STATE_FILE=".specify/.pr-triage-state.json"
PR_NUM=$(gh pr view --json number --jq .number 2>/dev/null || echo "")

if [ -f "$TRIAGE_STATE_FILE" ] && [ -n "$PR_NUM" ]; then
  COMMENT_COUNT=$(jq --arg pr "$PR_NUM" '.[$pr] // {} | length' "$TRIAGE_STATE_FILE" 2>/dev/null || echo "0")
else
  COMMENT_COUNT=0
fi
```

### Compare Against Threshold

```bash
COLLAB_CONFIG=".specify/extensions/spex-collab/collab-config.yml"
SPLIT_THRESHOLD=$(yq -r '.triage.split_threshold // 100' "$COLLAB_CONFIG" 2>/dev/null || echo "100")
```

### Recommend Action

If `COMMENT_COUNT` < `SPLIT_THRESHOLD`:

Output:

```
Triage complete: ${COMMENT_COUNT} review comments handled (threshold: ${SPLIT_THRESHOLD}).
Recommendation: Continue on the same PR. The review surface is manageable.
```

{harness:interactive-choice}:

**Question**: "Update this PR to include implementation?"
**Options**:
- "Yes, update title to [Spec + Impl] and continue" - update PR title and labels via the forge helper, then proceed to implementation
- "No, keep as spec-only PR" - leave the PR as-is, proceed without changes

If the user chooses to update:

```bash
FEATURE_NAME=$(head -1 "$FEATURE_DIR/spec.md" | sed 's/^# Feature Specification: //')
TOTAL_PHASES=$(jq '.collab.phase_plan | length' .specify/.spex-state 2>/dev/null || echo 1)

if [ "$TOTAL_PHASES" -gt 1 ]; then
  NEW_TITLE="${FEATURE_NAME} [Spec + Impl (1/${TOTAL_PHASES})]"
else
  NEW_TITLE="${FEATURE_NAME} [Spec + Impl]"
fi

# Triage can resume in a new invocation. Read the label config again.
FORGE=".specify/extensions/spex/scripts/spex-forge.sh"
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
  SPEC_LABEL=$(yq -r '.labels.spec // "spex/spec"' "$COLLAB_CONFIG" 2>/dev/null || echo "spex/spec")
  SPEC_APPROVED_LABEL=$(yq -r '.labels.spec_approved // "spex/spec-approved"' "$COLLAB_CONFIG" 2>/dev/null || echo "spex/spec-approved")
  LABEL_ARGS+=(--replace-label "$SPEC_LABEL" "$SPEC_APPROVED_LABEL")
fi

"$FORGE" edit --number "$PR_NUM" --title "$NEW_TITLE" "${LABEL_ARGS[@]}"
```

If `COMMENT_COUNT` >= `SPLIT_THRESHOLD`:

Output:

```
Triage complete: ${COMMENT_COUNT} review comments handled (threshold: ${SPLIT_THRESHOLD}).
Recommendation: The review surface is large. Consider merging this spec PR as-is
and creating separate implementation PR(s) to keep reviews focused.
```

{harness:interactive-choice}:

**Question**: "How would you like to proceed?"
**Options**:
- "Merge spec PR, create separate impl PR(s)" - leave the spec PR for merging, implementation will create new PR(s)
- "Continue on same PR anyway" - update PR title and labels as above
- "Pause to decide later" - stop execution for manual decision

## Final Report

After processing the phase, output a summary:

```
Phase [N] ([Phase Name]): [COMPLETE / PAUSED]
PR: [URL or "not created"]
REVIEWERS.md: updated with Phase [N] section
Next: [Phase N+1 name or "All phases complete"]
```
