#!/usr/bin/env bash
# Tests for spex-ship-statusline.sh state file resolution with parallel
# pipelines (main checkout + worktrees under .claude/worktrees/).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
STATUSLINE="$REPO_ROOT/spex/scripts/spex-ship-statusline.sh"

PASS=0
FAIL=0
WORKDIR=""

cleanup() {
  if [ -n "$WORKDIR" ] && [ -d "$WORKDIR" ]; then
    rm -rf "$WORKDIR"
  fi
}
trap cleanup EXIT

setup() {
  WORKDIR=$(mktemp -d)
  MAIN="$(cd "$WORKDIR" && pwd -P)/main"
  WT1="$MAIN/.claude/worktrees/001-first"
  WT2="$MAIN/.claude/worktrees/002-second"
  TEST_CONFIG_DIR=""
  TEST_SOURCE="$REPO_ROOT/spex"
  mkdir -p "$MAIN/.specify" "$WT1/.specify" "$WT2/.specify" "$WORKDIR/home/.claude"
}

ship_state() {
  printf '{"mode":"ship","stage":"%s","stage_index":%s,"total_stages":8,"ask":"smart","status":"running"}\n' "$1" "$2"
}

# Run the statusline like Claude Code does: process CWD is the session's
# current directory, and the JSON arrives on stdin slightly after startup.
run_statusline() {
  local cwd="$1" project="$2"
  local launch_env="${3-$project}"
  local -a environment=(env -u SHIP_STATE_FILE -u CLAUDE_PROJECT_DIR)
  if [ -n "$launch_env" ]; then
    environment+=("CLAUDE_PROJECT_DIR=$launch_env")
  fi
  local json
  json=$(printf '{"workspace":{"current_dir":"%s","project_dir":"%s"},"context_window":{"used_percentage":42}}' "$cwd" "$project")
  (cd "$cwd" && (sleep 0.1; echo "$json") | "${environment[@]}" bash "$STATUSLINE" 2>/dev/null || true) \
    | sed $'s/\033\\[[0-9;]*m//g'
}

assert_contains() {
  local desc="$1" needle="$2" haystack="$3"
  if [[ "$haystack" == *"$needle"* ]]; then
    echo "  PASS: $desc"; PASS=$((PASS + 1))
  else
    echo "  FAIL: $desc (expected '$needle' in '$haystack')"; FAIL=$((FAIL + 1))
  fi
}

assert_not_contains() {
  local desc="$1" needle="$2" haystack="$3"
  if [[ "$haystack" != *"$needle"* ]]; then
    echo "  PASS: $desc"; PASS=$((PASS + 1))
  else
    echo "  FAIL: $desc (did not expect '$needle' in '$haystack')"; FAIL=$((FAIL + 1))
  fi
}

echo "Test: finished worktree session ignores a new pipeline's state in main"
setup
ship_state specify 0 > "$MAIN/.specify/.spex-state"
OUT=$(run_statusline "$WT1" "$MAIN")
assert_not_contains "no ship status from main checkout" "ship" "$OUT"
cleanup

echo "Test: worktree session shows its own pipeline, not the other worktree's"
setup
ship_state implement 6 > "$WT1/.specify/.spex-state"
ship_state clarify 1 > "$WT2/.specify/.spex-state"
OUT=$(run_statusline "$WT1" "$MAIN")
assert_contains "own stage shown" "implement" "$OUT"
assert_not_contains "other stage not shown" "clarify" "$OUT"
cleanup

echo "Test: main session shows the pipeline running in main"
setup
ship_state specify 0 > "$MAIN/.specify/.spex-state"
OUT=$(run_statusline "$MAIN" "$MAIN")
assert_contains "main stage shown" "specify" "$OUT"
cleanup

echo "Test: subdirectory of a worktree resolves to that worktree's state"
setup
git -C "$WT1" init -q
mkdir -p "$WT1/src"
ship_state plan 3 > "$WT1/.specify/.spex-state"
ship_state specify 0 > "$MAIN/.specify/.spex-state"
OUT=$(run_statusline "$WT1/src" "$MAIN")
assert_contains "worktree stage shown" "plan" "$OUT"
cleanup

echo "Test: main session shows no progress for a pipeline moved into a worktree"
setup
# After spex-worktree.sh prepare, the ship state lives only in the worktree.
ship_state clarify 1 > "$WT1/.specify/.spex-state"
OUT=$(run_statusline "$MAIN" "$MAIN")
assert_not_contains "no ship status in main session" "ship" "$OUT"
assert_not_contains "worktree stage not shown in main session" "clarify" "$OUT"
cleanup

echo "Test: context percentage from delayed stdin JSON is rendered"
setup
ship_state plan 3 > "$WT1/.specify/.spex-state"
OUT=$(run_statusline "$WT1" "$MAIN")
assert_contains "context percentage shown" "42%" "$OUT"
cleanup

echo "Test: the chained status line runs whether it is a bare path or a command line (#54)"
# The previous status line echoes a marker, its arguments, and whether stdin reached it.
make_prev() {
  local path="$1"
  mkdir -p "$(dirname "$path")"
  cat > "$path" <<'PREV'
#!/usr/bin/env bash
input=$(cat)
case "$input" in *used_percentage*) got=stdin-ok ;; *) got=no-stdin ;; esac
echo "PREV[$*] $got"
PREV
  chmod +x "$path"
}
setup
make_prev "$WORKDIR/bin/prev.sh"
mkdir -p "$MAIN/.claude"
printf '%s\n' "$WORKDIR/bin/prev.sh" > "$MAIN/.claude/.spex-previous-statusline"
OUT=$(run_statusline "$MAIN" "$MAIN")
assert_contains "bare path: previous status line shown" "PREV[] stdin-ok" "$OUT"
printf '%s\n' "bash $WORKDIR/bin/prev.sh --compact" > "$MAIN/.claude/.spex-previous-statusline"
OUT=$(run_statusline "$MAIN" "$MAIN")
assert_contains "command line with bash and an argument: shown, argument passed" "PREV[--compact] stdin-ok" "$OUT"
make_prev "$WORKDIR/dir with space/prev.sh"
printf '%s\n' "$WORKDIR/dir with space/prev.sh" > "$MAIN/.claude/.spex-previous-statusline"
OUT=$(run_statusline "$MAIN" "$MAIN")
assert_contains "bare path containing a space: still shown" "PREV[] stdin-ok" "$OUT"
cleanup


echo "Test: the chain also works without stdin, and with an active ship state"
setup
make_prev "$WORKDIR/bin/prev.sh"
mkdir -p "$MAIN/.claude"
printf '%s\n' "bash $WORKDIR/bin/prev.sh --compact" > "$MAIN/.claude/.spex-previous-statusline"
OUT=$(cd "$MAIN" && env -u SHIP_STATE_FILE CLAUDE_PROJECT_DIR="$MAIN" bash "$STATUSLINE" </dev/null 2>/dev/null)
assert_contains "no stdin: argument passed, no stdin seen" "PREV[--compact] no-stdin" "$OUT"
ship_state implement 6 > "$MAIN/.specify/.spex-state"
OUT=$(run_statusline "$MAIN" "$MAIN")
if [[ "$OUT" == "PREV[--compact] stdin-ok "* ]]; then
  echo "  PASS: chain output comes first, then one space, then the spex line"; PASS=$((PASS + 1))
