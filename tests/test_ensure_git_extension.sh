#!/usr/bin/env bash
# Tests for spex/scripts/spex-ensure-git-extension.sh with the real specify CLI:
# setup repairs a git extension whose registration is lost, and keeps what the
# user chose. The refusal without a git extension is in
# test_init_worktrees_git.sh.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
ENSURE="$REPO_ROOT/spex/scripts/spex-ensure-git-extension.sh"

PASS=0
FAIL=0
WORK=$(mktemp -d) || exit 1
WORK=$(cd "$WORK" && pwd -P)
[ -n "$WORK" ] && [ "$WORK" != "$(pwd -P)" ] || { echo "cannot create a temporary directory" >&2; exit 1; }
trap 'rm -rf "$WORK"' EXIT

# Nothing may read or write the developer's home or git configuration.
export HOME="$WORK/home" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME"

assert_eq() {
  if [ "$2" = "$3" ]; then echo "  PASS: $1"; PASS=$((PASS + 1)); else
    echo "  FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL + 1))
  fi
}
assert_has() {
  if printf '%s' "$2" | grep -qF -- "$3"; then echo "  PASS: $1"; PASS=$((PASS + 1)); else
    echo "  FAIL: $1 (missing '$3' in: $2)"; FAIL=$((FAIL + 1))
  fi
}

REGISTRY=.specify/extensions/.registry
HOOKS=.specify/extensions.yml

# One project with the git extension, copied for every test.
mkdir "$WORK/base"
(
  cd "$WORK/base"
  git init -q
  specify init --here --integration claude --script sh --force --ignore-agent-tools
  specify extension add git
) > "$WORK/base.log" 2>&1 || { cat "$WORK/base.log" >&2; exit 1; }

# project: a fresh copy of the base project becomes the current directory
project() {
  rm -rf "$WORK/project"
  cp -R "$WORK/base" "$WORK/project"
  cd "$WORK/project"
}

# ensure <selection>: sets RC and OUT
ensure() {
  RC=0
  OUT=$(sh "$ENSURE" "$1" 2>&1) || RC=$?
}

# hook_of <event>: the git extension's hook of an event with its enabled state
hook_of() {
  yq -r "(.hooks.$1 // [])[] | select(.extension == \"git\") | .command + \" \" + (.enabled | tostring)" "$HOOKS" 2>/dev/null || true
}
hook_count() { yq -r '[(.hooks // {})[][] | select(.extension == "git")] | length' "$HOOKS" 2>/dev/null || echo 0; }
git_state() { jq -r '.extensions.git | if . == null then "absent" else (.enabled | tostring) end' "$REGISTRY"; }

ALL_HOOKS=$(cd "$WORK/base" && hook_count)
assert_eq "precondition: the base project creates a branch for a new feature" \
  "speckit.git.feature true" "$(cd "$WORK/base" && hook_of before_specify)"

for selection in spex,spex-gates,spex-worktrees spex,spex-gates; do
  echo "Test: [$selection] lost hooks of the git extension are restored"
  project
  sed 's/^branch_numbering:.*/branch_numbering: timestamp/' .specify/extensions/git/git-config.yml > "$WORK/mine.yml"
  cp "$WORK/mine.yml" .specify/extensions/git/git-config.yml
  rm "$HOOKS"
  ensure "$selection"
  assert_eq "exit code 0" "0" "$RC"
  assert_eq "every hook is back" "$ALL_HOOKS" "$(hook_count)"
  assert_eq "a new feature gets its branch" "speckit.git.feature true" "$(hook_of before_specify)"
  assert_has "setup says so" "$OUT" "NOTE: restored the hooks of the git extension"
  assert_eq "the settings are kept" "same" "$(cmp -s "$WORK/mine.yml" .specify/extensions/git/git-config.yml && echo same || echo different)"
done

