#!/usr/bin/env bash
# Boolean config keys must honour `false` (issue #56).
#
# `yq -r '.key // true'` returns true when the key is set to false, because `//` treats false
# like a missing key. This test runs the REAL config-reading block from the deep-review command
# against configs with the key true, false, missing, and with no yq on PATH at all. A stand-in
# `yq` that hands the query to `jq` keeps it runnable without yq (the configs are written as
# JSON, which is valid YAML). It also checks no `// true` / `// false` boolean read is left in
# any command file.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
RUN_MD="$REPO_ROOT/spex/extensions/spex-deep-review/commands/speckit.spex-deep-review.run.md"

BASH_BIN=$(command -v bash)
PASS=0
FAIL=0
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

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

if ! command -v jq >/dev/null 2>&1; then
  echo "SKIP: jq is needed for the stand-in yq"
  exit 0
fi

# The first ```bash block in run.md that reads the copilot setting.
awk '/^```bash/{inblock=1; block=""; next}
     /^```/{if (inblock && block ~ /DEFAULT_COPILOT=\$\(yq/) {printf "%s", block; exit} inblock=0; next}
     inblock{block = block $0 "\n"}' "$RUN_MD" > "$WORK/read_config.sh"
echo 'echo "coderabbit=$DEFAULT_CODERABBIT copilot=$DEFAULT_COPILOT codex=$DEFAULT_CODEX"' >> "$WORK/read_config.sh"

# Stand-in yq: `yq [-r] '<path>' <file>` -> `jq -r '<path>' <file>`. Like real yq, it ignores
# whole-line comments, so a comment-only file parses as empty.
mkdir -p "$WORK/fakebin"
cat > "$WORK/fakebin/yq" <<'SHIM'
#!/usr/bin/env bash
if [ "$1" = "-r" ]; then
  shift
fi
grep -v '^[[:space:]]*#' "$2" | jq -r "$1"
SHIM
chmod +x "$WORK/fakebin/yq"

run_with_config() {
  # $1 = JSON config body ("" = no config file); $2 = PATH to use
  # Optional remaining arguments: script to run, followed by its arguments.
  local project="$WORK/project"
  local body="$1" path="$2"
  shift 2
  [ "$#" -gt 0 ] || set -- "$WORK/read_config.sh"
  rm -rf "$project"
  mkdir -p "$project/.specify/extensions/spex-deep-review"
  if [ -n "$body" ]; then
    printf '%s\n' "$body" > "$project/.specify/extensions/spex-deep-review/deep-review-config.yml"
  fi
  # BASH_BIN was resolved before PATH was filtered, so removing a folder that holds both yq and
  # bash (for example /usr/bin) cannot make bash disappear.
  (cd "$project" && PATH="$path" "$BASH_BIN" "$@" 2>"$WORK/stderr")
}

echo "Test: the real config block from the deep-review command"
# Use the real yq when mikefarah's yq is installed (it reads these JSON configs as YAML); fall back
# to the jq stand-in only where it is not, so the test still runs there.
if command -v yq >/dev/null 2>&1 && yq --version 2>&1 | grep -q mikefarah; then
  WITH_YQ="$PATH"
  echo "  (real yq: $(yq --version))"
else
  WITH_YQ="$WORK/fakebin:$PATH"
  echo "  (yq not installed: using the jq stand-in)"
fi
assert_eq "copilot: false is honoured" "coderabbit=true copilot=false codex=true" \
  "$(run_with_config '{"external_tools":{"copilot":false}}' "$WITH_YQ")"
assert_eq "all three false are honoured" "coderabbit=false copilot=false codex=false" \
  "$(run_with_config '{"external_tools":{"coderabbit":false,"copilot":false,"codex":false}}' "$WITH_YQ")"
assert_eq "true stays true" "coderabbit=true copilot=true codex=true" \
  "$(run_with_config '{"external_tools":{"copilot":true}}' "$WITH_YQ")"
assert_eq "a missing key falls back to true" "coderabbit=true copilot=true codex=true" \
  "$(run_with_config '{"external_tools":{}}' "$WITH_YQ")"
assert_eq "a non-boolean value falls back to true" "coderabbit=true copilot=true codex=true" \
  "$(run_with_config '{"external_tools":{"copilot":"maybe"}}' "$WITH_YQ")"
assert_eq "no config file: defaults, no warning" "coderabbit=true copilot=true codex=true" \
  "$(run_with_config '' "$WITH_YQ")"
assert_eq "no config file: stderr is empty" "" "$(cat "$WORK/stderr")"

echo "Test: YAML 1.1 spellings are accepted, other words use the default"
assert_eq "False / no / OFF mean false" "coderabbit=false copilot=false codex=false" \
  "$(run_with_config '{"external_tools":{"coderabbit":"False","copilot":"no","codex":"OFF"}}' "$WITH_YQ")"
assert_eq "Yes / ON / True mean true" "coderabbit=true copilot=true codex=true" \
  "$(run_with_config '{"external_tools":{"coderabbit":"Yes","copilot":"ON","codex":"True"}}' "$WITH_YQ")"
run_with_config '{"external_tools":{"copilot":"maybe"}}' "$WITH_YQ" >/dev/null
assert_eq "a non-boolean word does not warn" "" "$(cat "$WORK/stderr")"
run_with_config '{"external_tools":{}}' "$WITH_YQ" >/dev/null
assert_eq "a missing key does not warn" "" "$(cat "$WORK/stderr")"
assert_eq "a malformed config uses defaults" "coderabbit=true copilot=true codex=true" \
  "$(run_with_config '{"external_tools": {' "$WITH_YQ")"
assert_eq "a malformed config warns once" \
  "spex: .specify/extensions/spex-deep-review/deep-review-config.yml is not valid YAML; using defaults" \
  "$(cat "$WORK/stderr")"
run_with_config '# only a comment' "$WITH_YQ" >/dev/null
assert_eq "a comment-only config does not warn" "" "$(cat "$WORK/stderr")"

echo "Test: config present but yq missing"
# A PATH that holds only the tools the tested blocks need, so no yq can be found even where
# yq and the system tools share a folder (CI runners ship yq in /usr/bin).
mkdir -p "$WORK/toolbin"
for tool in tr head sed jq; do
  printf '#!/bin/sh\nexec "%s" "$@"\n' "$(command -v "$tool")" > "$WORK/toolbin/$tool"
  chmod +x "$WORK/toolbin/$tool"
done
NO_YQ_PATH="$WORK/toolbin"
assert_eq "defaults are used" "coderabbit=true copilot=true codex=true" \
  "$(run_with_config '{"external_tools":{"copilot":false}}' "$NO_YQ_PATH")"
assert_eq "stderr is exactly the one warning line" \
  "spex: yq not found; .specify/extensions/spex-deep-review/deep-review-config.yml ignored, using defaults (install: brew install yq | winget install MikeFarah.yq | https://github.com/mikefarah/yq)" \
  "$(cat "$WORK/stderr")"
assert_eq "no config and no yq: defaults" "coderabbit=true copilot=true codex=true" \
  "$(run_with_config '' "$NO_YQ_PATH")"
assert_eq "no config and no yq: stderr is empty" "" "$(cat "$WORK/stderr")"

# Extract the first Bash block that contains the marker regex.
extract_block() {
  # A block that has no closing fence (reviewers.md has one) ends where the next block opens.
  awk -v marker="$2" '/^```bash/{if (inblock && block ~ marker) {printf "%s", block; exit} inblock=1; block=""; next}
       /^```/{if (inblock && block ~ marker) {printf "%s", block; exit} inblock=0; next}
       inblock{block = block $0 "\n"}' "$1"
}

# Run a config block with $3 = config path, $4 = JSON body ("" = none), $5 = result command.
run_other_block() {
  local file="$1" marker="$2" config_path="$3" body="$4" echo_line="$5"
  extract_block "$file" "$marker" > "$WORK/other_block.sh"
  # Cut at the first `git push` so the test never runs the push or the prose after it.
  sed '/^git push/,$d' "$WORK/other_block.sh" > "$WORK/other_block.cut"
  mv "$WORK/other_block.cut" "$WORK/other_block.sh"
  if [ ! -s "$WORK/other_block.sh" ]; then
    echo "NO BLOCK FOUND"
    return 0
  fi
  echo "$echo_line" >> "$WORK/other_block.sh"
  local project="$WORK/project"
  rm -rf "$project"
  mkdir -p "$project/$(dirname "$config_path")"
  if [ -n "$body" ]; then
    printf '%s\n' "$body" > "$project/$config_path"
  fi
  (cd "$project" && PATH="$WITH_YQ" "$BASH_BIN" "$WORK/other_block.sh" 2>"$WORK/stderr")
}

echo "Test: two-stage auto_commit in review-plan and review-spec"
GIT_CFG=".specify/extensions/git/git-config.yml"
for stage_file in "review-plan:after_tasks" "review-spec:after_specify"; do
  command_name="${stage_file%%:*}"
  stage_key="${stage_file##*:}"
  md="$REPO_ROOT/spex/extensions/spex-gates/commands/speckit.spex-gates.$command_name.md"
  run_auto() {
    run_other_block "$md" 'AUTO_COMMIT=\\$\\(yq' "$GIT_CFG" "$1" 'echo "auto_commit=$AUTO_COMMIT"'
  }
  assert_eq "$command_name: stage false beats default true" "auto_commit=false" \
    "$(run_auto '{"auto_commit":{"default":true,"'"$stage_key"'":{"enabled":false}}}')"
  assert_eq "$command_name: stage missing uses default true" "auto_commit=true" \
    "$(run_auto '{"auto_commit":{"default":true}}')"
  assert_eq "$command_name: both missing means false" "auto_commit=false" \
    "$(run_auto '{"auto_commit":{}}')"
  assert_eq "$command_name: stage 'maybe' falls to default false" "auto_commit=false" \
    "$(run_auto '{"auto_commit":{"default":false,"'"$stage_key"'":{"enabled":"maybe"}}}')"
  assert_eq "$command_name: stage 'Yes' means true" "auto_commit=true" \
    "$(run_auto '{"auto_commit":{"default":false,"'"$stage_key"'":{"enabled":"Yes"}}}')"
done

echo "Test: labels.enabled in the collab reviewers command"
COLLAB_MD="$REPO_ROOT/spex/extensions/spex-collab/commands/speckit.spex-collab.reviewers.md"
COLLAB_CFG=".specify/extensions/spex-collab/collab-config.yml"
run_labels() {
  run_other_block "$COLLAB_MD" 'LABELS_ENABLED=\\$\\(yq' "$COLLAB_CFG" "$1" 'echo "labels=$LABELS_ENABLED"'
}
assert_eq "labels.enabled: false is honoured" "labels=false" "$(run_labels '{"labels":{"enabled":false}}')"
assert_eq "labels.enabled: missing means true" "labels=true" "$(run_labels '{"labels":{}}')"
assert_eq "labels.enabled: 'off' means false" "labels=false" "$(run_labels '{"labels":{"enabled":"off"}}')"

echo "Test: no command file reads a boolean with // true or // false"
# Only `// true` is the bug: it turns an explicit false into true. `// false` is harmless (false
# stays false). Matches single- or double-quoted yq/jq queries, with or without -r, any spacing.
LEFT=$(grep -rnE "(yq|jq)[^|]*['\"][^'\"]*//[[:space:]]*true\b" \
  "$REPO_ROOT/spex" --include='*.md' --include='*.sh' || true)