else
  echo "  FAIL: expected output to start with 'PREV[--compact] stdin-ok ' (got '$OUT')"; FAIL=$((FAIL + 1))
fi
assert_contains "spex line shown after the chain output" "implement" "$OUT"
cleanup

echo "Test: a chained wrapper that calls the spex script again does not loop"
setup
mkdir -p "$MAIN/.claude" "$WORKDIR/bin"
cat > "$WORKDIR/bin/wrapper.sh" <<WRAP
#!/usr/bin/env bash
printf 'W['
bash "$STATUSLINE" </dev/null
printf ']'
WRAP
chmod +x "$WORKDIR/bin/wrapper.sh"
printf '%s\n' "bash $WORKDIR/bin/wrapper.sh" > "$MAIN/.claude/.spex-previous-statusline"
# timeout turns an endless loop into a failed assertion instead of a hung test run.
OUT=$(cd "$MAIN" && echo '{}' | timeout 15 env -u SHIP_STATE_FILE -u SPEX_STATUSLINE_CHAINING CLAUDE_PROJECT_DIR="$MAIN" bash "$STATUSLINE" 2>/dev/null || echo "TIMEOUT-OR-ERROR")
assert_contains "wrapper output appears once, inner spex stays silent" "W[]" "$OUT"
assert_not_contains "no timeout" "TIMEOUT" "$OUT"
cleanup

# --- Exercise the real init and setup entry points with the same cases. ---

INIT_STEP=$(awk '/^configure_statusline\(\) \{/{on=1} on{print} on && /^\}/{exit}' \
  "$REPO_ROOT/spex/scripts/spex-init.sh")
# From the step's `run: |` line to the next case (`codex:`), minus its 12-space indent.
SETUP_STEP=$(awk '/- id: claude-statusline/{f=1; next} f && /^ *run: \|/{r=1; next} r && /^      codex:/{exit} r{sub(/^ {12}/, ""); print}' \
  "$REPO_ROOT/spex/setup.yml")

# An extract that did not end where expected would run far more than the step (for init, the
# whole script's main dispatch), so refuse to run anything that does not look right.
INIT_LAST_LINE=$(printf '%s\n' "$INIT_STEP" | tail -n 1)
case "$INIT_STEP" in
  "configure_statusline() {"*) INIT_OK=yes ;;
  *) INIT_OK=no ;;
esac
if [ "$INIT_LAST_LINE" != "}" ] || [[ "$INIT_STEP" == *do_init* ]]; then INIT_OK=no; fi
case "$SETUP_STEP" in
  'SOURCE="${SPEX_SOURCE:-$SPECKIT_WORKFLOW_DIR}"'*) SETUP_OK=yes ;;
  *) SETUP_OK=no ;;
esac
if [ "$SETUP_OK" = "yes" ] && [[ "$SETUP_STEP" == *"id: codex"* ]]; then SETUP_OK=no; fi

# Run one entry point inside $MAIN using fixture-only user settings.
run_step() {
  (
    cd "$MAIN" || exit 1
    export HOME="$WORKDIR/home" CLAUDE_CONFIG_DIR="$TEST_CONFIG_DIR"
    if [ "$1" = init ]; then
      # $0 must point next to the shared installer, as in a real init run.
      bash -c "$INIT_STEP"$'\n'"configure_statusline" "$TEST_SOURCE/scripts/spex-init.sh"
    else
      SPEX_SOURCE="$TEST_SOURCE" bash -c "$SETUP_STEP"
    fi
  ) >/dev/null 2>"$WORKDIR/step.err"
}

settings_command() {
  jq -r '.statusLine.command // empty' "$MAIN/.claude/settings.local.json" 2>/dev/null
}

put_statusline() {
  mkdir -p "$(dirname "$1")"
  jq -n --arg command "$2" --argjson padding "$3" \
    '{statusLine: {type:"command", command:$command, padding:$padding}}' > "$1"
}

run_configured_statusline() {
  local cwd="${1:-$MAIN}" command
  command=$(settings_command)
  jq -cn --arg cwd "$cwd" '{workspace:{current_dir:$cwd},context_window:{used_percentage:42}}' \
    | (cd "$cwd" && env -u SHIP_STATE_FILE CLAUDE_PROJECT_DIR="$MAIN" bash -c "$command")
}

CHAIN_REL=".claude/.spex-previous-statusline"

