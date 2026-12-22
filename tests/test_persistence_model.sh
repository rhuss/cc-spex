#!/usr/bin/env bash
# Tests for spex-persistence-model.sh (spec 063 FR-022).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SCRIPT="$REPO_ROOT/spex/scripts/spex-persistence-model.sh"

PASS=0
FAIL=0
WORK=$(mktemp -d)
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

# model_case <description> <expected> <text as printf format>
model_case() {
  # shellcheck disable=SC2059
  printf -- "$3" > "$WORK/constitution.md"
  local rc=0 out
  out=$(sh "$SCRIPT" "$WORK/constitution.md" 2>&1) || rc=$?
  assert_eq "$1" "0:$2" "$rc:$out"
}

echo "=== Every model in every spelling ==="
for model in flow-back flow-forward living-spec; do
  spaced=$(printf '%s' "$model" | tr '-' ' ')
  upper=$(printf '%s' "$model" | tr '[:lower:]' '[:upper:]')
  model_case "$model: plain" "$model" "# C\n\nPersistence model: $model\n"
  model_case "$model: with a space" "$model" "Persistence model: $spaced\n"
  model_case "$model: upper case" "$model" "PERSISTENCE MODEL: $upper\n"
  for marker in - '*' +; do
    model_case "$model: list marker $marker" "$model" "$marker Persistence model: $model\n"
  done
  model_case "$model: surrounding whitespace" "$model" "  \tPersistence model:   $model  \t\n"
  model_case "$model: bold label" "$model" "**Persistence model:** $model\n"
  model_case "$model: bold label, colon outside" "$model" "- **Persistence model**: $model\n"
  model_case "$model: all bold" "$model" "**Persistence model: $model**\n"
  model_case "$model: emphasized value" "$model" "Persistence model: _${model}_\n"
  model_case "$model: CRLF" "$model" "# C\r\n\r\nPersistence model: $model\r\n"
  model_case "$model: no newline at the end" "$model" "Persistence model: $model"
done

echo "=== Mentions that are no declaration ==="
REAL='\n- Persistence model: living-spec\n'
model_case "prose before the real line" living-spec "Our persistence model: flow-forward is gone.\n$REAL"
model_case "a sentence that starts with the label" living-spec "Persistence model: flow-forward would lose the task history.\n$REAL"
model_case "inline code in a sentence" living-spec "Use a \`Persistence model: flow-forward\` line.\n$REAL"
model_case "a line that is inline code" living-spec "\`Persistence model: flow-forward\`\n$REAL"
model_case "fenced block" living-spec "\`\`\`text\nPersistence model: flow-forward\n\`\`\`\n$REAL"
model_case "fenced block with tildes" living-spec "~~~\nPersistence model: flow-forward\n~~~\n$REAL"
model_case "longer fence around a shorter one" living-spec "\`\`\`\`\n\`\`\`\nPersistence model: flow-forward\n\`\`\`\nPersistence model: flow-back\n\`\`\`\`\n$REAL"
model_case "indented fence in a list" living-spec "- item\n  \`\`\`\n  Persistence model: flow-forward\n  \`\`\`\n$REAL"
model_case "indented code block" living-spec "Example:\n\n    Persistence model: flow-forward\n\nEnd.\n$REAL"
model_case "nested list item is a declaration" flow-back "- Models\n\n    - Persistence model: flow-back\n$REAL"
model_case "triple backticks inside of a line" living-spec "\`\`\`x\`\`\` is inline code.\n$REAL"
model_case "table row" living-spec "| Persistence model: flow-forward |\n$REAL"
model_case "only inside of a code block" not-declared "\`\`\`\nPersistence model: flow-back\n\`\`\`\n"

echo "=== The first declaration wins ==="
model_case "two declarations" flow-forward "Persistence model: flow-forward\nPersistence model: flow-back\n"
model_case "an unrecognized first value" not-declared "Persistence model: waterfall\nPersistence model: flow-back\n"
model_case "an unrecognized value of two words" not-declared "Persistence model: flow sideways\n"
model_case "an unrecognized value with other characters" not-declared "Persistence model: foo_1\n$REAL"
model_case "no value" not-declared "Persistence model:\n"
model_case "no value, then a declaration" not-declared "Persistence model:\n$REAL"
model_case "no line" not-declared "# Constitution\n\nNothing here.\n"
model_case "empty file" not-declared ""

echo "=== Files ==="
assert_eq "missing file" "not-declared" "$(sh "$SCRIPT" "$WORK/missing.md" 2>&1)"
assert_eq "directory" "not-declared" "$(sh "$SCRIPT" "$WORK" 2>&1)"
assert_eq "default file is missing" "not-declared" "$(cd "$WORK" && sh "$SCRIPT" 2>&1)"
mkdir -p "$WORK/.specify/memory"
printf 'Persistence model: flow-forward\n' > "$WORK/.specify/memory/constitution.md"
assert_eq "default file" "flow-forward" "$(cd "$WORK" && sh "$SCRIPT" 2>&1)"
assert_eq "the constitution of this repository" "flow-back" "$(cd "$REPO_ROOT" && sh "$SCRIPT")"

echo ""
echo "=== Results: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ] || exit 1
