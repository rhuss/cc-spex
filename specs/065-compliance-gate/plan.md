# Implementation Plan: Compliance Gate

**Branch**: `065-compliance-gate` | **Date**: 2026-12-23 | **Spec**: [spec.md](spec.md)

## Summary

A new script `spex-compliance-gate.sh` reads `spec.md` and `COMPLIANCE.md`, decides, and calls `spex-verify-record.sh` when asked to record. The verify command writes the result, runs the gate in step 3 and records through it in step 7. The interface is in [contracts/spex-compliance-gate.md](contracts/spex-compliance-gate.md).

## Technical Context

**Language/Version**: POSIX `sh` and `awk` (macOS and Linux), Markdown

**Primary Dependencies**: `git`, `awk`, `find`; `jq` and Python only through `spex-verify-record.sh`, which needs them already

**Storage**: `specs/<feature>/COMPLIANCE.md`, `<git-dir>/spex-verified.json`, `<git-dir>/spex-verify-start`

**Testing**: new suite `tests/test_compliance_gate.sh`, part of `make test-fast`

**Target Platform**: Claude Code, Codex, OpenCode on macOS and Linux

## Constitution Check

| Principle | Result |
|---|---|
| II, III. Extensions self-contained and independent | Pass: `spex-gates` gets its copy through `make sync-scripts` |
| IV. Quality gates | Pass: the verdict no longer depends on the agent |
| V. Naming | Pass: `spex-` prefix, no new command |
| VII. State as scripts | Pass: a decision moves from prose into a script |
| Documentation in the same change | Pass: README, help text, changelog |

## Decisions

1. **One script, two calls.** Verify checks in step 3 and records in step 7, because tests, drift and success criteria come in between or after. `--record` repeats the check, so a record never depends on what the agent remembers from step 3.
2. **The record script stays separate.** Hooks and finish read the record through it. The gate is its only caller for `record`.
3. **No result, no record.** The run passes with a warning. Verify reports `pass not recorded`, which finish and submit already handle.
4. **No pass revokes.** This holds for a failure and for a run without a result. `specs/` is not part of the fingerprint. After a change of the spec, an old record would still say "verified" for the same code, and finish would skip the verification.
5. **Old results do not count.** `COMPLIANCE.md` is committed, so a result of an earlier run is always there. The gate compares its time with the start file that `begin` writes. A failure in an old result still fails.
6. **Strict parser.** Only the documented row form counts. A row that the parser does not recognize ends up as a requirement without a row, so mistakes in the format fail instead of passing.

## Project Structure

```text
spex/scripts/spex-compliance-gate.sh                                  # new
spex/scripts/spex-verify-record.sh                                    # comments only
spex/extensions/spex-gates/commands/speckit.spex-gates.verify.md      # steps 3, 6 and 7
spex/extensions/spex-gates/scripts/, spex/extensions/spex/scripts/    # copies
tests/test_compliance_gate.sh                                         # new
Makefile, README.md, CHANGELOG.md, spex/docs/help.md, brainstorm/
```
