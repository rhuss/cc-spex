#!/usr/bin/env bash
# All readers of the runbook header against the same runbooks (spec 063 FR-015).
#
# Readers: spex-runbook-status.py (show), spex-runbook-check.py and the awk
# reader in spex-ship-statusline.sh. They have to agree on whether a header is
# valid and on the step count.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SCRIPTS="$REPO_ROOT/spex/scripts"

PASS=0
FAIL=0
WORK=$(mktemp -d)
WORK="$(cd "$WORK" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/.specify" "$WORK/specs/001-x"
touch "$WORK/specs/001-x/spec.md"
printf '{"mode":"flow","spec_dir":"specs/001-x"}' > "$WORK/.specify/.spex-state"
RUNBOOK="$WORK/specs/001-x/RUNBOOK.md"

assert_eq() {
  if [ "$2" = "$3" ]; then
    echo "  PASS: $1"
    PASS=$((PASS + 1))
  else
    echo "  FAIL: $1 (expected '$2', got '$3')"
    FAIL=$((FAIL + 1))
  fi
}

# Each reader prints the step count, or "invalid".
read_status() {
  local out
  out=$(cd "$WORK" && "$SCRIPTS/spex-runbook-status.sh" show "$RUNBOOK" --no-git 2>&1) || { echo "crash"; return; }
  printf '%s' "$out" | jq -r 'if .readable then .steps.total else "invalid" end'
}

read_check() {
  local out rc=0
  # The runbooks here have no step headings, so the checker names every count
  # but 0 in its "does not match" finding.
  out=$("$SCRIPTS/spex-runbook-check.sh" "$RUNBOOK" 2>&1) || rc=$?
  case "$rc:$out" in
    *"does not match"*) printf '%s\n' "$out" | sed -n 's/.*steps_total \([0-9]*\) does not match.*/\1/p' ;;
    1:*"RUNBOOK_CHECK_FAIL frontmatter"*) echo "invalid" ;;
    0:*RUNBOOK_CHECK_PASS*) echo 0 ;;
    *) echo "crash" ;;
  esac
}

read_statusline() {
  local out
  out=$(cd "$WORK" && env -u CLAUDE_PROJECT_DIR SHIP_STATE_FILE="$WORK/.specify/.spex-state" \
    bash "$SCRIPTS/spex-ship-statusline.sh" </dev/null 2>&1 | sed $'s/\033\\[[0-9;]*m//g')
  case "$out" in
    *"WT "*) printf '%s\n' "$out" | sed -n 's|.*WT [^0-9]*[0-9]*/\([0-9]*\).*|\1|p' ;;
    *"spex spec"*R*) echo "invalid" ;;
    *) echo "crash" ;;
  esac
}

# runbook_case <description> <count|invalid> <printf format of the file>
runbook_case() {
  # The text is a printf format on purpose: the cases need \r and raw bytes.
  # shellcheck disable=SC2059
  printf -- "$3" > "$RUNBOOK"
  assert_eq "$1 [status command]" "$2" "$(read_status)"
  assert_eq "$1 [checker]" "$2" "$(read_check)"
  assert_eq "$1 [status line]" "$2" "$(read_statusline)"
}

# A header with the given steps_total line
with_total() {
  printf -- '---\\nrunbook_version: 1\\nfeature: 001-x\\nstatus: drafted\\nmode: light\\n%s\\nstep_results: pending\\n---\\n\\n# Try it\\n' "$1"
}

echo "=== Valid headers ==="
for status in drafted in_progress passed failed stale; do
  runbook_case "status $status" 3 "---\nstatus: $status\nmode: light\nsteps_total: 3\nstep_results: pending,pending,pending\n---\n\nbody\n"
