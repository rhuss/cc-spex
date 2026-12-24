#!/usr/bin/env bash
# Checks of command files and docs: texts and code blocks that agents follow.
# Code blocks with logic are extracted and run, everything else is a text check.
set -euo pipefail

# Isolate from the developer's git config (signing, hooks, global ignores)
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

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

echo "=== spex-worktree.sh needs bash, no text calls it with sh ==="
assert_eq "no call with sh" "" \
  "$(grep -rnE '(^|[^a-z])sh [^ ]*spex-worktree\.sh' "$REPO_ROOT/spex" "$REPO_ROOT/README.md" || true)"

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

echo "=== The clear command removes nothing in the git directory (063 FR-012) ==="
CLEAR="$EXT/spex/commands/speckit.spex.clear.md"
mkdir -p "$WORK/clear/.specify" && git -C "$WORK/clear" init -q
CLEAR_BLOCK=$(section "$CLEAR" "## Execution" | code_block)
echo '{}' > "$WORK/clear/.specify/.spex-state"
echo '{}' > "$WORK/clear/.git/spex-verified.json"
echo 'x' > "$WORK/clear/.git/spex-verify-start"
echo '1' > "$WORK/clear/.specify/.spex-nested-state"
GIT_BEFORE=$(find "$WORK/clear/.git" | sort)
(cd "$WORK/clear" && env -u SHIP_STATE_FILE bash -c "$CLEAR_BLOCK") >/dev/null 2>&1 || true
assert_eq "the state file is gone" "gone" "$([ -e "$WORK/clear/.specify/.spex-state" ] && echo there || echo gone)"
assert_eq "the nested implementation marker is gone (063 FR-021)" "gone" "$([ -e "$WORK/clear/.specify/.spex-nested-state" ] && echo there || echo gone)"
assert_eq "the git directory is unchanged" "$GIT_BEFORE" "$(find "$WORK/clear/.git" | sort)"
for word in "spex-verif" ".git/" "git-dir" "git-path" "spex-verify-record"; do
  assert_lacks "clear does not mention $word" "$(cat "$CLEAR")" "$word"
done

echo "=== The init command checks the git extension before it applies the selection (063 FR-025) ==="
INIT_BLOCK=$(awk '/^```/ { on = 0; next } /^set -e$/ { on = 1 } on' "$REPO_ROOT/spex/skills/init/SKILL.md" |
  awk '/^RESOLVED=/ { found = 1 } { text = text $0 "\n" } END { if (found) printf "%s", text }' |
  sed -e "s|<scripts>|$REPO_ROOT/spex/scripts|g" -e 's|<csv>|spex-gates,spex-worktrees|' \
      -e 's|<permissions>|none|' -e 's|^  \[--harness .*$|  --harness claude)|')
assert_has "precondition: the block was found" "$INIT_BLOCK" "spex-apply-extensions.sh"
INIT_DIR="$WORK/init"
mkdir -p "$INIT_DIR/bin" "$INIT_DIR/.specify/extensions"
cat > "$INIT_DIR/bin/specify" <<'STUB'
#!/bin/sh
# `extension enable|disable <name>` change the registry; git is not available
[ "$1" = extension ] && [ "$3" != git ] || exit 1
case "$2" in enable) value=true ;; disable) value=false ;; *) exit 1 ;; esac
jq --arg id "$3" --argjson value "$value" '.extensions[$id].enabled = $value' .specify/extensions/.registry > registry.new &&
  mv registry.new .specify/extensions/.registry
STUB
chmod +x "$INIT_DIR/bin/specify"
echo '{"extensions": {"spex": {"enabled": true}, "spex-gates": {"enabled": true}, "spex-worktrees": {"enabled": false}, "spex-collab": {"enabled": true}}}' \
  > "$INIT_DIR/.specify/extensions/.registry"
REGISTRY_BEFORE=$(jq -cS . "$INIT_DIR/.specify/extensions/.registry")
INIT_RC=0
INIT_OUT=$(cd "$INIT_DIR" && PATH="$INIT_DIR/bin:$PATH" bash -c "$INIT_BLOCK" 2>&1) || INIT_RC=$?
assert_eq "refused" "1" "$INIT_RC"
assert_has "says why" "$INIT_OUT" "ERROR: spex-worktrees requires the spec-kit git extension"
assert_eq "the enabled extensions are unchanged" "$REGISTRY_BEFORE" "$(jq -cS . "$INIT_DIR/.specify/extensions/.registry")"
assert_eq "no selection was stored" "no" "$([ -e "$INIT_DIR/.specify/spex.json" ] && echo yes || echo no)"