for KIND in init setup; do
  # ${KIND^^} needs bash 4; stock macOS still ships bash 3.2.
  OK_VAR="$(printf '%s' "$KIND" | tr '[:lower:]' '[:upper:]')_OK"
  if [ "${!OK_VAR}" != "yes" ]; then
    echo "  FAIL: could not extract the $KIND status-line step cleanly"; FAIL=$((FAIL + 1))
    continue
  fi

  echo "Test [$KIND]: a status line given as a command line is chained and spex is installed (#54)"
  setup
  make_prev "$WORKDIR/bin/prev.sh"
  put_statusline "$MAIN/.claude/settings.local.json" "bash $WORKDIR/bin/prev.sh --compact" 3
  put_statusline "$MAIN/.claude/settings.json" "bash $WORKDIR/bin/prev.sh --project" 2
  put_statusline "$WORKDIR/home/.claude/settings.json" "bash $WORKDIR/bin/prev.sh --user" 1
  run_step "$KIND"
  assert_contains "chain file holds the whole command line" "bash $WORKDIR/bin/prev.sh --compact" \
    "$(cat "$MAIN/$CHAIN_REL" 2>/dev/null)"
  assert_contains "settings now point at the spex script" "spex-ship-statusline.sh" "$(settings_command)"
  # Run the command that settings now hold (not $STATUSLINE directly): this is what Claude Code runs.
  OUT=$(run_configured_statusline)
  assert_contains "the old status line still shows after setup" "PREV[--compact] stdin-ok" "$OUT"
  assert_not_contains "the project command does not override local" "--project" "$OUT"
  assert_not_contains "the user command does not override local" "--user" "$OUT"
  assert_contains "keeps local padding" "3" "$(jq -r '.statusLine.padding' "$MAIN/.claude/settings.local.json")"

  echo "Test [$KIND]: running it twice changes nothing (idempotent)"
  CHAIN_BEFORE=$(cat "$MAIN/$CHAIN_REL")
  SETTINGS_BEFORE=$(cat "$MAIN/.claude/settings.local.json")
  run_step "$KIND"
  assert_contains "chain file unchanged" "$CHAIN_BEFORE" "$(cat "$MAIN/$CHAIN_REL")"
  assert_contains "settings unchanged" "$SETTINGS_BEFORE" "$(cat "$MAIN/.claude/settings.local.json")"
  cleanup

  echo "Test [$KIND]: project status line wins over user and displays without an active flow"
  setup
  make_prev "$WORKDIR/bin/prev.sh"
  put_statusline "$MAIN/.claude/settings.json" "bash $WORKDIR/bin/prev.sh --project" 2
  put_statusline "$WORKDIR/home/.claude/settings.json" "bash $WORKDIR/bin/prev.sh --user" 1
  printf '%s\n' '{"permissions":{"allow":["Skill"]}}' > "$MAIN/.claude/settings.local.json"
  PROJECT_BEFORE=$(cat "$MAIN/.claude/settings.json")
  USER_BEFORE=$(cat "$WORKDIR/home/.claude/settings.json")
  run_step "$KIND"
  OUT=$(run_configured_statusline)
  assert_contains "project status line displays with Claude stdin" "PREV[--project] stdin-ok" "$OUT"
  assert_not_contains "the user command does not override project" "--user" "$OUT"
  assert_contains "keeps project padding" "2" "$(jq -r '.statusLine.padding' "$MAIN/.claude/settings.local.json")"
  assert_contains "keeps existing local settings" '["Skill"]' "$(jq -c '.permissions.allow' "$MAIN/.claude/settings.local.json")"
  assert_contains "project settings are unchanged" "$PROJECT_BEFORE" "$(cat "$MAIN/.claude/settings.json")"
  assert_contains "user settings are unchanged" "$USER_BEFORE" "$(cat "$WORKDIR/home/.claude/settings.json")"
  git -C "$MAIN" init -q -b main
  mkdir -p "$MAIN/src"
  assert_contains "subdirectory still sees the idle project line" "PREV[--project] stdin-ok" "$(run_configured_statusline "$MAIN/src")"
  rm "$MAIN/.claude/settings.json"
  run_step "$KIND"
  assert_contains "retired project command falls back to the user line" "PREV[--user] stdin-ok" "$(run_configured_statusline)"
  rm "$WORKDIR/home/.claude/settings.json"
  run_step "$KIND"
  assert_not_contains "retired user line no longer appears" "PREV[" "$(run_configured_statusline)"
  cleanup

  echo "Test [$KIND]: user status line is restored under an existing Spex wrapper"
  setup
  make_prev "$WORKDIR/bin/prev.sh"
  put_statusline "$WORKDIR/home/.claude/settings.json" "bash $WORKDIR/bin/prev.sh --user" 1
  put_statusline "$MAIN/.claude/settings.local.json" "$STATUSLINE" 0
  run_step "$KIND"
  assert_contains "restores the user line without an active flow" "PREV[--user] stdin-ok" "$(run_configured_statusline)"
  cleanup

  echo "Test [$KIND]: CLAUDE_CONFIG_DIR is the user scope, with a plugin path containing spaces"
  setup
  make_prev "$WORKDIR/bin/prev.sh"
  TEST_CONFIG_DIR="$WORKDIR/custom config"
  TEST_SOURCE="$WORKDIR/plugin with spaces"
  mkdir -p "$TEST_SOURCE/scripts"
  cp "$REPO_ROOT"/spex/scripts/spex-{configure-statusline,ship-statusline}.sh "$TEST_SOURCE/scripts/"
  put_statusline "$TEST_CONFIG_DIR/settings.json" "bash $WORKDIR/bin/prev.sh --custom-user" 1
  put_statusline "$WORKDIR/home/.claude/settings.json" "bash $WORKDIR/bin/prev.sh --home-user" 0
  run_step "$KIND"
  OUT=$(run_configured_statusline)
  assert_contains "custom user settings drive the idle line" "PREV[--custom-user] stdin-ok" "$OUT"
  assert_not_contains "home settings do not override CLAUDE_CONFIG_DIR" "--home-user" "$OUT"
  cleanup

  echo "Test [$KIND]: a dead spex path is refreshed, not kept and not chained"
  for DEAD in "/nonexistent/spex-ship-statusline.sh" "bash /nonexistent/spex-ship-statusline.sh"; do
    setup
    mkdir -p "$MAIN/.claude"
    printf '{"statusLine":{"type":"command","command":"%s"}}\n' "$DEAD" > "$MAIN/.claude/settings.local.json"
    run_step "$KIND"
    assert_not_contains "'$DEAD' replaced in settings" "nonexistent" "$(settings_command)"
    assert_contains "'$DEAD': settings point at the real script" "/spex/scripts/spex-ship-statusline.sh" "$(settings_command)"
    if [ -f "$MAIN/$CHAIN_REL" ]; then
      echo "  FAIL: '$DEAD' was saved as a chain target"; FAIL=$((FAIL + 1))
    else
      echo "  PASS: '$DEAD' was not saved as a chain target"; PASS=$((PASS + 1))
    fi
    cleanup
  done

  echo "Test [$KIND]: a wrapper that only mentions the spex script as an argument is chained"
  setup
  mkdir -p "$MAIN/.claude"
  printf '{"statusLine":{"type":"command","command":"bash /x/wrapper.sh /y/spex-ship-statusline.sh --compact"}}\n' > "$MAIN/.claude/settings.local.json"
  run_step "$KIND"
  assert_contains "wrapper saved as the chain target" "bash /x/wrapper.sh /y/spex-ship-statusline.sh --compact" \
    "$(cat "$MAIN/$CHAIN_REL" 2>/dev/null)"
  cleanup

  echo "Test [$KIND]: custom wrapper with a quoted Spex path argument keeps working"
  setup
  make_prev "$WORKDIR/bin/prev.sh"
  WRAPPER="bash $WORKDIR/bin/prev.sh '/example/spex-ship-statusline.sh'"
  put_statusline "$MAIN/.claude/settings.json" "$WRAPPER" 0
  run_step "$KIND"
  assert_contains "inherited wrapper receives the final argument" "PREV[/example/spex-ship-statusline.sh] stdin-ok" "$(run_configured_statusline)"
  put_statusline "$MAIN/.claude/settings.local.json" "$WRAPPER" 0
  run_step "$KIND"
  assert_contains "local wrapper is saved verbatim" "$WRAPPER" "$(cat "$MAIN/$CHAIN_REL")"
  cleanup

  echo "Test [$KIND]: a project settings directory that aliases user settings is left alone"
  setup
  MAIN="$WORKDIR/project"
  mkdir "$MAIN"
  put_statusline "$WORKDIR/home/.claude/settings.json" "echo user" 0
  if ln -s "$WORKDIR/home/.claude" "$MAIN/.claude" 2>/dev/null && [ -L "$MAIN/.claude" ]; then
    run_step "$KIND"
    assert_contains "installer warns about the user settings alias" "resolves to user settings" "$(cat "$WORKDIR/step.err")"
    assert_not_contains "user settings.local.json remains absent" "yes" "$([ -e "$WORKDIR/home/.claude/settings.local.json" ] && echo yes || echo no)"
    assert_not_contains "user inherited chain remains absent" "yes" "$([ -e "$WORKDIR/home/.claude/.spex-inherited-statusline" ] && echo yes || echo no)"
  else
    echo "  SKIP: directory symlinks are unavailable"
  fi
  cleanup

  echo "Test [$KIND]: when the old command cannot be saved, the old status line is left alone"
  setup
  mkdir -p "$MAIN/.claude"
  printf '{"statusLine":{"type":"command","command":"bash /x/prev.sh --compact"}}\n' > "$MAIN/.claude/settings.local.json"
  # A directory where the chain file should go makes the write fail on every platform and for
  # root alike (a read-only folder would not).
  mkdir -p "$MAIN/$CHAIN_REL"
  SETTINGS_BEFORE=$(cat "$MAIN/.claude/settings.local.json")
  run_step "$KIND"
  assert_contains "a warning says it could not save" "could not save the existing status line" "$(cat "$WORKDIR/step.err")"
  assert_not_contains "no raw shell error as well" "Is a directory" "$(cat "$WORKDIR/step.err")"
  assert_contains "settings.local.json is untouched" "$SETTINGS_BEFORE" "$(cat "$MAIN/.claude/settings.local.json")"
  cleanup