echo "Test: a project that an earlier setup left without the git hooks is repaired"
project
printf 'installed:\n- spex\nsettings:\n  auto_execute_hooks: false\nhooks:\n  before_specify:\n  - extension: spex\n    command: speckit.spex.flow-state\n    enabled: false\n' > "$HOOKS"
ensure spex,spex-worktrees
assert_eq "exit code 0" "0" "$RC"
assert_eq "every hook is back" "$ALL_HOOKS" "$(hook_count)"
assert_eq "the hook of another extension stays off" "false" "$(yq '.hooks.before_specify[] | select(.extension == "spex") | .enabled' "$HOOKS")"
assert_eq "the hook settings stay" "false" "$(yq '.settings.auto_execute_hooks' "$HOOKS")"

echo "Test: an extensions.yml that is not valid YAML counts as lost and is kept as a copy"
project
printf 'broken: [\n' >> "$HOOKS"
cp "$HOOKS" "$WORK/broken.yml"
ensure spex,spex-worktrees
assert_eq "exit code 0" "0" "$RC"
assert_eq "every hook is back" "$ALL_HOOKS" "$(hook_count)"
assert_eq "the old file is kept" "same" "$(cmp -s "$WORK/broken.yml" "$HOOKS.broken" && echo same || echo different)"
assert_has "setup names the copy" "$OUT" "$HOOKS.broken"

echo "Test: an intact setup is left alone"
project
BEFORE=$(cat "$HOOKS" "$REGISTRY" | cksum)
ensure spex,spex-worktrees
assert_eq "exit code 0" "0" "$RC"
assert_eq "no output" "" "$OUT"
assert_eq "nothing changed" "$BEFORE" "$(cat "$HOOKS" "$REGISTRY" | cksum)"

echo "Test: hooks that the user switched off or removed stay that way"
project
yq -i '(.hooks[][] | select(.command == "speckit.git.feature")).enabled = false' "$HOOKS"
BEFORE=$(cksum < "$HOOKS")
ensure spex,spex-worktrees
assert_eq "one hook off: unchanged" "$BEFORE" "$(cksum < "$HOOKS")"
yq -i '.hooks[][].enabled = false' "$HOOKS"
BEFORE=$(cksum < "$HOOKS")
ensure spex,spex-worktrees
assert_eq "all hooks off: unchanged" "$BEFORE" "$(cksum < "$HOOKS")"
yq -i 'del(.hooks[][])' "$HOOKS"
BEFORE=$(cksum < "$HOOKS")
ensure spex,spex-worktrees
assert_eq "all entries removed, git still listed: unchanged" "$BEFORE" "$(cksum < "$HOOKS")"

echo "Test: a git extension that is switched off or not installed stays so without spex-worktrees"
project
specify extension disable git >/dev/null
rm "$HOOKS"
ensure spex,spex-gates
assert_eq "exit code 0" "0" "$RC"
assert_eq "still disabled" "false" "$(git_state)"
assert_eq "no hooks were added" "0" "$(hook_count)"
project
echo y | specify extension remove git >/dev/null
rm "$HOOKS"
ensure spex,spex-gates
assert_eq "not installed: exit code 0" "0" "$RC"
assert_eq "still not installed" "absent" "$(git_state)"

echo "Test: with spex-worktrees, a disabled git extension without its hooks gets both back"
project
specify extension disable git >/dev/null
rm "$HOOKS"
ensure spex,spex-worktrees
assert_eq "exit code 0" "0" "$RC"
assert_eq "enabled" "true" "$(git_state)"
assert_eq "a new feature gets its branch" "speckit.git.feature true" "$(hook_of before_specify)"

CONFIG=.specify/extensions/git/git-config.yml
SAVED=.specify/.git-config.saved.yml
same() { cmp -s "$1" "$2" && echo same || echo different; }
exists() { [ -e "$1" ] && echo yes || echo no; }
# customize: a project with changed settings and one hook switched off
customize() {
  project
  cp "$WORK/mine.yml" "$CONFIG"
  yq -i '(.hooks[][] | select(.command == "speckit.git.commit")).enabled = false' "$HOOKS"
}

