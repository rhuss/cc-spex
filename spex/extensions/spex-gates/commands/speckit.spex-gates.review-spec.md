---
description: "Review specifications for soundness, completeness, and implementability"
---

# Reviewing Specifications for Soundness

## Ship Pipeline Guard

If `.specify/.spex-state` exists and its `status` is `running`, this command is part of an autonomous pipeline. Check the `ask` field:
- If `ask` is `"smart"` or `"never"`: suppress all user prompts (do NOT prompt the user interactively), complete the review autonomously, and return immediately so the pipeline can advance.
- If `ask` is `"always"`: prompt the user as normal.

```bash
if [ -f ".specify/.spex-state" ]; then
  STATUS=$(jq -r '.status // empty' .specify/.spex-state 2>/dev/null)
  ASK=$(jq -r '.ask // "always"' .specify/.spex-state 2>/dev/null)
  if [ "$STATUS" = "running" ] && [ "$ASK" != "always" ]; then
    echo "AUTONOMOUS_MODE=true"
  else
    echo "AUTONOMOUS_MODE=false"
  fi
else
  echo "AUTONOMOUS_MODE=false"
fi
```

In autonomous mode: do NOT output a completion summary, do NOT ask "Shall I proceed?", do NOT suggest next steps. Complete the review and return.

## Overview

Validate specification quality before implementation begins.

A poor spec leads to confusion, rework, and spec/code drift. A sound spec enables smooth implementation.

This skill checks: completeness, clarity, implementability, and testability.

## When to Use

- After spec creation (before implementation)
- Before generating implementation plan
- When spec seems unclear or incomplete
- Periodically for important specs

## Prerequisites

Spec-kit must be initialized. If `.specify/` directory does not exist, tell the user to run `/spex:init` first and stop.

## Spec Selection

If a spec path is provided as an argument, use it directly.

Otherwise, attempt branch-based resolution:

```bash
.specify/scripts/bash/check-prerequisites.sh --json --paths-only 2>/dev/null
```

If this succeeds (outputs JSON with `FEATURE_SPEC`), use the resolved spec path. Parse the JSON to extract `FEATURE_SPEC` and `FEATURE_DIR`.

If this fails (not on a feature branch, no matching spec directory), fall back to interactive selection:

```bash
find specs/ -name "spec.md" -type f 2>/dev/null | head -20
```

**If specs found:** Present list and ask user to select one using the agent's interactive prompt mechanism (skip in autonomous mode).

**If no specs found:** Inform user:
```
No specs found in specs/ directory.

To create a spec first:
- Use `speckit-spex-brainstorm` to refine ideas into a spec
- Use `/speckit-specify` to create a spec from clear requirements

Cannot review without a spec to review.
```

## spec-kit Integration

This skill can use `/speckit-*` slash commands when available:

- `/speckit-clarify` - Find underspecified areas in the spec
- `/speckit-analyze` - Cross-artifact consistency check (if plan/tasks exist)

**If `/speckit-*` commands are available:**
Use them to assist with review, but always perform manual review as well.

**If `/speckit-*` commands are not available:**
Proceed with manual review only. This is acceptable.

## Review Dimensions

### 1. Completeness
- All sections filled
- No TBD or placeholder text
- All requirements defined
- Success criteria specified

### 2. Clarity
- No ambiguous language
- Concrete, specific requirements
- Edge cases explicitly defined
- Error handling specified

### 3. Implementability
- Can generate implementation plan
- Dependencies identified
- Constraints realistic
- Scope manageable

### 4. Testability
- Success criteria measurable
- Requirements verifiable
- Acceptance criteria clear

## The Process

### 1. Load and Read Spec

**Read the spec:**

```bash
cat specs/[feature-name]/spec.md
```

Read thoroughly, take notes on issues.

### 2. Check Structure

**Required sections (should exist):**
- [ ] Purpose/Overview
- [ ] Functional Requirements
- [ ] Success Criteria
- [ ] Error Handling

**Recommended sections:**
- [ ] Non-Functional Requirements
- [ ] Edge Cases
- [ ] Dependencies
- [ ] Constraints
- [ ] Out of Scope

