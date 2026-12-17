#!/bin/sh
# Configure the project-local status line for both init and the setup workflow.

script_dir=$(CDPATH= cd "$(dirname "$0")" && pwd) || exit 1
statusline_script="$script_dir/spex-ship-statusline.sh"
settings_file=".claude/settings.local.json"
chain_file=".claude/.spex-previous-statusline"

[ -f "$statusline_script" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0

case "$statusline_script" in
  *[!a-zA-Z0-9_./:-]*) wrapper_cmd=$(jq -nr --arg path "$statusline_script" '$path | @sh') || exit 1 ;;
  *) wrapper_cmd="$statusline_script" ;;
esac

read_statusline() {
  [ -f "$1" ] || return 0
  jq -cs 'select(length == 1) | .[0] | objects | .statusLine | objects
    | select(.command | strings | length > 0)' "$1" 2>/dev/null || true
}

is_spex_command() {
  case "$1" in
    *spex-ship-statusline.sh|*spex-ship-statusline.sh\'|*spex-ship-statusline.sh\") return 0 ;;
    *) return 1 ;;
  esac
}

read_command() {
  printf '%s\n' "$1" | jq -r '.command'
}

if [ -e "$settings_file" ] &&
   ! jq -es 'length == 1 and (.[0] | type == "object")' "$settings_file" >/dev/null 2>&1; then
  printf 'WARNING: could not read %s as a settings object; leaving it unchanged\n' "$settings_file" >&2
  exit 0
fi

local_line=$(read_statusline "$settings_file")
local_cmd=$(read_command "$local_line")
previous_cmd="$local_cmd"
inherited_line='{}'
already_chained=false
if is_spex_command "$local_cmd"; then
  # A previous customization may now exist only in the chain file.
  previous_cmd=""
  [ ! -s "$chain_file" ] || already_chained=true
fi

if [ -z "$previous_cmd" ] && [ "$already_chained" = false ]; then
  user_config="${CLAUDE_CONFIG_DIR:-${HOME:+$HOME/.claude}}"
  for candidate in ".claude/settings.json" "${user_config:+$user_config/settings.json}"; do
    statusline=$(read_statusline "$candidate")
    candidate_cmd=$(read_command "$statusline")
    [ -n "$candidate_cmd" ] || continue
    is_spex_command "$candidate_cmd" && continue
    inherited_line="$statusline"
    previous_cmd="$candidate_cmd"
    break
  done
fi

# Keep an up-to-date wrapper when there is nothing new to chain.
chmod +x "$statusline_script" 2>/dev/null || true
if [ -z "$previous_cmd" ] && [ "$local_cmd" = "$wrapper_cmd" ]; then
  exit 0
fi

mkdir -p .claude || exit 1
settings_tmp=$(mktemp "$settings_file.XXXXXX") || exit 1
chain_tmp=""
trap 'rm -f "$settings_tmp" ${chain_tmp:+"$chain_tmp"}' EXIT

settings_input="$settings_file"
[ -f "$settings_input" ] || settings_input=/dev/null
if ! jq -s --arg cmd "$wrapper_cmd" \
    --argjson inherited "$inherited_line" --argjson local_line "${local_line:-null}" \
    '(.[0] // {}) | .statusLine = ($inherited + ($local_line // {}) + {type:"command", command:$cmd})' \
    "$settings_input" > "$settings_tmp"; then
  exit 1
fi

# Save the command before installing the wrapper so a failed write cannot
# cause the effective status line to disappear.
if [ -n "$previous_cmd" ]; then
  if ! { [ ! -d "$chain_file" ] &&
         chain_tmp=$(mktemp "$chain_file.XXXXXX") &&
         printf '%s\n' "$previous_cmd" > "$chain_tmp" &&
         mv -f "$chain_tmp" "$chain_file"; } 2>/dev/null; then
    printf 'WARNING: could not save the existing status line to %s; leaving it unchanged\n' "$chain_file" >&2
    exit 0
  fi
fi

mv -f "$settings_tmp" "$settings_file" || exit 1
echo "Status line configured for ship pipeline progress"
