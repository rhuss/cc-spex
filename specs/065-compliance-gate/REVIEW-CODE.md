# Code Review: Compliance Gate

**Spec:** specs/065-compliance-gate/spec.md
**Date:** 2026-12-23
**Reviewer:** one independent Claude agent with read-only access. The `spex-deep-review` pipeline did not run, because the spex commands are not installed in this worktree.

## Summary

| Severity | Found | Fixed | Remaining |
|----------|-------|-------|-----------|
| Critical | 0 | 0 | 0 |
| Important | 4 | 4 | 0 |
| Minor | 11 | 10 | 1 |

## Important

1. A second `--record` run recorded code that the first run had refused. Without a known start, nothing is recorded now (exit 3, `reason=no-start`).
2. Requirement IDs in an unusual form (`FR-AUTH-001`, `FR-003A`, `**FR-002 [US1]**`, task boxes, tables) were dropped without a word. They count now.
3. A line that starts with inline triple backticks hid all later requirements.
4. A run without a result kept an old record. It is removed now (FR-012 extended).

## Minor

Fixed: a record that survived a failure without `jq` or on another code state, a row with an ID but no status in a spec without numbers, comments in the result and in the middle of a spec line, markers with a date or in a second paragraph, the wording for evidence, success criteria, warnings and submit, and a `sed` call in the tests that BSD `sed` reads differently.

Remaining: when verify passes without a record, finish does not notice code that a hook or the walkthrough changes afterwards. `speckit.spex.finish.md` has done this for every pass that could not be recorded since spec 055. Now a run without a result takes the same path.
