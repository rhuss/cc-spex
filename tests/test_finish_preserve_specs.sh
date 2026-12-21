#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
PRESERVE="$REPO_ROOT/spex/scripts/spex-finish-preserve-specs.sh"
WORKTREE_SCRIPT="$REPO_ROOT/spex/extensions/spex-worktrees/scripts/spex-worktree.sh"

PASS=0
FAIL=0
TEST_ROOT=""

cleanup() {
  if [ -n "$TEST_ROOT" ] && [ -d "$TEST_ROOT" ]; then
    rm -rf "$TEST_ROOT"
  fi
}
trap cleanup EXIT

setup() {
  TEST_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/spex finish.XXXXXX")
  WT="$TEST_ROOT/worktree"
  MAIN="$TEST_ROOT/main"
  mkdir -p "$WT/.specify/extensions/spex-detach/scripts" "$MAIN"
  cat > "$WT/.specify/extensions/spex-detach/scripts/spex-detach.sh" <<'EOF'
#!/bin/sh
if [ -n "${DETACH_ERROR:-}" ]; then echo "$DETACH_ERROR" >&2; exit 1; fi
if [ "$1" = "is-enabled" ]; then exit "${DETACH_RC:-1}"; fi
exit 0
EOF
  chmod +x "$WT/.specify/extensions/spex-detach/scripts/spex-detach.sh"
}

assert_eq() {
  local desc="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then
    echo "  PASS: $desc"; PASS=$((PASS + 1))
  else
    echo "  FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL + 1))
  fi
}

assert_contains() {
  local desc="$1" needle="$2" haystack="$3"
  if echo "$haystack" | grep -qF "$needle"; then
    echo "  PASS: $desc"; PASS=$((PASS + 1))
  else
    echo "  FAIL: $desc (expected to contain '$needle', got: $haystack)"; FAIL=$((FAIL + 1))
  fi
}

# ─── Test: detach enabled copies the feature dir, preserving extra files ───
echo "=== Test: preserve copies ==="
setup
mkdir -p "$WT/specs/foo"
echo "new spec" > "$WT/specs/foo/spec.md"
echo "new plan" > "$WT/specs/foo/plan.md"
# A detach-relocated runbook lives inside the self-ignoring .walkthrough scratch
# dir; the copy-back must carry it along (US6 scenario 2, FR-039, SC-007).
mkdir -p "$WT/specs/foo/.walkthrough"
echo "runbook body" > "$WT/specs/foo/.walkthrough/RUNBOOK.md"
mkdir -p "$MAIN/specs/foo/.walkthrough"
echo "old spec" > "$MAIN/specs/foo/spec.md"
echo "keep me" > "$MAIN/specs/foo/local-only.md"
echo "keep this too" > "$MAIN/specs/foo/.walkthrough/local-only.md"
touch -r "$WT/specs/foo/spec.md" "$MAIN/specs/foo/spec.md"
OUT=$(DETACH_RC=0 "$PRESERVE" "$WT" "$MAIN" specs/foo)
assert_contains "prints PRESERVED" "PRESERVED specs/foo" "$OUT"
assert_eq "same-size, same-mtime file updated" "new spec" "$(cat "$MAIN/specs/foo/spec.md")"
assert_eq "new file copied" "new plan" "$(cat "$MAIN/specs/foo/plan.md")"
assert_eq "relocated runbook copied" "runbook body" "$(cat "$MAIN/specs/foo/.walkthrough/RUNBOOK.md")"
assert_eq "extra file in main kept" "keep me" "$(cat "$MAIN/specs/foo/local-only.md")"
assert_eq "extra file in an existing nested directory kept" "keep this too" "$(cat "$MAIN/specs/foo/.walkthrough/local-only.md")"
cleanup

echo "=== Test: a failed Git Bash source copy leaves the existing spec intact ==="
setup
mkdir -p "$WT/specs/foo" "$MAIN/specs/foo" "$TEST_ROOT/fail-copy"
echo "new spec" > "$WT/specs/foo/spec.md"
echo "old spec" > "$MAIN/specs/foo/spec.md"
cat > "$TEST_ROOT/fail-copy/uname" <<'EOF'
#!/bin/sh
echo MINGW64_NT
EOF
cat > "$TEST_ROOT/fail-copy/cp" <<'EOF'
#!/bin/sh
# Simulate a copy that has written part of a file before the source read fails.
for destination do
  :