assert_eq "no // boolean reads remain" "" "$LEFT"

echo "Test: the Copilot opt-out guards both the detection and the call"
extract_block "$RUN_MD" "which copilot" > "$WORK/detect_copilot.sh"
extract_block "$RUN_MD" "copilot -s -p" > "$WORK/call_copilot.sh"
mkdir -p "$WORK/stubs"
cat > "$WORK/stubs/which" <<'STUB'
#!/bin/sh
[ "$1" = copilot ] || exit 1
echo detected >> "$TRACE"
STUB
cat > "$WORK/stubs/git" <<'STUB'
#!/bin/sh
echo diff >> "$TRACE"
echo sample-diff
STUB
cat > "$WORK/stubs/copilot" <<'STUB'
#!/bin/sh
case "$*" in
  *sample-diff*) echo invoked >> "$TRACE" ;;
  *) exit 1 ;;
esac
STUB
cat > "$WORK/stubs/gh" <<'STUB'
#!/bin/sh
case "$4" in
  --remove-label) echo "labels updated" ;;
esac
STUB
chmod +x "$WORK/stubs/"*

for block in detect_copilot call_copilot; do
  assert_eq "$block: shipped block found" "yes" "$([ -s "$WORK/$block.sh" ] && echo yes)"
done
run_copilot() {
  local body="$1" block
  shift
  export TRACE="$WORK/copilot-trace"
  : > "$TRACE"
  for block in detect_copilot call_copilot; do
    run_with_config "$body" "$WORK/stubs:$WITH_YQ" "$WORK/$block.sh" "$@" >/dev/null || return 1
  done
  cat "$TRACE"
}
COPILOT_ON=$'detected\ndiff\ninvoked'
assert_eq "copilot: false skips lookup, diff, and invocation" "" \
  "$(run_copilot '{"external_tools":{"copilot":false}}' || echo "BLOCK FAILED")"