**If sections missing:**
- Note which ones
- Assess if truly needed for this spec
- Recommend additions

### 3. Review Completeness

**For each section, check:**

**Purpose:**
- [ ] Clearly states why feature exists
- [ ] Describes problem being solved
- [ ] Avoids implementation details

**Functional Requirements:**
- [ ] Numbered/listed clearly
- [ ] Each requirement is specific
- [ ] No "TBD" or placeholders
- [ ] All aspects covered

**Success Criteria:**
- [ ] Measurable outcomes defined
- [ ] Clear completion indicators
- [ ] Testable assertions

**Error Handling:**
- [ ] All error cases identified
- [ ] Handling approach specified
- [ ] Error messages/codes defined

**Edge Cases:**
- [ ] Boundary conditions listed
- [ ] Expected behavior specified
- [ ] Not marked as "TBD"

### 4. Check for Ambiguities

**Red flag words/phrases:**
- "should" (vs "must")
- "might", "could", "probably"
- "fast", "slow" (without metrics)
- "user-friendly" (vague)
- "handle appropriately" (non-specific)
- "etc." (incomplete list)
- "similar to..." (unclear)

**For each ambiguity:**
- Identify the vague requirement
- Note what's unclear
- Suggest specific alternative

### 5. Validate Implementability

**Ask:**
- Can I generate an implementation plan from this?
- Are file locations/components identifiable?
- Are dependencies clear?
- Is scope reasonable?

**Check for:**
- Unknown dependencies
- Unrealistic constraints
- Scope too large
- Conflicting requirements

### 6. Assess Testability

**For each requirement:**
- How will this be tested?
- Is the outcome verifiable?
- Can success be measured?

**For success criteria:**
- Are they specific enough to test?
- Can they be automated?
- Are they objective (not subjective)?

### 7. Check Against Constitution

**If constitution exists:**

```bash
if [ -f ".specify/memory/constitution.md" ]; then
  cat .specify/memory/constitution.md
else
  echo "no-constitution"
fi
```

**Validate:**
- Does spec follow project principles?
- Are patterns consistent?
- Does error handling match standards?
- Are architectural decisions aligned?

**Note any violations with reasoning.**

### 8. Run Cross-Artifact Consistency Check (Optional)

**If plan or tasks exist and `/speckit-analyze` is available:**

Invoke `/speckit-analyze` to check consistency between:
- spec.md (requirements)
- plan.md (implementation approach)
- tasks.md (task list)

**Report any mismatches or gaps found.**

**After a flow-back evolve (FR-025):** If the feature has been through `speckit-spex-evolve`, expect `/speckit-analyze` findings about spec items marked `SUPERSEDED by <ID>` or `RETIRED`, and about completed tasks (`- [x]`/`- [X]`) that implemented them. These are expected and NOT actionable: superseded/retired items are no longer intent and their completed tasks are history. Findings about live spec items remain actionable as usual.

### 9. Generate Review Report

Output the review findings to the console. Do NOT write a `REVIEW-SPEC.md` file. All review information is presented directly in the conversation output.

### 10. Make Recommendation

**If sound (minor issues only):**
- Ready for implementation
- Proceed with `/speckit-implement`

**If needs work (important issues):**
- Fix issues before implementing
- Update spec, re-review

**If major issues:**
- Not ready for implementation
- Significant rework needed
- May need re-brainstorming

### 11. Offer to Fix Issues

After presenting the review report:

**Autonomous mode:** Fix all issues (both Important and Minor) automatically without prompting.

**If Important issues exist (with or without Minor):**

Present a summary of all Important findings as a numbered list, then ask the user (single-select prompt, header: "Fix"):

**"Found N Important issue(s). Fix them now?"**

Options (if Minor issues also exist):
1. **"Fix Important issues"**: "Apply fixes to the spec for all Important findings"
2. **"Fix all (Important + Minor)"**: "Also fix Minor issues in the same pass"
3. **"Skip fixes"**: "Proceed without fixing, review the findings manually"

Options (if no Minor issues):
1. **"Fix Important issues"**: "Apply fixes to the spec for all Important findings"
2. **"Skip fixes"**: "Proceed without fixing, review the findings manually"

