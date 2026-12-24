#!/bin/sh
# spex-harnesses.sh - Keep the spex setup of every agent harness in a project
# working side by side. Used by setup.yml, spex-init.sh and the init skill.
#
# Usage (from the project root):
#   spex-harnesses.sh [--primary <harness>] [--with-running] <list|init|render>
#
#   list    Print the project's harnesses, one per line, the primary one first.
#   init    Run `specify init` for each of them, the primary one last, so it
#           ends up as spec-kit's default integration.
#   render  Render the extension commands of every installed harness and replace
#           the {harness:...} markers with that harness's own text. Run it
#           after the extensions were installed, enabled or disabled.
#
#   --primary       Use this harness instead of resolving it.
#   --with-running  Also include the harness this script is running in, so
#                   /spex:init in a Codex project adds Claude next to Codex.
#
# The primary harness is, in this order: --primary, `harness` in
# .specify/spex.json (unless it is "auto"), spec-kit's default integration,
# the detected agent. Every other supported integration that spec-kit has
# installed in the project is kept.
#
# Why `render` is needed: `specify extension remove` deletes the extension's
# skills for every agent, but `specify extension add` and `enable` render them
# only for the default integration, and always with neutral markers.
#
# Messages go to stderr. Exit codes: 0 success, 1 the primary harness could
# not be set up, 2 usage error. A failing secondary harness is a WARNING.

set -u

SUPPORTED="claude codex opencode"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SOURCE_EXTENSIONS="$SCRIPT_DIR/../extensions"
ADAPTERS_DIR="$SCRIPT_DIR/adapters"
INTEGRATION_STATE=".specify/integration.json"
DECLARATION=".specify/spex.json"

usage() {
  echo "Usage: spex-harnesses.sh [--primary <harness>] [--with-running] <list|init|render>" >&2
  exit 2
}

is_supported() {
  case " $SUPPORTED " in *" $1 "*) [ -n "$1" ] ;; *) return 1 ;; esac
}

PRIMARY=""
WITH_RUNNING=false
ACTION=""
while [ $# -gt 0 ]; do
  case "$1" in
    --primary)
      [ $# -ge 2 ] || usage
      is_supported "$2" || { echo "ERROR: unknown harness '$2'" >&2; exit 2; }
      PRIMARY="$2"
      shift 2
      ;;
    --with-running) WITH_RUNNING=true; shift ;;
    list|init|render) [ -z "$ACTION" ] || usage; ACTION="$1"; shift ;;
    *) usage ;;
  esac
done
[ -n "$ACTION" ] || usage
command -v jq >/dev/null 2>&1 || { echo "ERROR: jq is required" >&2; exit 1; }

# The harness this process runs in; empty when the environment does not tell.
running_harness() {
  if [ -n "${CLAUDE_PROJECT_DIR:-}" ] || [ "${CLAUDECODE:-}" = "1" ]; then
    echo claude
  elif [ -n "${CODEX_SESSION_ID:-}" ]; then
    echo codex
  fi
}

installed_harnesses() {
  jq -r '(.installed_integrations // [])[]' "$INTEGRATION_STATE" 2>/dev/null || true
}

resolve_primary() {
  for candidate in \
    "$PRIMARY" \
    "$(jq -r '.harness // empty' "$DECLARATION" 2>/dev/null)" \
    "$(jq -r '.default_integration // empty' "$INTEGRATION_STATE" 2>/dev/null)" \
    "$(sh "$SCRIPT_DIR/hooks/shared/detect-agent.sh" "$PWD" 2>/dev/null)"; do
    if is_supported "$candidate"; then
      echo "$candidate"
      return 0
    fi
  done
  echo claude
}

PRIMARY=$(resolve_primary)
RUNNING=$(running_harness)
SECONDARY=""
add_secondary() {
  is_supported "$1" || return 0
  case " $PRIMARY $SECONDARY " in *" $1 "*) return 0 ;; esac
  SECONDARY="${SECONDARY:+$SECONDARY }$1"
}
for name in $(installed_harnesses); do add_secondary "$name"; done
[ "$WITH_RUNNING" = false ] || add_secondary "$RUNNING"

do_list() {
  for name in $PRIMARY $SECONDARY; do echo "$name"; done
}

# --ignore-agent-tools: the project may be shared with people who do not have
# the CLI of every harness installed.
init_one() {
  specify init --here --integration "$1" --script sh --force --ignore-agent-tools
}

do_init() {
  for name in $SECONDARY; do
    init_one "$name" ||
      echo "WARNING: could not refresh the $name integration; continuing with $PRIMARY" >&2
  done
  init_one "$PRIMARY" || return 1

  [ -n "$SECONDARY" ] || return 0
  echo "Harnesses: $PRIMARY (default), $(echo "$SECONDARY" | sed 's/ /, /g')" >&2
  if [ "$WITH_RUNNING" = true ] && [ -n "$RUNNING" ] && [ "$RUNNING" != "$PRIMARY" ]; then
    echo "NOTE: this project is set up for $PRIMARY, which stays the default; $RUNNING is set up next to it." >&2
  fi
}

# Where spec-kit renders the extension commands. OpenCode gets flat command
# files, the others skills.
rendered_dir() {
  case "$1" in
    claude) echo .claude/skills ;;
    codex) echo .agents/skills ;;
    opencode) echo .opencode/commands ;;
  esac
}

adapt() { # adapt <harness> <directory>
  [ -d "$2" ] || return 0
  sh "$SCRIPT_DIR/spex-adapt-commands.sh" "$1" "$2" "$ADAPTERS_DIR"
}

# The installed command files carry the primary harness's text after an
# earlier `render`. Put the neutral ones back, so the other harnesses are
# rendered from the markers.
restore_neutral_commands() {
  for source in "$SOURCE_EXTENSIONS"/*/commands; do
    installed=".specify/extensions/$(basename "$(dirname "$source")")/commands"
    [ -d "$source" ] && [ -d "$installed" ] || continue
    cp "$source"/*.md "$installed/" || return 1
  done
}

use_one() {
  if ! msg=$(specify integration use "$1" 2>&1); then
    printf '%s\n' "$msg" | sed 's/^/  /' >&2
    return 1
  fi
}

do_render() {
  if [ -n "$SECONDARY" ]; then
    restore_neutral_commands || { echo "ERROR: could not restore the neutral command files" >&2; return 1; }
    # `use` renders the enabled extensions for one harness and leaves the
    # skills of the others alone. The primary comes last to stay the default.
    for name in $SECONDARY; do
      use_one "$name" || echo "WARNING: could not render the extension skills for $name" >&2
    done
    use_one "$PRIMARY" || { echo "ERROR: could not make $PRIMARY the default integration again" >&2; return 1; }
  fi

  for name in $SECONDARY; do
    adapt "$name" "$(rendered_dir "$name")" ||
      echo "WARNING: could not adapt the $name commands" >&2
  done
  adapt "$PRIMARY" .specify/extensions && adapt "$PRIMARY" "$(rendered_dir "$PRIMARY")"
}

"do_$ACTION"
