---
description: "Create or update flow state for step-by-step SDD workflow tracking"
argument-hint: "[running <phase>|clarified|implemented|gate <name>]"
---

# Flow State Management

This command manages the `.specify/.spex-state` file with `"mode": "flow"` to enable the status line during step-by-step SDD workflow (as opposed to the autonomous ship pipeline).

## Execution

Run the `spex-flow-state.sh` script, passing through all arguments:

```bash
FLOW_STATE=".specify/extensions/spex/scripts/spex-flow-state.sh"
[ -x "$FLOW_STATE" ] || { echo "ERROR: spex-flow-state.sh not found"; exit 1; }
"$FLOW_STATE" "$@"
```

If invoked with no arguments (from the `after_specify` hook), pass `create`:

```bash
"$FLOW_STATE" create
```

If invoked with `--spec-dir` context available (e.g., the spec directory is known), pass it:

```bash
"$FLOW_STATE" create --spec-dir "specs/034-unified-setup-command"
```

## Available Commands

| Command | Hook | What it does |
|---------|------|-------------|
| `create [--spec-dir <dir>]` | `after_specify` | Create or update flow state (preserves gate fields if already exists) |
| `running <phase>` | `before_*` | Set active phase shown as `▶` in status line |
| `running done` | `after_*` | Clear active phase indicator |
| `clarified` | `after_clarify` | Mark clarification complete |
| `implemented` | `after_implement` | Mark implementation complete |
| `gate <name>` | spex-gates hooks | Mark quality gate passed (review-spec, review-plan, review-code) |
| `cleanup` | (manual) | Remove state file and the nested implementation marker |
| `nested-implement begin\|active\|end` | (used by evolve and the review commands) | Mark an implementation run that evolve starts inside a code review, so its review hooks are skipped |

`gate` prints a confirmation. `nested-implement active` prints one line and exits 0 while the marker is active, and exits 1 without output otherwise. All other commands are silent unless an error occurs. Ship mode state files are never overwritten.
