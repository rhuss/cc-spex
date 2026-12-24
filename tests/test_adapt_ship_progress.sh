#!/usr/bin/env bash
# Tests for the ship-progress harness marker: empty expansion support in
# spex-adapt-commands.sh and the per-harness expansion of the ship command.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
ADAPT="$REPO_ROOT/spex/scripts/spex-adapt-commands.sh"
ADAPTERS="$REPO_ROOT/spex/scripts/adapters"
EXTENSIONS="$REPO_ROOT/spex/extensions"
SHIP_REL="spex/commands/speckit.spex.ship.md"

PASS=0
FAIL=0
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

pass() { echo "  PASS: $1"; PASS=$((PASS + 1)); }
fail() { echo "  FAIL: $1"; FAIL=$((FAIL + 1)); }

assert_contains() {
  local desc="$1" needle="$2" file="$3"
  if grep -qF -- "$needle" "$file"; then pass "$desc"; else fail "$desc (expected '$needle')"; fi
}

assert_not_contains() {
  local desc="$1" needle="$2" file="$3"
  if grep -qF -- "$needle" "$file"; then fail "$desc (did not expect '$needle')"; else pass "$desc"; fi
}

# section <file> <heading>: print the subsection starting at <heading> up to
# the next heading of the same or higher level
section() {
  awk -v h="$2" '
    $0 == h { on = 1; print; next }
    on && /^#{1,3} / { exit }
    on { print }
  ' "$1"
}

# adapt_copy <harness> <source-tree> <dest>: copy a command tree and adapt it
adapt_copy() {
  local harness="$1" src="$2" dest="$3"
  rm -rf "$dest"
  cp -R "$src" "$dest"
  "$ADAPT" "$harness" "$dest" "$ADAPTERS" >/dev/null 2>&1
}

# --- (a) empty expansion of block and inline markers ---
echo "Test: empty token expands to nothing (block and inline)"
FIX="$TMP/fixture"
FIX_ADAPTERS="$TMP/adapters"
mkdir -p "$FIX/demo/commands" "$FIX_ADAPTERS/demo"
cat > "$FIX/demo/commands/cmd.md" <<'EOF'
# Demo

First paragraph line.
**Last line of the section.**
{harness:demo}
{/harness:demo}

Inline before{harness:demo-inline} after.
Trailing line.
EOF
cat > "$TMP/expected.md" <<'EOF'
# Demo

First paragraph line.
**Last line of the section.**

Inline before after.
Trailing line.
EOF
cat > "$FIX_ADAPTERS/demo/command-map.json" <<'EOF'
{
  "harness": "demo",
  "tokens": { "demo": "", "demo-inline": "" },
  "fallback_note": "> **Note:** FALLBACK on {harness}. {fallback_text}"
}
EOF
"$ADAPT" demo "$FIX" "$FIX_ADAPTERS" >/dev/null 2>&1
if cmp -s "$TMP/expected.md" "$FIX/demo/commands/cmd.md"; then
  pass "adapted output equals input without markers"
else
  fail "adapted output differs from expected"
  diff "$TMP/expected.md" "$FIX/demo/commands/cmd.md" || true
fi
assert_not_contains "no fallback note" "FALLBACK" "$FIX/demo/commands/cmd.md"

# --- (a2) non-empty and missing tokens expand as before this feature ---
# Golden output produced by the pre-feature adapter (jq -r token extraction),
# so a whitespace change in token extraction is caught for every harness.
echo "Test: non-empty block, inline and missing tokens expand as before"
FIX2="$TMP/fixture2"
FIX2_ADAPTERS="$TMP/adapters2"
mkdir -p "$FIX2/demo/commands" "$FIX2_ADAPTERS/demo"
cat > "$FIX2/demo/commands/cmd.md" <<'EOF'
# Demo

Before the block.
{harness:demo-block}
neutral fallback text
{/harness:demo-block}
After the block.

