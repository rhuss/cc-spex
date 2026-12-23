#!/bin/sh
# spex-compliance-gate.sh - Decide whether a feature complies with its spec
#
# Verify writes the status of each requirement to <spec-dir>/COMPLIANCE.md. This
# script reads that result, compares it with the requirements in spec.md and
# decides. Totals and verdicts in the result are ignored. It is the only caller
# of `spex-verify-record.sh record`, so only a checked result marks a feature as
# verified (spec 065).
#
# Usage:
#   spex-compliance-gate.sh [--record] <spec-dir>
#
# Arguments:
#   --record    Write the verification record when the result passes
#   spec-dir    Path to the feature spec directory
#
# Environment:
#   SPEX_COMPLIANCE_STRICT   Set to "1" to fail when there is no result to check,
#                            or when the spec has no numbered requirements
#
# Exit codes:
#   0   Pass, or no result to check (never recorded)
#   1   Fail
#   2   Usage error, or no spec.md
#   3   The result passes, but the code changed during the verification, spex was
#       updated, or no verification was started (not recorded)
#   4   The result passes, but the record could not be written
#
# Output (stdout; explanations go to stderr):
#   COMPLIANCE_PASS total=N implemented=N
#   COMPLIANCE_FAIL missing=N invalid=M unmapped=K
#                           unmapped: requirements without a row and rows
#                           without a requirement
#   COMPLIANCE_SKIP         No result to check
#   COMPLIANCE_STRICT_FAIL  No result or no numbered requirements in strict mode
#
# Without a pass, a record that marks this feature as verified is removed: a
# change of the spec does not change the code fingerprint, so the record would
# stay valid.

usage() {
  echo "Usage: spex-compliance-gate.sh [--record] <spec-dir>" >&2
  echo "" >&2
  echo "Check COMPLIANCE.md against the requirements in spec.md." >&2
  echo "Set SPEX_COMPLIANCE_STRICT=1 to require a result and numbered requirements." >&2
  exit 2
}

RECORD_PASS=false
SPEC_DIR=""
for arg in "$@"; do
  case "$arg" in
    --record) RECORD_PASS=true ;;
    -*) usage ;;
    *) [ -z "$SPEC_DIR" ] || usage; SPEC_DIR="$arg" ;;
  esac
done
[ -n "$SPEC_DIR" ] || usage

if [ ! -d "$SPEC_DIR" ]; then
  echo "ERROR: Spec directory not found: $SPEC_DIR" >&2
  exit 2