done

echo "Test: the launch project's chain takes priority over the current checkout"
setup
git -C "$WT1" init -q
mkdir -p "$WT1/src" "$WT1/.claude"
launch_chain="$MAIN/.claude/.spex-inherited-statusline"
printf 'echo launch-line\n' > "$launch_chain"
printf 'echo checkout-line\n' > "$WT1/$CHAIN_REL"
OUT=$(run_statusline "$WT1" "$MAIN")
assert_contains "launch project line displays" "launch-line" "$OUT"
assert_not_contains "session checkout root does not replace it" "checkout-line" "$OUT"
OUT=$(run_statusline "$WT1/src" "$MAIN")
assert_contains "launch project line displays from a subdirectory" "launch-line" "$OUT"
OUT=$(run_statusline "$WT1/src" "$MAIN" "")
assert_contains "the status-line payload locates the launch project without an environment variable" "launch-line" "$OUT"
OUT=$(run_statusline "$WT1" "$MAIN" "$WT1")
assert_contains "the payload takes priority over the environment" "launch-line" "$OUT"
assert_not_contains "a different environment path does not replace the launch command" "checkout-line" "$OUT"
OUT=$(run_statusline "$WT1/src" "" "$MAIN")
assert_contains "the environment is used when the payload has no launch directory" "launch-line" "$OUT"
rm "$launch_chain"
OUT=$(run_statusline "$WT1" "$MAIN")
assert_contains "current checkout supplies the fallback" "checkout-line" "$OUT"
cleanup

echo "Test: the configured status line displays when stale flow state is cleared"
setup
make_prev "$WORKDIR/bin/prev.sh"
put_statusline "$WORKDIR/home/.claude/settings.json" "bash $WORKDIR/bin/prev.sh --user" 1
git -C "$MAIN" init -q -b main
git -C "$MAIN" -c user.email=t@e -c user.name=t -c commit.gpgsign=false commit -q --allow-empty -m init
run_step init
printf '%s\n' '{"mode":"flow","feature_branch":"already-merged"}' > "$MAIN/.specify/.spex-state"
assert_contains "user line displays on the invocation that clears stale state" "PREV[--user] stdin-ok" "$(run_configured_statusline)"
assert_not_contains "stale flow state cleared" "yes" "$([ -e "$MAIN/.specify/.spex-state" ] && echo yes || echo no)"
cleanup

# --- Golden outputs: the rendered Claude status line must stay byte-identical ---
# Captured from the status line before the --banner mode was added. Each fixture
# runs in an empty temp dir (no extension registry, no chained status line),
# once without stdin JSON and once with a context percentage on stdin.

assert_equals() {
  local desc="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then
    echo "  PASS: $desc"; PASS=$((PASS + 1))
  else
    echo "  FAIL: $desc"
    echo "    expected: $(printf '%s' "$expected" | od -c | head -5)"
    echo "    actual:   $(printf '%s' "$actual" | od -c | head -5)"
    FAIL=$((FAIL + 1))
  fi
}

GOLDEN_DIR=""
golden_setup() {
  GOLDEN_DIR=$(mktemp -d)
  GOLDEN_DIR="$(cd "$GOLDEN_DIR" && pwd -P)"
  mkdir -p "$GOLDEN_DIR/specs/001-x"
  touch "$GOLDEN_DIR/specs/001-x/spec.md" "$GOLDEN_DIR/specs/001-x/plan.md"
}

# golden_run <state-json> [stdin-json]: raw output bytes (trailing newline kept)
golden_run() {
  local state="$1" stdin_json="${2:-}" out
  printf '%s' "$state" > "$GOLDEN_DIR/state"
  if [ -n "$stdin_json" ]; then
    out=$(cd "$GOLDEN_DIR" && printf '%s\n' "$stdin_json" \
      | env -u CLAUDE_PROJECT_DIR SHIP_STATE_FILE="$GOLDEN_DIR/state" bash "$STATUSLINE"; printf '.')
  else
    out=$(cd "$GOLDEN_DIR" && env -u CLAUDE_PROJECT_DIR SHIP_STATE_FILE="$GOLDEN_DIR/state" bash "$STATUSLINE" </dev/null; printf '.')
  fi
  printf '%s' "${out%.}"
}

CTX='{"context_window":{"used_percentage":42}}'

# golden_check <name> <state-json> <expected-no-stdin> <expected-with-stdin>
golden_check() {
  local name="$1" state="$2" exp_plain="$3" exp_ctx="$4"
  assert_equals "golden $name (no stdin)" "$exp_plain" "$(golden_run "$state"; printf '.')"
  assert_equals "golden $name (context on stdin)" "$exp_ctx" "$(golden_run "$state" "$CTX"; printf '.')"
}

echo "Test: golden Claude status line output is byte-identical"
golden_setup
golden_check "ship running smart" \
  '{"mode":"ship","stage":"implement","stage_index":6,"total_stages":8,"ask":"smart","status":"running"}' \
  $'\xf0\x9f\xa7\xac \033[33m\033[1mship\033[0m \xf0\x9f\x94\xa8 \033[33m\033[1mimplement\033[0m \033[2m\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x91\xe2\x96\x91\033[0m \033[2m7/8\033[0m \xf0\x9f\xa7\xa0.' \
  $'\xf0\x9f\xa7\xac \033[33m\033[1mship\033[0m \xf0\x9f\x94\xa8 \033[33m\033[1mimplement\033[0m \033[2m\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x91\xe2\x96\x91\033[0m \033[2m7/8\033[0m \xf0\x9f\xa7\xa0 \033[2m|\033[0m \033[32m42%\033[0m.'
golden_check "ship running always" \
  '{"mode":"ship","stage":"clarify","stage_index":1,"total_stages":8,"ask":"always","status":"running"}' \
  $'\xf0\x9f\xa7\xac \033[34m\033[1mship\033[0m \xf0\x9f\x94\x8d \033[34m\033[1mclarify\033[0m \033[2m\xe2\x96\x93\xe2\x96\x93\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\033[0m \033[2m2/8\033[0m \xf0\x9f\x91\x81\xef\xb8\x8f.' \
  $'\xf0\x9f\xa7\xac \033[34m\033[1mship\033[0m \xf0\x9f\x94\x8d \033[34m\033[1mclarify\033[0m \033[2m\xe2\x96\x93\xe2\x96\x93\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\033[0m \033[2m2/8\033[0m \xf0\x9f\x91\x81\xef\xb8\x8f \033[2m|\033[0m \033[32m42%\033[0m.'