Inline before {harness:demo-inline} after.
{harness:demo-missing}
neutral text for a missing token
{/harness:demo-missing}
Trailing line.
EOF
cat > "$FIX2_ADAPTERS/demo/command-map.json" <<'EOF'
{
  "harness": "demo",
  "tokens": { "demo-block": "Line one.\n\n- item with `code`\n- item two", "demo-inline": "**inline value**" },
  "fallback_note": "> **Note:** FALLBACK on {harness}. {fallback_text}"
}
EOF
cat > "$TMP/expected2.md" <<'EOF'
# Demo

Before the block.
Line one.

- item with `code`
- item two
After the block.

Inline before **inline value** after.
> **Note:** FALLBACK on demo. This feature requires harness-specific support.
Trailing line.
EOF
"$ADAPT" demo "$FIX2" "$FIX2_ADAPTERS" >/dev/null 2>&1
if cmp -s "$TMP/expected2.md" "$FIX2/demo/commands/cmd.md"; then
  pass "adapted output equals the pre-feature golden output"
else
  fail "adapted output differs from the pre-feature golden output"
  diff "$TMP/expected2.md" "$FIX2/demo/commands/cmd.md" || true
fi

# --- (b) Claude adaptation is unchanged by the ship-progress marker ---
echo "Test: Claude adaptation ignores the ship-progress marker"
adapt_copy claude "$EXTENSIONS" "$TMP/claude-with"
cp -R "$EXTENSIONS" "$TMP/claude-src-without"
grep -vxF -e '{harness:ship-progress}' -e '{/harness:ship-progress}' \
  "$EXTENSIONS/$SHIP_REL" > "$TMP/claude-src-without/$SHIP_REL"
adapt_copy claude "$TMP/claude-src-without" "$TMP/claude-without"
rm -rf "$TMP/claude-src-without"
if diff -r "$TMP/claude-with" "$TMP/claude-without" >/dev/null; then
  pass "Claude adaptation identical with and without marker lines"
else
  fail "Claude adaptation differs"
  diff -r "$TMP/claude-with" "$TMP/claude-without" | head -20 || true
fi

# --- (c) Codex adaptation carries the banner and plan rule ---
echo "Test: Codex adaptation of the ship command"
adapt_copy codex "$EXTENSIONS" "$TMP/codex"
CODEX_SHIP="$TMP/codex/$SHIP_REL"
CODEX_SEC="$TMP/codex-section.md"
section "$CODEX_SHIP" "### Progress Reporting (Codex)" > "$CODEX_SEC"
if [ -s "$CODEX_SEC" ]; then pass "has Progress Reporting (Codex) subsection"; else fail "missing Progress Reporting (Codex) subsection"; fi
assert_contains "mentions progress command" '"$SHIP_STATE" progress' "$CODEX_SEC"
assert_contains "mentions BANNER" "BANNER" "$CODEX_SEC"
assert_contains "mentions PLAN" "PLAN" "$CODEX_SEC"
assert_contains "mentions update_plan" "update_plan" "$CODEX_SEC"
assert_contains "inline stage skill rule" 'do not call `update_plan`' "$CODEX_SEC"
assert_contains "pause before progress" '"$SHIP_STATE" pause' "$CODEX_SEC"
assert_contains "fail before progress" '"$SHIP_STATE" fail' "$CODEX_SEC"
assert_contains "PIPELINE_COMPLETE timing" "PIPELINE_COMPLETE" "$CODEX_SEC"
assert_not_contains "no raw marker" "{harness:ship-progress}" "$CODEX_SHIP"
assert_not_contains "no raw closing marker" "{/harness:ship-progress}" "$CODEX_SHIP"