done
mkdir -p "$destination"
echo "partial copy" > "$destination/spec.md"
echo "simulated source read error" >&2
exit 1
EOF
chmod +x "$TEST_ROOT/fail-copy/"*
EXIT=0
OUT=$(PATH="$TEST_ROOT/fail-copy:$PATH" DETACH_RC=0 "$PRESERVE" "$WT" "$MAIN" specs/foo 2>&1) || EXIT=$?
assert_eq "failed copy exits 1" "1" "$EXIT"
assert_contains "the source copy failed" "simulated source read error" "$OUT"
assert_eq "existing spec content survives" "old spec" "$(cat "$MAIN/specs/foo/spec.md")"
assert_eq "source is retained" "new spec" "$(cat "$WT/specs/foo/spec.md")"
assert_eq "partial staging is removed" "" "$(find "$MAIN/specs" -name '.spex-copy.*' -print)"
cleanup

echo "=== Test: spec copy replaces a destination symlink and keeps its target ==="
setup
mkdir -p "$WT/specs/foo" "$MAIN/specs/foo"
echo "new spec" > "$WT/specs/foo/spec.md"
echo "outside specs" > "$MAIN/outside.md"
if ln -s ../../outside.md "$MAIN/specs/foo/spec.md" 2>/dev/null && [ -L "$MAIN/specs/foo/spec.md" ]; then
  OUT=$(DETACH_RC=0 "$PRESERVE" "$WT" "$MAIN" specs/foo)
  assert_eq "link target content kept" "outside specs" "$(cat "$MAIN/outside.md")"
  assert_eq "destination is now a regular spec" "no" "$([ -L "$MAIN/specs/foo/spec.md" ] && echo yes || echo no)"
  assert_eq "updated spec copied" "new spec" "$(cat "$MAIN/specs/foo/spec.md")"
else
  echo "  SKIP: symlinks are unavailable"
fi
cleanup

echo "=== Test: a symlinked destination cannot redirect spec preservation ==="
setup
mkdir -p "$WT/specs/foo" "$MAIN/specs" "$TEST_ROOT/other-specs"
echo "worktree version" > "$WT/specs/foo/spec.md"
echo "outside version" > "$TEST_ROOT/other-specs/spec.md"
if ln -s "$TEST_ROOT/other-specs" "$MAIN/specs/foo" 2>/dev/null && [ -L "$MAIN/specs/foo" ]; then
  EXIT=0
  OUT=$(DETACH_RC=0 "$PRESERVE" "$WT" "$MAIN" specs/foo 2>&1) || EXIT=$?
  assert_eq "symlinked destination exits 1" "1" "$EXIT"
  assert_contains "destination link is reported" "symlink or junction" "$OUT"
  assert_eq "outside spec is unchanged" "outside version" "$(cat "$TEST_ROOT/other-specs/spec.md")"
  assert_eq "worktree spec is unchanged" "worktree version" "$(cat "$WT/specs/foo/spec.md")"
  assert_eq "handoff stays pending without a journal" "specs/foo" "$(cat "$WT/.specify/.spex-finish-pending")"
else
  echo "  SKIP: directory symlinks are unavailable"
fi
cleanup

echo "=== Test: detach disabled ==="
setup
mkdir -p "$WT/specs/foo"
echo "x" > "$WT/specs/foo/spec.md"
OUT=$(DETACH_RC=1 "$PRESERVE" "$WT" "$MAIN" specs/foo)
assert_contains "prints PRESERVE_SKIPPED detach-off" "PRESERVE_SKIPPED reason=detach-off" "$OUT"
assert_eq "nothing copied" "no" "$([ -e "$MAIN/specs/foo" ] && echo yes || echo no)"
cleanup

