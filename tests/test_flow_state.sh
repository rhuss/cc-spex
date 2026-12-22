#!/usr/bin/env bash
# Tests for spex-flow-state.sh: invalidate (spec 059 FR-029) and
# nested-implement (spec 063 FR-019 to FR-021).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
FLOW="$REPO_ROOT/spex/scripts/spex-flow-state.sh"

PASS=0
FAIL=0
TMPDIR=""

cleanup() {
  if [ -n "$TMPDIR" ] && [ -d "$TMPDIR" ]; then
    rm -rf "$TMPDIR"
  fi
  TMPDIR=""
}
trap cleanup EXIT

setup_project() {
  TMPDIR=$(mktemp -d)
  cd "$TMPDIR"
  mkdir -p .specify
}

assert_eq() {
  local desc="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then
    echo "  PASS: $desc"
    PASS=$((PASS + 1))
  else
    echo "  FAIL: $desc (expected '$expected', got '$actual')"
    FAIL=$((FAIL + 1))
  fi
}

field() { jq -r ".$1" .specify/.spex-state; }

# ─── Test: invalidate resets clarify and review gates in flow mode ───
echo "=== Test: invalidate in flow mode ==="
setup_project
cat > .specify/.spex-state <<'EOF'
{
  "mode": "flow",
  "feature_branch": "001-x",
  "spec_dir": "specs/001-x",
  "implemented": true,
  "clarified": true,
  "review_spec_passed": true,
  "review_plan_passed": true,
  "review_code_passed": true,
  "triage_spec_passed": true,
  "triage_impl_passed": true
}
EOF
OUT=$("$FLOW" invalidate)
assert_eq "prints confirmation" "gates invalidated" "$OUT"
assert_eq "clarified reset" "false" "$(field clarified)"
assert_eq "review_spec_passed reset" "false" "$(field review_spec_passed)"
assert_eq "review_plan_passed reset" "false" "$(field review_plan_passed)"
assert_eq "review_code_passed reset" "false" "$(field review_code_passed)"
assert_eq "implemented unchanged" "true" "$(field implemented)"
assert_eq "triage_spec_passed unchanged" "true" "$(field triage_spec_passed)"
assert_eq "triage_impl_passed unchanged" "true" "$(field triage_impl_passed)"
assert_eq "spec_dir unchanged" "specs/001-x" "$(field spec_dir)"
cleanup

# ─── Test: invalidate adds false gates that were never set ───
echo "=== Test: invalidate on a fresh flow state ==="
setup_project
printf '{"mode":"flow","spec_dir":"specs/001-x","implemented":false,"clarified":true}\n' > .specify/.spex-state
"$FLOW" invalidate >/dev/null
assert_eq "review_code_passed present and false" "false" "$(field review_code_passed)"
assert_eq "clarified reset" "false" "$(field clarified)"
cleanup

# ─── Test: no state file stays absent ───
echo "=== Test: invalidate without a state file ==="
setup_project
RC=0; OUT=$("$FLOW" invalidate) || RC=$?
assert_eq "exit 0" "0" "$RC"
assert_eq "no output" "" "$OUT"
assert_eq "state file still absent" "absent" "$([ -f .specify/.spex-state ] && echo present || echo absent)"
cleanup

# ─── Test: ship state is left untouched ───
echo "=== Test: invalidate in ship mode ==="
setup_project
printf '{"mode":"ship","stage":"review-code","stage_index":7,"status":"running","ask":"smart"}\n' > .specify/.spex-state
BEFORE=$(shasum .specify/.spex-state | cut -d' ' -f1)
RC=0; OUT=$("$FLOW" invalidate) || RC=$?
assert_eq "exit 0" "0" "$RC"
assert_eq "no output" "" "$OUT"
assert_eq "ship state byte-identical" "$BEFORE" "$(shasum .specify/.spex-state | cut -d' ' -f1)"
cleanup

# ─── Test: SHIP_STATE_FILE override is honored ───
echo "=== Test: invalidate honors SHIP_STATE_FILE ==="
setup_project
printf '{"mode":"flow","review_spec_passed":true}\n' > "$TMPDIR/custom-state"
SHIP_STATE_FILE="$TMPDIR/custom-state" "$FLOW" invalidate >/dev/null
assert_eq "custom state file updated" "false" "$(jq -r .review_spec_passed "$TMPDIR/custom-state")"
cleanup

# ─── Test: nested implementation marker ───
echo "=== Test: nested-implement ==="
unset SHIP_STATE_FILE || true
MARKER=.specify/.spex-nested-state
active() { # prints "yes" or "no", and the message in MESSAGE
  if MESSAGE=$("$FLOW" nested-implement active 2>&1); then ACTIVE=yes; else ACTIVE=no; fi
}
setup_project
active
assert_eq "no marker: not active" "no" "$ACTIVE"
assert_eq "no marker: no output" "" "$MESSAGE"
assert_eq "end without a marker: exit 0, silent" "0:" "$(OUT=$("$FLOW" nested-implement end 2>&1); echo "$?:$OUT")"
assert_eq "begin is silent" "0:" "$(OUT=$("$FLOW" nested-implement begin 2>&1); echo "$?:$OUT")"
assert_eq "begin creates no state file" "no" "$([ -e .specify/.spex-state ] && echo yes || echo no)"
active
assert_eq "after begin: active" "yes" "$ACTIVE"
assert_eq "the message says why and how to clear it" \
  "Review skipped: evolve is running an implementation inside a code review. If that run was interrupted, clear the marker with /speckit-spex-clear or: bash $FLOW nested-implement end" \
  "$MESSAGE"
"$FLOW" nested-implement end
active
assert_eq "after end: not active" "no" "$ACTIVE"
assert_eq "after end: marker gone" "no" "$([ -e "$MARKER" ] && echo yes || echo no)"

NOW=$(date +%s)
marker_case() { # <expected> <description> <content>
  printf '%s' "$3" > "$MARKER"
  active
  assert_eq "$2" "$1" "$ACTIVE"
}
marker_case no "empty marker" ""
marker_case no "text instead of a number" "yesterday"
marker_case no "an expression is not evaluated" "a[\$(touch owned)]"
assert_eq "nothing was executed" "no" "$([ -e owned ] && echo yes || echo no)"
marker_case no "leading zero" "0$NOW"
marker_case no "oversized number" "99999999999999999999999"
marker_case no "start in the future" "$((NOW + 600))"
marker_case no "older than two hours" "$((NOW - 7201))"
marker_case yes "just below two hours" "$((NOW - 7100))"
marker_case yes "with a newline" "$NOW
"

"$FLOW" nested-implement begin
"$FLOW" cleanup
assert_eq "cleanup removes the marker" "no" "$([ -e "$MARKER" ] && echo yes || echo no)"
for mode in flow ship; do
  printf '{"mode":"%s","stage":"review-code","review_code_passed":false}\n' "$mode" > .specify/.spex-state
  BEFORE=$(shasum .specify/.spex-state | cut -d' ' -f1)
  "$FLOW" nested-implement begin
  "$FLOW" nested-implement active >/dev/null
  "$FLOW" nested-implement end
  assert_eq "$mode state untouched" "$BEFORE" "$(shasum .specify/.spex-state | cut -d' ' -f1)"
done
RC=0; "$FLOW" nested-implement bogus >/dev/null 2>&1 || RC=$?
assert_eq "unknown action: usage error" "2" "$RC"
cleanup

# ─── Summary ───
echo ""
echo "=== Results: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ] || exit 1