echo "=== Finish names the recorded pass, submit explains the leftover state (063 FR-011, FR-013) ==="
FINISH="$EXT/spex/commands/speckit.spex.finish.md"
SUBMIT="$EXT/spex/commands/speckit.spex.submit.md"
PASSED_ROW=$(awk 'index($0, "`Verification already passed for this code.`") && /^\|/' "$FINISH")
assert_has "finish prints the describe line for a recorded pass" "$PASSED_ROW" 'sh "$RECORD" describe --feature "$FEATURE_DIR"'
SUBMIT_VERIFY=$(section "$SUBMIT" "## Phase 1: Verification")
assert_has "submit names the case" "$SUBMIT_VERIFY" "If submit stops after verification"
assert_has "submit says that the state file stays, and why" "$SUBMIT_VERIFY" "\`.specify/.spex-state\` stays in place, because"
assert_has "submit says how to remove it" "$SUBMIT_VERIFY" "/speckit-spex-clear"

echo "=== Ensure accepts a worktree prepared for an exact branch name (063 FR-017) ==="
MANAGE="$EXT/spex-worktrees/commands/speckit.spex-worktrees.manage.md"
ENSURE_2=$(section "$MANAGE" "### Step 2: Check if on a Feature Branch")
ENSURE_BLOCK=$(printf '%s\n' "$ENSURE_2" | code_block)
git -C "$WORK/clear" -c user.name=t -c user.email=t@e commit -q --allow-empty -m init
prepared_for() { # <branch checked out in the main checkout>
  (cd "$WORK/clear" && git checkout -q -B "$1" && bash -c "$ENSURE_BLOCK
[ -n \"\$PREPARED\" ] && echo yes || echo no" 2>&1)
}
assert_eq "no prepared worktree" "no" "$(prepared_for my-topic)"
mkdir -p "$WORK/clear/.git/worktrees/w1"
printf 'branch=my-topic\nshort_name=topic\n' > "$WORK/clear/.git/worktrees/w1/spex-prepared"
assert_eq "worktree prepared for this name" "yes" "$(prepared_for my-topic)"
assert_eq "worktree prepared for a longer name" "no" "$(prepared_for my-top)"
assert_has "it does not stop at the worktree check" "$ENSURE_2" "Skip Step 3 and continue with Step 4"
assert_has "adopt explains the case" "$(section "$MANAGE" "## Action: Adopt")" "prepared for exactly this branch name"

echo "=== A walkthrough with only skipped steps is not a pass ==="
FINISH="$EXT/spex/commands/speckit.spex.finish.md"
RB_WORK="$WORK/runbook"
mkdir -p "$RB_WORK/specs/001-x" "$RB_WORK/spex"
ln -s "$REPO_ROOT/spex/scripts" "$RB_WORK/spex/scripts"
git -C "$RB_WORK" init -q
printf '# Try it\n' > "$RB_WORK/specs/001-x/RUNBOOK.md"
RB_STATUS="$REPO_ROOT/spex/scripts/spex-runbook-status.sh"
(cd "$RB_WORK" && "$RB_STATUS" init specs/001-x/RUNBOOK.md --feature 001-x --mode light --steps 2)
finish_reads() { # prints "<status> <all skipped>" as finish sees them
  (cd "$RB_WORK" && FEATURE_DIR=specs/001-x bash -c "$(section "$FINISH" "### Step 2: Read runbook status" | code_block)
echo \"\$WT_STATUS \${WT_ALL_SKIPPED:-unset}\"" 2>&1)
}
assert_eq "finish: a new draft" "drafted false" "$(finish_reads)"
SKIP_BLOCK=$(section "$FINISH" "### Step 3: Apply the finish gate (FR-033, FR-033a)" | code_block)
(cd "$RB_WORK" && STATUS="$RB_STATUS" SHOW="$("$RB_STATUS" show specs/001-x)" bash -c "$SKIP_BLOCK")
assert_eq "finish: skipped and marked done" "drafted true" "$(finish_reads)"
assert_has "finish has a row for it" "$(cat "$FINISH")" '| `drafted`, every step skipped, `current: true` |'
VERIFY_WT=$(section "$EXT/spex-gates/commands/speckit.spex-gates.verify.md" "### 0a. Walkthrough Reminder" | code_block)
assert_eq "verify still reminds" "drafted" \
  "$(cd "$RB_WORK" && FEATURE_DIR=specs/001-x bash -c "$VERIFY_WT
echo \"\$WT_STATUS\"" 2>&1)"