echo "=== Test: an up-to-date retry leaves a read-only destination alone ==="
setup
mkdir -p "$WT/specs/foo" "$MAIN/specs/foo" "$TEST_ROOT/no-copy"
echo "up-to-date plan" > "$WT/specs/foo/plan.md"
OUT=$(DETACH_RC=0 "$PRESERVE" "$WT" "$MAIN" specs/foo)
assert_contains "first copy establishes the retry journal" "PRESERVED specs/foo" "$OUT"

main_plan="$MAIN/specs/foo/plan.md"
if [ -e "$MAIN/specs/foo/Plan.md" ]; then
  # Force the alternate spelling even on filesystems that ignore case.
  mv "$main_plan" "$MAIN/specs/foo/rename-stage"
  main_plan="$MAIN/specs/foo/Plan.md"
  mv "$MAIN/specs/foo/rename-stage" "$main_plan"
fi
chmod a-w "$main_plan" "$MAIN/specs/foo"

# Git Bash may allow directory writes despite chmod. Reject any attempt to
# stage or copy files on either platform to verify this is a true no-op.
for copier in cp rsync; do
  cat > "$TEST_ROOT/no-copy/$copier" <<'EOF'
#!/bin/sh
echo "unexpected copy of an up-to-date spec" >&2
exit 1
EOF
  chmod +x "$TEST_ROOT/no-copy/$copier"
done
EXIT=0
OUT=$(PATH="$TEST_ROOT/no-copy:$PATH" DETACH_RC=0 "$PRESERVE" "$WT" "$MAIN" specs/foo 2>&1) || EXIT=$?
chmod u+w "$MAIN/specs/foo" "$main_plan"
assert_eq "read-only retry succeeds" "0" "$EXIT"
assert_contains "up-to-date retry reports success" "PRESERVED specs/foo" "$OUT"
assert_eq "up-to-date spec stays intact" "up-to-date plan" "$(cat "$main_plan")"
cleanup

echo "=== Test: a retry detects a main edit made while staging ==="
setup
mkdir -p "$WT/specs/foo" "$MAIN/specs/foo/spec.md" "$TEST_ROOT/edit-during-copy"
echo "worktree plan" > "$WT/specs/foo/plan.md"
echo "worktree spec" > "$WT/specs/foo/spec.md"
echo "original plan" > "$MAIN/specs/foo/plan.md"
echo blocker > "$MAIN/specs/foo/spec.md/blocker"
EXIT=0
OUT=$(DETACH_RC=0 "$PRESERVE" "$WT" "$MAIN" specs/foo 2>&1) || EXIT=$?
assert_eq "first attempt fails and records a baseline" "1" "$EXIT"
rm "$MAIN/specs/foo/spec.md/blocker"
rmdir "$MAIN/specs/foo/spec.md"
# Either native copier can take time to read the source. Inject an editor save
# at that point, while still running the real copy command.
case "$(uname -s)" in
  MINGW*|MSYS*) copy_tool=cp ;;
  *) copy_tool=rsync ;;
esac
cat > "$TEST_ROOT/edit-during-copy/$copy_tool" <<'EOF'
#!/bin/sh
printf '%s\n' 'newer edit during staging' > "$EDITED_PLAN"
exec "$REAL_COPY_TOOL" "$@"
EOF
chmod +x "$TEST_ROOT/edit-during-copy/$copy_tool"
EXIT=0
OUT=$(REAL_COPY_TOOL=$(command -v "$copy_tool") EDITED_PLAN="$MAIN/specs/foo/plan.md" \
  PATH="$TEST_ROOT/edit-during-copy:$PATH" DETACH_RC=0 "$PRESERVE" "$WT" "$MAIN" specs/foo 2>&1) || EXIT=$?
assert_eq "retry rejects a main edit made after the first check" "1" "$EXIT"
assert_contains "retry identifies the late edit" "plan.md changed in the main checkout" "$OUT"
assert_eq "the late edit survives" "newer edit during staging" "$(cat "$MAIN/specs/foo/plan.md")"
assert_eq "the worktree spec survives" "worktree spec" "$(cat "$WT/specs/foo/spec.md")"
cleanup

