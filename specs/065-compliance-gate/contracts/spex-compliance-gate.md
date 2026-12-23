# Contract: `spex-compliance-gate.sh`

```text
spex-compliance-gate.sh [--record] <spec-dir>
```

Runs from inside the repository. `--record` also writes the verification record when the result passes.

## Result file

`<spec-dir>/COMPLIANCE.md`, one row per live requirement:

```markdown
FR-001: Short text of the requirement
  Status: IMPLEMENTED
  Evidence: src/app.sh:12, tests/test_app.sh "starts"
```

- A row starts with the ID at the start of a line, followed by a colon. A list marker, heading marks and bold are allowed around it.
- Evidence stays on one line. HTML comments are ignored.
- The status is `IMPLEMENTED` or `MISSING`, with nothing after it.
- For a spec without numbered requirements, any text can take the place of the ID.

## Output

| Standard output | When | Exit |
|---|---|---|
| `COMPLIANCE_PASS total=N implemented=N` | the result passes | 0 |
| `COMPLIANCE_FAIL missing=N invalid=M unmapped=K` | the result has a failure | 1 |
| `COMPLIANCE_SKIP` | no result to check | 0 |
| `COMPLIANCE_STRICT_FAIL` | strict mode: no result, or no numbered requirements | 1 |

`unmapped` counts requirements without a row and rows without a requirement. With `--record`, the output of `spex-verify-record.sh record` follows after `COMPLIANCE_PASS`. Warnings and one line per failure go to standard error.

| Exit code | Meaning |
|---|---|
| 0 | pass, or nothing to check |
| 1 | fail |
| 2 | usage error, or no `spec.md` |
| 3 | the result passes, but the code changed during the verification or its start is unknown; not recorded |
| 4 | the result passes, but the record could not be written |

## Environment

`SPEX_COMPLIANCE_STRICT=1`: fail when there is no result, or when the spec has no numbered requirements.
