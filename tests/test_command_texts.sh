#!/usr/bin/env bash
# Checks of command files and docs: texts and code blocks that agents follow.
# Code blocks with logic are extracted and run, everything else is a text check.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
EXT="$REPO_ROOT/spex/extensions"

PASS=0
FAIL=0
WORK=$(mktemp -d)
WORK="$(cd "$WORK" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT

pass() { echo "  PASS: $1"; PASS=$((PASS + 1)); }
fail() { echo "  FAIL: $1"; FAIL=$((FAIL + 1)); }

assert_eq() { # description expected actual
  if [ "$2" = "$3" ]; then pass "$1"; else fail "$1 (expected '$2', got '$3')"; fi
}
assert_has() { # description text needle
  case "$2" in *"$3"*) pass "$1" ;; *) fail "$1 (missing: $3)" ;; esac
}
assert_lacks() { # description text needle
  case "$2" in *"$3"*) fail "$1 (unwanted: $3)" ;; *) pass "$1" ;; esac
}

# The text from a heading (whole line) to the next heading of the same or a
# higher level. Headings inside code blocks do not count.
section() { # file heading
  awk -v h="$2" '
    /^```/ { fence = !fence }
    !fence && /^#+ / {
      match($0, /^#+/); n = RLENGTH
      if (on && n <= level) exit
      if ($0 == h) { on = 1; level = n }
    }
    on { print }' "$1"
}

# The n-th code block (default: first) of the text on stdin. It reads to the end,
# so the writer never gets a broken pipe.
code_block() { # [n]
  awk -v want="${1:-1}" '
    /^ *```/ { if (on) on = 0; else { n++; on = 1 } next }
    on && n == want { print }'
}

# Line number of the first line that contains a text, empty when there is none.
line_of() { # file needle
  awk -v t="$2" 'index($0, t) { print NR; exit }' "$1"
}

echo "=== Command files start with frontmatter ==="
for f in "$EXT"/*/commands/*.md; do
  if awk 'NR == 1 && $0 != "---" { exit } NR > 1 && $0 == "---" { ok = 1; exit } END { exit !ok }' "$f"; then
    pass "$(basename "$f")"
  else
    fail "$(basename "$f") has no frontmatter block"
  fi
done

echo "=== A failed gate update does not keep the feature from being implemented (063 FR-001) ==="
REVIEW_CODE="$EXT/spex-gates/commands/speckit.spex-gates.review-code.md"
DEEP_REVIEW="$EXT/spex-deep-review/commands/speckit.spex-deep-review.run.md"
gate_block_case() { # extension file heading
  local dir="$WORK/$1" block
  mkdir -p "$dir/.specify/extensions/$1/scripts"
  cat > "$dir/.specify/extensions/$1/scripts/spex-flow-state.sh" <<'STUB'
#!/bin/sh
echo "$*" >> calls
[ "$1" != "gate" ] || exit "${GATE_RC:-0}"
STUB
  chmod +x "$dir/.specify/extensions/$1/scripts/spex-flow-state.sh"
  block=$(section "$2" "$3" | code_block)
  [ -n "$block" ] || { fail "$1: no code block under '$3'"; return; }
  for rc in 1 0; do
    rm -f "$dir/calls"
    (cd "$dir" && GATE_RC=$rc bash -c "$block") >/dev/null 2>&1 || true
    assert_eq "$1: gate exits $rc, both calls made" "gate review-code,implemented" \
      "$(paste -sd, "$dir/calls" 2>/dev/null)"
  done
  rm -rf "$dir/.specify" "$dir/calls"
  (cd "$dir" && bash -c "$block") >"$dir/out" 2>&1 || true
  assert_eq "$1: silent when the script is missing" "" "$(cat "$dir/out")"
}
gate_block_case spex-gates "$REVIEW_CODE" "## Update Flow State"
gate_block_case spex-deep-review "$DEEP_REVIEW" "### Step 10: Update Flow State"

echo ""
echo "=== Results: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ] || exit 1
