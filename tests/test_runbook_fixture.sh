#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
FIXTURE="$REPO_ROOT/spex/scripts/spex-runbook-fixture.sh"

PASS=0
FAIL=0
TMPDIR=""

cleanup() {
  if [ -n "$TMPDIR" ] && [ -d "$TMPDIR" ]; then
    rm -rf "$TMPDIR"
  fi
}
trap cleanup EXIT

new_scratch() {
  TMPDIR=$(mktemp -d)
  SCRATCH="$TMPDIR/.walkthrough"
  mkdir -p "$SCRATCH"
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

# ─── Test: start process ───
echo "=== Test: start process ==="
new_scratch
"$FIXTURE" start "$SCRATCH" --name proc1 --kind process -- sleep 30 >/dev/null
STATE_JSON=$(cat "$SCRATCH/fixtures.json")
assert_eq "tier quick" "quick" "$(echo "$STATE_JSON" | jq -r '.fixtures[0].tier')"
assert_eq "owner agent" "agent" "$(echo "$STATE_JSON" | jq -r '.fixtures[0].owner')"
assert_eq "state running" "running" "$(echo "$STATE_JSON" | jq -r '.fixtures[0].state')"
assert_eq "log path recorded" "yes" "$([ -n "$(echo "$STATE_JSON" | jq -r '.fixtures[0].log')" ] && echo yes || echo no)"
PID=$(echo "$STATE_JSON" | jq -r '.fixtures[0].pid')
assert_eq "pid alive" "alive" "$(kill -0 "$PID" 2>/dev/null && echo alive || echo dead)"

# ─── Test: starting the same name again exits 1 ───
echo "=== Test: duplicate name exits 1 ==="
EXIT=0
"$FIXTURE" start "$SCRATCH" --name proc1 --kind process -- sleep 30 >/dev/null 2>&1 || EXIT=$?
assert_eq "duplicate start exit 1" "1" "$EXIT"

# ─── Test: status refreshes state via kill -0 ───
echo "=== Test: status refresh ==="
kill "$PID" 2>/dev/null || true
sleep 0.3
"$FIXTURE" status "$SCRATCH" >/dev/null
assert_eq "state stopped after kill" "stopped" "$(jq -r '.fixtures[] | select(.name=="proc1") | .state' "$SCRATCH/fixtures.json")"
cleanup

# ─── Test: stop --name ends the process ───
echo "=== Test: stop --name ==="
new_scratch
"$FIXTURE" start "$SCRATCH" --name p1 --kind process -- sleep 30 >/dev/null
PID=$(jq -r '.fixtures[0].pid' "$SCRATCH/fixtures.json")
"$FIXTURE" stop "$SCRATCH" --name p1 >/dev/null
assert_eq "process killed after stop" "dead" "$(kill -0 "$PID" 2>/dev/null && echo alive || echo dead)"
assert_eq "state stopped after stop --name" "stopped" "$(jq -r '.fixtures[] | select(.name=="p1") | .state' "$SCRATCH/fixtures.json")"
cleanup

# ─── Test: stop --quick stops all quick fixtures ───
echo "=== Test: stop --quick ==="
new_scratch
"$FIXTURE" start "$SCRATCH" --name q1 --kind process -- sleep 30 >/dev/null
"$FIXTURE" start "$SCRATCH" --name q2 --kind process -- sleep 30 >/dev/null
PID1=$(jq -r '.fixtures[] | select(.name=="q1") | .pid' "$SCRATCH/fixtures.json")
PID2=$(jq -r '.fixtures[] | select(.name=="q2") | .pid' "$SCRATCH/fixtures.json")
"$FIXTURE" stop "$SCRATCH" --quick >/dev/null
assert_eq "q1 killed" "dead" "$(kill -0 "$PID1" 2>/dev/null && echo alive || echo dead)"
assert_eq "q2 killed" "dead" "$(kill -0 "$PID2" 2>/dev/null && echo alive || echo dead)"
assert_eq "q1 stopped" "stopped" "$(jq -r '.fixtures[] | select(.name=="q1") | .state' "$SCRATCH/fixtures.json")"
cleanup

# ─── Test: container lifecycle (skipped if podman unavailable) ───
echo "=== Test: container lifecycle ==="
new_scratch
if command -v podman >/dev/null 2>&1 && podman info >/dev/null 2>&1; then
  "$FIXTURE" start "$SCRATCH" --name c1 --kind container -- podman run -d docker.io/library/alpine:3.20 sleep 30 >/dev/null
  CID=$(jq -r '.fixtures[] | select(.name=="c1") | .id' "$SCRATCH/fixtures.json")
  assert_eq "container id recorded" "yes" "$([ -n "$CID" ] && [ "$CID" != "null" ] && echo yes || echo no)"
  "$FIXTURE" status "$SCRATCH" >/dev/null
  assert_eq "container running" "running" "$(jq -r '.fixtures[] | select(.name=="c1") | .state' "$SCRATCH/fixtures.json")"
  "$FIXTURE" stop "$SCRATCH" --name c1 >/dev/null
  assert_eq "container removed" "gone" "$(podman inspect "$CID" >/dev/null 2>&1 && echo present || echo gone)"
else
  echo "  SKIP: podman not available, container lifecycle not tested"
fi
cleanup

# ─── Test: exit 4 when container kind used without a container runtime ───
echo "=== Test: exit 4 without runtime ==="
new_scratch
EXIT=0
SPEX_PODMAN="podman-does-not-exist-xyz" "$FIXTURE" start "$SCRATCH" --name c2 --kind container -- podman run -d docker.io/library/alpine:3.20 sleep 30 >/dev/null 2>&1 || EXIT=$?
assert_eq "container without runtime exit 4" "4" "$EXIT"
cleanup

# ─── Test: external fixtures via record/keep (US4) ───
echo "=== Test: external fixtures ==="
new_scratch
"$FIXTURE" record "$SCRATCH" --name cluster --tier remote --owner user --teardown "rosa delete cluster" --note "set up by hand" >/dev/null
assert_eq "record kind external" "external" "$(jq -r '.fixtures[] | select(.name=="cluster") | .kind' "$SCRATCH/fixtures.json")"
assert_eq "record tier remote" "remote" "$(jq -r '.fixtures[] | select(.name=="cluster") | .tier' "$SCRATCH/fixtures.json")"
assert_eq "record owner user" "user" "$(jq -r '.fixtures[] | select(.name=="cluster") | .owner' "$SCRATCH/fixtures.json")"
assert_eq "record teardown" "rosa delete cluster" "$(jq -r '.fixtures[] | select(.name=="cluster") | .teardown' "$SCRATCH/fixtures.json")"
"$FIXTURE" start "$SCRATCH" --name p1 --kind process -- sleep 30 >/dev/null
"$FIXTURE" stop "$SCRATCH" --quick >/dev/null
assert_eq "stop --quick leaves external alone" "unknown" "$(jq -r '.fixtures[] | select(.name=="cluster") | .state' "$SCRATCH/fixtures.json")"
assert_eq "stop --quick stops the quick fixture" "stopped" "$(jq -r '.fixtures[] | select(.name=="p1") | .state' "$SCRATCH/fixtures.json")"
"$FIXTURE" status "$SCRATCH" >/dev/null
assert_eq "status keeps external unknown" "unknown" "$(jq -r '.fixtures[] | select(.name=="cluster") | .state' "$SCRATCH/fixtures.json")"
"$FIXTURE" keep "$SCRATCH" --name cluster >/dev/null
assert_eq "keep marks kept" "kept" "$(jq -r '.fixtures[] | select(.name=="cluster") | .state' "$SCRATCH/fixtures.json")"
"$FIXTURE" status "$SCRATCH" >/dev/null
assert_eq "status leaves kept as kept" "kept" "$(jq -r '.fixtures[] | select(.name=="cluster") | .state' "$SCRATCH/fixtures.json")"
cleanup

# ─── Tests: a fixture that cannot be recorded is stopped again (spec 063 FR-004) ───
# The scratch folder becomes read-only right after the fixture has started: the
# `ps` stub (process) and the `podman` stub (container, compose) do that.
stub_setup() {
  new_scratch
  STUB="$TMPDIR/stub"
  mkdir -p "$STUB"
  export STUB SCRATCH
  cat > "$STUB/ps" <<'PS'
#!/bin/sh
[ ! -e "$STUB/break-record" ] || chmod 555 "$SCRATCH"
exec /bin/ps "$@"
PS
  cat > "$STUB/podman" <<'PODMAN'
#!/bin/sh
# One container and one compose project. "running" and "exists" are their state.
echo "$*" >> "$STUB/calls"
[ ! -e "$STUB/no-runtime" ] || exit 125
case "$1" in
  info) exit 0 ;;
  run)
    touch "$STUB/exists"
    [ -e "$STUB/exits-at-once" ] || touch "$STUB/running"
    [ ! -e "$STUB/auto-remove" ] || rm -f "$STUB/exists"
    [ ! -e "$STUB/break-record" ] || chmod 555 "$SCRATCH"
    [ -e "$STUB/no-id" ] || echo c0ffee
    ;;
  stop)
    [ ! -e "$STUB/runtime-dies" ] || { touch "$STUB/no-runtime"; exit 125; }
    [ -e "$STUB/exists" ] && [ ! -e "$STUB/stop-fails" ] || exit 125
    rm -f "$STUB/running"
    ;;
  rm) [ -e "$STUB/exists" ] && [ ! -e "$STUB/running" ] && rm -f "$STUB/exists" ;;
  inspect)
    [ -e "$STUB/exists" ] || exit 125
    [ -e "$STUB/running" ] && echo true || echo false
    ;;
  compose)
    [ "$2" = "-f" ] || exit 1
    case "$4" in
      up)
        [ ! -e "$STUB/up-fails-at-once" ] || exit 1
        echo "$3" > "$STUB/running"
        [ ! -e "$STUB/break-record" ] || chmod 555 "$SCRATCH"
        [ ! -e "$STUB/up-fails" ] || exit 1
        ;;
      down) [ ! -e "$STUB/stop-fails" ] && [ "$(cat "$STUB/running")" = "$3" ] && rm -f "$STUB/running" ;;
      ps) [ ! -e "$STUB/running" ] || echo c0ffee ;;
    esac
    ;;
