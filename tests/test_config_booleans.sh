#!/usr/bin/env bash
# Boolean config keys must honour `false` (issue #56).
#
# `yq -r '.key // true'` returns true when the key is set to false, because `//` treats false
# like a missing key. This test runs the shipped config-reading blocks against true, false,
# missing values, and configurations with no yq on PATH. A stand-in
# `yq` that hands the query to `jq` keeps it runnable without yq (the configs are written as
# JSON, which is valid YAML). It also checks no `// true` boolean read is left in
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
[ -r "$2" ] || exit 1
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

# Extract the first Bash block that contains the marker regex, including list-indented fences.
extract_block() {
  # A block that has no closing fence (reviewers.md has one) ends where the next block opens.
  awk -v marker="$2" '/^[[:space:]]*```bash[[:space:]]*$/{if (inblock && block ~ marker) {printf "%s", block; exit} inblock=1; block=""; next}
       /^[[:space:]]*```[[:space:]]*$/{if (inblock && block ~ marker) {printf "%s", block; exit} inblock=0; next}
       inblock{block = block $0 "\n"}' "$1"
}

mkdir -p "$WORK/config-stubs"
cat > "$WORK/config-stubs/git" <<'STUB'
#!/bin/sh
case "$1" in
  branch) echo test ;;
  rev-parse) pwd ;;
  remote|diff) ;;
  *) echo "Unexpected git operation: $*" >&2; exit 1 ;;
esac
STUB
cat > "$WORK/config-stubs/gh" <<'STUB'
#!/bin/sh
echo "Unexpected gh operation: $*" >&2
exit 1
STUB
chmod +x "$WORK/config-stubs/"*

# Run a config block with $3 = config path, $4 = JSON body ("" = none), $5 = result command.
run_other_block() {
  local file="$1" marker="$2" config_path="$3" body="$4" echo_line="$5"
  local path="${6:-$WITH_YQ}"
  extract_block "$file" "$marker" > "$WORK/other_block.sh"
  # Cut at the first `git push` so the test never runs the push or the prose after it.
  sed '/^[[:space:]]*git push/,$d' "$WORK/other_block.sh" > "$WORK/other_block.cut"
  mv "$WORK/other_block.cut" "$WORK/other_block.sh"
  if [ ! -s "$WORK/other_block.sh" ]; then
    echo "NO BLOCK FOUND"
    return 0
  fi
  echo "$echo_line" >> "$WORK/other_block.sh"
  local project="$WORK/project"
  local forge=".specify/extensions/spex/scripts/spex-forge.sh"
  rm -rf "$project"
  mkdir -p "$project/$(dirname "$config_path")" "$project/$(dirname "$forge")" "$project/specs/test"
  printf '#!/bin/sh\n[ "$1" = link ]\n' > "$project/$forge"
  chmod +x "$project/$forge"
  printf '# Feature Specification: Demo\n' > "$project/specs/test/spec.md"
  printf '%s\n' '- [ ] A task' > "$project/specs/test/tasks.md"
  if [ -n "$body" ]; then
    printf '%s\n' "$body" > "$project/$config_path"
  fi
  (cd "$project" && FEATURE_DIR=specs/test DEFAULT_BRANCH=main FORGE="$forge" PATH="$WORK/config-stubs:$path" \
    "$BASH_BIN" "$WORK/other_block.sh" 2>"$WORK/stderr")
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

echo "Test: labels.enabled and the resulting label flags"
COLLAB_MD="$REPO_ROOT/spex/extensions/spex-collab/commands/speckit.spex-collab.reviewers.md"
COLLAB_CFG=".specify/extensions/spex-collab/collab-config.yml"
PHASE_MD="$REPO_ROOT/spex/extensions/spex-collab/commands/speckit.spex-collab.phase-manager.md"
SUBMIT_MD="$REPO_ROOT/spex/extensions/spex/commands/speckit.spex.submit.md"
for md in "$COLLAB_MD" "$PHASE_MD" "$SUBMIT_MD"; do
  label=${md##*/}
  label=${label#speckit.}
  label=${label%.md}
  run_labels() {
    run_other_block "$md" 'LABELS_ENABLED=\\$\\(yq' "$COLLAB_CFG" "$1" \
      'echo "labels=$LABELS_ENABLED args=${LABEL_ARGS[*]}"'
  }
  case "$md" in
    "$COLLAB_MD") default_args='--label spex/spec' ;;
    "$PHASE_MD") default_args='--label spex/implement --replace-label spex/spec spex/spec-approved' ;;
    *) default_args='--label spex/implement' ;;
  esac
  assert_eq "$label: labels.enabled false omits flags" "labels=false args=" "$(run_labels '{"labels":{"enabled":false}}')"
  assert_eq "$label: missing labels.enabled uses defaults" "labels=true args=$default_args" "$(run_labels '{"labels":{}}')"
  assert_eq "$label: labels.enabled off omits flags" "labels=false args=" "$(run_labels '{"labels":{"enabled":"off"}}')"
done

echo "Test: ship reads the task-test and review checkpoint settings"
SHIP_MD="$REPO_ROOT/spex/extensions/spex/commands/speckit.spex.ship.md"
SPEX_CFG=".specify/extensions/spex/spex-config.yml"
for setting in test_between_tasks review_checkpoints; do
  variable=$(printf '%s' "$setting" | tr '[:lower:]' '[:upper:]')
  run_ship() {
    run_other_block "$SHIP_MD" "implement[.]$setting'" "$SPEX_CFG" "$1" "echo \"\$$variable\""
  }
  assert_eq "ship: $setting false" "false" "$(run_ship '{"implement":{"'"$setting"'":false}}')"
  assert_eq "ship: $setting OFF" "false" "$(run_ship '{"implement":{"'"$setting"'":"OFF"}}')"
  assert_eq "ship: $setting missing defaults to true" "true" "$(run_ship '{"implement":{}}')"
done

echo "Test: external defaults in review-code and ship"
REVIEW_CODE_MD="$REPO_ROOT/spex/extensions/spex-gates/commands/speckit.spex-gates.review-code.md"
DEEP_REVIEW_CFG=".specify/extensions/spex-deep-review/deep-review-config.yml"
for md in "$REVIEW_CODE_MD" "$SHIP_MD"; do
  run_external_defaults() {
    run_other_block "$md" 'DEFAULT_CODERABBIT=\\$\\(yq' "$DEEP_REVIEW_CFG" "$1" \
      'echo "$DEFAULT_CODERABBIT/$DEFAULT_COPILOT/${DEFAULT_CODEX:-n/a}"'
  }
  label=review-code
  [ "$md" = "$SHIP_MD" ] && label=ship
  assert_eq "$label: external review opt-outs" "false/false/false" \
    "$(run_external_defaults '{"external_tools":{"coderabbit":false,"copilot":"no","codex":"OFF"}}')"
  assert_eq "$label: missing external settings use defaults" "true/true/true" \
    "$(run_external_defaults '{"external_tools":{}}')"
done

echo "Test: review-code forwards external flags instead of prompt settings"
FORWARD=$(grep -n "passed as flags to the deep-review command" "$REVIEW_CODE_MD" || true)
assert_eq "review-code: invocation forwards the CLI flags" "yes" "$([ -n "$FORWARD" ] && echo yes)"
PROMPT_SETTINGS=$(grep -n "External tool settings:" "$REVIEW_CODE_MD" || true)
assert_eq "review-code: no prompt-text settings in the invocation" "" "$PROMPT_SETTINGS"
CODEX_FLAG=$(grep -n -e '--no-codex' "$REVIEW_CODE_MD" || true)
assert_eq "review-code: codex flags are accepted" "yes" "$([ -n "$CODEX_FLAG" ] && echo yes)"

echo "Test: extensions that read yq configs declare yq"
WORKTREES_YML="$REPO_ROOT/spex/extensions/spex-worktrees/extension.yml"
WORKTREES_YQ=$(grep -n "name: yq" "$WORKTREES_YML" || true)
assert_eq "spex-worktrees declares optional yq" "yes" "$([ -n "$WORKTREES_YQ" ] && echo yes)"

echo "Test: deep-review reads the test command and timeout"
run_test_config() {
  run_other_block "$RUN_MD" 'TEST_CMD=\\$\\(yq' "$DEEP_REVIEW_CFG" "$1" \
    'echo "command=$TEST_CMD timeout=$TEST_TIMEOUT"' "${2:-$WITH_YQ}"
}
assert_eq "deep-review: configured test command and timeout" "command=make integration-test timeout=45" \
  "$(run_test_config '{"test_command":"make integration-test","test_timeout_seconds":45}')"
assert_eq "deep-review: missing keys use defaults" "command= timeout=300" "$(run_test_config '{}')"
assert_eq "deep-review: no config uses defaults" "command= timeout=300" "$(run_test_config '')"
assert_eq "deep-review: missing yq uses defaults" "command= timeout=300" \
  "$(run_test_config '{"test_command":"make integration-test","test_timeout_seconds":45}' "$NO_YQ_PATH")"
assert_eq "deep-review: missing yq warns" \
  "spex: yq not found; $DEEP_REVIEW_CFG ignored, using defaults (install: brew install yq | winget install MikeFarah.yq | https://github.com/mikefarah/yq)" \
  "$(cat "$WORK/stderr")"

echo "Test: no command file reads a boolean with // true"
# Only `// true` is the bug: it turns an explicit false into true. `// false` is harmless (false
# stays false). Matches single- or double-quoted yq/jq queries, with or without -r, any spacing.
LEFT=$(grep -rnE "(yq|jq)[^|]*['\"][^'\"]*//[[:space:]]*true\b" \
  "$REPO_ROOT/spex" --include='*.md' --include='*.sh' || true)
assert_eq "no // boolean reads remain" "" "$LEFT"

echo "Test: external opt-outs guard both CLI detection and review"
mkdir -p "$WORK/stubs"
cat > "$WORK/stubs/which" <<'STUB'
#!/bin/sh
case "$1" in
  coderabbit|copilot|codex) echo "detected:$1" >> "$TRACE" ;;
  *) exit 1 ;;