golden_check "ship running never" \
  '{"mode":"ship","stage":"plan","stage_index":3,"total_stages":8,"ask":"never","status":"running"}' \
  $'\xf0\x9f\xa7\xac \033[32m\033[1mship\033[0m \xf0\x9f\x97\xba\xef\xb8\x8f \033[32m\033[1mplan\033[0m \033[2m\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\033[0m \033[2m4/8\033[0m \xf0\x9f\x9a\x80.' \
  $'\xf0\x9f\xa7\xac \033[32m\033[1mship\033[0m \xf0\x9f\x97\xba\xef\xb8\x8f \033[32m\033[1mplan\033[0m \033[2m\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\033[0m \033[2m4/8\033[0m \xf0\x9f\x9a\x80 \033[2m|\033[0m \033[32m42%\033[0m.'
golden_check "ship paused" \
  '{"mode":"ship","stage":"review-spec","stage_index":2,"total_stages":8,"ask":"smart","status":"paused"}' \
  $'\xf0\x9f\xa7\xac \033[35m\033[1mship\033[0m \xf0\x9f\x94\xac \033[35m\033[1mreview-spec\033[0m \033[2m\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\033[0m \033[2m3/8\033[0m \xf0\x9f\xa7\xa0 \033[31m\033[1m\xe2\x8f\xb8 paused\033[0m.' \
  $'\xf0\x9f\xa7\xac \033[35m\033[1mship\033[0m \xf0\x9f\x94\xac \033[35m\033[1mreview-spec\033[0m \033[2m\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\033[0m \033[2m3/8\033[0m \xf0\x9f\xa7\xa0 \033[31m\033[1m\xe2\x8f\xb8 paused\033[0m \033[2m|\033[0m \033[32m42%\033[0m.'
golden_check "ship failed" \
  '{"mode":"ship","stage":"implement","stage_index":6,"total_stages":8,"ask":"smart","status":"failed"}' \
  $'\xf0\x9f\xa7\xac \033[33m\033[1mship\033[0m \xf0\x9f\x94\xa8 \033[33m\033[1mimplement\033[0m \033[2m\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x91\xe2\x96\x91\033[0m \033[2m7/8\033[0m \xf0\x9f\xa7\xa0 \033[31m\033[1m\xe2\x9c\x97 failed\033[0m.' \
  $'\xf0\x9f\xa7\xac \033[33m\033[1mship\033[0m \xf0\x9f\x94\xa8 \033[33m\033[1mimplement\033[0m \033[2m\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x91\xe2\x96\x91\033[0m \033[2m7/8\033[0m \xf0\x9f\xa7\xa0 \033[31m\033[1m\xe2\x9c\x97 failed\033[0m \033[2m|\033[0m \033[32m42%\033[0m.'
golden_check "ship done" \
  '{"mode":"ship","stage":"done","stage_index":8,"total_stages":8,"ask":"smart","status":"completed"}' \
  $'\xf0\x9f\xa7\xac \033[32m\033[1mship\033[0m \xe2\x9c\x85 \033[32m\033[1mdone\033[0m \033[2m\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\033[0m \033[2m8/8\033[0m.' \
  $'\xf0\x9f\xa7\xac \033[32m\033[1mship\033[0m \xe2\x9c\x85 \033[32m\033[1mdone\033[0m \033[2m\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\033[0m \033[2m8/8\033[0m \033[2m|\033[0m \033[32m42%\033[0m.'
golden_check "legacy ship (no mode)" \
  '{"stage":"tasks","stage_index":4,"total_stages":8,"ask":"smart","status":"running"}' \
  $'\xf0\x9f\xa7\xac \033[32m\033[1mship\033[0m \xf0\x9f\x93\x8b \033[32m\033[1mtasks\033[0m \033[2m\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\033[0m \033[2m5/8\033[0m \xf0\x9f\xa7\xa0.' \
  $'\xf0\x9f\xa7\xac \033[32m\033[1mship\033[0m \xf0\x9f\x93\x8b \033[32m\033[1mtasks\033[0m \033[2m\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x93\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\xe2\x96\x91\033[0m \033[2m5/8\033[0m \xf0\x9f\xa7\xa0 \033[2m|\033[0m \033[32m42%\033[0m.'
golden_check "flow" \
  '{"mode":"flow","spec_dir":"specs/001-x","clarified":true,"running":"tasks"}' \
  $'\xf0\x9f\xa7\xac \033[36m\033[1mspex\033[0m \033[32mspec \xe2\x9c\x93\033[0m \033[32mplan \xe2\x9c\x93\033[0m \033[36m\033[1mtasks \xe2\x96\xb6\033[0m \033[2mimpl \xe2\x97\x8b\033[0m \033[2m|\033[0m \033[32mC \xe2\x9c\x93\033[0m \033[2mS \xe2\x97\x8b\033[0m \033[2mP \xe2\x97\x8b\033[0m \033[2mR \xe2\x97\x8b\033[0m.' \
  $'\xf0\x9f\xa7\xac \033[36m\033[1mspex\033[0m \033[32mspec \xe2\x9c\x93\033[0m \033[32mplan \xe2\x9c\x93\033[0m \033[36m\033[1mtasks \xe2\x96\xb6\033[0m \033[2mimpl \xe2\x97\x8b\033[0m \033[2m|\033[0m \033[32mC \xe2\x9c\x93\033[0m \033[2mS \xe2\x97\x8b\033[0m \033[2mP \xe2\x97\x8b\033[0m \033[2mR \xe2\x97\x8b\033[0m \033[2m|\033[0m \033[32m42%\033[0m.'
# Watch elapsed time is computed from "now", so start the watch now (0m).
WATCH_NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)
golden_check "watch" \
  '{"mode":"watch","pr_number":42,"last_ci_status":"passing","watch_started_at":"'"$WATCH_NOW"'","watch_timeout_minutes":30,"triage_count":2,"ci_fix_attempts":1}' \
  $'\xf0\x9f\x91\x80 \033[36m\033[1mPR #42\033[0m \033[2m|\033[0m \033[2m0m\033[0m \033[2m|\033[0m \033[32mCI \xe2\x9c\x93\033[0m \033[31mF:1\033[0m \033[2m|\033[0m \033[35mT:2\033[0m.' \
  $'\xf0\x9f\x91\x80 \033[36m\033[1mPR #42\033[0m \033[2m|\033[0m \033[2m0m\033[0m \033[2m|\033[0m \033[32mCI \xe2\x9c\x93\033[0m \033[31mF:1\033[0m \033[2m|\033[0m \033[35mT:2\033[0m \033[2m|\033[0m \033[32m42%\033[0m.'
