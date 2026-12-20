#!/usr/bin/env bash
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd -P)
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
submit="$repo_root/spex/extensions/spex/commands/speckit.spex.submit.md"

# Test the retry snippet that ships in submit with controlled Git results.
awk '/If a fix is made, commit and push:/ { section=1; next }
     section && /^[[:space:]]*```bash$/ { block=1; next }
     block && /^[[:space:]]*```$/ { exit }
     block { print }' "$submit" > "$scratch/retry.sh"
test -s "$scratch/retry.sh"
awk '/Switch to the PR.s source branch before editing:/ { section=1; next }
     section && /^[[:space:]]*```bash$/ { block=1; next }
     block && /^[[:space:]]*```$/ { exit }
     block { print }' "$submit" > "$scratch/switch.sh"
test -s "$scratch/switch.sh"

cat > "$scratch/git" <<'STUB'
#!/bin/sh
case "$1" in
  branch) printf '%s\n' "$CHECKOUT_BRANCH" ;;
  switch) exit "${SWITCH_EXIT:-0}" ;;
  add) exit "${ADD_EXIT:-0}" ;;
  commit) exit "${COMMIT_EXIT:-0}" ;;
  push)
    printf '%s\n' "$*" > "$PUSH_TRACE"
    exit "$PUSH_EXIT"
    ;;
  *) exit 99 ;;
esac
STUB
cat > "$scratch/state" <<'STUB'
#!/bin/sh
printf '%s\n' "$*" > "$STATE_TRACE"
[ "$1" != watch-update ] || exit "${UPDATE_EXIT:-0}"
STUB
chmod +x "$scratch/git" "$scratch/state"

export PATH="$scratch:$PATH"
export REMOTE=origin PR_HEAD_BRANCH=feature/review-clean FIX_ATTEMPTS=0
export SHIP_STATE="$scratch/state" PUSH_TRACE="$scratch/push" STATE_TRACE="$scratch/attempt"
export CHECKOUT_BRANCH="$PR_HEAD_BRANCH" PUSH_EXIT=0
bash "$scratch/retry.sh"
test "$(cat "$PUSH_TRACE")" = 'push -- origin refs/heads/feature/review-clean:refs/heads/feature/review-clean'
test "$(cat "$STATE_TRACE")" = 'watch-update ci_fix_attempts 1'

rm "$STATE_TRACE"
if PUSH_EXIT=1 bash "$scratch/retry.sh"; then
  echo 'FAIL: a rejected push did not stop the retry'
  exit 1
fi
test "$(cat "$STATE_TRACE")" = 'watch-cleanup'

rm "$PUSH_TRACE"
if CHECKOUT_BRANCH=feature/original bash "$scratch/retry.sh" 2>"$scratch/mismatch"; then
  echo 'FAIL: a different checkout was accepted'
  exit 1
fi
test ! -e "$PUSH_TRACE"
test "$(cat "$STATE_TRACE")" = 'watch-cleanup'
grep -q 'current branch is not the PR source branch' "$scratch/mismatch"
for failure in ADD_EXIT COMMIT_EXIT UPDATE_EXIT; do
  rm -f "$STATE_TRACE"
  if env "$failure=1" bash "$scratch/retry.sh"; then
    echo "FAIL: $failure did not stop the retry"
    exit 1
  fi
  test "$(cat "$STATE_TRACE")" = 'watch-cleanup'
done
if SWITCH_EXIT=1 bash "$scratch/switch.sh"; then
  echo 'FAIL: a failed branch switch did not stop the retry'
  exit 1
fi
test "$(cat "$STATE_TRACE")" = 'watch-cleanup'
echo 'PASS: watch retries push the PR source and clear watch state on failure'