assert_eq "copilot: OFF also skips lookup, diff, and invocation" "" \
  "$(run_copilot '{"external_tools":{"copilot":"OFF"}}' || echo "BLOCK FAILED")"
assert_eq "copilot: true performs lookup and sends the diff" "$COPILOT_ON" \
  "$(run_copilot '{"external_tools":{"copilot":true}}' || echo "BLOCK FAILED")"
assert_eq "--no-copilot overrides copilot: true" "" \
  "$(run_copilot '{"external_tools":{"copilot":true}}' --no-copilot || echo "BLOCK FAILED")"
assert_eq "later --no-external overrides --copilot" "" \
  "$(run_copilot '{}' --copilot --no-external || echo "BLOCK FAILED")"
assert_eq "later --copilot overrides --no-external and config" "$COPILOT_ON" \
  "$(run_copilot '{"external_tools":{"copilot":false}}' --no-external --copilot || echo "BLOCK FAILED")"

echo "Test: resumed phase-manager label handling"
PHASE_MD="$REPO_ROOT/spex/extensions/spex-collab/commands/speckit.spex-collab.phase-manager.md"
extract_block "$PHASE_MD" "gh pr edit.*--remove-label" > "$WORK/resume_phase.sh"
assert_eq "phase-manager: shipped resume block found" "yes" \
  "$([ -s "$WORK/resume_phase.sh" ] && echo yes)"
