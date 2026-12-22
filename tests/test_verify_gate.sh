#!/usr/bin/env bash
# Tests for the pre-commit verification reminder hooks (spec 055):
# spex/scripts/hooks/shared/verify-gate.sh and spex/scripts/hooks/pretool-gate.py
# both read the shared verification record (spex-verify-record.sh) and must
# agree on when the reminder is relevant (active feature, code in the commit,
# once per session per feature).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
GATE="$REPO_ROOT/spex/scripts/hooks/shared/verify-gate.sh"
PRETOOL="$REPO_ROOT/spex/scripts/hooks/pretool-gate.py"
RECORD="$REPO_ROOT/spex/scripts/spex-verify-record.sh"

REMINDER="spex verify reminder: Feature 056-demo has code changes with no recorded verification."

# Isolate from the developer's git config (global ignores, signing, hooks)
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

PASS=0
FAIL=0
WORKDIR=""
SID_COUNTER=0

cleanup() {
  cd "$REPO_ROOT" || true
  if [ -n "$WORKDIR" ] && [ -d "$WORKDIR" ]; then
    rm -rf "$WORKDIR"
  fi
  WORKDIR=""
}
trap cleanup EXIT

# Repo on feature branch 056-demo with tasks.md and a staged code change.
setup_test_repo() {
  WORKDIR=$(mktemp -d)
  cd "$WORKDIR" || exit 1
  git init -q -b main test-repo
  cd test-repo || exit 1
  git config user.email test@example.com
  git config user.name "Test User"
  git commit --allow-empty -m "initial" -q
  git checkout -q -b 056-demo
  mkdir -p .specify src specs/056-demo docs
  echo '- [ ] T001 demo' > specs/056-demo/tasks.md
  echo 'echo hi' > src/app.sh
  git add src/app.sh
  REPO="$(pwd -P)"
  HOOK_TMP="$WORKDIR/tmp"
  mkdir -p "$HOOK_TMP"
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

assert_contains() {
  local desc="$1" needle="$2" haystack="$3"
  if printf '%s\n' "$haystack" | grep -qF -- "$needle"; then
    echo "  PASS: $desc"
    PASS=$((PASS + 1))
  else
    echo "  FAIL: $desc (expected to contain '$needle', got '$haystack')"
    FAIL=$((FAIL + 1))
  fi
}

assert_not_contains() {
  local desc="$1" needle="$2" haystack="$3"
  if printf '%s\n' "$haystack" | grep -qF -- "$needle"; then
    echo "  FAIL: $desc (did not expect '$needle', got '$haystack')"
    FAIL=$((FAIL + 1))
  else
    echo "  PASS: $desc"
    PASS=$((PASS + 1))
  fi
}

# new_sid: set SID to a fresh session id (no subshell, so the counter advances)
new_sid() {
  SID_COUNTER=$((SID_COUNTER + 1))
  SID="sid$SID_COUNTER"
}

# run_impl <gate|pretool> <command> <sid>: set OUT (empty when silent) and ELAPSED
run_impl() {
  local impl="$1" cmd="$2" sid="$3" start
  start=$(date +%s)
  if [ "$impl" = gate ]; then
    OUT=$(TMPDIR="$HOOK_TMP" sh "$GATE" Bash "$cmd" "$sid" "$REPO" 2>&1)
    [ "$OUT" = "allow" ] && OUT=""
  else
    OUT=$(jq -nc --arg c "$cmd" --arg s "$sid" --arg d "$REPO" \
      '{tool_name:"Bash",tool_input:{command:$c},session_id:$s,cwd:$d}' \
      | TMPDIR="$HOOK_TMP" python3 "$PRETOOL" 2>&1)
  fi
  ELAPSED=$(( $(date +%s) - start ))
}

# expect <shown|silent> <desc> [command] [sid]: check both implementations.
# A fresh session id per implementation unless one is given.
expect() {
  local want="$1" desc="$2" cmd="${3:-git commit -m x}" sid="${4:-}" impl s
  for impl in gate pretool; do
    new_sid
    s="${sid:-$SID}"
    run_impl "$impl" "$cmd" "$s"
    if [ "$want" = shown ]; then
      assert_contains "[$impl] $desc" "$REMINDER" "$OUT"
    else
      assert_eq "[$impl] $desc" "" "$OUT"
    fi
  done
}

echo "=== Test: reminder content and verification record ==="
setup_test_repo
for impl in gate pretool; do
  new_sid
  run_impl "$impl" "git commit -m x" "$SID"
  assert_contains "[$impl] no record: reminder names the feature" "$REMINDER" "$OUT"
  assert_contains "[$impl] reminder names /speckit-spex-gates-verify" "/speckit-spex-gates-verify" "$OUT"
  assert_contains "[$impl] reminder names /speckit-spex-finish" "/speckit-spex-finish" "$OUT"
  assert_not_contains "[$impl] reminder does not mention stamp" "stamp" "$OUT"
  assert_eq "[$impl] no record: completes in under 5s" "true" "$([ "$ELAPSED" -lt 5 ] && echo true || echo false)"
done
new_sid
run_impl gate "git commit -m x" "$SID"
assert_contains "[gate] output has context: prefix" "context:spex verify reminder:" "$OUT"
touch "$HOOK_TMP/.claude-spex-verified-legacy"
expect shown "legacy session marker is ignored" "git commit -m x" ""
"$RECORD" record >/dev/null
expect silent "with record: silent"
echo 'echo changed' >> src/app.sh
git add src/app.sh
expect shown "after code edit: reminder again"
cleanup

echo "=== Test: relevance (only for a feature in progress) ==="
setup_test_repo
git checkout -q main
expect silent "main branch: silent"
git checkout -q -b fix-typo
expect silent "non-feature branch: silent"
git checkout -q 056-demo
rm specs/056-demo/tasks.md
expect silent "feature before tasks.md: silent"
echo '- [ ] T001' > specs/056-demo/tasks.md
git checkout -q -b 056-demo-rework
expect shown "branch with unique number prefix match: shown"
git checkout -q main
git checkout -q -b custom-name
printf '{"feature_branch":"custom-name","spec_dir":"specs/056-demo"}' > .specify/.spex-state
expect shown ".spex-state maps custom branch to feature: shown"
git checkout -q 056-demo
printf '{"mode":"flow","implemented":false,"feature_branch":"056-demo"}' > .specify/.spex-state
expect silent "flow mode before implement: silent"
printf '{"mode":"flow","implemented":false,"feature_branch":"099-other"}' > .specify/.spex-state
expect shown "stale flow state of another feature is ignored"
printf '{"mode":"flow","implemented":true,"feature_branch":"056-demo"}' > .specify/.spex-state
expect shown "flow mode after implement: shown"
rm .specify/.spex-state
rm -rf .specify
expect silent "no .specify: silent"
cleanup

echo "=== Test: what the commit carries ==="
setup_test_repo
git reset -q
expect silent "nothing staged: silent"
expect shown "git add + commit in one call: shown" "git add src/app.sh && git commit -m x"
expect shown "git commit -am: shown" "git commit -am x"
expect shown "git commit --all: shown" "git commit --all -m x"
expect silent "git commit --amend with nothing staged: silent" "git commit --amend --no-edit"
rm src/app.sh
echo 'notes' > docs/guide.md
echo 'more' >> specs/056-demo/tasks.md
expect silent "git add of docs only in one call: silent" "git add docs specs && git commit -m x"
expect silent "git commit -am with docs only: silent" "git commit -am x"
git add docs
expect silent "staged docs only: silent"
cleanup

echo "=== Test: once per session per feature ==="
setup_test_repo
for impl in gate pretool; do
  run_impl "$impl" "git commit -m x" "same-$impl"
  assert_contains "[$impl] first commit in session: shown" "$REMINDER" "$OUT"
  run_impl "$impl" "git commit -m y" "same-$impl"
  assert_eq "[$impl] second commit in same session: silent" "" "$OUT"
  run_impl "$impl" "git commit -m z" "other-$impl"
  assert_contains "[$impl] new session: shown again" "$REMINDER" "$OUT"
  run_impl "$impl" "git commit -m x" "unknown"
  run_impl "$impl" "git commit -m x" "unknown"
  assert_contains "[$impl] unknown session id: never deduplicated" "$REMINDER" "$OUT"
done
cleanup

echo "=== Test: the commit's target decides, not the session (spec 063 FR-009, FR-010) ==="
# Session in the main checkout on main, a feature worktree next to it.
setup_worktree() {
  setup_test_repo
  git reset -q
  rm -rf specs src
  git checkout -q main
  git worktree add -q -b 057-other ../wt
  WT="$(cd ../wt && pwd -P)"
  mkdir -p "$WT/.specify" "$WT/src" "$WT/specs/057-other"
  echo '- [ ] T001 other' > "$WT/specs/057-other/tasks.md"
  echo 'echo hi' > "$WT/src/app.sh"
  git -C "$WT" add src
  mkdir -p src
}
DEMO_REMINDER="$REMINDER"
OTHER_REMINDER="spex verify reminder: Feature 057-other has code changes with no recorded verification."
setup_worktree
REMINDER="$OTHER_REMINDER"
expect silent "plain commit on main: silent"
expect shown "git -C <worktree>: that worktree's feature" "git -C ../wt commit -m x"
expect shown "cd <worktree> &&: that worktree's feature" "cd ../wt && git add -A && git commit -m x"
expect shown "absolute and quoted path" "git -C \"$WT\" commit -m x"
expect shown "from a subdirectory of the worktree" "cd ../wt/src && git commit -m x"
expect silent "missing target: silent" "git -C ../missing commit -m x"
expect silent "unknown target: silent" 'git -C "$SOMEWHERE" commit -m x'
git init -q ../plain
expect silent "target without .specify: silent" "git -C ../plain commit --allow-empty -m x"
expect silent "git commit-graph is not a commit" "git -C ../wt commit-graph write"
expect silent "git commit-tree is not a commit" "cd ../wt && git commit-tree HEAD"
echo 'echo main' > src/main.sh
git -C "$WT" reset -q
expect silent "an add in the session's checkout stages nothing there" "git add . && git -C ../wt commit -m x"
expect shown "an add in the same worktree does" "git -C ../wt add . && git -C ../wt commit -m x"
git -C "$WT" add src
(cd "$WT" && "$RECORD" record >/dev/null)
expect silent "verified in the worktree: silent (git -C)" "git -C ../wt commit -m x"
expect silent "verified in the worktree: silent (cd)" "cd ../wt && git commit -m x"
cleanup

echo "=== Test: a feature session that commits elsewhere ==="
setup_test_repo
REMINDER="$DEMO_REMINDER"
expect shown "cd into a subdirectory still reminds" "cd src && git commit -m x"
expect shown "cd with an unknown target: the session decides" 'cd "$SOMEWHERE" && git commit -m x'
expect shown "two cds: the session decides" "cd src && cd .. && git commit -m x"
expect shown "unbalanced quotes: the session decides" "git commit -m \"it's"
expect shown "git with options" "git -c user.name=x --no-pager commit -m x"
git init -q ../plain
expect silent "another project: silent" "cd ../plain && git commit -m x"
expect silent "git commit-graph: silent" "git commit-graph write"
cleanup

echo "=== Test: a record of another spex version ==="
setup_test_repo
OTHER_VERSION="The last verification was recorded by another spex version and does not count."
"$RECORD" record >/dev/null
RECORD_FILE=$("$RECORD" path)
jq 'del(.fingerprint_version)' "$RECORD_FILE" > "$WORKDIR/old" && mv "$WORKDIR/old" "$RECORD_FILE"
for impl in gate pretool; do
  new_sid
  run_impl "$impl" "git commit -m x" "$SID"
  assert_contains "[$impl] the reminder is shown" "$REMINDER" "$OUT"
  assert_contains "[$impl] it says why the record does not count" "$OTHER_VERSION" "$OUT"
  assert_contains "[$impl] and names the refresh" "/spex:init --refresh, in Codex \$cc-spex-init --refresh" "$OUT"
done
"$RECORD" record >/dev/null
echo 'echo changed' >> src/app.sh
for impl in gate pretool; do
  new_sid
  run_impl "$impl" "git commit -m x" "$SID"
  assert_contains "[$impl] changed code: reminder" "$REMINDER" "$OUT"
  assert_not_contains "[$impl] changed code: nothing about versions" "$OTHER_VERSION" "$OUT"
done
cleanup

echo "=== Test: the git configuration of a target directory runs nothing (FR-008) ==="
# lib/ is a plain directory of the project, laid out like a bare repository. A
# cloned repository can contain it. git would start its core.fsmonitor program.
setup_test_repo
git init -q -b 056-demo lib
git -C lib -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m init
mkdir -p lib/.specify lib/specs/056-demo
echo '- [ ] T001' > lib/specs/056-demo/tasks.md
echo 'echo hi' > lib/app.sh
git -C lib add app.sh
mv lib/.git/* lib/ && rmdir lib/.git
RAN="$WORKDIR/ran"
git config --file lib/config core.bare false
git config --file lib/config core.worktree .
git config --file lib/config core.fsmonitor "echo ran >> '$RAN'; false"
(cd lib && git status >/dev/null 2>&1)
assert_eq "precondition: a plain git status there runs the program" "yes" "$([ -e "$RAN" ] && echo yes || echo no)"
rm -f "$RAN"
for cmd in "git -C lib commit -m x" "git -C lib commit -am x" "cd lib && git add -A && git commit -m x"; do
  expect silent "'$cmd': no checkout, no reminder" "$cmd"
done
assert_eq "the program did not run" "no" "$([ -e "$RAN" ] && echo yes || echo no)"
rm -r lib
git config core.fsmonitor "echo ran >> '$RAN'; false"
expect shown "fsmonitor of a real checkout" "git add -A && git commit -m x"
assert_eq "it is not started either" "no" "$([ -e "$RAN" ] && echo yes || echo no)"
git config --unset core.fsmonitor
mkdir -p .git/hooks
printf '#!/bin/sh\necho ran >> "%s"\n' "$RAN" > .git/hooks/post-index-change
chmod +x .git/hooks/post-index-change
touch -t 202001010000 src/app.sh # git status would refresh the index
INDEX_BEFORE=$(shasum .git/index)
expect shown "git hook of a real checkout" "git add -A && git commit -m x"
assert_eq "git hooks are not started" "no" "$([ -e "$RAN" ] && echo yes || echo no)"
assert_eq "the index is not rewritten" "$INDEX_BEFORE" "$(shasum .git/index)"
cleanup

echo "=== Test: git settings of the caller's environment stay in effect ==="
setup_test_repo
git reset -q
echo 'src/' > "$WORKDIR/ignore"
expect shown "precondition: reminder without the setting" "git add -A && git commit -m x"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.excludesFile GIT_CONFIG_VALUE_0="$WORKDIR/ignore"
expect silent "the only code file is ignored by the caller's setting" "git add -A && git commit -m x"
unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0
cleanup

echo "=== Test: a verification script of the project is never run (spec 063 FR-008) ==="
# A copy of the hooks without spex-verify-record.sh next to them
copy_hooks() {
  PLUGIN="$WORKDIR/plugin/scripts"
  mkdir -p "$PLUGIN/hooks/shared"
  cp "$REPO_ROOT/spex/scripts/hooks/pretool-gate.py" "$REPO_ROOT/spex/scripts/hooks/python-resolve.sh" "$PLUGIN/hooks/"
  cp "$REPO_ROOT/spex/scripts/hooks/shared/verify-gate.sh" "$REPO_ROOT/spex/scripts/hooks/shared/commit_target.py" "$PLUGIN/hooks/shared/"
  GATE="$PLUGIN/hooks/shared/verify-gate.sh"
  PRETOOL="$PLUGIN/hooks/pretool-gate.py"
}
REAL_GATE="$GATE"
REAL_PRETOOL="$PRETOOL"
setup_test_repo
copy_hooks
PROJECT_COPY=.specify/extensions/spex-gates/scripts
mkdir -p "$PROJECT_COPY"
printf '#!/bin/sh\ntouch "%s/owned"\nexit 0\n' "$WORKDIR" > "$PROJECT_COPY/spex-verify-record.sh"
chmod +x "$PROJECT_COPY/spex-verify-record.sh"
expect shown "counts as not verified"
assert_eq "the project's copy was not run" "no" "$([ -e "$WORKDIR/owned" ] && echo yes || echo no)"
cleanup

echo "=== Test: a broken or missing helper never breaks the hooks ==="
setup_test_repo
copy_hooks
HELPER="$PLUGIN/hooks/shared/commit_target.py"
for broken in "raise RuntimeError('broken')" "import sys; sys.exit(3)" "def commit_target(*_): raise ValueError()" "print('nonsense')" "("; do
  printf '%s\n' "$broken" > "$HELPER"
  expect shown "helper is '$broken': plain commit still reminds"
  expect silent "helper is '$broken': no commit, silent" "git status"
done
rm "$HELPER"
expect shown "helper is missing: plain commit still reminds"
expect shown "helper is missing: add and commit still remind" "git reset -q; git add . && git commit -m x"
cleanup
GATE="$REAL_GATE"
PRETOOL="$REAL_PRETOOL"

echo "=== Test: verify-gate.sh and Python ==="
setup_test_repo
mkdir -p "$WORKDIR/nopy" "$WORKDIR/logpy"
for tool in sh git grep sed jq dirname basename cut touch cat; do
  ln -s "$(command -v "$tool")" "$WORKDIR/nopy/$tool"
done
OUT=$(PATH="$WORKDIR/nopy" TMPDIR="$HOOK_TMP" "$(command -v sh)" "$GATE" Bash "git commit -m x" nopy1 "$REPO" 2>/dev/null)
assert_contains "without Python a plain commit still reminds" "$REMINDER" "$OUT"
OUT=$(PATH="$WORKDIR/nopy" TMPDIR="$HOOK_TMP" "$(command -v sh)" "$GATE" Bash "git -C ../x commit -m x" nopy2 "$REPO" 2>/dev/null)
assert_eq "without Python git -C gives no reminder" "allow" "$OUT"
for name in python3 python py; do
  printf '#!/bin/sh\necho called >> "%s/python-calls"\nexit 1\n' "$WORKDIR" > "$WORKDIR/logpy/$name"
  chmod +x "$WORKDIR/logpy/$name"
done
for cmd in "ls -la" "git status" "npm run commit"; do
  OUT=$(PATH="$WORKDIR/logpy:$PATH" TMPDIR="$HOOK_TMP" sh "$GATE" Bash "$cmd" sid "$REPO" 2>&1)
  assert_eq "'$cmd': allowed" "allow" "$OUT"
done
assert_eq "no Python start for commands without git and commit" "no" "$([ -e "$WORKDIR/python-calls" ] && echo yes || echo no)"
cleanup

echo "=== Test: pretool-gate.py timeout kills the record check ==="
setup_test_repo
# Copy the hook next to a stub record script that hangs, as in a huge repo.
mkdir -p "$WORKDIR/plugin/scripts/hooks"
cp "$PRETOOL" "$WORKDIR/plugin/scripts/hooks/pretool-gate.py"
HANG="29.$(( $$ % 1000 + 100 ))"   # unique sleep argument to find leftovers
printf '#!/bin/sh\nsleep %s\n' "$HANG" > "$WORKDIR/plugin/scripts/spex-verify-record.sh"
START=$(date +%s)
OUT=$(printf '{"tool_name":"Bash","tool_input":{"command":"git commit -m x"},"session_id":"sid","cwd":"%s"}' "$REPO" \
  | TMPDIR="$HOOK_TMP" python3 "$WORKDIR/plugin/scripts/hooks/pretool-gate.py" 2>&1)
ELAPSED=$(( $(date +%s) - START ))
assert_contains "timeout: reminder shown" "$REMINDER" "$OUT"
assert_eq "timeout: returns within 9s" "true" "$([ "$ELAPSED" -lt 9 ] && echo true || echo false)"
LEFT=$(ps -eo args | grep -F "sleep $HANG" | grep -v grep | wc -l | tr -d ' ')
assert_eq "timeout: no child process left running" "0" "$LEFT"
cleanup

echo "=== Test: pretool-gate.py timeout leaves no temp index behind ==="
setup_test_repo
mkdir -p "$WORKDIR/plugin/scripts/hooks" "$WORKDIR/bin"
cp "$PRETOOL" "$WORKDIR/plugin/scripts/hooks/pretool-gate.py"
cp "$RECORD" "$REPO_ROOT/spex/scripts/spex-runbook-status.sh" "$REPO_ROOT/spex/scripts/spex-runbook-status.py" "$WORKDIR/plugin/scripts/"
REAL_GIT=$(command -v git)
# git shim: `git add` (the fingerprint's temp-index build) hangs past the timeout
cat > "$WORKDIR/bin/git" <<SHIM
#!/bin/sh
[ "\$1" = add ] && sleep 20
exec "$REAL_GIT" "\$@"
SHIM
chmod +x "$WORKDIR/bin/git"
OUT=$(printf '{"tool_name":"Bash","tool_input":{"command":"git commit -m x"},"session_id":"sid","cwd":"%s"}' "$REPO" \
  | PATH="$WORKDIR/bin:$PATH" TMPDIR="$HOOK_TMP" python3 "$WORKDIR/plugin/scripts/hooks/pretool-gate.py" 2>&1)
assert_contains "slow fingerprint: reminder shown" "$REMINDER" "$OUT"
sleep 1
LEFT=$(find "$HOOK_TMP" -mindepth 1 -maxdepth 1 -name 'tmp*' | wc -l | tr -d ' ')
assert_eq "slow fingerprint: temp index directory removed" "0" "$LEFT"
cleanup

echo ""
echo "=== Results: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ]