# ─── Test: missing feature dir skips ───
echo "=== Test: missing feature dir ==="
setup
OUT=$(DETACH_RC=0 "$PRESERVE" "$WT" "$MAIN" specs/missing)
assert_contains "prints PRESERVE_SKIPPED no-spec-dir" "PRESERVE_SKIPPED reason=no-spec-dir" "$OUT"
cleanup

# ─── Test: missing arguments exit 2 ───
echo "=== Test: usage ==="
setup
EXIT=0
"$PRESERVE" "$WT" >/dev/null 2>&1 || EXIT=$?
assert_eq "missing arguments exit 2" "2" "$EXIT"
cleanup

echo "=== Test: detach probe failure cannot be mistaken for disabled detach ==="
setup
EXIT=0
OUT=$(DETACH_ERROR="Python unavailable" "$PRESERVE" "$WT" "$MAIN" specs/foo 2>&1) || EXIT=$?
assert_eq "probe failure exits 1" "1" "$EXIT"
assert_contains "probe error is reported" "Python unavailable" "$OUT"
cleanup

echo "=== Test: finish keeps the worktree, branch, and state when spec copying fails ==="
setup
git -C "$MAIN" init -q -b main
printf '%s\n' '/specs/' '/.specify/' > "$MAIN/.gitignore"
git -C "$MAIN" add .gitignore
git -C "$MAIN" -c user.name=Test -c user.email=test@example.com -c commit.gpgsign=false commit -qm initial
git -C "$MAIN" worktree add -q -b feature "$TEST_ROOT/attached"
cp -a "$WT/." "$TEST_ROOT/attached/"
WT="$TEST_ROOT/attached"
mkdir -p "$WT/specs/custom" "$MAIN/specs/custom/spec.md" "$MAIN/.specify/extensions"
echo "uncommitted spec" > "$WT/specs/custom/spec.md"
echo "worktree plan" > "$WT/specs/custom/plan.md"
main_plan="$MAIN/specs/custom/Plan.md"
echo "original plan" > "$main_plan"
if [ -f "$MAIN/specs/custom/plan.md" ]; then
  echo "  TEST: the destination resolves Plan.md and plan.md as one file"
else
  # Keep exercising the ordinary overlapping edit on case-sensitive systems.
  mv "$main_plan" "$MAIN/specs/custom/plan.md"
  main_plan="$MAIN/specs/custom/plan.md"
fi
echo "blocks replacing the directory" > "$MAIN/specs/custom/spec.md/blocker"
echo worktree-state > "$WT/.specify/.spex-state"
echo main-state > "$MAIN/.specify/.spex-state"
cp -a "$REPO_ROOT/spex/extensions/spex" "$MAIN/.specify/extensions/spex"

awk '/^### Worktree cleanup after a merge$/ { section=1; next }
     section && /^```bash$/ { block=1; next }
     block && /^```$/ { exit }
     block { print }' "$REPO_ROOT/spex/extensions/spex/commands/speckit.spex.finish.md" > "$TEST_ROOT/finish.sh"
assert_eq "shipped cleanup block found" "yes" "$([ -s "$TEST_ROOT/finish.sh" ] && echo yes || echo no)"

# Simulate an installed legacy hook and an unrelated post-Finish hook.
printf '%s\n' 'for HOOK_COMMAND in speckit.spex.flow-state example.after-finish; do' \
  '  HOOK_ARGS=cleanup' >> "$TEST_ROOT/finish.sh"
awk '/Skip the legacy Spex state cleanup hook/ { section=1; next }
     section && /^[[:space:]]*```bash$/ { block=1; next }
     block && /^[[:space:]]*```$/ { exit }
     block { print }' "$REPO_ROOT/spex/extensions/spex/commands/speckit.spex.finish.md" > "$TEST_ROOT/hook-filter.sh"