rm -rf "$GOLDEN_DIR"

# --- Walkthrough (WT) segment, including the stale marker (spec 059 FR-031) ---
echo "Test: WT segment renders drafted, passed, and stale runbooks"
WT_DIR=$(mktemp -d); WT_DIR="$(cd "$WT_DIR" && pwd -P)"
RB_STATUS="$(cd "$(dirname "$STATUSLINE")" && pwd)/spex-runbook-status.sh"
(cd "$WT_DIR" && git init -q && git -c user.email=t@e -c user.name=t commit -q --allow-empty -m init)
mkdir -p "$WT_DIR/.specify" "$WT_DIR/specs/001-x"
touch "$WT_DIR/specs/001-x/spec.md" "$WT_DIR/specs/001-x/plan.md"
printf '%s' '{"mode":"flow","spec_dir":"specs/001-x","implemented":true,"clarified":true,"review_spec_passed":true}' \
  > "$WT_DIR/.specify/.spex-state"
printf '# Try it: Thing\n\nbody\n' > "$WT_DIR/specs/001-x/RUNBOOK.md"
wt_line() {
  (cd "$WT_DIR" && env -u CLAUDE_PROJECT_DIR SHIP_STATE_FILE="$WT_DIR/.specify/.spex-state" \
    bash "$STATUSLINE" </dev/null 2>/dev/null) | sed $'s/\033\\[[0-9;]*m//g'
}
(cd "$WT_DIR" && "$RB_STATUS" init specs/001-x/RUNBOOK.md --feature 001-x --mode light --steps 3)
assert_contains "drafted runbook shows WT ◌" "WT ◌ 0/3" "$(wt_line)"
for n in 1 2 3; do (cd "$WT_DIR" && "$RB_STATUS" step specs/001-x/RUNBOOK.md "$n" passed >/dev/null); done
assert_contains "passed runbook shows WT ✓" "WT ✓ 3/3" "$(wt_line)"
(cd "$WT_DIR" && "$RB_STATUS" reset specs/001-x --reason "spec evolved 2026-11-08: FR-029" >/dev/null)
OUT=$(wt_line)
assert_contains "stale runbook shows WT ⟳" "WT ⟳ 0/3" "$OUT"
assert_not_contains "stale runbook no longer shows WT ✓" "WT ✓" "$OUT"
rm -rf "$WT_DIR"

# --- Banner mode (--banner): plain-text ship line for Codex/OpenCode ---

BANNER_DIR=""
banner_setup() {
  BANNER_DIR=$(mktemp -d)
  BANNER_DIR="$(cd "$BANNER_DIR" && pwd -P)"
  # An enabled optional extension, so a leaked extension list would show up
  mkdir -p "$BANNER_DIR/.specify/extensions"
  printf '{"extensions":{"spex-gates":{"enabled":true}}}\n' > "$BANNER_DIR/.specify/extensions/.registry"
}

# banner_run <state-json|-> : runs --banner, sets BANNER_OUT (raw, trailing
# newline kept) and BANNER_RC. "-" means no state file at all.
BANNER_OUT=""
BANNER_RC=0
banner_run() {
  local state="$1"
  rm -f "$BANNER_DIR/state"
  [ "$state" != "-" ] && printf '%s' "$state" > "$BANNER_DIR/state"
  BANNER_RC=0
  (cd "$BANNER_DIR" && printf '%s\n' "$CTX" \
    | env -u CLAUDE_PROJECT_DIR SHIP_STATE_FILE="$BANNER_DIR/state" bash "$STATUSLINE" --banner \
    > "$BANNER_DIR/out" 2>/dev/null) || BANNER_RC=$?
  BANNER_OUT=$(cat "$BANNER_DIR/out"; printf '.')
  BANNER_OUT="${BANNER_OUT%.}"
}

ship_fixture() {
  printf '{"mode":"ship","stage":"%s","stage_index":%s,"total_stages":8,"ask":"%s","status":"%s"}' "$1" "$2" "${3:-smart}" "${4:-running}"
}

echo "Test: --banner renders the plain ship line"
banner_setup
banner_run "$(ship_fixture specify 0)"
assert_equals "running specify" $'🧬 ship 📝 specify ▓░░░░░░░░ 1/8 🧠\n' "$BANNER_OUT"
assert_equals "exit 0" "0" "$BANNER_RC"
banner_run "$(ship_fixture implement 6)"
assert_equals "running implement" $'🧬 ship 🔨 implement ▓▓▓▓▓▓▓░░ 7/8 🧠\n' "$BANNER_OUT"
assert_not_contains "no ESC byte" $'\033' "$BANNER_OUT"
assert_not_contains "no extension list" "[" "$BANNER_OUT"
assert_not_contains "no context percentage" "%" "$BANNER_OUT"
banner_run '{"mode":"ship","stage":"done","stage_index":8,"total_stages":8,"ask":"smart","status":"completed"}'
assert_equals "done" $'🧬 ship ✅ done ▓▓▓▓▓▓▓▓ 8/8\n' "$BANNER_OUT"
banner_run "$(ship_fixture review-spec 2 smart paused)"
assert_equals "paused" $'🧬 ship 🔬 review-spec ▓▓▓░░░░░░ 3/8 🧠 ⏸ paused\n' "$BANNER_OUT"
banner_run "$(ship_fixture implement 6 smart failed)"
assert_equals "failed" $'🧬 ship 🔨 implement ▓▓▓▓▓▓▓░░ 7/8 🧠 ✗ failed\n' "$BANNER_OUT"
banner_run "$(ship_fixture clarify 1 always)"
assert_equals "oversight always" $'🧬 ship 🔍 clarify ▓▓░░░░░░░ 2/8 👁️\n' "$BANNER_OUT"
banner_run "$(ship_fixture plan 3 never)"
assert_equals "oversight never" $'🧬 ship 🗺️ plan ▓▓▓▓░░░░░ 4/8 🚀\n' "$BANNER_OUT"
banner_run '{"stage":"tasks","stage_index":4,"total_stages":8,"ask":"smart","status":"running"}'
assert_equals "legacy ship (no mode)" $'🧬 ship 📋 tasks ▓▓▓▓▓░░░░ 5/8 🧠\n' "$BANNER_OUT"
banner_run "$(ship_fixture mystery 3)"
assert_contains "unknown stage uses generic icon" "⚙️ mystery" "$BANNER_OUT"
assert_equals "unknown stage exit 0" "0" "$BANNER_RC"

echo "Test: --banner prints nothing without a ship state"
banner_run "-"
assert_equals "missing state: empty" "" "$BANNER_OUT"
assert_equals "missing state: exit 0" "0" "$BANNER_RC"
banner_run "{not json"
assert_equals "invalid JSON: empty" "" "$BANNER_OUT"
assert_equals "invalid JSON: exit 0" "0" "$BANNER_RC"
banner_run '{"mode":"flow","spec_dir":"specs/001-x","running":"tasks"}'
assert_equals "flow state: empty" "" "$BANNER_OUT"
assert_equals "flow state: exit 0" "0" "$BANNER_RC"
assert_equals "flow state file kept" "yes" "$([ -f "$BANNER_DIR/state" ] && echo yes || echo no)"
banner_run '{"mode":"watch","pr_number":42,"watch_started_at":"2026-01-01T00:00:00Z"}'
assert_equals "watch state: empty" "" "$BANNER_OUT"
assert_equals "watch state: exit 0" "0" "$BANNER_RC"

