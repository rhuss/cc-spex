---
description: "Review code against spec compliance with deviation tracking and evolution triggers"
---

# Code Review Against Specification

## Nested Run Guard (first step)

Run this before anything else, also before any flow state update:

```bash
FLOW_STATE=".specify/extensions/spex-gates/scripts/spex-flow-state.sh"; [ -x "$FLOW_STATE" ] && "$FLOW_STATE" nested-implement active
```

If it prints a line that starts with `Review skipped:`, print that line and **stop**. `/speckit-spex-evolve` is running an implementation inside a code review, and that outer review continues afterwards. Do not review, do not update the flow state, and do not mark any gate as passed. Without output, continue below.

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

## Flow Status Update (before review starts)

If review-code is running, implementation is by definition done. Mark it immediately so the status line shows `impl ✓` during the review:

```bash
FLOW_STATE=".specify/extensions/spex-gates/scripts/spex-flow-state.sh" && [ -x "$FLOW_STATE" ] && "$FLOW_STATE" implemented && "$FLOW_STATE" running review-code
```

## IMPORTANT: Deep Review Extension Check

**Before starting any review work**, check if the `spex-deep-review` extension is enabled:

```bash
# Check via extensions registry
jq -r '.extensions["spex-deep-review"].enabled // false' .specify/extensions/.registry 2>/dev/null
```

If deep review is enabled, this command MUST invoke `speckit.spex-deep-review.run` after spec compliance passes (>= 95%). Do NOT produce only a basic compliance review when deep-review is active. When cc-review is detected by spex-deep-review, the enhanced review (with external tools like CodeRabbit, Copilot, Codex) runs instead of the simplified fallback. See step 9a below for details.

## Overview

Review code implementation against specification to ensure compliance.

**Key Difference from Standard Code Review:**
- Primary focus: **Does code match spec?**
- Secondary focus: Code quality, patterns, best practices
- Output: **Compliance score** + deviation list
- Triggers: **Spec evolution** if mismatches found

## When to Use

- After implementation complete (called via spex-gates hook on after_implement)
- Before merging/deploying code
- When validating existing code against spec
- As part of verification workflow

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

Code review against spec requires a spec to compare against.
Use `speckit-spex-brainstorm` or `/speckit-specify` to create one first.
```

## The Process

### 1. Load Spec and Code

**Read specification:**
```bash
cat specs/features/[feature-name].md
```

**Identify implementation files:**
```bash
# From implementation plan or code exploration
ls -la [implementation-files]
```

### 2. Review Functional Requirements

**Assess compliance against LIVE spec items only (after an evolve).**

A feature that has been through `speckit-spex-evolve` records accepted changes with flow-back markers. Build the compliance set from **live** spec items only — items with no trailing `**SUPERSEDED by <ID>**`, `**SUPERSEDED**` (the ID-less form on superseded acceptance scenarios and edge-case entries), or `**RETIRED**` marker:

- **FR-022**: An item marked `SUPERSEDED by <ID>`, the ID-less `**SUPERSEDED**`, or `RETIRED` is no longer intent. It MUST NOT be counted as unmet, and MUST NOT appear as a deviation or missing requirement. Assess the live replacement item instead.
- **FR-023**: Do NOT raise a finding whose only evidence is the wording of a completed task (`- [x]`/`- [X]`) in `tasks.md`. Completed tasks that implemented a now-superseded item are history, not obligations; a completed task's old wording differing from the current spec is not a deviation.
- **FR-024**: Still report every **live** spec item the code does not satisfy. Removing superseded/retired noise MUST NOT suppress genuine gaps against current intent.

**For each live functional requirement in spec:**

1. **Find implementation** in code
2. **Compare behavior**: Does code do what spec says?
3. **Check completeness**: All aspects implemented?
4. **Note deviations**: Any differences?

**Create compliance matrix:**
```
Requirement 1: [Spec text]
  Implementation: [file:line]
  Status: Compliant | Deviation | Missing
  Notes: [If deviation, explain]

