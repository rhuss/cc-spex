# Feature Specification: Compliance Gate

**Feature Branch**: `065-compliance-gate`

**Created**: 2026-12-23

**Status**: Draft

**Input**: Brainstorm `brainstorm/46-mechanical-compliance-gate.md`, approach A: the agent that verifies a feature decides by itself whether it passed. A script has to decide instead. It reads the agent's result, checks it against the requirements in the spec, and is the only one that marks a feature as verified.

## Clarifications

### Session 2026-12-23

- Q: What format does the result have? → A: Markdown with `Status:` lines, in `specs/<feature>/COMPLIANCE.md`.
- Q: Fail-open or strict by default? → A: A result with a failure always fails. Without a result to check, the gate warns and lets the work pass. `SPEX_COMPLIANCE_STRICT=1` turns that into a failure.
- Q: What happens for a spec without numbered requirements? → A: A warning, and only the statuses are checked. In strict mode the gate fails.
- Q: Does the agent still write totals or a `gate:` field? → A: No. The script counts.
- Q: Does the gate block a commit, or stop an agent that writes the marker itself? → A: No to both. The commit reminder stays a reminder, and the hook goes to the idea inbox.
- Q: The brainstorm calls the marker `.claude-spex-verified-<session>`. Does it still exist? → A: No. Since spec 055 the marker is the verification record in the git directory (`spex-verify-record.sh`). "The marker" means that record here.
- Q: Does a run without a result get the marker? → A: No. The work passes with a warning, but nothing was checked, so nothing is marked as verified. Finish already accepts a pass that was not recorded.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - A wrong verdict is caught (Priority: P1)

A developer lets an agent verify a feature. The agent writes down the status of each requirement. When that result has a gap, an invented status or a forgotten requirement, verification fails, whatever the agent concludes from it.

**Why this priority**: This is the purpose of the feature. Today nothing checks the agent's own verdict.

**Independent Test**: Run the gate on a spec with three requirements and on results with one defect each. Each run fails and names the requirement.

**Acceptance Scenarios**:

1. **Given** a result where every requirement is `IMPLEMENTED`, **When** the gate runs, **Then** it passes and prints the counts.
2. **Given** a result with `Status: IMPLEMENTED (known limitation)`, **When** the gate runs, **Then** it fails and names the requirement and the status.
3. **Given** a result that leaves out a requirement of the spec, **When** the gate runs, **Then** it fails and names that requirement.
4. **Given** a result with a row for a requirement that the spec does not have, **When** the gate runs, **Then** it fails and names that row.
5. **Given** a result with one `MISSING` requirement and a line `gate: PASS`, **When** the gate runs, **Then** it fails.
6. **Given** a requirement marked as superseded or retired in the spec, **When** the result has no row for it, **Then** the gate does not ask for one.

---

### User Story 2 - Only a checked result marks a feature as verified (Priority: P1)

A developer relies on the verification record: finish skips the verification when it exists, and the commit reminder stays silent. The record exists only when the gate has passed.

**Why this priority**: A record without a verdict makes every later check worthless.

**Independent Test**: Run the gate with recording on a passing, a failing and a missing result. Only the first run leaves a record.

**Acceptance Scenarios**:

1. **Given** a passing result, **When** the gate runs with recording, **Then** the pass is recorded for the feature.
2. **Given** a failing result, **When** the gate runs with recording, **Then** nothing is recorded.
3. **Given** a recorded pass and a result for the same feature that now fails, **When** the gate runs, **Then** the record is removed.
4. **Given** a passing result, **When** the code changed since the verification started, **Then** nothing is recorded and the output says why.
5. **Given** a passing result from an earlier run, **When** a new verification started after it was written, **Then** the gate treats it as no result.

---

### User Story 3 - Missing input does not stop anyone by surprise (Priority: P2)

A developer works on a feature without a result file, or with a spec that has no numbered requirements. The gate says what it could not check and lets the work continue. A team that wants certainty sets one variable.

**Why this priority**: Existing projects and older specs must keep working.

**Independent Test**: Run the gate without a result and with a spec without numbers, with and without `SPEX_COMPLIANCE_STRICT=1`.

**Acceptance Scenarios**:

1. **Given** no result, **When** the gate runs, **Then** it warns and passes, and records nothing.
2. **Given** no result and strict mode, **When** the gate runs, **Then** it fails.
3. **Given** a spec without numbered requirements and a result with valid statuses, **When** the gate runs, **Then** it warns and passes.
4. **Given** the same spec and a `MISSING` or unknown status, **When** the gate runs, **Then** it fails.
5. **Given** the same spec and strict mode, **When** the gate runs, **Then** it fails.