echo "=== Nested reviews are skipped, real ones never (063 FR-019, FR-020) ==="
EVOLVE="$EXT/spex/commands/speckit.spex.evolve.md"
SHIP="$EXT/spex/commands/speckit.spex.ship.md"
guard_case() { # extension file
  local guard block dir="$WORK/guard-$1" first_guard first_flow
  guard=$(section "$2" "## Nested Run Guard (first step)")
  block=$(printf '%s\n' "$guard" | code_block)
  mkdir -p "$dir/.specify/extensions/$1/scripts"
  assert_eq "$1: silent when the script is missing" "" "$(cd "$dir" && bash -c "$block" 2>&1)"
  cp "$REPO_ROOT/spex/scripts/spex-flow-state.sh" "$dir/.specify/extensions/$1/scripts/"
  assert_eq "$1: silent without a marker" "" "$(cd "$dir" && env -u SHIP_STATE_FILE bash -c "$block" 2>&1)"
  date +%s > "$dir/.specify/.spex-nested-state"
  assert_has "$1: prints the message with a marker" \
    "$(cd "$dir" && env -u SHIP_STATE_FILE bash -c "$block" 2>&1)" "Review skipped: "
  assert_has "$1: then stops" "$guard" 'print that line and **stop**'
  assert_has "$1: marks no gate" "$guard" "do not mark any gate as passed"
  first_guard=$(line_of "$2" "nested-implement active")
  first_flow=$(awk '/"\$FLOW_STATE" (implemented|running|gate|clarified|create)/ { print NR; exit }' "$2")
  assert_eq "$1: the check comes before the first flow state update" "yes" \
    "$([ "$first_guard" -lt "$first_flow" ] && echo yes || echo no)"
  assert_eq "$1: the check is in the first section" "## Nested Run Guard (first step)" \
    "$(awk '/^## / { print; exit }' "$2")"
}
guard_case spex-gates "$REVIEW_CODE"
guard_case spex-deep-review "$DEEP_REVIEW"

NESTED=$(section "$EVOLVE" "#### After converge appends tasks")
assert_has "evolve begins the marker for a run from a code review" \
  "$(printf '%s\n' "$NESTED" | code_block 1)" "spex-flow-state.sh nested-implement begin"
assert_has "evolve ends the marker" \
  "$(printf '%s\n' "$NESTED" | code_block 2)" "spex-flow-state.sh nested-implement end"
assert_has "also when the implementation failed" "$NESTED" "also when the implementation failed"
assert_has "only for a code review" "$NESTED" "Never set the marker when anything else started evolve"

echo "=== Ship never finishes without a review (063 FR-020, FR-021) ==="
STAGE_7=$(section "$SHIP" "### Stage 7: Review Code (Forked Subagent)")
assert_has "--resume removes a leftover marker" "$(section "$SHIP" "## Resume Logic")" "spex-flow-state.sh nested-implement end"
assert_has "stage 7 removes it before the review starts" "${STAGE_7%%spawn-worker*}" "spex-flow-state.sh nested-implement end"
assert_has "a skipped review counts as not reviewed" "$STAGE_7" "A skipped review is not a review."
assert_has "it is repeated within the retry limit" "$STAGE_7" "limit of 2 retries"

assert_has "evolve reads the persistence model through the script (063 FR-022)" \
  "$(section "$EVOLVE" "### Persistence model" | code_block)" "scripts/spex-persistence-model.sh"

echo "=== The README flowchart ends with submit and finish (063 FR-023) ==="
CHART=$(awk '/^```mermaid/ { on = 1; next } on && /^```/ { exit } on { print }' "$REPO_ROOT/README.md")
has_edge() { # <description> <extended regular expression>
  if printf '%s\n' "$CHART" | awk -v re="$2" '$0 ~ re { found = 1 } END { exit !found }'; then
    pass "$1"
  else
    fail "$1"
  fi
}
has_edge "submit is a node with an incoming edge" '^ *[A-Za-z]+ --.*Submit\\["/speckit-spex-submit'
has_edge "finish is a node with an incoming edge" '^ *[A-Za-z]+ --.*Finish\\["/speckit-spex-finish'
has_edge "ship leads to submit" '^ *Ship --.* Submit$'
has_edge "ship leads to finish" '^ *Ship --.* Finish$'
has_edge "submit leads to a pull request" '^ *Submit --> ImplPR'
has_edge "finish lands the code" '^ *Finish --> Landed'

