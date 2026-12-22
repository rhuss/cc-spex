#!/usr/bin/env bash
# Renders the status line for every valid state and prints all outputs, raw
# bytes included, as one text. expected.txt holds this text for the script at
# 95e01b2. tests/test_ship_statusline.sh compares the current script with it.
#
# Usage: generate.sh <path to spex-ship-statusline.sh>
#
# To record a new baseline after a wanted change of the output:
#   tests/fixtures/statusline-063/generate.sh spex/scripts/spex-ship-statusline.sh \
#     > tests/fixtures/statusline-063/expected.txt
set -euo pipefail

STATUSLINE="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
WORK=$(mktemp -d)
WORK="$(cd "$WORK" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT

# The watch line shows the minutes since the start, so "now" is fixed.
NOW=1798000000
mkdir -p "$WORK/bin"
cat > "$WORK/bin/date" <<STUB
#!/bin/sh
case "\$*" in "-u +%s"|"+%s") echo $NOW; exit 0 ;; esac
exec /bin/date "\$@"
STUB
chmod +x "$WORK/bin/date"
iso() { /bin/date -u -r "$1" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || /bin/date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ; }

CTX='{"context_window":{"used_percentage":42}}'

PROJ=""
project() { # new empty project with a spec
  PROJ="$WORK/proj"
  rm -rf "$PROJ"
  mkdir -p "$PROJ/.specify/extensions" "$PROJ/specs/001-x/.walkthrough"
  touch "$PROJ/specs/001-x/spec.md" "$PROJ/specs/001-x/plan.md" "$PROJ/specs/001-x/tasks.md"
}

render() { # <case name> <state json> [args...]
  local name="$1" state="$2"
  shift 2
  printf '%s' "$state" > "$PROJ/.specify/.spex-state"
  printf '### %s\n' "$name"
  (cd "$PROJ" && env -u CLAUDE_PROJECT_DIR PATH="$WORK/bin:$PATH" \
    SHIP_STATE_FILE="$PROJ/.specify/.spex-state" bash "$STATUSLINE" "$@" </dev/null 2>&1) || printf '[exit %s]' "$?"
  printf '\n### %s, with context\n' "$name"
  (cd "$PROJ" && printf '%s\n' "$CTX" | env -u CLAUDE_PROJECT_DIR PATH="$WORK/bin:$PATH" \
    SHIP_STATE_FILE="$PROJ/.specify/.spex-state" bash "$STATUSLINE" "$@" 2>&1) || printf '[exit %s]' "$?"
  printf '\n'
}

ship() { # stage index total ask status
  printf '{"mode":"ship","stage":"%s","stage_index":%s,"total_stages":%s,"ask":"%s","status":"%s"}' "$@"
}

runbook() { # path status steps_total step_results
  printf -- '---\nrunbook_version: 1\nfeature: 001-x\nstatus: %s\nmode: light\nsteps_total: %s\nstep_results: %s\ndrafted_at: abc1234\ndrafted_fingerprint:\ntested_at:\ntested_fingerprint:\nupdated: 2026-12-22\n---\n\n# Try it: Thing\n\nbody\n' \
    "$2" "$3" "$4" > "$1"
}

repeat() { # <word> <count>, comma separated
  awk -v w="$1" -v n="$2" 'BEGIN { for (i = 1; i <= n; i++) printf "%s%s", (i > 1 ? "," : ""), w }'
}

# --- ship and banner: every stage with every status and oversight level ---
project
for mode in "" --banner; do
  i=0
  for stage in specify clarify review-spec plan tasks review-plan implement review-code; do
    for status in running paused failed; do
      render "ship$mode $stage $status" "$(ship "$stage" "$i" 8 smart "$status")" $mode
    done
    i=$((i + 1))
  done
  render "ship$mode done" "$(ship done 8 8 smart completed)" $mode
  render "ship$mode finish" "$(ship finish 7 8 smart running)" $mode
  render "ship$mode unknown stage" "$(ship mystery 3 8 smart running)" $mode
  render "ship$mode always" "$(ship plan 3 8 always running)" $mode
  render "ship$mode never" "$(ship plan 3 8 never running)" $mode
  render "ship$mode one stage" "$(ship plan 0 1 smart running)" $mode
  render "ship$mode 12 stages" "$(ship plan 10 12 smart running)" $mode
  render "ship$mode no count" '{"mode":"ship","stage":"plan","stage_index":3}' $mode
  render "ship$mode legacy" '{"stage":"tasks","stage_index":4,"total_stages":8}' $mode
  render "flow$mode, no runbook" '{"mode":"flow","spec_dir":"specs/001-x"}' $mode