# spec-kit emits skills during extension installation, before setup adapts
# the command sources. Adapt the emitted copy that Codex actually reads.
echo "Test: Codex generated skill adaptation"
SKILLS="$TMP/skills"
mkdir -p "$SKILLS/speckit-spex-ship"
cp "$EXTENSIONS/$SHIP_REL" "$SKILLS/speckit-spex-ship/SKILL.md"
mkdir -p "$SKILLS/unrelated"
printf '%s' '# User skill without a trailing newline' > "$SKILLS/unrelated/SKILL.md"
cp "$SKILLS/unrelated/SKILL.md" "$TMP/unrelated-original"
chmod 444 "$SKILLS/unrelated/SKILL.md"
"$ADAPT" codex "$SKILLS" "$ADAPTERS" >/dev/null 2>&1
assert_contains "generated skill updates native progress" 'Call `update_plan`' "$SKILLS/speckit-spex-ship/SKILL.md"
assert_not_contains "generated skill has no raw markers" '{harness:' "$SKILLS/speckit-spex-ship/SKILL.md"
if cmp -s "$TMP/unrelated-original" "$SKILLS/unrelated/SKILL.md"; then
  pass "unrelated read-only skill is left untouched"
else
  fail "unrelated skill was changed"
fi
"$ADAPT" --dry-run codex "$SKILLS" "$ADAPTERS" > "$TMP/skill-diff" 2>/dev/null
if [ ! -s "$TMP/skill-diff" ]; then pass "generated skill adaptation is idempotent"; else fail "generated skill adaptation is not idempotent"; fi

# --- (d) OpenCode adaptation carries the banner rule only ---
echo "Test: OpenCode adaptation of the ship command"
adapt_copy opencode "$EXTENSIONS" "$TMP/opencode"
OC_SHIP="$TMP/opencode/$SHIP_REL"
OC_SEC="$TMP/opencode-section.md"
section "$OC_SHIP" "### Progress Reporting (OpenCode)" > "$OC_SEC"
if [ -s "$OC_SEC" ]; then pass "has Progress Reporting (OpenCode) subsection"; else fail "missing Progress Reporting (OpenCode) subsection"; fi
assert_contains "mentions progress command" '"$SHIP_STATE" progress' "$OC_SEC"
assert_contains "mentions BANNER" "BANNER" "$OC_SEC"
assert_contains "pause before progress" '"$SHIP_STATE" pause' "$OC_SEC"
assert_contains "fail before progress" '"$SHIP_STATE" fail' "$OC_SEC"
assert_not_contains "no update_plan" "update_plan" "$OC_SHIP"
assert_not_contains "no raw marker" "{harness:ship-progress}" "$OC_SHIP"

# OpenCode has no skill directories: spec-kit writes the commands as flat files
# next to the user's own ones.
echo "Test: OpenCode generated command adaptation"
FLAT="$TMP/opencode-commands"
mkdir -p "$FLAT"
cp "$EXTENSIONS/$SHIP_REL" "$FLAT/speckit.spex.ship.md"
printf '%s' 'About {harness:spawn-worker}, without a trailing newline' > "$FLAT/mine.md"
cp "$FLAT/mine.md" "$TMP/mine-original"
"$ADAPT" opencode "$FLAT" "$ADAPTERS" >/dev/null 2>&1
assert_contains "generated command has the OpenCode section" "### Progress Reporting (OpenCode)" "$FLAT/speckit.spex.ship.md"
assert_not_contains "generated command has no raw markers" '{harness:' "$FLAT/speckit.spex.ship.md"
if cmp -s "$TMP/mine-original" "$FLAT/mine.md"; then pass "the user's command is left untouched"; else fail "the user's command was changed"; fi