esac
STUB
cat > "$WORK/stubs/git" <<'STUB'
#!/bin/sh
echo diff >> "$TRACE"
case "$*" in
  "diff HEAD") echo sample-diff ;;
  "diff --name-only -z main...HEAD") printf '%s\0' 'src/some file.sh' 'specs/spec.md' 'brainstorm/idea.md' ;;
  *) exit 1 ;;
esac
STUB
cat > "$WORK/stubs/copilot" <<'STUB'
#!/bin/sh
case "$*" in
  *sample-diff*) echo 'invoked:copilot' >> "$TRACE" ;;
  *) exit 1 ;;
esac
STUB
cat > "$WORK/stubs/coderabbit" <<'STUB'
#!/bin/sh
case "$3" in
  --files)
    [ "$#" -eq 4 ] && [ "$4" = 'src/some file.sh' ] || exit 1
    echo 'invoked:coderabbit:initial' >> "$TRACE"
    ;;
  --type)
    [ "$#" -eq 4 ] && [ "$4" = uncommitted ] || exit 1
    echo 'invoked:coderabbit:fix' >> "$TRACE"
    ;;
  *) exit 1 ;;
esac
STUB
cat > "$WORK/stubs/codex" <<'STUB'
#!/bin/sh
case "$*" in
  'review --base main') echo 'invoked:codex:initial' >> "$TRACE" ;;
  'review --uncommitted') echo 'invoked:codex:fix' >> "$TRACE" ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$WORK/stubs/"*