assert_eq "legacy hook filter found" "yes" "$([ -s "$TEST_ROOT/hook-filter.sh" ] && echo yes || echo no)"
cat "$TEST_ROOT/hook-filter.sh" >> "$TEST_ROOT/finish.sh"
cat >> "$TEST_ROOT/finish.sh" <<'HOOKS'
  case "$HOOK_COMMAND" in
    speckit.spex.flow-state) bash .specify/extensions/spex/scripts/spex-flow-state.sh "$HOOK_ARGS" ;;
    example.after-finish) echo "unrelated hook ran" ;;
  esac
done
HOOKS

run_finish_cleanup() {
  DETACH_RC=0 MAIN_WORKTREE="$MAIN" WORKTREE_PATH="$WT" \
    CURRENT_BRANCH=feature DEFAULT_BRANCH=main FEATURE_DIR=specs/custom \
    SHIP_STATE_FILE="$MAIN/.specify/.spex-state" \
    bash "$TEST_ROOT/finish.sh"
}

EXIT=0
(cd "$MAIN" && bash "$WORKTREE_SCRIPT" check-removal "$WT") || EXIT=$?
assert_eq "ordinary merged worktree is eligible for cleanup" "0" "$EXIT"

EXIT=0
OUT=$(run_finish_cleanup 2>&1) || EXIT=$?
assert_eq "finish stops on copy failure" "1" "$EXIT"
assert_contains "finish reports the retained worktree" "Worktree kept at $WT" "$OUT"
assert_eq "uncopied spec remains" "uncommitted spec" "$(cat "$WT/specs/custom/spec.md")"
assert_eq "worktree state remains" "worktree-state" "$(cat "$WT/.specify/.spex-state")"
assert_eq "main state remains" "main-state" "$(cat "$MAIN/.specify/.spex-state")"
assert_eq "local feature branch remains" "yes" "$(git -C "$MAIN" show-ref --verify --quiet refs/heads/feature && echo yes || echo no)"
EXIT=0
OUT=$(cd "$MAIN" && bash "$WORKTREE_SCRIPT" check-removal "$WT" 2>&1) || EXIT=$?
assert_eq "cleanup must keep the merged worktree after a copy failure" "1" "$EXIT"
assert_contains "cleanup reports the pending handoff" "spec preservation is pending" "$OUT"

worktree_git_dir=$(git -C "$WT" rev-parse --absolute-git-dir)
test -f "$worktree_git_dir/spex-finish-pending"
rm "$worktree_git_dir/spex-finish-pending"
EXIT=0
OUT=$(cd "$MAIN" && bash "$WORKTREE_SCRIPT" check-removal "$WT" 2>&1) || EXIT=$?
assert_eq "older journal without a marker also prevents cleanup" "1" "$EXIT"

rmdir_blocker="$MAIN/specs/custom/spec.md"
rm "$rmdir_blocker/blocker"
rmdir "$MAIN/specs/custom/spec.md"
successor_state='{"mode":"ship","stage":"implement","status":"running"}'
printf '%s\n' "$successor_state" > "$MAIN/.specify/.spex-state"
echo "new main plan" > "$main_plan"
EXIT=0
OUT=$(run_finish_cleanup 2>&1) || EXIT=$?
assert_eq "finish stops on a newer overlapping edit" "1" "$EXIT"
assert_contains "conflict names the changed spec" "plan.md changed in the main checkout" "$OUT"
assert_eq "newer main edit survives" "new main plan" "$(cat "$main_plan")"
assert_eq "worktree version survives" "worktree plan" "$(cat "$WT/specs/custom/plan.md")"
assert_eq "retry keeps both versions for reconciliation" "yes" "$([ -d "$WT" ] && echo yes || echo no)"
assert_eq "no further specs copied before reconciliation" "no" "$([ -e "$MAIN/specs/custom/spec.md" ] && echo yes || echo no)"

cp "$main_plan" "$WT/specs/custom/plan.md"
echo "commit made after the merge" > "$WT/late.txt"
git -C "$WT" add late.txt
git -C "$WT" -c user.name=Test -c user.email=test@example.com -c commit.gpgsign=false commit -qm late
late_tip=$(git -C "$WT" rev-parse HEAD)
EXIT=0
OUT=$(run_finish_cleanup 2>&1) || EXIT=$?
assert_eq "cleanup refuses to remove a worktree with unmerged commits" "1" "$EXIT"
assert_contains "cleanup reports the unmerged tip" "unmerged commits" "$OUT"
assert_eq "the unmerged tip remains on the local branch" "$late_tip" "$(git -C "$MAIN" rev-parse -q --verify refs/heads/feature || true)"
assert_eq "worktree still contains the new commit" "yes" "$([ -f "$WT/late.txt" ] && echo yes || echo no)"