mkdir -p "$WORK/resume/$(dirname "$COLLAB_CFG")"
printf '# Feature Specification: Demo\n' > "$WORK/resume/spec.md"
printf '{"collab":{"phase_plan":[{}]}}\n' > "$WORK/resume/.specify/.spex-state"
printf '{"labels":{"enabled":false}}\n' > "$WORK/resume/$COLLAB_CFG"
run_phase_labels() {
  (cd "$WORK/resume" && FEATURE_DIR=. PR_NUM=1 PATH="$WORK/stubs:$1" \
    "$BASH_BIN" "$WORK/resume_phase.sh" 2>"$WORK/stderr")
}
assert_eq "resumed phase honors labels.enabled: false" "" "$(run_phase_labels "$WITH_YQ")"
assert_eq "resumed phase with missing yq uses default labels" "labels updated" \
  "$(run_phase_labels "$NO_YQ_PATH")"
assert_eq "resumed phase with missing yq warns exactly once" \
  "spex: yq not found; $COLLAB_CFG ignored, using defaults (install: brew install yq | winget install MikeFarah.yq | https://github.com/mikefarah/yq)" \
  "$(cat "$WORK/stderr")"
rm "$WORK/resume/$COLLAB_CFG"
assert_eq "resumed phase with no config uses default labels" "labels updated" \
  "$(run_phase_labels "$NO_YQ_PATH")"
assert_eq "resumed phase with no config does not warn" "" "$(cat "$WORK/stderr")"

echo ""
echo "Results: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
