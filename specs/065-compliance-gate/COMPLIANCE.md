# Compliance

FR-001: Verify MUST write the status of every live requirement to `COMPLIANCE.md` in the feature's spec directory, as Markdown with one `Status:` line per requirement
  Status: IMPLEMENTED
  Evidence: speckit.spex-gates.verify.md step 3; tests "the template in step 3 is valid"

FR-002: The result MUST NOT ask the agent for totals, a percentage or a `gate:` field
  Status: IMPLEMENTED
  Evidence: speckit.spex-gates.verify.md step 3; tests "MISSING with gate: PASS", "asks for no gate field"

FR-003: A gate script MUST decide between pass and fail from the spec and the result alone, and MUST count the rows itself
  Status: IMPLEMENTED
  Evidence: spex/scripts/spex-compliance-gate.sh, awk END block; tests "all implemented", "every kind is counted"

FR-004: The gate MUST accept exactly two statuses, `IMPLEMENTED` and `MISSING`
  Status: IMPLEMENTED
  Evidence: spex-compliance-gate.sh, row checks; tests "Failure mode: invented status", "Rows that contradict themselves"

FR-005: The gate MUST fail when at least one live requirement is `MISSING`
  Status: IMPLEMENTED
  Evidence: spex-compliance-gate.sh, missing count; test "MISSING with gate: PASS"

FR-006: The gate MUST read the numbered requirements (`FR-` and `NFR-` IDs) from the spec and MUST fail when one has no row, or when a row has no requirement in the spec
  Status: IMPLEMENTED
  Evidence: spex-compliance-gate.sh id_of; tests "dropped row", "unknown requirement", "not dropped: ..."

FR-007: The gate MUST NOT ask for a row for a requirement marked `SUPERSEDED` or `RETIRED`, and MUST NOT fail because such a requirement is `MISSING`
  Status: IMPLEMENTED
  Evidence: spex-compliance-gate.sh, retired; tests "only live requirements need a row", "a superseded requirement cannot be missing"

FR-008: Without a result to check, the gate MUST print a warning and pass
  Status: IMPLEMENTED
  Evidence: spex-compliance-gate.sh no_result; tests "no result", "no result, strict"

FR-009: For a spec without numbered requirements, the gate MUST print a warning and check only the statuses
  Status: IMPLEMENTED
  Evidence: spex-compliance-gate.sh, end of the script; tests "No numbered requirements"

FR-010: A passing result that is older than the start of the current verification MUST count as no result
  Status: IMPLEMENTED
  Evidence: spex-compliance-gate.sh, comparison with spex-verify-start; tests "old result"

FR-011: On a pass, and only when asked to record, the gate MUST write the verification record
  Status: IMPLEMENTED
  Evidence: spex-compliance-gate.sh, --record; tests "The record", "A pass that cannot be recorded"

FR-012: When the gate fails or has no result to check, it MUST remove an existing record of the same feature, for whichever code state
  Status: IMPLEMENTED
  Evidence: spex-compliance-gate.sh revoke; tests "removes the record"

FR-013: Every command that marks a feature as verified MUST do so through the gate
  Status: IMPLEMENTED
  Evidence: speckit.spex-gates.verify.md step 7; test "neither does another command"

FR-014: The output and exit codes MUST follow `spex-closeout-gate.sh`: one line with the verdict on standard output, explanations on standard error, 0 for pass, 1 for fail, 2 for a usage error
  Status: IMPLEMENTED
  Evidence: spex-compliance-gate.sh, exit codes 0 to 4; tests "Usage", "exit 3", "exit 4"

FR-015: Each failure MUST name the requirement or the line that caused it
  Status: IMPLEMENTED
  Evidence: spex-compliance-gate.sh problem(); tests "names the requirement", "names the row", "names the line"

FR-016: The gate MUST work for every harness that cc-spex supports: no session variables, no harness tools, and only programs that cc-spex already requires
  Status: IMPLEMENTED
  Evidence: spex-compliance-gate.sh uses sh, awk, sed, find, tr and git only, no session variables; tested with dash and mawk

FR-017: The gate MUST NOT block a commit, and the commit reminder MUST stay unchanged
  Status: IMPLEMENTED
  Evidence: no change in spex/scripts/hooks (git diff e856ffa -- spex/scripts/hooks is empty)

FR-018: The README, the help text and the changelog MUST describe the gate, and the idea inbox MUST have an entry for a hook that stops an agent from writing the record itself
  Status: IMPLEMENTED
  Evidence: README.md "Compliance gate", spex/docs/help.md, CHANGELOG.md, brainstorm/idea-inbox.md verification-record-write-guard