echo "Test: --banner does not block on an open stdin pipe"
ship_fixture implement 6 > "$BANNER_DIR/state"
# stdin is a FIFO whose writer (sleep) keeps it open for 5 s without writing.
mkfifo "$BANNER_DIR/stdin.fifo"
sleep 5 > "$BANNER_DIR/stdin.fifo" &
WRITER_PID=$!
(cd "$BANNER_DIR" && exec env -u CLAUDE_PROJECT_DIR SHIP_STATE_FILE="$BANNER_DIR/state" \
  bash "$STATUSLINE" --banner < "$BANNER_DIR/stdin.fifo" > "$BANNER_DIR/out" 2>/dev/null) &
BANNER_PID=$!
waited=0
while kill -0 "$BANNER_PID" 2>/dev/null && [ "$waited" -lt 20 ]; do
  sleep 0.1
  waited=$((waited + 1))
done
if kill -0 "$BANNER_PID" 2>/dev/null; then
  echo "  FAIL: --banner returns without waiting for stdin (still running after 2s)"; FAIL=$((FAIL + 1))
  kill "$BANNER_PID" 2>/dev/null || true
else
  echo "  PASS: --banner returns without waiting for stdin"; PASS=$((PASS + 1))
  assert_contains "banner printed with open stdin" "implement" "$(cat "$BANNER_DIR/out")"
fi
kill "$WRITER_PID" 2>/dev/null || true
wait 2>/dev/null || true
rm -rf "$BANNER_DIR"

# --- Baseline and tampered values (spec 063 FR-002, FR-003) ---

echo "Test: every valid state renders byte-identical to the baseline"
BASE_DIR="$SCRIPT_DIR/fixtures/statusline-063"
BASE_OUT=$(mktemp)
bash "$BASE_DIR/generate.sh" "$STATUSLINE" > "$BASE_OUT" 2>&1 || true
if cmp -s "$BASE_DIR/expected.txt" "$BASE_OUT"; then
  echo "  PASS: all baseline outputs unchanged"; PASS=$((PASS + 1))
else
  echo "  FAIL: output differs from the baseline"; FAIL=$((FAIL + 1))
  diff "$BASE_DIR/expected.txt" "$BASE_OUT" | head -10 || true
fi
rm -f "$BASE_OUT"

TAMPER_DIR=$(mktemp -d); TAMPER_DIR="$(cd "$TAMPER_DIR" && pwd -P)"
# tamper_run <state-json> [args]: sets TAMPER_OUT to stdout and stderr, without colors
tamper_run() {
  local state="$1"
  shift
  printf '%s' "$state" > "$TAMPER_DIR/state"
  # timeout: a huge index used to draw a bar without end
  TAMPER_OUT=$(cd "$TAMPER_DIR" && timeout 5 env -u CLAUDE_PROJECT_DIR SHIP_STATE_FILE="$TAMPER_DIR/state" \
    bash "$STATUSLINE" "$@" </dev/null 2>&1 | sed $'s/\033\\[[0-9;]*m//g') || true
}
not_owned() {
  assert_equals "$1: nothing was executed" "no" "$([ -e "$TAMPER_DIR/owned" ] && echo yes || echo no)"
  rm -f "$TAMPER_DIR/owned"
}
BAD_VALUES=("a[\$(touch $TAMPER_DIR/owned)]" "08" "-1" "1+1" "99999999999999999999" "" " 3" "3 x" $'3\nx')
WATCH_START=$(date -u +%Y-%m-%dT%H:%M:%SZ)

