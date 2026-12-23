#!/usr/bin/env bash
# Tests for tests/run-suites.sh (spec 063 FR-031). It runs a copy of the runner
# in a temporary directory with small fake suites, never the real ones.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

PASS=0
FAIL=0
WORK=$(mktemp -d)
WORK="$(cd "$WORK" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT

assert_eq() {
  if [ "$2" = "$3" ]; then
    echo "  PASS: $1"
    PASS=$((PASS + 1))
  else
    echo "  FAIL: $1 (expected '$2', got '$3')"
    FAIL=$((FAIL + 1))
  fi
}
assert_has() { # description text needle
  case "$2" in *"$3"*) assert_eq "$1" ok ok ;; *) assert_eq "$1" "...$3..." "$2" ;; esac
}
assert_lacks() { # description text needle
  case "$2" in *"$3"*) assert_eq "$1" "no '$3'" "$2" ;; *) assert_eq "$1" ok ok ;; esac
}

mkdir -p "$WORK/tests"
cp "$SCRIPT_DIR/run-suites.sh" "$WORK/tests/"
LOG="$WORK/log"
# suite <name> <body>: every suite writes "start" and "end" lines to the log
suite() {
  printf '#!/usr/bin/env bash\necho "start %s" >> "%s"\n%s\nrc=$?\necho "end %s" >> "%s"\nexit $rc\n' \
    "$1" "$LOG" "$2" "$1" "$LOG" > "$WORK/tests/$1.sh"
}
run() { # runner arguments; sets RC and OUT
  rm -f "$LOG"
  RC=0
  OUT=$(bash "$WORK/tests/run-suites.sh" "$@" 2>&1) || RC=$?
}
# The output without the seconds
lines() { printf '%s\n' "$OUT" | sed -E 's/ [0-9]+s$//'; }

echo "=== Test: discovery ==="
suite test_alpha "sleep 0.3"
suite test_beta "sleep 0.3"
suite test_marketplace_install "true"
suite helper "true"
printf 'import unittest\nclass T(unittest.TestCase):\n    def test_ok(self):\n        self.assertTrue(True)\n' > "$WORK/tests/test_gamma.py"
run --list
assert_eq "--list exits 0" "0" "$RC"
assert_eq "--list prints the suites, without the marketplace suite" "test_alpha test_beta test_gamma" "$(printf '%s' "$OUT" | tr '\n' ' ')"
assert_eq "--list runs nothing" "no" "$([ -e "$LOG" ] && echo yes || echo no)"
suite test_new "true"
run --list
assert_has "a new suite is found without another edit" "$OUT" "test_new"

echo "=== Test: one at a time by default ==="
run
assert_eq "all pass: exit 0" "0" "$RC"
assert_eq "one line per suite" "PASS test_alpha,PASS test_beta,PASS test_new,PASS test_gamma" "$(lines | grep '^PASS' | paste -sd, -)"
assert_has "summary" "$OUT" "4 passed, 0 failed"
assert_eq "never two at once" "start test_alpha,end test_alpha,start test_beta,end test_beta,start test_new,end test_new" "$(paste -sd, "$LOG")"

echo "=== Test: several at once ==="
run -j 2 test_alpha test_beta
assert_eq "-j 2: exit 0" "0" "$RC"
assert_eq "-j 2: both start before one ends" "start start" "$(head -2 "$LOG" | cut -d' ' -f1 | paste -sd' ' -)"
run -j2 test_alpha test_beta
assert_eq "-j2: same" "start start" "$(head -2 "$LOG" | cut -d' ' -f1 | paste -sd' ' -)"

echo "=== Test: names ==="
for name in test_beta test_beta.sh tests/test_beta.sh ./tests/test_beta; do
  run "$name"
  assert_eq "$name: only this suite" "0:start test_beta,end test_beta" "$RC:$(paste -sd, "$LOG")"
done
run test_gamma.py
assert_eq "a Python suite by name" "0:PASS test_gamma" "$RC:$(lines | grep '^PASS')"
run test_alpha test_nothing
assert_eq "unknown name: exit 2" "2" "$RC"
assert_has "unknown name: named" "$OUT" "unknown suite 'test_nothing'"
assert_eq "unknown name: nothing ran" "no" "$([ -e "$LOG" ] && echo yes || echo no)"
for name in test_marketplace_install tests/test_marketplace_install.sh; do
  run test_alpha "$name"
  assert_eq "$name: exit 2" "2" "$RC"
  assert_has "$name: says why" "$OUT" "uninstalls the real plugin"
  assert_eq "$name: nothing ran" "no" "$([ -e "$LOG" ] && echo yes || echo no)"
done

echo "=== Test: usage errors ==="
for args in "-j" "-j 0" "-j x" "-j -1" "--bogus"; do
  # shellcheck disable=SC2086
  run $args
  assert_eq "$args: exit 2" "2" "$RC"
done

echo "=== Test: failures ==="
suite test_bad "echo 'the reason'; false"
printf 'import unittest\nclass T(unittest.TestCase):\n    def test_bad(self):\n        self.fail("python reason")\n' > "$WORK/tests/test_pybad.py"
for jobs in 1 3; do
  run -j "$jobs"
  assert_eq "-j $jobs: exit 1" "1" "$RC"
  assert_has "-j $jobs: FAIL line" "$(lines)" "FAIL test_bad"
  assert_has "-j $jobs: output of the failed suite" "$OUT" "the reason"
  assert_has "-j $jobs: output of the failed Python suite" "$OUT" "python reason"
  assert_has "-j $jobs: the others still ran" "$(lines)" "PASS test_new"
  assert_has "-j $jobs: summary" "$OUT" "4 passed, 2 failed:"
  assert_eq "-j $jobs: the summary names them" "test_bad test_pybad" \
    "$(printf '%s\n' "$OUT" | sed -n '/failed:$/,$p' | sed 1d | tr -d ' ' | sort | paste -sd' ' -)"