If the user selects to fix: apply the fixes directly to `spec.md`, then re-display only the changed sections so the user can verify.

**If only Minor issues exist (no Important):**

Present a summary of all Minor findings, then ask the user (single-select prompt, header: "Fix"):

**"Found N Minor issue(s). Fix them now?"**

Options:
1. **"Fix Minor issues"**: "Apply fixes to the spec"
2. **"Skip fixes"**: "Proceed without fixing"

If the user selects to fix: apply the fixes directly to `spec.md`, then re-display only the changed sections.

**If no issues:** Skip this step entirely.

## Review Checklist

- [ ] Load and read spec thoroughly
- [ ] Check structure (all sections present)
- [ ] Review completeness (no TBD, all covered)
- [ ] Identify ambiguities (vague language)
- [ ] Validate implementability (can plan from this)
- [ ] Assess testability (can verify requirements)
- [ ] Check constitution alignment (if exists)
- [ ] Run `/speckit-analyze` for cross-artifact consistency (if available)
- [ ] Generate review report
- [ ] Make recommendation (ready/needs work/major issues)
- [ ] Offer to fix Important/Minor issues

## Quality Standards

**A sound spec has:**
- All sections complete
- No ambiguous language
- Specific, measurable requirements
- Identified dependencies
- Realistic constraints
- Clear error handling
- Defined edge cases
- Testable success criteria

**A poor spec has:**
- Missing sections
- Vague language
- Unmeasurable requirements
- Unknown dependencies
- Unrealistic constraints
- Unclear error handling
- Ignored edge cases
- Subjective criteria

## Remember

**Reviewing specs saves time in implementation.**

- 1 hour reviewing spec saves 10 hours debugging
- Ambiguities caught early prevent rework
- Complete specs enable smooth TDD
- Sound specs reduce spec/code drift

**Be thorough but not pedantic:**
- Flag real issues, not nitpicks
- Focus on what blocks implementation
- Suggest specific improvements
- Balance perfection with pragmatism

**The goal is implementability, not perfection.**

## Update Flow State

**MANDATORY: Update flow state.** This MUST run on every exit path, including early returns (e.g., "already passed"). Use the flow state script:

```bash
FLOW_STATE=".specify/extensions/spex-gates/scripts/spex-flow-state.sh" && [ -x "$FLOW_STATE" ] && "$FLOW_STATE" gate review-spec
```

This updates the status line to show `S ✓`.

## Auto-Commit (if enabled)

Check the git extension's auto-commit config. Only commit if the user has enabled auto-commit for this stage:

```bash
GIT_CONFIG=".specify/extensions/git/git-config.yml"
if [ -f "$GIT_CONFIG" ] && ! command -v yq >/dev/null 2>&1; then
  echo "spex: yq not found; $GIT_CONFIG ignored, using defaults (install: brew install yq | winget install MikeFarah.yq | https://github.com/mikefarah/yq)" >&2
fi
AUTO_COMMIT=$(yq -r '.auto_commit.after_specify.enabled' "$GIT_CONFIG" 2>/dev/null | tr '[:upper:]' '[:lower:]')
case "$AUTO_COMMIT" in true|yes|on) AUTO_COMMIT=true ;; false|no|off) AUTO_COMMIT=false ;; *) AUTO_COMMIT=$(yq -r '.auto_commit.default' "$GIT_CONFIG" 2>/dev/null | tr '[:upper:]' '[:lower:]') ;; esac
case "$AUTO_COMMIT" in true|yes|on) AUTO_COMMIT=true ;; *) AUTO_COMMIT=false ;; esac
```

If `AUTO_COMMIT` is `true` and there are uncommitted changes:

```bash
if ! git diff --quiet || ! git diff --cached --quiet || [ -n "$(git ls-files --others --exclude-standard specs/ .specify/ 2>/dev/null)" ]; then
  git add -u
  git add specs/ .specify/ 2>/dev/null || true
fi
```

With auto-commit enabled and changes staged, commit with a short subject that
names the specification decision or gap addressed. Follow repository conventions
and preserve applicable trailers. Add a body only when it explains context the
diff cannot supply.

Do NOT suggest manual commit commands or next steps. The workflow continues automatically.