### Edge Cases

- A requirement has two rows, or a row has two statuses: the result contradicts itself, so the row counts as invalid.
- A row has no status: the row counts as invalid.
- A requirement ID appears in a code block, a comment or in the middle of a sentence of the spec: it is not a requirement.
- A result has a row for a superseded or retired requirement: an unknown status still fails, `MISSING` does not.
- A result exists but has no status at all: with numbered requirements every requirement lacks its row, so the gate fails. Without them there is no result to check.
- A stale result that has a failure: it still fails.
- Files with Windows line endings give the same answer.
- A partial implementation marked as `IMPLEMENTED` is an error of judgment. The gate cannot see it.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Verify MUST write the status of every live requirement to `COMPLIANCE.md` in the feature's spec directory, as Markdown with one `Status:` line per requirement. It MUST write the file anew in every run.
- **FR-002**: The result MUST NOT ask the agent for totals, a percentage or a `gate:` field. The gate MUST ignore them when they are there.
- **FR-003**: A gate script MUST decide between pass and fail from the spec and the result alone, and MUST count the rows itself.
- **FR-004**: The gate MUST accept exactly two statuses, `IMPLEMENTED` and `MISSING`. Any other value, an addition to a valid value, a row without a status, a row with several statuses and a second row for the same requirement MUST fail.
- **FR-005**: The gate MUST fail when at least one live requirement is `MISSING`.
- **FR-006**: The gate MUST read the numbered requirements (`FR-` and `NFR-` IDs) from the spec and MUST fail when one has no row, or when a row has no requirement in the spec.
- **FR-007**: The gate MUST NOT ask for a row for a requirement marked `SUPERSEDED` or `RETIRED`, and MUST NOT fail because such a requirement is `MISSING`.
- **FR-008**: Without a result to check, the gate MUST print a warning and pass. With `SPEX_COMPLIANCE_STRICT=1` it MUST fail.
- **FR-009**: For a spec without numbered requirements, the gate MUST print a warning and check only the statuses. With `SPEX_COMPLIANCE_STRICT=1` it MUST fail.
- **FR-010**: A passing result that is older than the start of the current verification MUST count as no result.
- **FR-011**: On a pass, and only when asked to record, the gate MUST write the verification record. It MUST NOT write it on a failure, without a result, or when the start of the verification is unknown.
- **FR-012**: When the gate fails or has no result to check, it MUST remove an existing record of the same feature, for whichever code state.
- **FR-013**: Every command that marks a feature as verified MUST do so through the gate. No command text may write the record in another way.
- **FR-014**: The output and exit codes MUST follow `spex-closeout-gate.sh`: one line with the verdict on standard output, explanations on standard error, 0 for pass, 1 for fail, 2 for a usage error. A pass that could not be recorded MUST have its own exit codes, so that verify can tell it from a failed result.
- **FR-015**: Each failure MUST name the requirement or the line that caused it.
- **FR-016**: The gate MUST work for every harness that cc-spex supports: no session variables, no harness tools, and only programs that cc-spex already requires.
- **FR-017**: The gate MUST NOT block a commit, and the commit reminder MUST stay unchanged.
- **FR-018**: The README, the help text and the changelog MUST describe the gate, and the idea inbox MUST have an entry for a hook that stops an agent from writing the record itself.

### Key Entities

- **Result**: `COMPLIANCE.md` in the spec directory. One row per live requirement with ID, status and evidence.
- **Verification record**: `spex-verified.json` in the git directory. It says for which code and which feature verification passed.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Each failure mode that the brainstorm lists as checkable (invented status, dropped row, contradicting totals, marker without verdict) has a test that fails without the gate.
- **SC-002**: In all tests with a failing or missing result, no verification record exists afterwards.
- **SC-003**: The gate finds the numbered requirements in every existing spec of this repository that has them.
- **SC-004**: The suites that passed before the change still pass.

## Assumptions

- Requirement IDs follow the spec template: `- **FR-001**: ...`, optionally with letters (`FR-009a`, `FR-S1`).
- `COMPLIANCE.md` is a normal spec artifact like `REVIEW-CODE.md` and is committed with the feature. Files below `specs/` are not part of the code fingerprint, so writing it does not invalidate a pass.
- The script that stores the record stays callable. Stopping an agent that calls it directly is out of scope.