done
suite test_killed 'kill -9 $$'
run test_killed
assert_eq "a killed suite counts as failed" "1" "$RC"

echo "=== Test: stopping the runner stops the suites ==="
suite test_long "sleep 47 & echo \"\$\$ \$!\" > '$WORK/pids'; wait"
for jobs in 1 2; do
  rm -f "$WORK/pids"
  bash "$WORK/tests/run-suites.sh" -j "$jobs" test_long >/dev/null 2>&1 &
  RUNNER=$!
  for _ in $(seq 100); do [ ! -s "$WORK/pids" ] || break; sleep 0.1; done
  read -r SUITE_PID CHILD_PID < "$WORK/pids"
  kill -TERM "$RUNNER"
  RC=0
  wait "$RUNNER" || RC=$?
  assert_eq "-j $jobs: exit 143" "143" "$RC"
  assert_eq "-j $jobs: the suite is gone" "gone" "$(kill -0 "$SUITE_PID" 2>/dev/null && echo there || echo gone)"
  assert_eq "-j $jobs: so is what it started" "gone" "$(kill -0 "$CHILD_PID" 2>/dev/null && echo there || echo gone)"
  kill "$SUITE_PID" "$CHILD_PID" 2>/dev/null || true
done
rm "$WORK/tests/test_long.sh"

echo "=== Test: parts ==="
{
  echo '#!/usr/bin/env bash'
  echo 'case "${1:-}" in'
  echo '  --list-parts) echo one; echo two; exit 0 ;;'
  echo 'esac'
  echo "echo \"parts:\$*\" >> \"$LOG\""
  echo '[ "${1:-}" != two ]'
} > "$WORK/tests/test_parts.sh"
run test_parts
assert_eq "one at a time: the whole suite" "0:parts:" "$RC:$(cat "$LOG")"
run -j 2 test_parts
assert_eq "several at once: every part" "parts:one,parts:two" "$(sort "$LOG" | paste -sd, -)"
assert_eq "a failed part fails the run" "1" "$RC"
assert_has "a part has its own line" "$(lines)" "PASS test_parts[one]"
assert_has "the summary names the part" "$OUT" "  test_parts[two]"

{
  echo '#!/usr/bin/env bash'
  echo "echo \"mention:\$*\" >> \"$LOG\""
  echo "# it only writes about '  --list-parts) ...'"
} > "$WORK/tests/test_mention.sh"
run -j 2 test_mention
assert_eq "a suite that only mentions the option runs whole" "0:mention:" "$RC:$(cat "$LOG")"

echo "=== Test: the fast run ==="
suite test_worktree "true" # one of the names that --fast leaves out
run --fast --list
assert_eq "--fast --list exits 0" "0" "$RC"
assert_lacks "a slow suite is left out" "$OUT" "test_worktree"
assert_has "the others are in" "$OUT" "test_alpha"
run --list
assert_has "without --fast the slow suite is in" "$OUT" "test_worktree"
run --fast
assert_lacks "the slow suite does not run" "$(cat "$LOG")" "test_worktree"
assert_has "the run says what it left out" "$OUT" "Left out: test_worktree"
assert_has "and what to run before a merge" "$OUT" "make test"
run --fast test_worktree
assert_eq "--fast with a name is a usage error" "2" "$RC"

echo "=== Test: the real directory ==="
OUT=$(bash "$SCRIPT_DIR/run-suites.sh" --list)
assert_lacks "the marketplace suite is not in the real list" "$OUT" "test_marketplace_install"
assert_eq "every other suite is" "$(cd "$SCRIPT_DIR" && printf '%s\n' test_*.sh test_*.py | grep -v marketplace_install | sed 's/\.[a-z]*$//' | sort)" "$(printf '%s\n' "$OUT" | sort)"


echo "=== Test: the real wiring ==="
SETUP_SUITE="$SCRIPT_DIR/test_workflow_setup.sh"
assert_eq "the slowest suite lists every part it has" \
  "$(grep -oE '^part_[a-z_]+\(\)' "$SETUP_SUITE" | sed -e 's/^part_//' -e 's/()$//' | sort)" \
  "$(bash "$SETUP_SUITE" --list-parts | tr '-' '_' | sort)"
assert_eq "the runner recognizes that it has parts" "yes" \
  "$(grep -q '^ *--list-parts)' "$SETUP_SUITE" && echo yes || echo no)"
MAKEFILE="$SCRIPT_DIR/../Makefile"
assert_has "make test runs the runner" "$(grep -A1 '^test:' "$MAKEFILE")" 'tests/run-suites.sh -j $(JOBS)'
assert_has "make test-fast runs the fast part" "$(grep -A1 '^test-fast:' "$MAKEFILE")" 'tests/run-suites.sh --fast'
SLOW=$(sed -n 's/^SLOW="\(.*\)"$/\1/p' "$SCRIPT_DIR/run-suites.sh")
for name in $SLOW; do
  assert_eq "slow suite $name exists" yes "$([ -f "$SCRIPT_DIR/$name.sh" ] || [ -f "$SCRIPT_DIR/$name.py" ] && echo yes || echo no)"
done
assert_eq "the fast run is the full one without the slow suites" \
  "$(printf '%s\n' "$(bash "$SCRIPT_DIR/run-suites.sh" --list)" | grep -vxF "$(printf '%s\n' $SLOW)")" \
  "$(bash "$SCRIPT_DIR/run-suites.sh" --fast --list)"
assert_has "make release runs the tests before the install test" "$(grep '^release:' "$MAKEFILE")" " test test-install"

echo ""
echo "=== Results: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ] || exit 1
