#!/usr/bin/env bash
# run-suites.sh - Run the test suites of this directory
#
# Usage: tests/run-suites.sh [-j N] [--fast] [--list] [name ...]
#
#   -j N     run N suites at once (default 1). Suites that offer --list-parts
#            are then split into their parts.
#   --fast   leave out the slow suites (SLOW below). Ship and deep review use this
#            through `make test-fast`. It does not replace `make test`, which has
#            to pass before a merge.
#   --list   print the suites and run nothing
#   name     a suite, with or without tests/ and the file extension
#            (default: all of them)
#
# Every test_*.sh and test_*.py next to this script is a suite. One is left out:
# test_marketplace_install.sh uninstalls the real cc-spex plugin. `make
# test-install` runs it.
#
# Prints one line per suite (PASS or FAIL, name, seconds), the output of each
# failed suite, and a summary with the names of the failed ones.
#
# Exit codes: 0 all passed, 1 a suite failed, 2 usage error.
set -uo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$DIR")"
EXCLUDED="test_marketplace_install"
# Left out by --fast. These eight need most of the time. The others take about
# 2 minutes together on a busy machine, and deep review stops a run after 5
# minutes. Keep that distance when you add a suite: list it here when it takes
# more than about 20 seconds.
SLOW="test_workflow_setup test_worktree test_init_detach test_multi_harness test_verify_gate test_init_worktrees_git test_verify_record test_permissions"

usage_error() {
  echo "ERROR: $1" >&2
  echo "Usage: tests/run-suites.sh [-j N] [--fast] [--list] [name ...]" >&2
  exit 2
}

JOBS=1
LIST=false
FAST=false
NAMES=()
while [ $# -gt 0 ]; do
  case "$1" in
    -j) [ $# -ge 2 ] || usage_error "-j needs a number"; JOBS="$2"; shift ;;
    -j*) JOBS="${1#-j}" ;;
    --fast) FAST=true ;;
    --list) LIST=true ;;
    -*) usage_error "unknown option $1" ;;
    *) NAMES+=("$1") ;;
  esac
  shift
done
case "$JOBS" in
  ''|*[!0123456789]*|0*|????*) usage_error "-j needs a number from 1 to 999, got '$JOBS'" ;;
esac