done
printf '{"extensions":{"git":{"enabled":true},"spex-gates":{"enabled":true},"spex-teams":{"enabled":false}}}\n' \
  > "$PROJ/.specify/extensions/.registry"
render "ship with extensions" "$(ship plan 3 8 smart running)"

# --- flow ---
project
FLOW='{"mode":"flow","spec_dir":"specs/001-x","implemented":true,"clarified":true,"review_spec_passed":true}'
ALL='{"mode":"flow","spec_dir":"specs/001-x","implemented":true,"clarified":true,"review_spec_passed":true,"review_plan_passed":true,"review_code_passed":true}'
render "flow all done" "$ALL"
for phase in specify clarify review-spec plan tasks review-plan implement review-code; do
  render "flow running $phase" "{\"mode\":\"flow\",\"spec_dir\":\"specs/001-x\",\"running\":\"$phase\"}"
done
render "flow without spec dir" '{"mode":"flow","spec_dir":"specs/missing"}'
RB="$PROJ/specs/001-x/RUNBOOK.md"
runbook "$RB" drafted 3 pending,pending,pending
render "flow runbook drafted" "$FLOW"
runbook "$RB" in_progress 3 passed,pending,pending
render "flow runbook in progress" "$FLOW"
runbook "$RB" passed 3 passed,skipped,passed
render "flow runbook passed" "$FLOW"
render "flow runbook passed, all done" "$ALL"
runbook "$RB" failed 3 passed,failed,pending
render "flow runbook failed" "$FLOW"
runbook "$RB" stale 3 pending,pending,pending
render "flow runbook stale" "$FLOW"
runbook "$RB" mystery 3 pending,pending,pending
render "flow runbook with an unknown status" "$FLOW"
runbook "$RB" in_progress 120 "$(repeat passed 100),$(repeat pending 20)"
render "flow runbook with 120 steps" "$FLOW"
runbook "$RB" drafted 0 ""
render "flow runbook without steps" "$FLOW"
printf '# no header\n' > "$RB"
render "flow runbook without a header" "$FLOW"
rm "$RB"
runbook "$PROJ/specs/001-x/.walkthrough/RUNBOOK.md" in_progress 4 passed,passed,pending,pending
render "flow runbook in the scratch folder" "$FLOW"
printf '{"extensions":{"spex-collab":{"enabled":true},"spex-gates":{"enabled":true}}}\n' \
  > "$PROJ/.specify/extensions/.registry"
render "flow with collab" "$ALL"
render "flow with collab, triage done" "${ALL%\}},\"triage_spec_passed\":true,\"triage_impl_passed\":true}"

# --- watch ---
project
watch() { # <minutes ago> <extra fields>
  printf '{"mode":"watch","pr_number":%s,"watch_started_at":"%s"%s}' "${3:-42}" "$(iso $((NOW - $1 * 60)))" "$2"
}
for ci in passing failing pending none other; do
  render "watch $ci" "$(watch 5 ",\"last_ci_status\":\"$ci\",\"watch_timeout_minutes\":30")"
done
render "watch counts" "$(watch 5 ',"watch_timeout_minutes":30,"triage_count":2,"ci_fix_attempts":1')"
render "watch default timeout, before" "$(watch 24 '')"
render "watch default timeout, close" "$(watch 25 '')"
render "watch timeout 120, before" "$(watch 114 ',"watch_timeout_minutes":120')"
render "watch timeout 120, close" "$(watch 115 ',"watch_timeout_minutes":120')"
render "watch timeout 0" "$(watch 5 ',"watch_timeout_minutes":0')"
render "watch PR 1234" "$(watch 5 ',"watch_timeout_minutes":30' 1234)"
