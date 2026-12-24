#!/usr/bin/env bash
# Tests that setup and refresh keep every installed agent harness working.
#
# Uses the real `specify` CLI, because the bugs covered here come from how it
# renders extension skills: `extension remove` deletes them for every agent,
# `extension add` renders them again only for the default agent, and neither
# replaces the {harness:...} markers. The scenarios are independent and run in
# parallel, each in its own project.
set -euo pipefail

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
# The harness running this test must not influence the result.
unset CLAUDECODE CLAUDE_PROJECT_DIR CODEX_SESSION_ID SPEX_SOURCE

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
SRC="$REPO_ROOT/spex"
INIT="$SRC/scripts/spex-init.sh"
BOOTSTRAP="$SRC/codex/skills/cc-spex-init/scripts/bootstrap.sh"

command -v specify >/dev/null 2>&1 || { echo "SKIP: specify CLI not installed"; exit 0; }

RAW="$(mktemp -d "${TMPDIR:-/tmp}/spex-multi-harness.XXXXXX")" || exit 1
SCRATCH="$(cd "$RAW" && pwd -P)" || exit 1
[ -n "$SCRATCH" ] && [ "$SCRATCH" != "$(pwd -P)" ] || { echo "cannot create a temporary directory" >&2; exit 1; }
trap 'rm -rf -- "$SCRATCH"' EXIT
# No network: check_update returns early when curl fails.
mkdir -p "$SCRATCH/bin"
printf '#!/bin/sh\nexit 7\n' > "$SCRATCH/bin/curl"
chmod +x "$SCRATCH/bin/curl"
export PATH="$SCRATCH/bin:$PATH"

FAILED=0
check() { # check <description> <command...>
  local desc="$1"; shift
  if "$@"; then echo "  PASS: $desc"; else echo "  FAIL: $desc"; FAILED=1; fi
}

# has_skills <skills-dir>: core and enabled spex skills are there.
has_skills() {
  local s
  for s in speckit-plan speckit-spex-ship speckit-spex-gates-review-code \
    speckit-spex-worktrees-manage speckit-spex-deep-review-run speckit-git-feature; do
    [ -f "$1/$s/SKILL.md" ] || { echo "    missing: $1/$s/SKILL.md"; return 1; }
  done
}
# no_markers <dir>: no unresolved markers (follows spec-kit's dev symlinks).
no_markers() {
  local hits
  hits="$(find -L "$1" -name '*.md' -type f -exec grep -lE '\{/?harness:' {} + || true)"
  [ -z "$hits" ] || { echo "    unresolved markers:"; printf '%s\n' "$hits" | head -5 | sed 's/^/      /'; return 1; }
}
# ship_is <skills-dir> <claude|codex>: the ship skill carries that harness's text.
ship_is() {
  local codex=no
  grep -qF 'Call `update_plan`' "$1/speckit-spex-ship/SKILL.md" && codex=yes
  if [ "$2" = codex ]; then [ "$codex" = yes ]; else [ "$codex" = no ]; fi
}
default_is() { [ "$(jq -r .default_integration .specify/integration.json)" = "$1" ]; }
declared_is() { [ "$(jq -r .harness .specify/spex.json)" = "$1" ]; }
output_has() { printf '%s' "$OUT" | grep -F -- "$1" >/dev/null || { echo "    output:"; printf '%s\n' "$OUT" | tail -20 | sed 's/^/      /'; return 1; }; }
no_skills() { ! ls "$1"/speckit-* >/dev/null 2>&1; }

both_ok() { # both_ok <default harness>
  check "Codex has its skills" has_skills .agents/skills
  check "Claude has its skills" has_skills .claude/skills
  check "Codex skills have no markers" no_markers .agents/skills
  check "Claude skills have no markers" no_markers .claude/skills
  check "Codex ship skill is the Codex version" ship_is .agents/skills codex
  check "Claude ship skill is the Claude version" ship_is .claude/skills claude
  check "default integration is $1" default_is "$1"
  check "declared harness is $1" declared_is "$1"
}

codex_setup() { sh "$BOOTSTRAP" >setup.log 2>&1 || { cat setup.log; return 1; }; }
claude_setup() {
  SPEX_SOURCE="$SRC" specify workflow run "$SRC/setup.yml" \
    -i integration=claude -i extensions=recommended -i security=safe >setup.log 2>&1 || { cat setup.log; return 1; }
}
opencode_setup() {
  SPEX_SOURCE="$SRC" specify workflow run "$SRC/setup.yml" \
    -i integration=opencode -i extensions=recommended -i security=safe >setup.log 2>&1 || { cat setup.log; return 1; }
}
# as_claude [flag]: spex-init.sh as /spex:init runs it. Sets RC and OUT.
as_claude() { RC=0; OUT="$(CLAUDECODE=1 bash "$INIT" "$@" 2>&1)" || RC=$?; }

scenario_codex_then_claude_refresh() {
  codex_setup
  printf '\n# My own guidance\n' >> AGENTS.md
  cp AGENTS.md agents.before
  as_claude --refresh
  check "refresh asks for a restart (exit 3)" [ "$RC" = 3 ]
  both_ok codex
  check "reports that the project stays on Codex" output_has "Harnesses: codex (default), claude"
  check "AGENTS.md is untouched" cmp -s AGENTS.md agents.before
  as_claude --refresh
  check "second refresh exits 3" [ "$RC" = 3 ]
  both_ok codex
}

