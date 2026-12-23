#!/usr/bin/env bash
# Tests for spex/scripts/spex-extension-config.sh: the settings of every spex
# extension survive a reinstall. The spex-detach cases are in
# test_detach_config_preserve.sh.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SCRIPT="$REPO_ROOT/spex/scripts/spex-extension-config.sh"
TEMPLATES="$REPO_ROOT/spex/extensions"

PASS=0
FAIL=0
WORK=""

cleanup() {
  [ -z "$WORK" ] || [ ! -d "$WORK" ] || { chmod -R u+w "$WORK" 2>/dev/null || true; rm -rf "$WORK"; }
  WORK=""
}
trap cleanup EXIT

assert_eq() {
  if [ "$2" = "$3" ]; then echo "  PASS: $1"; PASS=$((PASS + 1)); else
    echo "  FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL + 1))
  fi
}

EXT=.specify/extensions
CORE="$EXT/spex/spex-config.yml"
REVIEW="$EXT/spex-deep-review/deep-review-config.yml"

# What `specify extension remove` and `add` do: everything goes, then the new
# extension arrives, with its template as the configuration when it has one.
reinstall() {
  local id name
  for id in spex spex-worktrees spex-deep-review spex-teams spex-collab spex-detach; do
    rm -rf "${EXT:?}/$id"
    mkdir -p "$EXT/$id"
    touch "$EXT/$id/extension.yml"
    [ -f "$TEMPLATES/$id/config-template.yml" ] || continue
    name="${id#spex-}-config.yml"
    [ "$id" != spex-detach ] || name=spex-detach-config.yml
    cp "$TEMPLATES/$id/config-template.yml" "$EXT/$id/config-template.yml"
    cp "$TEMPLATES/$id/config-template.yml" "$EXT/$id/$name"
  done
}

project() {
  cleanup
  WORK=$(mktemp -d)
  cd "$WORK"
  mkdir -p .specify
  reinstall
}

hash_of() { shasum "$1" | cut -d' ' -f1; }
# spex-detach is saved in any case (see the header of the script), so leave it out
saved_files() { find .specify -maxdepth 1 -name '.spex-*' ! -name '.spex-detach-*' | sort | tr '\n' ' '; }

echo "=== Test: settings with the value false survive a reinstall ==="
project
printf 'implement:\n  test_between_tasks: false # too slow here\n' > "$CORE"
sed 's/codex: true/codex: false/' "$TEMPLATES/spex-deep-review/config-template.yml" > "$REVIEW"
printf 'worktrees:\n  base_path: ".."\n' > "$EXT/spex-worktrees/worktree-config.yml"
printf 'labels:\n  enabled: false\n' > "$EXT/spex-collab/collab-config.yml"
printf 'mine: true\n' > "$EXT/spex-teams/teams-config.yml"
FILES="$CORE $REVIEW $EXT/spex-worktrees/worktree-config.yml $EXT/spex-collab/collab-config.yml $EXT/spex-teams/teams-config.yml"
BEFORE=$(for f in $FILES; do hash_of "$f"; done)
RC=0; sh "$SCRIPT" save || RC=$?
assert_eq "save exits 0" 0 "$RC"
reinstall
assert_eq "the reinstall lost codex: false" 0 "$(grep -c 'codex: false' "$REVIEW" || true)"
RC=0; sh "$SCRIPT" restore || RC=$?
assert_eq "restore exits 0" 0 "$RC"
assert_eq "all five files are byte-identical" "$BEFORE" "$(for f in $FILES; do hash_of "$f"; done)"
assert_eq "no saved copy is left" "" "$(saved_files)"

echo "=== Test: restore of one extension leaves the others waiting ==="
project
printf 'implement:\n  test_between_tasks: false\n' > "$CORE"
printf 'external_tools:\n  copilot: false\n  codex: false\n' > "$REVIEW"
sh "$SCRIPT" save
reinstall
sh "$SCRIPT" restore spex
assert_eq "spex is restored" 1 "$(grep -c 'test_between_tasks: false' "$CORE")"
assert_eq "deep review still waits" 0 "$(sh "$SCRIPT" pending >/dev/null; echo $?)"
sh "$SCRIPT" restore spex-deep-review
assert_eq "deep review is restored" 1 "$(grep -c 'codex: false' "$REVIEW")"
sh "$SCRIPT" restore spex-detach
assert_eq "nothing is pending" 1 "$(sh "$SCRIPT" pending >/dev/null; echo $?)"

echo "=== Test: untouched defaults follow a new template ==="
project
# An older spex version: another template, and a configuration equal to it
printf 'external_tools:\n  copilot: true\n' > "$EXT/spex-deep-review/config-template.yml"
cp "$EXT/spex-deep-review/config-template.yml" "$REVIEW"
sh "$SCRIPT" save
assert_eq "an unedited configuration is not saved" "" "$(saved_files)"
reinstall
sh "$SCRIPT" restore
assert_eq "the new template is used" "$(hash_of "$TEMPLATES/spex-deep-review/config-template.yml")" "$(hash_of "$REVIEW")"

echo "=== Test: a run that stopped before the restore does not lose the settings ==="
project
printf 'external_tools:\n  codex: false\n' > "$REVIEW"
USER_HASH=$(hash_of "$REVIEW")
sh "$SCRIPT" save
reinstall
ERR=$(sh "$SCRIPT" save 2>&1)
assert_eq "the next save says that it keeps the copy" 1 "$(printf '%s\n' "$ERR" | grep -c 'saved by an earlier run' || true)"
reinstall
sh "$SCRIPT" restore
assert_eq "the settings are back" "$USER_HASH" "$(hash_of "$REVIEW")"

echo "=== Test: discard-unchanged after a refused setup ==="
project
printf 'external_tools:\n  codex: false\n' > "$REVIEW"
sh "$SCRIPT" save
sh "$SCRIPT" discard-unchanged
assert_eq "the copy is gone" "" "$(saved_files)"
assert_eq "the configuration stays" 1 "$(grep -c 'codex: false' "$REVIEW")"

echo "=== Test: a file that cannot be saved stops the setup and leaves no copies ==="
if [ "$(id -u)" = 0 ]; then
  echo "  SKIP: running as root"
else
  project
  printf 'implement:\n  test_between_tasks: false\n' > "$CORE"
  printf 'external_tools:\n  codex: false\n' > "$REVIEW"
  chmod 000 "$REVIEW"
  RC=0; ERR=$(sh "$SCRIPT" save 2>&1) || RC=$?
  chmod 644 "$REVIEW"
  assert_eq "save exits 1" 1 "$RC"
  assert_eq "the error names the file" 1 "$(printf '%s\n' "$ERR" | grep -cF "ERROR: cannot save $REVIEW" || true)"
  assert_eq "the copy of the other file is dropped" "" "$(saved_files)"
fi

echo "=== Test: usage errors ==="
project
for args in "" "unknown" "save spex-gates" "save ../x"; do
  RC=0
  # shellcheck disable=SC2086
  sh "$SCRIPT" $args >/dev/null 2>&1 || RC=$?
  assert_eq "'$args' exits 2" 2 "$RC"
done

echo ""
echo "Results: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