esac
PODMAN
  chmod +x "$STUB/ps" "$STUB/podman"
  local flag
  for flag in "$@"; do touch "$STUB/$flag"; done
}
stub_start() { # start arguments; sets EXIT and ERR
  EXIT=0
  ERR=$(PATH="$STUB:$PATH" "$FIXTURE" start "$SCRATCH" "$@" 2>&1 >/dev/null) || EXIT=$?
  chmod 755 "$SCRATCH"
}
assert_has() { # description needle text
  case "$3" in
    *"$2"*) assert_eq "$1" ok ok ;;
    *) assert_eq "$1" "$2" "$3" ;;
  esac
}
recorded() { jq '.fixtures | length' "$SCRATCH/fixtures.json"; }
is_running() { [ -e "$STUB/running" ] && echo yes || echo no; }
STOPPED="it was stopped again"

if [ "$(id -u)" = "0" ]; then
  echo "  SKIP: running as root, a read-only folder does not stop root"
else
  echo "=== Test: process that cannot be recorded ==="
  stub_setup break-record
  stub_start --name lost --kind process -- sh -c 'echo $$ > "$STUB/pid"; exec sleep 30'
  assert_eq "exit 1" "1" "$EXIT"
  assert_has "message names the fixture" "start: could not record fixture 'lost'; $STOPPED" "$ERR"
  sleep 0.2
  LOST_PID=$(cat "$STUB/pid" 2>/dev/null || echo none)
  assert_eq "process is gone" "dead" "$([ "$LOST_PID" != none ] && kill -0 "$LOST_PID" 2>/dev/null && echo alive || echo dead)"
  assert_eq "nothing recorded" "0" "$(recorded)"
  cleanup

  echo "=== Test: process that had already exited ==="
  stub_setup break-record
  stub_start --name quick --kind process -- true
  assert_eq "exit 1" "1" "$EXIT"
  assert_has "counts as stopped" "$STOPPED" "$ERR"
  cleanup

  echo "=== Test: container that cannot be recorded ==="
  stub_setup break-record
  stub_start --name box --kind container -- podman run -d alpine sleep 30
  assert_eq "exit 1" "1" "$EXIT"
  assert_has "message names the fixture" "start: could not record fixture 'box'; $STOPPED" "$ERR"
  assert_eq "container stopped" "no" "$(is_running)"
  assert_has "exactly that container" "stop c0ffee" "$(cat "$STUB/calls")"
  cleanup

  echo "=== Test: container that is already gone (--rm) ==="
  stub_setup break-record exits-at-once auto-remove
  stub_start --name gone --kind container -- podman run --rm -d alpine true
  assert_eq "exit 1" "1" "$EXIT"
  assert_has "counts as stopped" "$STOPPED" "$ERR"
  cleanup

  echo "=== Test: container that cannot be stopped ==="
  stub_setup break-record stop-fails
  stub_start --name stuck --kind container -- podman run -d alpine sleep 30
  assert_eq "exit 1" "1" "$EXIT"
  assert_has "message has the teardown command" \
    "start: fixture 'stuck' is still running and not recorded; stop it with: podman stop c0ffee && podman rm c0ffee" "$ERR"
  cleanup

  echo "=== Test: runtime goes away before the container is stopped ==="
  stub_setup break-record runtime-dies
  stub_start --name unknown --kind container -- podman run -d alpine sleep 30
  assert_eq "exit 1" "1" "$EXIT"
  assert_has "not reported as stopped" "stop it with: podman stop c0ffee" "$ERR"
  cleanup

  echo "=== Test: compose project that cannot be recorded ==="
  stub_setup break-record
  stub_start --name stack --kind compose --file "$TMPDIR/my stack.yml"
  assert_eq "exit 1" "1" "$EXIT"
  assert_has "message names the fixture" "start: could not record fixture 'stack'; $STOPPED" "$ERR"
  assert_eq "torn down with the same file" "no" "$(is_running)"
  cleanup

  echo "=== Test: compose project that cannot be stopped ==="
  stub_setup break-record stop-fails
  stub_start --name stack --kind compose --file stack.yml
  assert_eq "exit 1" "1" "$EXIT"
  assert_has "message has the teardown command" 'stop it with: podman compose -f "stack.yml" down' "$ERR"
  cleanup