run_external() {
  local tool="$1" round="$2" body="$3" block
  shift 3
  export TRACE="$WORK/external-trace" MAIN_BRANCH=main REVIEW_ROUND="$round"
  : > "$TRACE"
  for block in detect call; do
    run_with_config "$body" "$WORK/stubs:$WITH_YQ" "$WORK/${block}_$tool.sh" "$@" >/dev/null || return 1
  done
  cat "$TRACE"
}
for tool in copilot coderabbit codex; do
  extract_block "$RUN_MD" "which $tool" > "$WORK/detect_$tool.sh"
  call_marker="$tool review"
  [ "$tool" != copilot ] || call_marker="copilot -s -p"
  extract_block "$RUN_MD" "$call_marker" > "$WORK/call_$tool.sh"
  for block in detect call; do
    assert_eq "$tool: shipped $block block found" "yes" "$([ -s "$WORK/${block}_$tool.sh" ] && echo yes)"
  done
  disabled='{"external_tools":{"'"$tool"'":false}}'
  off='{"external_tools":{"'"$tool"'":"OFF"}}'
  enabled='{"external_tools":{"'"$tool"'":true}}'
  case "$tool" in
    copilot) initial_trace=$'detected:copilot\ndiff\ninvoked:copilot' ;;
    coderabbit) initial_trace=$'detected:coderabbit\ndiff\ninvoked:coderabbit:initial' ;;
    codex) initial_trace=$'detected:codex\ninvoked:codex:initial' ;;
  esac
  assert_eq "$tool: false skips lookup, diff, and invocation" "" \
    "$(run_external "$tool" initial "$disabled" || echo "BLOCK FAILED")"
  assert_eq "$tool: OFF also skips lookup, diff, and invocation" "" \
    "$(run_external "$tool" initial "$off" || echo "BLOCK FAILED")"
  assert_eq "$tool: true performs lookup and runs the initial review" "$initial_trace" \
    "$(run_external "$tool" initial "$enabled" || echo "BLOCK FAILED")"
  assert_eq "$tool: missing setting enables initial review" "$initial_trace" \
    "$(run_external "$tool" initial '{}' || echo "BLOCK FAILED")"
  assert_eq "--no-$tool overrides $tool: true" "" \
    "$(run_external "$tool" initial "$enabled" "--no-$tool" || echo "BLOCK FAILED")"
  assert_eq "later --no-external overrides --$tool" "" \
    "$(run_external "$tool" initial '{}' "--$tool" --no-external || echo "BLOCK FAILED")"
  assert_eq "later --$tool overrides --no-external and config" "$initial_trace" \
    "$(run_external "$tool" initial "$disabled" --no-external "--$tool" || echo "BLOCK FAILED")"
  assert_eq "later --external overrides --no-$tool and config" "$initial_trace" \
    "$(run_external "$tool" initial "$disabled" "--no-$tool" --external || echo "BLOCK FAILED")"
  assert_eq "later --no-$tool overrides --external" "" \
    "$(run_external "$tool" initial '{}' --external "--no-$tool" || echo "BLOCK FAILED")"
  if [ "$tool" != copilot ]; then
    fix_trace=$(printf 'detected:%s\ninvoked:%s:fix' "$tool" "$tool")
    assert_eq "$tool: false also blocks fix-loop review" "" \
      "$(run_external "$tool" fix "$disabled" || echo "BLOCK FAILED")"
    assert_eq "$tool: enabled fix-loop review uses uncommitted scope" "$fix_trace" \
      "$(run_external "$tool" fix "$enabled" || echo "BLOCK FAILED")"
  fi