# A project already damaged by an earlier refresh: declared for Codex, both
# integrations installed, Claude as the default, Codex spex skills gone.
scenario_repairs_damaged_project() {
  codex_setup
  specify init --here --integration claude --script sh --force >/dev/null 2>&1
  rm -rf .agents/skills/speckit-spex-*
  as_claude --refresh
  check "refresh exits 3" [ "$RC" = 3 ]
  both_ok codex
}

scenario_codex_then_claude_init() {
  codex_setup
  as_claude
  check "init succeeds" [ "$RC" = 0 ]
  both_ok codex
  check "reports both harnesses" output_has "Harnesses: codex (default), claude"
  check "Claude status line is configured" jq -e .statusLine.command .claude/settings.local.json
  # Step 2 of the init skill: a changed selection reaches both harnesses.
  sh "$SRC/scripts/spex-apply-extensions.sh" spex,spex-gates,spex-worktrees,spex-deep-review,spex-collab >/dev/null 2>&1
  sh "$SRC/scripts/spex-harnesses.sh" render >/dev/null 2>&1
  check "Codex gets a newly enabled extension" test -f .agents/skills/speckit-spex-collab-revise/SKILL.md
  check "Claude gets a newly enabled extension" test -f .claude/skills/speckit-spex-collab-revise/SKILL.md
  both_ok codex
}

scenario_claude_then_codex_setup() {
  claude_setup
  codex_setup
  both_ok codex
}

scenario_claude_only() {
  claude_setup
  as_claude --refresh
  check "refresh exits 3" [ "$RC" = 3 ]
  check "Claude has its skills" has_skills .claude/skills
  check "Claude skills have no markers" no_markers .claude/skills
  check "Codex is not added" no_skills .agents/skills
  check "default integration is claude" default_is claude
}

scenario_codex_only() {
  codex_setup
  codex_setup
  check "Codex has its skills" has_skills .agents/skills
  check "Codex skills have no markers" no_markers .agents/skills
  check "Claude is not added" no_skills .claude/skills
  # A new worktree is ready for a Codex session of its own.
  git -c user.name=Test -c user.email=test@example.invalid commit -q --allow-empty -m initial
  .specify/extensions/spex-worktrees/scripts/spex-worktree.sh prepare --short-name demo > prepare.log 2>&1 || cat prepare.log
  local worktree
  worktree="$(sed -n '1s/.* path=\([^ ]*\).*/\1/p' prepare.log)"
  check "a new worktree is prepared" [ -n "$worktree" ]
  check "the worktree has the Codex skills" has_skills "$worktree/.agents/skills"
  check "the worktree has the Codex text" ship_is "$worktree/.agents/skills" codex
}

opencode_commands_ok() {
  check "OpenCode has the ship command" test -f .opencode/commands/speckit.spex.ship.md
  check "OpenCode commands have no markers" no_markers .opencode/commands
  check "OpenCode ship command is the OpenCode version" \
    grep -qF 'Progress Reporting (OpenCode)' .opencode/commands/speckit.spex.ship.md
}

# OpenCode reads its commands from .opencode/commands and its guidance from
# AGENTS.md, which can already hold the project's own text.
scenario_opencode() {
  printf '# Team rules\n' > AGENTS.md
  opencode_setup
  check "setup keeps the project's guidance" [ "$(head -1 AGENTS.md)" = "# Team rules" ]
  check "setup adds the spex guidance" grep -q '^# spex: Spec-Driven' AGENTS.md
  opencode_commands_ok
  cp AGENTS.md agents.before
  RC=0; OUT="$(bash "$INIT" --refresh 2>&1)" || RC=$?
  check "refresh exits 3" [ "$RC" = 3 ]
  check "refresh leaves AGENTS.md as it is" cmp -s AGENTS.md agents.before
  opencode_commands_ok
}

scenario_codex_refresh_keeps_agents_md() {
  codex_setup
  printf '\n# My own guidance\n' >> AGENTS.md
  cp AGENTS.md agents.before
  RC=0; OUT="$(CODEX_SESSION_ID=test bash "$INIT" --refresh 2>&1)" || RC=$?
  check "refresh exits 3" [ "$RC" = 3 ]
  check "refresh leaves AGENTS.md as it is" cmp -s AGENTS.md agents.before
}

SCENARIOS="codex_then_claude_refresh repairs_damaged_project codex_then_claude_init claude_then_codex_setup claude_only codex_only opencode codex_refresh_keeps_agents_md"
for s in $SCENARIOS; do
  (
    mkdir -p "$SCRATCH/$s" && cd "$SCRATCH/$s" && git init -q .
    "scenario_$s"
    exit "$FAILED"
  ) > "$SCRATCH/$s.log" 2>&1 &
  printf '%s' "$!" > "$SCRATCH/$s.pid"
done

rc=0
for s in $SCENARIOS; do
  scenario_rc=0
  wait "$(cat "$SCRATCH/$s.pid")" || scenario_rc=$?
  echo "Test: $s"
  cat "$SCRATCH/$s.log"
  [ "$scenario_rc" = 0 ] || { echo "  FAILED: $s (exit $scenario_rc)"; rc=1; }
done
[ "$rc" = 0 ] && echo "All multi-harness tests passed"
exit "$rc"