fi

echo "=== Test: compose project that starts only in part ==="
stub_setup up-fails
stub_start --name stack --kind compose --file stack.yml
assert_eq "exit 1" "1" "$EXIT"
assert_has "message says what may still run" \
  "some services of 'stack' may be running, and they are not recorded; stop them with: podman compose -f \"stack.yml\" down" "$ERR"
assert_eq "nothing recorded" "0" "$(recorded)"
cleanup
stub_setup up-fails-at-once
stub_start --name stack --kind compose --file stack.yml
assert_eq "nothing started: only the failure" "1 start: compose up failed (see $SCRATCH/fixtures/stack.log)" "$EXIT $ERR"
cleanup

echo "=== Test: container command without an id ==="
stub_setup no-id
stub_start --name anon --kind container -- podman run -d "my image" sleep 30
assert_eq "exit 1" "1" "$EXIT"
assert_has "says that a container may still be running" "a container may still be running" "$ERR"
assert_has "names the command" 'podman run -d my\ image sleep 30' "$ERR"
assert_eq "nothing recorded" "0" "$(recorded)"
cleanup

echo "=== Test: damaged state file ==="
stub_setup
: > "$SCRATCH/fixtures.json"
stub_start --name empty --kind container -- podman run -d alpine sleep 30
assert_eq "empty state file: exit 0" "0" "$EXIT"
assert_eq "empty state file: the fixture is recorded" "1" "$(recorded)"
cleanup
stub_setup
echo '{"fixtures": [' > "$SCRATCH/fixtures.json"
stub_start --name broken --kind container -- podman run -d alpine sleep 30
assert_eq "invalid state file: fails" "yes" "$([ "$EXIT" -ne 0 ] && echo yes || echo no)"
assert_eq "invalid state file: no container left" "no" "$(is_running)"
cleanup

# ─── Summary ───
echo ""
echo "=== Results: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ] || exit 1
