# Data Model: Idea Inbox Hardening

## Verification record (`<git-dir>/spex-verified.json`)

| Field | Type | Change | Rule |
|---|---|---|---|
| `version` | integer | unchanged, 1 | any other value: `unreadable` |
| `fingerprint_version` | integer | **new** | missing or not equal to the current one: `stale` |
| `fingerprint` | string | now includes file modes | not equal to the current one: `stale` |
| `head` | string | unchanged | returned by `check` from now on |
| `feature` | string | unchanged | |
| `verified_at` | string | unchanged | |

States: `missing`, `unreadable`, `stale`, `verified`. Only `verified` exits 0.

## Nested implementation marker (`.specify/.spex-nested-state`)

One line: start time in epoch seconds.

| Condition | Active |
|---|---|
| file missing | no |
| content is not a plain number | no |
| start time in the future | no |
| older than 7200 seconds | no |
| otherwise | yes |

Transitions: `begin` writes it. `end`, `cleanup`, `/speckit-spex-clear`, the start of a new ship pipeline, ship's `--resume` steps and the start of ship's stage 7 remove it. Expiry needs no writer.

## Runbook header

No field changes. `runbook_version` stays and has no reader. Valid when every non-blank line is `key:` with an optional value, the keys `status`, `mode`, `steps_total` and `step_results` exist, and `steps_total` matches `0|[1-9][0-9]{0,5}` after spaces around it are removed. When a key appears twice, the last one wins. CRLF line ends, blank lines and invalid UTF-8 are accepted.

## Commit target

| Field | Meaning |
|---|---|
| `kind` | `none` (no reminder), `session` (session's directory), `target` (a resolved checkout) |
| `dir` | absolute top level of the checkout, for `target` |
| `stages` | whether the command stages changes itself (`git add` for the same checkout, `commit -a`) |

## Shared fragments (`spex/scripts/adapters/shared-fragments.json`)

`{"fragments": {"<name>": "<text>"}}`. Referenced as `{shared:<name>}` inside token values. No nesting.