done
runbook_case "100 steps" 100 "$(with_total 'steps_total: 100')"
runbook_case "0 steps" 0 "$(with_total 'steps_total: 0')"
runbook_case "six digits" 999999 "$(with_total 'steps_total: 999999')"
runbook_case "CRLF line ends" 3 '---\r\nstatus: drafted\r\nmode: light\r\nsteps_total: 3\r\nstep_results: pending\r\n---\r\n\r\nbody\r\n'
runbook_case "blank lines in the header" 3 '---\n\nstatus: drafted\n \t\nmode: light\nsteps_total: 3\nstep_results: pending\n\n---\nbody\n'
runbook_case "duplicate key, the last one wins" 4 '---\nstatus: drafted\nmode: light\nsteps_total: x\nsteps_total: 4\nstep_results: pending\n---\nbody\n'
runbook_case "spaces around the number" 3 "$(with_total 'steps_total:   3  ')"
runbook_case "tabs around the number" 3 "$(with_total 'steps_total:\t3\t')"
runbook_case "no space after the colon" 3 "$(with_total 'steps_total:3')"
runbook_case "invalid UTF-8 in the header" 3 '---\nfeature: \377\376\nstatus: drafted\nmode: light\nsteps_total: 3\nstep_results: pending\n---\nbody\n'
runbook_case "invalid UTF-8 in the body" 3 '---\nstatus: drafted\nmode: light\nsteps_total: 3\nstep_results: pending\n---\nbody \377\376\n'
runbook_case "unusual separators in a value" 3 '---\nfeature: a\013b\014c\302\205d\342\200\250e\nstatus: drafted\nmode: light\nsteps_total: 3\nstep_results: pending\n---\nbody\n'
runbook_case "a carriage return inside of a value" 3 '---\nfeature: a\rb\nstatus: drafted\nmode: light\nsteps_total: 3\nstep_results: pending\n---\nbody\n'
runbook_case "empty values" 3 '---\nstatus: drafted\nmode:\nsteps_total: 3\nstep_results:\n---\nbody\n'
runbook_case "a result that is not known" 3 '---\nstatus: passed\nmode: light\nsteps_total: 3\nstep_results: passed,done, x\n---\nbody\n'
runbook_case "no newline at the end" 3 '---\nstatus: drafted\nmode: light\nsteps_total: 3\nstep_results: pending\n---'
runbook_case "more dashes at the end of the header" 3 '---\nstatus: drafted\nmode: light\nsteps_total: 3\nstep_results: pending\n-----\nbody\n'

echo "=== Invalid headers ==="
runbook_case "empty file" invalid ''
runbook_case "no header" invalid '# Try it\n\nbody\n'
runbook_case "text after the opening dashes" invalid '--- x\nstatus: drafted\nmode: light\nsteps_total: 3\nstep_results: pending\n---\nbody\n'
runbook_case "header without an end" invalid '---\nstatus: drafted\nmode: light\nsteps_total: 3\nstep_results: pending\n'
runbook_case "missing status" invalid '---\nmode: light\nsteps_total: 3\nstep_results: pending\n---\nbody\n'
runbook_case "missing mode" invalid '---\nstatus: drafted\nsteps_total: 3\nstep_results: pending\n---\nbody\n'
runbook_case "missing steps_total" invalid '---\nstatus: drafted\nmode: light\nstep_results: pending\n---\nbody\n'
runbook_case "missing step_results" invalid '---\nstatus: drafted\nmode: light\nsteps_total: 3\n---\nbody\n'
runbook_case "line without a colon" invalid '---\nstatus: drafted\nmode: light\nsteps_total: 3\nstep_results: pending\nnonsense\n---\nbody\n'
runbook_case "indented key" invalid '---\nstatus: drafted\n mode: light\nsteps_total: 3\nstep_results: pending\n---\nbody\n'
runbook_case "duplicate key, the last one is invalid" invalid '---\nstatus: drafted\nmode: light\nsteps_total: 4\nsteps_total: x\nstep_results: pending\n---\nbody\n'
for value in 08 +3 1_0 -1 3.0 0x3 '' 1234567 '3 4' three; do
  runbook_case "steps_total '$value'" invalid "$(with_total "steps_total: $value")"
done
runbook_case "digits of another script" invalid "$(with_total 'steps_total: \331\243')"

echo "=== Every reader names the format owner ==="
for reader in spex-runbook-status.py spex-runbook-check.py spex-ship-statusline.sh; do
  assert_eq "$reader names serialize_frontmatter in a comment" "yes" \
    "$(awk '/#.*serialize_frontmatter/ { found = 1 } END { print found ? "yes" : "no" }' "$SCRIPTS/$reader")"
done

echo ""
echo "=== Results: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ] || exit 1