[ "$FAST" = false ] || [ ${#NAMES[@]} -eq 0 ] ||
  usage_error "--fast cannot be combined with suite names"

# --- Discover and select ---
FILES=()
LEFT_OUT=""
for file in "$DIR"/test_*.sh "$DIR"/test_*.py; do
  [ -f "$file" ] || continue
  file="${file##*/}"
  [ "${file%.*}" != "$EXCLUDED" ] || continue
  if [ "$FAST" = true ]; then
    case " $SLOW " in
      *" ${file%.*} "*) LEFT_OUT="$LEFT_OUT ${file%.*}"; continue ;;
    esac
  fi
  FILES+=("$file")
done
[ ${#FILES[@]} -gt 0 ] || usage_error "no suites in $DIR"

SELECTED=()
if [ ${#NAMES[@]} -eq 0 ]; then
  SELECTED=("${FILES[@]}")
else
  for name in "${NAMES[@]}"; do
    plain="${name##*/}"
    plain="${plain%.sh}"
    plain="${plain%.py}"
    [ "$plain" != "$EXCLUDED" ] ||
      usage_error "$EXCLUDED uninstalls the real plugin and is never run from here (see make test-install)"
    found=""
    for file in "${FILES[@]}"; do
      [ "${file%.*}" != "$plain" ] || found="$file"
    done
    [ -n "$found" ] || usage_error "unknown suite '$name'"
    SELECTED+=("$found")
  done
fi

if [ "$LIST" = true ]; then
  printf '%s\n' "${SELECTED[@]%.*}"
  exit 0
fi

# --- Units of work: "<file>" or "<file>|<part>" ---
UNITS=()
for file in "${SELECTED[@]}"; do
  if [ "$JOBS" -gt 1 ] && [ "${file##*.}" = sh ] && grep -q '^ *--list-parts)' "$DIR/$file"; then
    parts=$(bash "$DIR/$file" --list-parts) || usage_error "$file --list-parts failed"
    for part in $parts; do UNITS+=("$file|$part"); done
  else
    UNITS+=("$file")
  fi
done

LOGS=$(mktemp -d "${TMPDIR:-/tmp}/spex-suites.XXXXXX") || exit 1
# Every unit runs in its own process group, so stopping the runner also stops
# the suites and what they started. TERM first: a suite cleans up on exit.
stop_all() {
  local pid pids tries=0
  pids=$(jobs -p)
  for pid in $pids; do kill -TERM -- "-$pid" 2>/dev/null; done
  for pid in $pids; do
    while kill -0 -- "-$pid" 2>/dev/null && [ "$tries" -lt 50 ]; do
      sleep 0.1
      tries=$((tries + 1))
    done
    kill -KILL -- "-$pid" 2>/dev/null
  done
  rm -rf "$LOGS"
}
trap stop_all EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

label() { # <unit>: test_x or test_x[part]
  local file="${1%%|*}"
  case "$1" in
    *"|"*) printf '%s[%s]' "${file%.*}" "${1#*|}" ;;
    *) printf '%s' "${file%.*}" ;;
  esac
}

run_unit() { # <index>: writes <index>.log, then <index>.done with "<exit code> <seconds>"
  local unit="${UNITS[$1]}" file start rc=0
  file="${unit%%|*}"
  start=$(date +%s)
  cd "$ROOT" || exit 1
  case "$unit" in
    *.py) python3 -m unittest "$(basename "$DIR")/$file" ;;
    *"|"*) bash "$DIR/$file" "${unit#*|}" ;;
    *) bash "$DIR/$file" ;;
  esac > "$LOGS/$1.log" 2>&1 < /dev/null || rc=$?
  echo "$rc $(($(date +%s) - start))" > "$LOGS/$1.tmp"
  mv "$LOGS/$1.tmp" "$LOGS/$1.done"
}

PASSED=0
FAILED=()
report() { # <index>
  local rc seconds name
  read -r rc seconds < "$LOGS/$1.done"
  name=$(label "${UNITS[$1]}")
  if [ "$rc" -eq 0 ]; then
    echo "PASS $name ${seconds}s"
    PASSED=$((PASSED + 1))
  else
    echo "FAIL $name ${seconds}s"
    sed 's/^/    /' "$LOGS/$1.log"
    FAILED+=("$name")
  fi
}

# --- Run at most JOBS units at once (bash 3.2 has no `wait -n`) ---
next=0
ACTIVE=()
while [ "$next" -lt ${#UNITS[@]} ] || [ ${#ACTIVE[@]} -gt 0 ]; do
  while [ "$next" -lt ${#UNITS[@]} ] && [ ${#ACTIVE[@]} -lt "$JOBS" ]; do
    set -m # job control: the unit gets its own process group
    run_unit "$next" &
    set +m
    ACTIVE+=("$next:$!")
    next=$((next + 1))
  done
  STILL=()
  for entry in "${ACTIVE[@]}"; do
    index="${entry%%:*}"
    if [ -e "$LOGS/$index.done" ]; then
      wait "${entry#*:}" 2>/dev/null
      report "$index"
    elif ! kill -0 "${entry#*:}" 2>/dev/null && [ ! -e "$LOGS/$index.done" ]; then
      # Killed from outside before it could write its result
      echo "137 0" > "$LOGS/$index.done"
      report "$index"
    else
      STILL+=("$entry")
    fi
  done
  ACTIVE=(${STILL[@]+"${STILL[@]}"})
  [ ${#ACTIVE[@]} -eq 0 ] || sleep 0.2
done

echo ""
[ -z "$LEFT_OUT" ] || echo "Left out:$LEFT_OUT. Run \`make test\` before a merge."
if [ ${#FAILED[@]} -eq 0 ]; then
  echo "$PASSED passed, 0 failed"
  exit 0
fi
echo "$PASSED passed, ${#FAILED[@]} failed:"
printf '  %s\n' "${FAILED[@]}"
exit 1
