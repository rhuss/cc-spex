# Tasks: Compliance Gate

**Input**: `specs/065-compliance-gate/` (spec.md, plan.md, contracts/spex-compliance-gate.md)

**Tests**: Included (SC-001).

## Phase 1: The gate (US1, US3)

- [ ] T001 [US1] Write `tests/test_compliance_gate.sh`: each failure mode of the brainstorm, the edge cases and both strict cases (FR-003 to FR-010, FR-014, FR-015)
- [ ] T002 [US1] Implement the check in `spex/scripts/spex-compliance-gate.sh` (FR-003 to FR-007, FR-014 to FR-016)
- [ ] T003 [US3] Add the cases without a result, without numbered requirements and with an old result, and strict mode (FR-008 to FR-010)
- [ ] T004 [US1] Check the parser against all specs of this repository in the suite (SC-003)

## Phase 2: The record (US2)

- [ ] T005 [US2] Add `--record` and the removal of a record after a failure (FR-011, FR-012, FR-014)
- [ ] T006 [US2] Add the script to `SCRIPTS_spex_gates` in the `Makefile`, add a `test-compliance-gate` target, run `make sync-scripts`

## Phase 3: The verify command

- [ ] T007 [US1] Change step 3, 6 and 7 of `speckit.spex-gates.verify.md`: write `COMPLIANCE.md`, run the gate, record through the gate; remove totals and `gate:` (FR-001, FR-002, FR-013)
- [ ] T008 [US2] Add checks of the command texts to the suite: no `gate:` field, no direct `record` call, the code blocks run (FR-002, FR-013)

## Phase 4: Documentation

- [ ] T009 Update README.md, `spex/docs/help.md`, CHANGELOG.md, brainstorm 46, the overview and the idea inbox (FR-018)
- [ ] T010 Run `make test-fast`, then `make test` once (SC-004, FR-017)