Requirement 2: [Spec text]
  ...
```

### 3. Review Error Handling

**For each error case in spec:**

1. **Find error handling** in code
2. **Check error response**: Matches spec?
3. **Verify error codes**: Correct HTTP status / error codes?
4. **Test error messages**: Clear and helpful?

**Error handling compliance:**
```
Error Case 1: [From spec]
  Implemented: Yes/No
  Location: [file:line]
  Response: [What code returns]
  Spec Expected: [What spec says]
  Status: Compliant / Deviation
```

### 4. Review Edge Cases

**For each edge case in spec:**

1. **Find handling** in code
2. **Check behavior**: Matches spec?
3. **Verify tests**: Edge case tested?

### 5. Check for Extra Features

**Identify code features NOT in spec:**

- Functions/endpoints not mentioned in spec
- Behavior beyond spec requirements
- Additional error handling
- Extra validations

**For each extra feature:**
- Document what it does
- Assess: Helpful addition or scope creep?
- Note for potential spec update

### 6. Calculate Compliance Score

**Formula:**
```
Compliance % = (Compliant Requirements / Total Requirements) x 100
```

**Include:**
- Functional requirements
- Error cases
- Edge cases
- Non-functional requirements

### 7. Generate Report

**Report structure:**

```markdown
# Code Review: [Feature Name]

**Spec:** specs/features/[feature].md
**Date:** YYYY-MM-DD
**Reviewer:** Claude (speckit.spex-gates.review-code)

## Compliance Summary

**Overall Score: XX%**

- Functional Requirements: X/X (XX%)
- Error Handling: X/X (XX%)
- Edge Cases: X/X (XX%)
- Non-Functional: X/X (XX%)

## Detailed Review

### Functional Requirements

#### Requirement 1: [Spec text]
**Implementation:** src/[file]:line
**Status:** Compliant
**Notes:** Correctly implemented as specified

#### Requirement 2: [Spec text]
**Implementation:** src/[file]:line
**Status:** Deviation
**Issue:** [What differs from spec]
**Impact:** [Minor/Major]
**Recommendation:** [Update spec / Fix code]

### Error Handling

[Similar format for each error case]

### Edge Cases

[Similar format for each edge case]

### Extra Features (Not in Spec)

#### [Feature name]
**Location:** src/[file]:line
**Description:** [What it does]
**Assessment:** [Helpful / Scope creep]
**Recommendation:** [Add to spec / Remove]

## Code Quality Notes

[Secondary observations about code quality, patterns, etc.]

## Recommendations

### Critical (Must Fix)
- [ ] [Issue requiring immediate attention]

### Spec Evolution Candidates
- [ ] [Deviation that might warrant spec update]

### Optional Improvements
- [ ] [Nice-to-have suggestions]

## Conclusion

[Overall assessment]

**Next Steps:**
- If compliance < 100%: Use `speckit-spex-evolve` to reconcile deviations
- If compliance = 100%: Proceed to verification
```

### 7b. Spec-Declared Constants Check

**This check activates ONLY when the spec contains a `## Constants` section.** If no such section exists, skip this entire step silently (zero false positives, per FR-010).

#### Parsing Constants from the Spec

Search the spec for a `## Constants` heading. If found, extract constant declarations from the lines between `## Constants` and the next `##` heading (or EOF). Two bullet formats are supported:

- `- NAME = value` (equals separator)
- `- NAME: value` (colon separator)