for damage in lost "not valid JSON"; do
  echo "Test: the choices of the user survive when the registry is $damage"
  customize
  cp "$HOOKS" "$WORK/hooks.yml"
  if [ "$damage" = lost ]; then rm "$REGISTRY"; else echo '{' > "$REGISTRY"; fi
  ensure spex,spex-worktrees
  assert_eq "exit code 0" "0" "$RC"
  assert_eq "git is registered again" "true" "$(git_state)"
  assert_eq "the settings are kept" "same" "$(same "$WORK/mine.yml" "$CONFIG")"
  assert_eq "the hooks that were off stay off" "same" "$(same "$WORK/hooks.yml" "$HOOKS")"
  assert_eq "no saved copy is left" "no" "$(exists "$SAVED")"
done

echo "Test: the settings survive when the registry and the hooks are lost"
customize
rm "$REGISTRY" "$HOOKS"
ensure spex,spex-worktrees
assert_eq "exit code 0" "0" "$RC"
assert_eq "the settings are kept" "same" "$(same "$WORK/mine.yml" "$CONFIG")"
assert_eq "a new feature gets its branch" "speckit.git.feature true" "$(hook_of before_specify)"

echo "Test: without a registry, hooks that are all off mean a disabled extension"
project
specify extension disable git >/dev/null
rm "$REGISTRY"
ensure spex,spex-gates
assert_eq "not needed: the hooks stay off" "speckit.git.feature false" "$(hook_of before_specify)"
ensure spex,spex-worktrees
assert_eq "needed by spex-worktrees: they are on" "speckit.git.feature true" "$(hook_of before_specify)"

project
yq -i 'del(.hooks[][])' "$HOOKS"
rm "$REGISTRY"
ensure spex,spex-worktrees
assert_eq "entries that the user deleted do not come back" "0" "$(hook_count)"

echo "Test: an interrupted run gives the settings back later"
project
cp "$WORK/mine.yml" "$SAVED"
ensure spex,spex-worktrees
assert_eq "exit code 0" "0" "$RC"
assert_eq "the settings are back" "same" "$(same "$WORK/mine.yml" "$CONFIG")"
assert_eq "no saved copy is left" "no" "$(exists "$SAVED")"

echo "Test: settings that cannot be saved stop the setup before it changes them"
customize
rm "$REGISTRY"
mkdir "$SAVED"
ensure spex,spex-worktrees
assert_eq "exit code 1" "1" "$RC"
assert_has "names the file" "$OUT" "ERROR: cannot save $CONFIG"
assert_eq "the settings are untouched" "same" "$(same "$WORK/mine.yml" "$CONFIG")"
assert_eq "git was not added" "no" "$(exists "$REGISTRY")"

echo "Test: a git extension that cannot be added keeps its settings and hooks"
customize
cp "$HOOKS" "$WORK/hooks.yml"
rm "$REGISTRY"
mkdir -p "$WORK/bin"
printf '#!/bin/sh\n[ "$2" = add ] || exit 1\nrm -rf .specify/extensions/git .specify/extensions.yml\nexit 1\n' > "$WORK/bin/specify"
chmod +x "$WORK/bin/specify"
RC=0
OUT=$(PATH="$WORK/bin:$PATH" sh "$ENSURE" spex,spex-worktrees 2>&1) || RC=$?
assert_eq "exit code 1" "1" "$RC"
assert_has "refused" "$OUT" "ERROR: spex-worktrees requires the spec-kit git extension"
assert_eq "the settings are kept" "same" "$(same "$WORK/mine.yml" "$CONFIG")"
assert_eq "the hooks are kept" "same" "$(same "$WORK/hooks.yml" "$HOOKS")"