# Without a text the marker becomes a note that the feature is not supported.
# That is meant for one case only: Codex does not review its own work.
echo "Test: every marker of the commands has a text for every harness"
grep -rhoE '\{harness:[a-z][a-z0-9-]*\}' "$EXTENSIONS"/*/commands | sed 's/{harness://;s/}//' | sort -u > "$TMP/used-keys"
for name in claude codex opencode; do
  jq -r '.tokens | keys[]' "$ADAPTERS/$name/command-map.json" | sort -u > "$TMP/known-keys"
  missing=$(comm -23 "$TMP/used-keys" "$TMP/known-keys" | tr '\n' ' ')
  [ "$name" != codex ] || missing="${missing%codex-review-tool }"
  if [ -z "$missing" ]; then pass "$name"; else fail "$name has no text for: $missing"; fi
done

# --- (e) The expanded sections stay byte-identical (spec 063 FR-024) ---
# The fixtures hold the sections as they were before the common text moved to
# shared-fragments.json. After a wanted change of the text, record them again:
#   section <adapted ship command> "### Progress Reporting (Codex)" > codex.md
echo "Test: the expanded progress sections equal the recorded ones"
for name in codex opencode; do
  sec="$CODEX_SEC"
  [ "$name" = codex ] || sec="$OC_SEC"
  if cmp -s "$SCRIPT_DIR/fixtures/ship-progress/$name.md" "$sec"; then
    pass "$name section unchanged"
  else
    fail "$name section differs"
    diff "$SCRIPT_DIR/fixtures/ship-progress/$name.md" "$sec" | head -10 || true
  fi
done

# --- (f) Shared fragments ---
echo "Test: shared fragments"
FIX3="$TMP/fixture3"
FIX3_ADAPTERS="$TMP/adapters3"
mkdir -p "$FIX3/demo/commands" "$FIX3_ADAPTERS/demo" "$FIX3_ADAPTERS/other"
printf 'A {harness:x} B\n' > "$TMP/shared-source.md"
printf '{"harness":"demo","tokens":{"x":"[demo {shared:one} and {shared:two}]"}}\n' > "$FIX3_ADAPTERS/demo/command-map.json"
printf '{"harness":"other","tokens":{"x":"[other {shared:one}]"}}\n' > "$FIX3_ADAPTERS/other/command-map.json"
shared_run() { # <harness>: adapts a fresh copy, sets RC and ERR
  cp "$TMP/shared-source.md" "$FIX3/demo/commands/cmd.md"
  RC=0
  ERR=$("$ADAPT" "$1" "$FIX3" "$FIX3_ADAPTERS" 2>&1 >/dev/null) || RC=$?
}
expect_text() { # <description> <expected>
  if [ "$(cat "$FIX3/demo/commands/cmd.md")" = "$2" ]; then pass "$1"; else fail "$1 (got '$(cat "$FIX3/demo/commands/cmd.md")')"; fi
}
printf '%s\n' '{"fragments":{"one":"1 \\ & {shared:two}","two":"line\nline"}}' > "$FIX3_ADAPTERS/shared-fragments.json"
shared_run demo
expect_text "expands, keeps special characters, does not nest" "$(printf 'A [demo 1 \\ & {shared:two} and line\nline] B')"
printf '%s\n' '{"fragments":{"one":"new","two":"2"}}' > "$FIX3_ADAPTERS/shared-fragments.json"
shared_run demo
expect_text "one edit changes the first harness" "A [demo new and 2] B"
shared_run other
expect_text "and the second harness" "A [other new] B"
printf '%s\n' '{"fragments":{"one":"new"}}' > "$FIX3_ADAPTERS/shared-fragments.json"
shared_run demo
if [ "$RC" -ne 0 ]; then pass "an unknown fragment is an error"; else fail "an unknown fragment is an error"; fi
case "$ERR" in *"Unknown shared fragment"*two*) pass "the error names it" ;; *) fail "the error names it (got '$ERR')" ;; esac
expect_text "and nothing is changed" "A {harness:x} B"
printf 'not json' > "$FIX3_ADAPTERS/shared-fragments.json"
shared_run demo
if [ "$RC" -ne 0 ]; then pass "a damaged file is an error"; else fail "a damaged file is an error"; fi
rm "$FIX3_ADAPTERS/shared-fragments.json"
printf '{"harness":"demo","tokens":{"x":"plain"}}\n' > "$FIX3_ADAPTERS/demo/command-map.json"
shared_run demo
expect_text "adapters without the file still work" "A plain B"

echo ""
echo "Results: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