echo "Test: an invalid stage index or count hides the ship line"
for value in "${BAD_VALUES[@]}"; do
  shown=$(printf '%q' "$value")
  for field in stage_index total_stages; do
    for mode in ship legacy; do
      state=$(jq -cn --arg f "$field" --arg v "$value" --arg m "$mode" \
        '{stage:"plan", stage_index:3, total_stages:8, ask:"smart", status:"running"}
         | (if $m == "ship" then .mode = "ship" else . end) | .[$f] = $v')
      tamper_run "$state"
      assert_equals "$mode $field=$shown: empty" "" "$TAMPER_OUT"
      not_owned "$mode $field=$shown"
    done
    tamper_run "$state" --banner
    assert_equals "banner $field=$shown: empty" "" "$TAMPER_OUT"
    not_owned "banner $field=$shown"
  done
done
tamper_run '{"mode":"ship","stage":"plan","stage_index":9,"total_stages":8}'
assert_equals "index above the count: empty" "" "$TAMPER_OUT"
tamper_run '{"mode":"ship","stage":"plan","stage_index":0,"total_stages":0}'
assert_equals "count 0: empty" "" "$TAMPER_OUT"
tamper_run '{"mode":"ship","stage":"plan","stage_index":3,"total_stages":100}'
assert_equals "count with 3 digits: empty" "" "$TAMPER_OUT"
tamper_run '{"mode":"ship","stage":"plan","stage_index":100,"total_stages":99}'
assert_equals "index with 3 digits: empty" "" "$TAMPER_OUT"
tamper_run '{"mode":"ship","stage":"plan","stage_index":3,"total_stages":99}'
assert_contains "count with 2 digits is valid" "4/99" "$TAMPER_OUT"
mkdir -p "$TAMPER_DIR/.claude"
echo "echo previous line" > "$TAMPER_DIR/.claude/.spex-previous-statusline"
tamper_run '{"mode":"ship","stage":"plan"}'
CHAINED="$TAMPER_OUT"
tamper_run '{"mode":"ship","stage":"plan","stage_index":"08","total_stages":8}'
assert_equals "an earlier status line behaves as for a missing index" "$CHAINED" "$TAMPER_OUT"
rm -r "$TAMPER_DIR/.claude"
tamper_run '{"mode":"ship","stage":"plan"}'
assert_equals "missing index: empty" "" "$TAMPER_OUT"
tamper_run '{"mode":"ship","stage":"plan","stage_index":3}'
assert_contains "missing count keeps the default of 8" "4/8" "$TAMPER_OUT"

echo "Test: an invalid watch timeout hides only the timeout warning"
for value in "${BAD_VALUES[@]}"; do
  shown=$(printf '%q' "$value")
  # A PR that started long ago would show the warning with any valid timeout.
  state=$(jq -cn --arg v "$value" \
    '{mode:"watch", pr_number:42, last_ci_status:"passing", watch_started_at:"2026-01-01T00:00:00Z",
      watch_timeout_minutes:$v, triage_count:2, ci_fix_attempts:1}')
  tamper_run "$state"
  assert_contains "timeout=$shown: line shown" "PR #42" "$TAMPER_OUT"
  assert_contains "timeout=$shown: counts shown" "F:1 | T:2" "$TAMPER_OUT"
  assert_not_contains "timeout=$shown: no warning" "⏰" "$TAMPER_OUT"
  assert_not_contains "timeout=$shown: no error text" "$STATUSLINE" "$TAMPER_OUT"
  not_owned "timeout=$shown"
done
tamper_run '{"mode":"watch","pr_number":1234,"watch_started_at":"2026-01-01T00:00:00Z","watch_timeout_minutes":120}'
assert_contains "timeout 120 and PR 1234 are valid" "PR #1234" "$TAMPER_OUT"
assert_contains "timeout 120 is used" "⏰" "$TAMPER_OUT"
tamper_run "{\"mode\":\"watch\",\"pr_number\":42,\"watch_started_at\":\"$WATCH_START\"}"
assert_not_contains "missing timeout keeps the default of 30" "⏰" "$TAMPER_OUT"
tamper_run '{"mode":"watch","pr_number":42,"watch_started_at":"2026-01-01T00:00:00Z"}'
assert_contains "missing timeout still warns after 30 minutes" "⏰" "$TAMPER_OUT"
rm -rf "$TAMPER_DIR"

# --- Walkthrough segment without Python (spec 063 FR-014) ---

RB_DIR=$(mktemp -d); RB_DIR="$(cd "$RB_DIR" && pwd -P)"
mkdir -p "$RB_DIR/.specify" "$RB_DIR/specs/001-x/.walkthrough" "$RB_DIR/bin"
touch "$RB_DIR/specs/001-x/spec.md"
for name in python3 python py; do
  printf '#!/bin/sh\necho "%s $*" >> "%s/python-calls"\nexit 1\n' "$name" "$RB_DIR" > "$RB_DIR/bin/$name"
  chmod +x "$RB_DIR/bin/$name"
done
rb_write() { # <file> <status> <steps_total> <step_results>
  printf -- '---\nstatus: %s\nmode: light\nsteps_total: %s\nstep_results: %s\n---\n\nbody\n' "$2" "$3" "$4" > "$1"
}
# rb_run <state-json>: sets RB_OUT to stdout and stderr, without colors
rb_run() {
  printf '%s' "$1" > "$RB_DIR/.specify/.spex-state"
  RB_OUT=$(cd "$RB_DIR" && PATH="$RB_DIR/bin:$PATH" timeout 10 env -u CLAUDE_PROJECT_DIR \
    SHIP_STATE_FILE="$RB_DIR/.specify/.spex-state" bash "$STATUSLINE" </dev/null 2>&1 \
    | sed $'s/\033\\[[0-9;]*m//g') || true
}
FLOW_STATE='{"mode":"flow","spec_dir":"specs/001-x"}'
FLOW_LINE="🧬 spex spec ✓ plan ○ tasks ○ impl ○ | C ○ S ○ P ○ R ○"
RB_FILE="$RB_DIR/specs/001-x/RUNBOOK.md"

echo "Test: no Python process in any mode"
rb_write "$RB_FILE" in_progress 3 passed,pending,pending
rb_run "$FLOW_STATE"
assert_equals "flow with a runbook" "$FLOW_LINE WT 1/3" "$RB_OUT"
rb_run '{"mode":"ship","stage":"plan","stage_index":3,"total_stages":8}'
assert_contains "ship" "4/8" "$RB_OUT"
rb_run "{\"mode\":\"watch\",\"pr_number\":42,\"watch_started_at\":\"$WATCH_START\"}"
assert_contains "watch" "PR #42" "$RB_OUT"
assert_equals "Python was never started" "" "$(cat "$RB_DIR/python-calls" 2>/dev/null)"

echo "Test: runbooks with many steps and in the scratch folder"
rb_write "$RB_FILE" in_progress 100 "$(awk 'BEGIN { for (i = 1; i <= 100; i++) printf "%s%s", (i > 1 ? "," : ""), (i <= 60 ? "passed" : "pending") }')"
rb_run "$FLOW_STATE"
assert_equals "100 steps" "$FLOW_LINE WT 60/100" "$RB_OUT"
rm "$RB_FILE"
rb_write "$RB_DIR/specs/001-x/.walkthrough/RUNBOOK.md" passed 2 passed,skipped
rb_run "$FLOW_STATE"
assert_equals "runbook in .walkthrough" "$FLOW_LINE WT ✓ 2/2" "$RB_OUT"
rb_write "$RB_FILE" drafted 5 pending,pending,pending,pending,pending
rb_run "$FLOW_STATE"
assert_equals "RUNBOOK.md comes first" "$FLOW_LINE WT ◌ 0/5" "$RB_OUT"

echo "Test: skipped steps alone are not a pass"
rb_write "$RB_FILE" drafted 2 skipped,skipped
rb_run "$FLOW_STATE"
assert_equals "every step skipped" "$FLOW_LINE WT ◌ 0/2" "$RB_OUT"
rb_write "$RB_FILE" passed 2 skipped,skipped # as an earlier version recorded it
rb_run "$FLOW_STATE"
assert_equals "every step skipped, recorded as passed" "$FLOW_LINE WT ◌ 0/2" "$RB_OUT"

echo "Test: a tampered runbook hides only the walkthrough segment"
EVIL="a[\$(touch $RB_DIR/owned)]"
rb_hidden() { # <description> <steps_total> <step_results>
  rb_write "$RB_FILE" in_progress "$2" "$3"
  rb_run "$FLOW_STATE"
  assert_equals "$1: segment hidden" "$FLOW_LINE" "$RB_OUT"
  assert_equals "$1: nothing was executed" "no" "$([ -e "$RB_DIR/owned" ] && echo yes || echo no)"
  rm -f "$RB_DIR/owned"
}
rb_hidden "steps_total is an expression" "$EVIL" pending
rb_hidden "steps_total is oversized" 99999999999999999999 pending
rb_hidden "steps_total with a leading zero" 08 pending
rb_hidden "more open steps than steps" 1 pending,pending
rb_write "$RB_FILE" in_progress 3 "passed,$EVIL,pending"
rb_run "$FLOW_STATE"
assert_equals "step_results holds an expression: only counted" "$FLOW_LINE WT 2/3" "$RB_OUT"
assert_equals "step_results holds an expression: nothing was executed" "no" "$([ -e "$RB_DIR/owned" ] && echo yes || echo no)"
rb_write "$RB_FILE" "$EVIL" 3 pending
rb_run "$FLOW_STATE"
assert_equals "status is an expression: segment hidden" "$FLOW_LINE" "$RB_OUT"
assert_equals "status is an expression: nothing was executed" "no" "$([ -e "$RB_DIR/owned" ] && echo yes || echo no)"
if [ "$(id -u)" != "0" ]; then
  rb_write "$RB_FILE" drafted 3 pending
  chmod 000 "$RB_FILE"
  rb_run "$FLOW_STATE"
  assert_equals "unreadable runbook: segment hidden, no error text" "$FLOW_LINE" "$RB_OUT"
fi
rm -rf "$RB_DIR"

echo ""
echo "Results: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