```bash
# Extract the ## Constants section content (skip heading, stop before next ## heading)
awk '/^## Constants$/{found=1; next} /^## /{found=0} found{print}' "$FEATURE_SPEC" | grep -E '^[[:space:]]*-[[:space:]]+[A-Z_]+[[:space:]]*[=:][[:space:]]*' | while read -r line; do
  # Parse name and value (use POSIX [[:space:]] for macOS BSD sed compatibility)
  NAME=$(echo "$line" | sed -E 's/^[[:space:]]*-[[:space:]]+([A-Z_]+)[[:space:]]*[=:][[:space:]]*.*/\1/')
  VALUE=$(echo "$line" | sed -E 's/^[[:space:]]*-[[:space:]]+[A-Z_]+[[:space:]]*[=:][[:space:]]*(.*)/\1/' | sed -E 's/[[:space:]]*$//')
  echo "$NAME=$VALUE"
done

# Warn about unparseable lines in the Constants section
awk '/^## Constants$/{found=1; next} /^## /{found=0} found{print}' "$FEATURE_SPEC" | grep -v -E '^[[:space:]]*$' | grep -v -E '^[[:space:]]*-[[:space:]]+[A-Z_]+[[:space:]]*[=:][[:space:]]*' | while read -r line; do
  echo "WARNING: Unparseable constants line: $line"
done
```

**Rules:**
- Constant names consist of uppercase letters and underscores (e.g., `NULL_THRESHOLD`, `SKEW_LIMIT`)
- Values are compared as strings, not parsed numerically. Threshold expressions like `>5%` or `+/-1` are valid values
- Lines that do not match either supported format MUST be skipped with a warning listing the unparseable lines

#### Checking Code for Constants

For each parsed constant:

1. **Search the codebase** for definitions matching the constant name:
   ```bash
   rg -n "\b${NAME}\b" --type-not md --type-not yaml -- . | grep -v '^\./specs/' | grep -v '^\./\.specify/'
   ```

2. **Check value match**: Compare the spec-declared value with the code-defined value. Values are compared as trimmed strings. Report a drift finding if they differ:
   ```
   DRIFT: ${NAME}
     Spec value:  ${SPEC_VALUE}
     Code value:  ${CODE_VALUE}
     Code file:   ${FILE_PATH}:${LINE}
   ```

3. **Check consolidation** (cross-constant, after all individual checks): Collect the set of all files that define any spec-declared constant. If the union of defining files contains more than one distinct file, report a single consolidation finding:
   ```
   CONSOLIDATION: Spec-declared constants are spread across multiple files.
     Recommend defining all spec-declared constants in a single module.
     Files: ${FILE1}, ${FILE2}, ...
   ```

4. **Check for missing constants**: If a spec-declared constant is not found anywhere in the codebase, report it:
   ```
   MISSING: ${NAME} declared in spec but not found in code.
   ```

#### Including Constants Findings in the Report

Add a "Spec-Declared Constants" section to the compliance report (after "Extra Features"):

```markdown
### Spec-Declared Constants

| Constant | Spec Value | Code Value | File | Status |
|----------|-----------|------------|------|--------|
| NULL_THRESHOLD | 5% | 5% | src/config.py:12 | Match |
| SKEW_LIMIT | 1.0 | 2.0 | src/config.py:13 | DRIFT |
| CV_LIMIT | 30% | - | - | MISSING |
```

If a CONSOLIDATION finding exists, add a row below the table:
```markdown
**Consolidation**: Constants spread across 3 files (src/config.py, src/utils.py, src/defaults.py). Recommend a single module.
```

**Scoring formula**: Each spec-declared constant contributes one check to the compliance denominator. Match = pass (no deviation). DRIFT, MISSING = fail (one deviation each). CONSOLIDATION = one additional deviation regardless of how many constants are affected. After including constants findings, recalculate the Overall Compliance Score from Step 6 to reflect these additional deviations before proceeding to Step 8.

### 8. Deep Review Enhancement (if extension enabled)

**First, parse flags from the invocation arguments:**

When this command is invoked with arguments, extract flags before treating the remainder as hint text:

- `--no-external`: disable all external tools
- `--no-coderabbit`: disable CodeRabbit only
- `--no-copilot`: disable Copilot only
- `--no-codex`: disable Codex only
- `--external`: enable all external tools
- `--coderabbit`: enable CodeRabbit only
- `--copilot`: enable Copilot only
- `--codex`: enable Codex only

Flags are consumed and removed from the argument string. The remaining text (if any) becomes the hint text.

**Resolve external tool settings (defaults + flag overrides):**

```bash
# Read defaults from deep-review extension config. A tool is on unless its key is a clear
# false (false/no/off); a missing key, a non-boolean value, or a missing yq all mean true.
DEEP_REVIEW_CONFIG=".specify/extensions/spex-deep-review/deep-review-config.yml"
if [ -f "$DEEP_REVIEW_CONFIG" ] && ! command -v yq >/dev/null 2>&1; then
  echo "spex: yq not found; $DEEP_REVIEW_CONFIG ignored, using defaults (install: brew install yq | winget install MikeFarah.yq | https://github.com/mikefarah/yq)" >&2
fi
DEFAULT_CODERABBIT=$(yq -r '.external_tools.coderabbit' "$DEEP_REVIEW_CONFIG" 2>/dev/null | tr '[:upper:]' '[:lower:]')
case "$DEFAULT_CODERABBIT" in
  true|yes|on) DEFAULT_CODERABBIT=true ;;
  false|no|off) DEFAULT_CODERABBIT=false ;;
  *) DEFAULT_CODERABBIT=true ;;
esac
DEFAULT_COPILOT=$(yq -r '.external_tools.copilot' "$DEEP_REVIEW_CONFIG" 2>/dev/null | tr '[:upper:]' '[:lower:]')
case "$DEFAULT_COPILOT" in
  true|yes|on) DEFAULT_COPILOT=true ;;
  false|no|off) DEFAULT_COPILOT=false ;;
  *) DEFAULT_COPILOT=true ;;
esac
DEFAULT_CODEX=$(yq -r '.external_tools.codex' "$DEEP_REVIEW_CONFIG" 2>/dev/null | tr '[:upper:]' '[:lower:]')
case "$DEFAULT_CODEX" in
  true|yes|on) DEFAULT_CODEX=true ;;
  false|no|off) DEFAULT_CODEX=false ;;
  *) DEFAULT_CODEX=true ;;
esac
```

```
Resolution logic:

1. Start with config defaults:
   coderabbit = DEFAULT_CODERABBIT
   copilot    = DEFAULT_COPILOT
   codex      = DEFAULT_CODEX

2. Apply flag overrides (flags always win over defaults):
   --external       -> coderabbit = true,  copilot = true,  codex = true
   --no-external    -> coderabbit = false, copilot = false, codex = false
   --coderabbit     -> coderabbit = true
   --no-coderabbit  -> coderabbit = false
   --copilot        -> copilot = true
   --no-copilot     -> copilot = false
   --codex          -> codex = true
   --no-codex       -> codex = false

3. Flags are applied in order. Later flags override earlier ones:
   --external --no-copilot -> coderabbit = true, copilot = false
   --no-external --coderabbit -> coderabbit = true, copilot = false

The resolved values stay in this command; they document what the flags mean here.
The deep-review command re-resolves every tool from its own config and applies only
the CLI flags forwarded to it. External tool settings passed as prompt text are
ignored by deep-review by design, so the flags themselves are what gets forwarded.
```

**After spec compliance is calculated, check for deep review:**

**If deep review is enabled AND spec compliance >= 95% (or no spec exists):**
- Invoke `speckit.spex-deep-review.run` with:
  - Stage 1 compliance score (or null if no spec)
  - Invocation context: `quality-gate` if called from hook, `manual` if called directly
  - Hint text: remaining argument text after flag extraction
  - The external-tool CLI flags from this invocation, in their original order (`--external`, `--no-external`, `--coderabbit`, `--no-coderabbit`, `--copilot`, `--no-copilot`, `--codex`, `--no-codex`), passed as flags to the deep-review command. Do NOT pass external tool settings as prompt text: deep-review reads its own config and applies only the forwarded flags.
  - Spec path and feature directory