echo "Test: lost files of a registered git extension are installed again"
customize
cp "$HOOKS" "$WORK/hooks.yml"
rm -rf .specify/extensions/git
ensure spex,spex-gates
assert_eq "exit code 0" "0" "$RC"
assert_eq "the script that creates the branch is back" "yes" "$(exists .specify/extensions/git/scripts/bash/create-new-feature-branch.sh)"
assert_eq "the hooks that were off stay off" "same" "$(same "$WORK/hooks.yml" "$HOOKS")"
assert_has "setup says that the settings are gone" "$OUT" \
  "NOTE: reinstalled the git extension, whose files were missing; its settings are back to the defaults"
yq -i '.hooks[][].enabled = false' "$HOOKS"
cp "$HOOKS" "$WORK/hooks.yml"
rm -rf .specify/extensions/git
ensure spex,spex-worktrees
assert_eq "all hooks off in an enabled extension: they stay off" "same" "$(same "$WORK/hooks.yml" "$HOOKS")"
customize
rm .specify/extensions/git/extension.yml
ensure spex,spex-worktrees
assert_eq "only some files lost: exit code 0" "0" "$RC"
assert_eq "the manifest is back" "yes" "$(exists .specify/extensions/git/extension.yml)"
assert_eq "the settings are kept" "same" "$(same "$WORK/mine.yml" "$CONFIG")"
assert_has "setup says so" "$OUT" "NOTE: reinstalled the git extension, whose files were missing; its settings are kept"
project
rm -rf .specify/extensions/git "$HOOKS"
ensure spex,spex-worktrees
assert_eq "files and hooks lost: the manifest is back" "yes" "$(exists .specify/extensions/git/extension.yml)"
assert_eq "a new feature gets its branch" "speckit.git.feature true" "$(hook_of before_specify)"

echo "Test: lost files of a disabled git extension"
project
specify extension disable git >/dev/null
rm -rf .specify/extensions/git
ensure spex,spex-gates
assert_eq "not needed: nothing is installed" "no" "$(exists .specify/extensions/git)"
assert_eq "still disabled" "false" "$(git_state)"
ensure spex,spex-worktrees
assert_eq "needed by spex-worktrees: exit code 0" "0" "$RC"
assert_eq "enabled" "true" "$(git_state)"
assert_eq "the manifest is back" "yes" "$(exists .specify/extensions/git/extension.yml)"
assert_eq "a new feature gets its branch" "speckit.git.feature true" "$(hook_of before_specify)"

echo "Test: files that cannot be installed again are an error"
project
rm -rf .specify/extensions/git
printf '#!/bin/sh\necho "stub: no git extension here"\nexit 1\n' > "$WORK/bin/specify"
RC=0
OUT=$(PATH="$WORK/bin:$PATH" sh "$ENSURE" spex,spex-gates 2>&1) || RC=$?
assert_eq "exit code 1" "1" "$RC"
assert_has "names the problem" "$OUT" "ERROR: the files of the git extension are missing from .specify/extensions/git"
assert_has "names the cause" "$OUT" "stub: no git extension here"

echo "Test: hooks that cannot be restored are an error"
project
rm "$HOOKS"
mkdir -p "$WORK/bin"
printf '#!/bin/sh\necho "stub: no git extension here"\nexit 1\n' > "$WORK/bin/specify"
chmod +x "$WORK/bin/specify"
RC=0
OUT=$(PATH="$WORK/bin:$PATH" sh "$ENSURE" spex,spex-gates 2>&1) || RC=$?
assert_eq "exit code 1" "1" "$RC"
assert_has "names the problem" "$OUT" "ERROR: the hooks of the git extension are missing from .specify/extensions.yml"
assert_has "names the cause" "$OUT" "stub: no git extension here"
assert_has "names a fix" "$OUT" "specify extension add git --force"

echo ""
echo "Results: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