echo "=== The help text has one source (063 FR-029) ==="
HELP_SOURCE=spex/docs/help.md
HELP_COPY=spex/extensions/spex/docs/help.md
assert_eq "both help files are identical" "yes" "$(cmp -s "$REPO_ROOT/$HELP_SOURCE" "$REPO_ROOT/$HELP_COPY" && echo yes || echo no)"
mkdir -p "$WORK/sync/spex"
cp "$REPO_ROOT/Makefile" "$WORK/sync/"
cp -R "$REPO_ROOT/spex/scripts" "$REPO_ROOT/spex/extensions" "$REPO_ROOT/spex/docs" "$WORK/sync/spex/"
sync_check() { # sets SYNC_RC and SYNC_OUT
  SYNC_RC=0
  SYNC_OUT=$(make -C "$WORK/sync" sync-scripts-check 2>&1) || SYNC_RC=$?
}
sync_check
assert_eq "the check passes when all copies match" "0" "$SYNC_RC"
echo "a new line" >> "$WORK/sync/$HELP_SOURCE"
sync_check
assert_eq "the check fails when the help files differ" "yes" "$([ "$SYNC_RC" -ne 0 ] && echo yes || echo no)"
assert_has "and names the file" "$SYNC_OUT" "STALE: $HELP_COPY"
make -C "$WORK/sync" sync-scripts >/dev/null 2>&1
sync_check
assert_eq "sync-scripts repairs it" "0" "$SYNC_RC"

echo "=== Ship and deep review prefer a fast test target, verify runs everything ==="
RUN_MD="$REPO_ROOT/spex/extensions/spex-deep-review/commands/speckit.spex-deep-review.run.md"
mkdir -p "$WORK/detect/.specify/extensions/spex-deep-review"
awk '/^```bash$/ { on = 1; b = ""; next }
     /^```$/ { if (on && b ~ /# 1\. Config override/) printf "%s", b; on = 0; next }
     on { b = b $0 "\n" }' "$RUN_MD" > "$WORK/detect.sh"
echo 'echo "[$TEST_CMD]"' >> "$WORK/detect.sh"
detected() { # <Makefile content>
  printf '%b' "$1" > "$WORK/detect/Makefile"
  (cd "$WORK/detect" && bash "$WORK/detect.sh" 2>/dev/null)
}
assert_eq "a test target is used" "[make test]" "$(detected 'test:\n\ttrue\n')"
assert_eq "a test-fast target comes first" "[make test-fast]" "$(detected 'test:\n\ttrue\ntest-fast:\n\ttrue\n')"
assert_eq "other targets with that prefix do not count" "[make test]" "$(detected 'test:\n\ttrue\ntest-faster:\n\ttrue\n')"
if command -v yq >/dev/null 2>&1; then
  echo 'test_command: "make mine"' > "$WORK/detect/.specify/extensions/spex-deep-review/deep-review-config.yml"
  assert_eq "test_command wins over both" "[make mine]" "$(detected 'test:\n\ttrue\ntest-fast:\n\ttrue\n')"
fi
SHIP_MD="$REPO_ROOT/spex/extensions/spex/commands/speckit.spex.ship.md"
FAST_LINE=$(line_of "$SHIP_MD" "'test-fast' target: run 'make test-fast'")
FULL_LINE=$(line_of "$SHIP_MD" "'test' target: run 'make test'")
assert_eq "ship: test-fast comes before test" yes "$([ -n "$FAST_LINE" ] && [ "$FAST_LINE" -lt "$FULL_LINE" ] && echo yes || echo no)"
VERIFY_MD=$(cat "$REPO_ROOT/spex/extensions/spex-gates/commands/speckit.spex-gates.verify.md")
assert_has "verify runs the complete suite" "$VERIFY_MD" 'Never use a fast subset such as `make test-fast` here'

echo "=== A declined progress display applies to the whole project (063 FR-030) ==="
CODEX_SKILL=$(cat "$REPO_ROOT/spex/codex/skills/cc-spex-init/SKILL.md")
HELP_TEXT=$(cat "$REPO_ROOT/$HELP_SOURCE")
for text in "$CODEX_SKILL" "$HELP_TEXT"; do
  name=help; [ "$text" = "$HELP_TEXT" ] || name="Codex init skill"
  assert_has "$name: names the key" "$text" "codex_progress"
  assert_has "$name: it applies to everyone" "$text" "applies to everyone who uses the project"
  assert_has "$name: how to undo it" "$(printf '%s' "$text" | tr '\n' ' ' | tr -s ' ')" "remove that key"
done

echo ""
echo "=== Results: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ] || exit 1