- Wait for deep review to complete before proceeding
- Deep review includes a post-fix spec compliance check (Step 7b) that catches requirements dropped during the fix loop. If deep review reports dropped requirements, treat them as Critical findings that must be resolved before proceeding.

**If deep review is enabled AND spec compliance < 95%:**
- Do NOT invoke deep review
- Report the compliance score and non-compliant requirements
- Instruct the user to fix spec compliance issues first

**If deep review is NOT enabled:**
- Continue with standard review behavior (steps 9b below)

### 9b. Trigger Evolution if Needed

**If deviations found (standard review path, no deep-review):**
- Present review results to user
- Recommend using `speckit-spex-evolve`
- Don't proceed to verification until resolved

**If 100% compliant (standard review path):**
- Approve for verification
- Proceed to `speckit.spex.finish`

## Assessment Criteria

### Compliant
- Code does exactly what spec says
- No deviations in behavior
- All aspects covered

### Minor Deviation
- Small differences (naming, details)
- Non-breaking additions
- Better error messages than spec
- Typically: Update spec

### Major Deviation
- Different behavior than spec
- Missing functionality
- Wrong error handling
- Typically: Fix code or evolve spec

### Missing
- Spec requires it, code doesn't have it
- Critical gap
- Must fix code

## Anti-Rationalization: What You Must NOT Do

**DO NOT skip checking ANY requirement.** Each spec requirement must be verified against code. Not "spot checking." Not "seems fine." Every. Single. One.

**DO NOT assume compliance.** "It looks right" is not compliance. "I think it matches" is not compliance. Show the code location. Compare the behavior. Document the status.

**DO NOT hide deviations.** A deviation is not a failure; it's information. Hiding deviations breaks the feedback loop. Report every deviation, even minor ones.

**DO NOT proceed with deviations unresolved.** 89% compliance is NOT ready for verification. 99% compliance is NOT ready for verification. Only 100% compliance proceeds to verification.

**DO NOT rationalize scope creep.** "But this feature is useful!" is not justification for unspecified code. Either add it to the spec (via evolution) or remove it. Undocumented features are invisible bugs.

**DO NOT conflate code quality with spec compliance.** Code can be beautiful AND non-compliant. Code can be ugly AND compliant. Check both, report both, but never confuse them.

## Remember

**Spec compliance is primary concern.**

This is not just code quality review; it's **spec validation**.

- Does code match spec? (Most important)
- Is code quality good? (Secondary)
- Any improvements? (Tertiary)

**100% compliance is the goal.**

- < 90%: Significant issues, fix before proceeding
- 90-99%: Minor deviations, likely spec updates
- 100%: Perfect compliance, ready for verification

**Deviations trigger evolution.**

- Don't force-fit wrong spec
- Don't ignore deviations
- Use `speckit-spex-evolve` to reconcile

**The code and spec must tell the same story.**

**Evidence before assertions. Always.**

## Update Flow State

**MANDATORY: Update flow state.** This MUST run on every exit path. Use the flow state script:

```bash
FLOW_STATE=".specify/extensions/spex-gates/scripts/spex-flow-state.sh" && [ -x "$FLOW_STATE" ] && { "$FLOW_STATE" gate review-code || true; "$FLOW_STATE" implemented; }
```

This updates the status line to show both `impl ✓` and `R ✓`. If code review passed, implementation is by definition complete.

## Next Steps (tell the user)

After code review passes, tell the user:

```
Code review complete. To close out this feature:
  1. /speckit-spex-walkthrough   (try the feature with a runbook)
  2. /clear                      (free context for final gate)
  3. /speckit-spex-finish         (verify + merge/PR, all-in-one)
```

This prompt is mandatory on every PASS exit. The user needs to know how to finalize.