# The same retained worktree can be cleaned up once the new commit is merged.
git -C "$MAIN" merge --ff-only -q "$late_tip"
EXIT=0
OUT=$(run_finish_cleanup 2>&1) || EXIT=$?
assert_eq "finish succeeds after reconciliation" "0" "$EXIT"
assert_eq "spec preserved before removal" "uncommitted spec" "$(cat "$MAIN/specs/custom/spec.md")"
assert_eq "reconciled plan remains in main" "new main plan" "$(cat "$MAIN/specs/custom/plan.md")"
assert_eq "worktree removed" "no" "$([ -e "$WT" ] && echo yes || echo no)"
assert_eq "new main state survived the retry and hooks" "$successor_state" "$(cat "$MAIN/.specify/.spex-state")"
assert_contains "unrelated hook still runs" "unrelated hook ran" "$OUT"

echo "=== Test: a squash-merged PR needs confirmation and proof of its branch tip ==="
WT="$TEST_ROOT/pr-worktree"
git -C "$MAIN" worktree add -q -b feature "$WT"
echo "reviewed PR change" > "$WT/pr.txt"
git -C "$WT" add pr.txt
git -C "$WT" -c user.name=Test -c user.email=test@example.com -c commit.gpgsign=false commit -qm feature
pr_head=$(git -C "$WT" rev-parse HEAD)
git -C "$MAIN" merge --squash -q feature
git -C "$MAIN" -c user.name=Test -c user.email=test@example.com -c commit.gpgsign=false commit -qm squash
merge_commit=$(git -C "$MAIN" rev-parse HEAD)

# Stand in for GitHub's merged-PR response. Git ancestry and cleanup are real.
mkdir "$TEST_ROOT/forge"
cat > "$TEST_ROOT/forge/gh" <<'EOF'
#!/bin/sh
[ "$1 $2 $3" = 'pr view 42' ] || exit 2
printf '%s\t%s\n' "$TEST_PR_HEAD" "$TEST_MERGE_COMMIT"
EOF
chmod +x "$TEST_ROOT/forge/gh"
run_pr_cleanup() {
  PATH="$TEST_ROOT/forge:$PATH" ACTION_TAKEN=pr-merge EXISTING_PR_NUMBER=42 \
    PR_WORKTREE_CLEANUP_CONFIRMED="$1" TEST_PR_HEAD="$2" TEST_MERGE_COMMIT="$merge_commit" \
    run_finish_cleanup
}

EXIT=0
OUT=$(run_pr_cleanup false "$pr_head" 2>&1) || EXIT=$?
assert_eq "the PR merge alone cannot start local cleanup" "1" "$EXIT"
assert_contains "cleanup requires confirmation" "Confirm cleanup first" "$OUT"
EXIT=0
OUT=$(run_pr_cleanup true "$merge_commit" 2>&1) || EXIT=$?
assert_eq "confirmed cleanup refuses a tip that differs from the merged PR head" "1" "$EXIT"
assert_eq "unproven branch tip retained" "$pr_head" "$(git -C "$WT" rev-parse HEAD)"
EXIT=0
OUT=$(run_pr_cleanup true "$pr_head" 2>&1) || EXIT=$?
assert_eq "confirmed cleanup accepts a proven squash merge" "0" "$EXIT"
assert_eq "proven squash worktree removed" "no" "$([ -e "$WT" ] && echo yes || echo no)"
assert_eq "proven squash branch removed" "no" "$(git -C "$MAIN" show-ref --verify --quiet refs/heads/feature && echo yes || echo no)"
cleanup

# ─── Summary ───
echo ""
echo "=== Results: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ] || exit 1