fi
# awk reads a name like a=b as an assignment, unless it starts with ./ or /
case "$SPEC_DIR" in /*|./*) ;; *) SPEC_DIR="./$SPEC_DIR" ;; esac

SPEC="$SPEC_DIR/spec.md"
RESULT="$SPEC_DIR/COMPLIANCE.md"
RECORD="$(cd "$(dirname "$0")" && pwd)/spex-verify-record.sh"

if [ ! -r "$SPEC" ]; then
  echo "ERROR: No readable spec.md in $SPEC_DIR" >&2
  exit 2
fi

# Remove the record, unless it belongs to another feature. The state of the code
# does not matter: an old record would count again after a return to that code.
revoke() {
  record_file=$(sh "$RECORD" path 2>/dev/null) || return 0
  [ -f "$record_file" ] || return 0
  recorded=$(sed -n 's/^ *"feature": "\(.*\)",*$/\1/p' "$record_file" 2>/dev/null)
  feature=$(cd "$SPEC_DIR" && git rev-parse --show-prefix 2>/dev/null)
  if [ -n "$recorded" ] && [ "$recorded" != "${feature%/}" ]; then return 0; fi
  rm -f "$record_file" && echo "The recorded verification of this feature was removed." >&2
}

fail() { # <line for stdout>
  revoke
  echo "$1"
  exit 1
}

no_result() { # <reason>
  if [ "${SPEX_COMPLIANCE_STRICT:-0}" = "1" ]; then
    echo "Compliance gate failed: $1 (strict mode)" >&2
    fail "COMPLIANCE_STRICT_FAIL"
  fi
  echo "WARNING: $1. Compliance was not checked and no verification is recorded." >&2
  revoke
  echo "COMPLIANCE_SKIP"
  exit 0
}

[ -e "$RESULT" ] || no_result "no COMPLIANCE.md in $SPEC_DIR"
if [ ! -f "$RESULT" ] || [ ! -r "$RESULT" ]; then
  echo "ERROR: Cannot read $RESULT" >&2
  exit 2
fi

# Prints one line per failure, then "=" and the counts.
REPORT=$(LC_ALL=C awk '
  # The text of a line without indentation, list marker and heading marks
  function plain(s) {
    sub(/^[ \t]+/, "", s)
    sub(/^([-*+]|[0-9]+[.)]|#+)[ \t]+/, "", s)
    sub(/^\[[ xX]\][ \t]+/, "", s)
    return s
  }
  # The ID when a requirement or a row starts on this line, else "". Without
  # bold, only a colon (or a table cell in the spec) makes the difference to a
  # sentence that starts with an ID.
  function id_of(s,    id, rest, bold, cell) {
    s = plain(s)
    cell = (part == 1 && sub(/^\|[ \t]*/, "", s))
    bold = sub(/^(\*\*|__)/, "", s)
    if (!match(s, /^(N?FR|SC)-[A-Za-z0-9]+([-.][A-Za-z0-9]+)*/)) return ""
    id = substr(s, 1, RLENGTH)
    rest = substr(s, RLENGTH + 1)
    if (id !~ /[0-9]/) return ""
    if (bold || rest ~ /^:/ || (cell && rest ~ /^[ \t]*\|/)) return id
    return ""
  }
  # Skip HTML comments. A line can open one after its text; inline code cannot.
  function in_comment(    s) {
    if (comment) {
      if (index($0, "-->")) comment = 0
      return 1
    }
    s = $0
    gsub(/`[^`]*`/, "", s)
    if (!index(s, "<!--")) return 0
    if (!index(substr(s, index(s, "<!--")), "-->")) comment = 1
    return s ~ /^[ \t]*<!--/
  }
  function problem(text) { print text }

  { sub(/\r$/, "") }

  # --- spec.md: collect the requirements ---
  part == 1 {
    if (fence != "") {
      if (match($0, /^[ \t]*(```+|~~~+)[ \t]*$/)) {
        mark = $0
        gsub(/[ \t]/, "", mark)
        if (index(mark, fence) == 1) fence = ""
      }
      next
    }
    if (in_comment()) next
    # Text with more backticks after the first ones is inline code
    if ($0 !~ /^[ \t]*```+[^`]+`/ && match($0, /^[ \t]*(```+|~~~+)/)) {
      fence = substr($0, 1, RLENGTH)
      gsub(/[ \t]/, "", fence)
      item = ""
      next
    }
    id = id_of($0)
    if (id != "" && id !~ /^SC-/) {
      item = id
      if (!(id in known)) { known[id] = 1; order[++requirements] = id }
      gap = 0
    } else if ($0 ~ /^[ \t]*$/) {
      gap = 1 # an indented paragraph after it still belongs to the item
    } else if ($0 ~ /^[ \t]*([-*+]|[0-9]+[.)]|#+)[ \t]/ || (gap && $0 !~ /^[ \t]/)) {
      item = ""
    }
    if (item != "" && $0 ~ /\*\*(SUPERSEDED( by [^*]+)?|RETIRED)\*\*[ \t.]*(\([^()]*\)[ \t.]*)?$/) retired[item] = 1
    next
  }

  # --- COMPLIANCE.md: collect the rows ---
  FNR == 1 { comment = 0 }
  in_comment() { next }
  {
    id = id_of($0)
    if (id != "") { row[++rows] = id; current = rows; next }
    if ($0 ~ /^#+[ \t]/) current = 0
    s = plain($0)
    sub(/^\*\*/, "", s)
    if (tolower(s) !~ /^status(\*\*)?[ \t]*:/) next
    sub(/^[^:]*:/, "", s)
    gsub(/^[ \t*`]+|[ \t*`]+$/, "", s)
    statuses++
    line_status[statuses] = s
    line_number[statuses] = FNR
    line_row[statuses] = current + 0
    if (current) { count[current]++; status[current] = s }
  }

  END {
    for (i = 1; i <= requirements; i++) if (!(order[i] in retired)) live++
    if (!statuses && !live) { print "= none"; exit }
    if (!requirements) {
      for (i = 1; i <= statuses; i++) {
        s = line_status[i]
        if (s == "IMPLEMENTED") implemented++
        else if (s == "MISSING") { missing++; problem("line " line_number[i] ": MISSING") }
        else { invalid++; problem("line " line_number[i] ": unknown status \"" s "\"") }
      }
      for (i = 1; i <= rows; i++) if (!count[i]) { invalid++; problem(row[i] ": no status") }
      total = statuses
    } else {
      for (i = 1; i <= statuses; i++) if (!line_row[i]) {
        unmapped++
        problem("line " line_number[i] ": status without a requirement")
      }
      for (i = 1; i <= rows; i++) {
        id = row[i]
        s = status[i]
        if (!(id in known)) { unmapped++; problem(id ": not a requirement in spec.md"); continue }
        if (seen[id]++) { invalid++; problem(id ": more than one row"); continue }
        if (!count[i]) { invalid++; problem(id ": no status") }
        else if (count[i] > 1) { invalid++; problem(id ": more than one status") }
        else if (s != "IMPLEMENTED" && s != "MISSING") { invalid++; problem(id ": unknown status \"" s "\"") }
        else if (id in retired) continue
        else if (s == "MISSING") { missing++; problem(id ": MISSING") }
        else implemented++
      }
      for (i = 1; i <= requirements; i++) {
        id = order[i]
        if (!(id in retired) && !(id in seen)) { unmapped++; problem(id ": no row in COMPLIANCE.md") }
      }
      total = live
    }
    print "= " missing + 0, invalid + 0, unmapped + 0, total + 0, implemented + 0, requirements + 0
  }
' part=1 "$SPEC" part=2 "$RESULT" | LC_ALL=C tr -d '\000-\010\013-\037\177')

COUNTS=$(printf '%s\n' "$REPORT" | sed -n '$s/^= //p')
[ "$COUNTS" != none ] || no_result "COMPLIANCE.md in $SPEC_DIR has no status"
# shellcheck disable=SC2086
set -- $COUNTS
if [ $# -ne 6 ]; then
  echo "ERROR: Cannot evaluate $RESULT" >&2
  exit 2
fi

if [ "$1" -gt 0 ] || [ "$2" -gt 0 ] || [ "$3" -gt 0 ]; then
  echo "Compliance gate failed: $1 missing, $2 invalid, $3 without a counterpart" >&2
  printf '%s\n' "$REPORT" | sed '$d; s/^/  /' >&2
  fail "COMPLIANCE_FAIL missing=$1 invalid=$2 unmapped=$3"
fi

# A result from before this verification says nothing about the current code
START=$(git rev-parse --git-path spex-verify-start 2>/dev/null) || START=""
if [ -n "$START" ] && [ -f "$START" ] && [ -n "$(find "$START" -newer "$RESULT" 2>/dev/null)" ]; then
  no_result "COMPLIANCE.md in $SPEC_DIR is older than this verification"
fi

if [ "$6" -eq 0 ]; then
  if [ "${SPEX_COMPLIANCE_STRICT:-0}" = "1" ]; then
    echo "Compliance gate failed: spec.md has no numbered requirements (strict mode)" >&2
    fail "COMPLIANCE_STRICT_FAIL"
  fi
  echo "WARNING: spec.md has no numbered requirements (FR-001). Only the statuses were checked." >&2
fi

echo "COMPLIANCE_PASS total=$4 implemented=$5"
[ "$RECORD_PASS" = true ] || exit 0
# `record` compares the code with the start state, but only when there is one. It
# also removes the start state, so a second try must not record what it refused.
if { [ -z "$START" ] || [ ! -f "$START" ]; } && sh "$RECORD" fingerprint >/dev/null 2>&1; then
  echo "The start of this verification is unknown; pass not recorded (rerun verify)" >&2
  echo "VERIFY_NOT_RECORDED reason=no-start"
  exit 3
fi
sh "$RECORD" record --feature "$SPEC_DIR"
case $? in
  0) exit 0 ;;
  1) exit 3 ;;
  *) exit 4 ;;
esac