done

echo "Test: resumed phase-manager label handling"
extract_block "$PHASE_MD" 'edit --number.*--title.*NEW_TITLE' > "$WORK/resume_phase.sh"
assert_eq "phase-manager: shipped resume block found" "yes" \
  "$([ -s "$WORK/resume_phase.sh" ] && echo yes)"
mkdir -p "$WORK/resume/$(dirname "$COLLAB_CFG")"
mkdir -p "$WORK/resume/.specify/extensions/spex/scripts"
cat > "$WORK/resume/.specify/extensions/spex/scripts/spex-forge.sh" <<'STUB'
#!/bin/sh
[ "$1" = edit ] && [ "$2" = --number ] && [ "$3" = 1 ] &&
  [ "$4" = --title ] && [ "$5" = 'Demo [Spec + Impl]' ] || exit 1
shift 5
if [ "$#" -eq 0 ]; then
  echo "title updated"
elif [ "$#" -eq 5 ] && [ "$1" = --label ] && [ "$2" = spex/implement ] &&
     [ "$3" = --replace-label ] && [ "$4" = spex/spec ] && [ "$5" = spex/spec-approved ]; then
  echo "labels updated"
else
  exit 1
fi
STUB
chmod +x "$WORK/resume/.specify/extensions/spex/scripts/spex-forge.sh"
printf '# Feature Specification: Demo\n' > "$WORK/resume/spec.md"
printf '{"collab":{"phase_plan":[{}]}}\n' > "$WORK/resume/.specify/.spex-state"
printf '{"labels":{"enabled":false}}\n' > "$WORK/resume/$COLLAB_CFG"
run_phase_labels() {
  (cd "$WORK/resume" && FEATURE_DIR=. PR_NUM=1 PATH="$WORK/stubs:$1" \
    "$BASH_BIN" "$WORK/resume_phase.sh" 2>"$WORK/stderr")
}
assert_eq "resumed phase honors labels.enabled: false" "title updated" "$(run_phase_labels "$WITH_YQ")"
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
