#!/bin/sh
# spex-permissions.sh - Owns every Claude Code permission write spex makes in a
# project (spec 061).
#
# Usage:
#   spex-permissions.sh migrate [--root DIR] [--init-script FILE]
#   spex-permissions.sh apply [--root DIR] [--default-mode MODE] [--init-script FILE] RULE...
#
#   migrate  Rewrite the legacy allow rules Bash(*), Read(*), Edit(*) and
#            Write(*) to their bare tool names in .claude/settings.json and
#            .claude/settings.local.json under DIR, when those files exist.
#            Also removes a spex security level that an earlier version wrote
#            into the committed .claude/settings.json: only when its allow
#            list is exactly a known spex level. A YOLO match also clears
#            defaultMode bypassPermissions. Obsolete init wildcard approvals
#            are removed even in mixed lists. Unrecognized rules are kept.
#   apply   Append each RULE that is missing to permissions.allow in
#            .claude/settings.local.json (created when missing; the personal,
#            uncommitted file, never the committed settings.json), keeping the order
#            of the existing entries, optionally set permissions.defaultMode,
#            then migrate legacy rules in the same file. The file is left
#            alone with a WARNING if Git cannot verify its status, it is
#            tracked or unignored in a work tree, or it is a symlink or a hard
#            link.
#
#   --root          Project root (default: current directory). Paths in the
#                   output are relative to it.
#   --default-mode  Value for permissions.defaultMode (apply only).
#   --init-script   Installed Spex script. Apply adds exact approvals for it.
#                   Migrate replaces obsolete approvals in personal Standard settings.
#
# Only the project settings files are touched, never the user-level settings
# (~/.claude/settings.json, ~/.claude/settings.local.json, and the same files
# under $CLAUDE_CONFIG_DIR). A project settings path that resolves to one of
# them (through a symlink, a symlinked .claude directory, or a project root
# that is the home directory) is left alone with a warning.
# A file is written only when its content changes; otherwise its bytes are
# kept. Settings files that are not valid JSON or have an unexpected shape
# are left alone.
#
# Output goes to stderr (stdout stays empty):
#   Migrated: <file> permissions: <old> -> <new>[, <old> -> <new>...]
#   Removed: <file> permissions: <n> spex <level> rules[, defaultMode ... cleared]
#   Default mode set to <mode> in <file>
#   Permissions configured in <file> (<n> rules added)
#   WARNING: <file> ...
#
# Exit codes: 0 success (including no-op and every WARNING case), 1 jq is not
# installed (apply only; migrate warns and exits 0), 2 usage error.

set -u
# Rules such as Bash(*) must never expand as globs.
set -f
# cd must resolve paths exactly as given, never through CDPATH.
unset CDPATH

SETTINGS_FILES=".claude/settings.json .claude/settings.local.json"
# apply writes only here: the personal, uncommitted file. Rules such as YOLO
# are one person's trust decision and must not land in the committed
# .claude/settings.json (issue #62). migrate still repairs both files.
APPLY_FILE=".claude/settings.local.json"

usage_text() {
  echo "Usage: spex-permissions.sh migrate [--root DIR] [--init-script FILE]"
  echo "       spex-permissions.sh apply [--root DIR] [--default-mode MODE] [--init-script FILE] RULE..."
}

usage() {
  usage_text >&2
  exit 2
}

warn() {
  printf 'WARNING: %s\n' "$*" >&2
}

# phys_dir <dir>: print the physical path of <dir> (symlinks resolved, ".."
# applied after them, as the kernel does). A directory that does not exist yet
# is resolved through its nearest existing ancestor.
phys_dir() {
  if [ -d "$1" ]; then
    # "./" keeps a relative name such as "-" from being read as an option.
    case "$1" in
      /*) (cd -P "$1" 2>/dev/null && pwd -P) ;;
      *) (cd -P "./$1" 2>/dev/null && pwd -P) ;;
    esac
  else
    # "." or ".." after a missing directory cannot be resolved physically.
    case "$(basename "$1")" in
      .|..) return 1 ;;
    esac
    _pd=$(phys_dir "$(dirname "$1")") || return 1
    printf '%s/%s\n' "${_pd%/}" "$(basename "$1")"
  fi
}

# canon <path>: print the physical path that a write to <path> lands on:
# symlinks in the directories and in the last component are followed (relative
# link targets against the link's directory), so the file stays a link and its
# target is updated. Fails after 40 hops, and fails whenever the result is
# not the file the kernel opens for <path> (for example names that end in a
# newline, which command substitution would strip), so callers can rely on it.
canon() {
  _c=$1
  _ch=0
  while :; do
    _cd=$(phys_dir "$(dirname "$_c")") || return 1
    _c="${_cd%/}/$(basename "$_c")"
    [ -L "$_c" ] || break
    _ch=$((_ch + 1))
    [ "$_ch" -le 40 ] || return 1
    # The trailing "x" keeps newlines at the end of the link target.
    _cl=$(readlink "$_c" && echo x) || return 1
    _cl=${_cl%?x}
    case "$_cl" in
      /*) _c=$_cl ;;
      *) _c="${_cd%/}/$_cl" ;;
    esac
  done
  if [ -e "$1" ] && ! [ "$1" -ef "$_c" ]; then
    return 1
  fi
  # Callers read the result through command substitution, which would strip
  # a trailing newline and silently change the path.
  case "$_c" in
    *'
') return 1 ;;
  esac
  printf '%s\n' "$_c"
}

# Render the literal Bash command emitted by the Claude context hook.
# Paths that would introduce permission-rule syntax cannot be auto-approved.
init_script_command() (
  LC_ALL=C
  export LC_ALL
  installed_script=$1
  if command -v cygpath >/dev/null 2>&1; then
    installed_script=$(cygpath -au -- "$installed_script") || return 1
  fi
  [ "${installed_script##*/}" = spex-init.sh ] || return 1
  [ -f "$installed_script" ] && [ ! -L "$installed_script" ] || return 1
  installed_script=$(canon "$installed_script") || return 1
  if command -v cygpath >/dev/null 2>&1; then
    installed_script=$(cygpath -am -- "$installed_script") || return 1
  fi
  case "$installed_script" in
    *'*'*|*'('*|*')'*|*"'"*|*'\'*|*[[:cntrl:]]*) return 1 ;;
    *[!a-zA-Z0-9_@%+=:,./-]*) printf "'%s'\n" "$installed_script" ;;
    *) printf '%s\n' "$installed_script" ;;
  esac
)

# same_file <a> <b>: true when the canonical paths <a> and <b> name the same
# file. Existing files are compared by identity (-ef: device and inode), which
# also catches hard links and case-insensitive file systems. A file that does
# not exist yet matches when its directory is the same directory and the
# names are equal ignoring case.
same_file() {
  [ "$1" = "$2" ] && return 0
  if [ -e "$1" ] && [ -e "$2" ]; then
    [ "$1" -ef "$2" ]
    return
  fi
  _ad=$(dirname "$1")
  _bd=$(dirname "$2")
  [ -d "$_ad" ] && [ -d "$_bd" ] && [ "$_ad" -ef "$_bd" ] || return 1
  [ "$(basename "$1" | tr '[:upper:]' '[:lower:]')" = "$(basename "$2" | tr '[:upper:]' '[:lower:]')" ]
}

# is_user_settings <canonical-path>: true when the path names one of the
# user-level Claude settings files (FR-012) in ~/.claude or in
# $CLAUDE_CONFIG_DIR. The user side is canonicalized too, so a user settings
# file that is itself a symlink (dotfile managers) is still recognized. Both
# directories count, because either can hold the user's settings.
is_user_settings() {
  for _udir in "${HOME:+$HOME/.claude}" "${CLAUDE_CONFIG_DIR:-}"; do
    [ -n "$_udir" ] || continue
    for _un in settings.json settings.local.json; do
      _up=$(canon "$_udir/$_un") || continue
      same_file "$1" "$_up" && return 0
    done
  done
  return 1
}

# project_target <relpath>: print the canonical path of a project settings
# file under $ROOT. Fails (after a warning) when the path cannot be resolved
# or resolves to the user-level settings; every read and write then uses the
# printed path, so the checked file and the used file are the same.
project_target() {
  if ! _pt=$(canon "$ROOT/$1"); then
    warn "$1 cannot be resolved safely; left unchanged"
    return 1
  fi
  if is_user_settings "$_pt"; then
    warn "$1 resolves to the user-level Claude settings; left unchanged"
    return 1
  fi
  printf '%s\n' "$_pt"
}

# safe_write <target>: replace <target> with the content read from stdin.
# The content goes to a temporary file next to the resolved target, which then
# takes the target's place with mv, so a failure at any point leaves the
# original file intact. An existing target keeps its file mode. Returns
# non-zero on failure, after removing the temporary file. A trap removes the
# temporary file when the script is interrupted while it exists.
safe_write() {
  # Callers pass the canonical path from project_target. Resolve it again and
  # re-check it, so a link swapped in the meantime cannot redirect the write
  # to the user-level settings.
  _target=$(canon "$1") || return 1
  is_user_settings "$_target" && return 1
  _dir=$(dirname "$_target")
  _tmp="$_dir/.$(basename "$_target").spex-tmp.$$"
  # noclobber: create the temporary file exclusively, with the umask's mode.
  if ! (set -C; : > "$_tmp") 2>/dev/null; then
    return 1
  fi
  trap 'rm -f "$_tmp"' EXIT
  trap 'rm -f "$_tmp"; exit 130' INT HUP TERM
  # Braces: a failing redirection reports on the group's stderr, which is
  # silenced, so only the caller's WARNING line reaches the user.
  if { [ -e "$_target" ] && ! cp -p "$_target" "$_tmp"; } 2>/dev/null ||
     ! { cat > "$_tmp"; } 2>/dev/null ||
     ! mv -f "$_tmp" "$_target" 2>/dev/null; then
    rm -f "$_tmp"
    trap - EXIT INT HUP TERM
    return 1
  fi
  trap - EXIT INT HUP TERM
  return 0
}

# jq definitions shared by migrate and apply.
#   mig: allow list -> {list, pairs}. Maps the exact legacy strings to their
#        bare names. pairs lists each legacy string found once, in order of
#        first occurrence. Only when pairs is non-empty, later occurrences of
#        the four bare names are dropped (the first one keeps its position);
#        every other entry, duplicates and non-strings included, stays put.
# shellcheck disable=SC2016
JQ_DEFS='
def legacy_map: {"Bash(*)": "Bash", "Read(*)": "Read", "Edit(*)": "Edit", "Write(*)": "Write"};
def is_legacy: if type == "string" then legacy_map[.] != null else false end;
def is_bare: . as $x | any(("Bash", "Read", "Edit", "Write"); . == $x);
def obsolete_init_rules: [
  "Bash(*spex-init.sh*)", "Bash(/*/spex-init.sh*)",
  "Bash(/*/spex-init.sh)", "Bash(/*/spex-init.sh --refresh)", "Bash(/*/spex-init.sh --update)",
  "Bash(C:/*/spex-init.sh)", "Bash(C:/*/spex-init.sh --refresh)", "Bash(C:/*/spex-init.sh --update)"
];
def without_obsolete_init: map(. as $rule | select(any(obsolete_init_rules[]; . == $rule) | not));
def init_variants: ["", " --refresh", " --update"];
def exact_init_rules($command; $variants):
  if $command == "" then [] else [$variants[] | "Bash(\($command)\(.))"] end;
def init_rule_parts:
  if type == "string" then
    capture("^Bash\\((?<command>.+?)(?<variant> --refresh| --update)?\\)$") // null
  else null end;
# Match only versions in the same Claude Code Spex cache. Other exact paths
# may be user approvals for a separate checkout or install.
def spex_cache_family:
  ltrimstr("\u0027") | rtrimstr("\u0027")
  | capture("^(?<family>.*[/]plugins[/]cache[/][^/]+[/]spex[/])[A-Za-z0-9][A-Za-z0-9._+-]*[/]scripts[/]spex-init\\.sh$").family // "";
def obsolete_init_variants($current_command; $current_family):
  . as $rule
  | init_rule_parts as $parts
  | if any(obsolete_init_rules[]; . == $rule) then
      if $parts.command | endswith("*") then init_variants
      else [($parts.variant // "")] end
    elif $parts != null and $current_family != "" and $parts.command != $current_command
         and ($parts.command | spex_cache_family) == $current_family then
      [($parts.variant // "")]
    else [] end;
def init_approval_migration($current_command):
  ($current_command | spex_cache_family) as $current_family
  | reduce .[] as $rule ({list: [], removed: 0, variants: []};
      ($rule | obsolete_init_variants($current_command; $current_family)) as $variants
      | if ($variants | length) == 0 then .list += [$rule]
        else .removed += 1 | .variants += $variants end);
def append_missing($rules):
  reduce $rules[] as $rule (. ; if any(.[]; . == $rule) then . else . + [$rule] end);
def mig:
  . as $a
  | (reduce ($a[] | select(is_legacy)) as $x ([]; if any(.[]; . == $x) then . else . + [$x] end)) as $p
  | if ($p | length) == 0 then {list: $a, pairs: []}
    else {
      list: (reduce ($a[] | if is_legacy then legacy_map[.] else . end) as $x ({out: [], seen: []};
               if ($x | is_bare) then
                 (if any(.seen[]; . == $x) then . else .out += [$x] | .seen += [$x] end)
               else .out += [$x] end)
             | .out),
      pairs: [$p[] | "\(.) -> \(legacy_map[.])"]
    }
    end;
'

# migrate program: settings document -> {status, pairs, doc}.
#   status "skip"      unexpected shape (silent no-op)
#   status "unchanged" no legacy rule
#   status "migrated"  doc holds the new document, pairs the rewrites
# shellcheck disable=SC2016
JQ_MIGRATE='
if type != "object" then {status: "skip"}
elif (.permissions | type) != "object" then {status: "skip"}
elif (.permissions.allow | type) != "array" then {status: "skip"}
else
  (.permissions.allow | mig) as $m
  | (if $personal then ($m.list | init_approval_migration($init_command))
     else {list: $m.list, removed: 0, variants: []} end) as $init
  | if $init.removed == 0 and ($m.pairs | length) == 0 then {status: "unchanged"}
    else
      (if $init.removed > 0 and .permissions.defaultMode != "bypassPermissions" and ($init.list | index("Bash")) == null
       then $init.list | append_missing(exact_init_rules($init_command; $init.variants))
       else $init.list end) as $rules
      | {status: "migrated", pairs: ($m.pairs | join(", ")), removed: $init.removed,
         doc: (.permissions.allow = $rules)}
    end
end
'

# Known spex security levels, as earlier and current spex versions wrote them
# into allow lists (issue #62). Used by the downgrade of the committed
# .claude/settings.json only; compared as sets after the legacy Tool(*) forms
# are turned into bare names, so order, duplicates and Tool(*) vs bare do not
# matter, but any extra or missing entry means "no known level".
# looks_spex: the document carries spex-style permissions even though no known
# level matches exactly (reported as a warning, never changed).
# shellcheck disable=SC2016
JQ_DOWNGRADE='
def init_rules: [
  ["Bash(*spex-init.sh*)", "Bash(*spex-ship-statusline.sh*)"],
  ["Bash(/*/spex-init.sh*)", "Bash(*spex-ship-statusline.sh*)"],
  ["Bash(/*/spex-init.sh)", "Bash(/*/spex-init.sh --refresh)", "Bash(/*/spex-init.sh --update)",
   "Bash(C:/*/spex-init.sh)", "Bash(C:/*/spex-init.sh --refresh)", "Bash(C:/*/spex-init.sh --update)"]
];
def standard_bases: [["Bash(specify *)"], ["Skill", "Bash(specify *)"]];
def yolo_bases: [
  ["Bash", "Read", "Edit", "Write", "mcp__*__*", "Bash(specify *)"],
  ["Bash", "Read", "Edit", "Write", "Skill", "mcp__*__*", "Bash(specify *)"],
  ["Bash", "Read", "Edit", "Write", "Skill", "Bash(specify *)"],
  ["Bash", "Read", "Edit", "Write", "WebFetch", "WebSearch", "Skill", "Bash(specify *)"]
];
def yolo_setup_list: ["Bash", "Read", "Edit", "Write", "Skill", "Agent(*)", "WebFetch", "WebSearch",
                      "EnterPlanMode", "ExitPlanMode", "EnterWorktree", "ExitWorktree"];
def known_levels:
  [standard_bases[] as $b | init_rules[] as $i | {level: "standard", rules: ($b + $i)}]
  + [yolo_bases[] as $b | init_rules[] as $i | {level: "yolo", rules: ($b + $i)}]
  + [{level: "yolo", rules: yolo_setup_list}];
def looks_spex($norm):
  .permissions.defaultMode == "bypassPermissions"
  or any(.permissions.allow[]; type == "string" and (contains("spex-init.sh") or contains("spex-ship-statusline.sh")))
  or ((["Bash", "Read", "Edit", "Write"] - $norm) | length) == 0;
if type != "object" then {status: "skip"}
elif (.permissions | type) != "object" then {status: "skip"}
elif (.permissions.allow | type) != "array" then {status: "skip"}
else
  (.permissions.allow | mig | .list | unique) as $norm
  | ([known_levels[] | select((.rules | unique) == $norm)] | .[0]) as $hit
  | if $hit != null then
      (($hit.level == "yolo") and (.permissions.defaultMode == "bypassPermissions")) as $clear
      | {
          status: "match",
          level: $hit.level,
          removed: (.permissions.allow | length),
          mode_cleared: $clear,
          doc: ((.permissions.allow = []) | if $clear then del(.permissions.defaultMode) else . end)
        }
    elif ($norm | without_obsolete_init) != $norm then
      (.permissions.allow | without_obsolete_init) as $clean
      | (.permissions.allow = $clean) as $doc
      | {status: "obsolete", removed: ((.permissions.allow | length) - ($clean | length)),
         needs_review: ($doc | looks_spex($clean)), doc: $doc}
    elif looks_spex($norm) then {status: "warn"}
    else {status: "none"}
    end
end
'

# is_json_document <file>: true when the file holds exactly one JSON value.
is_json_document() {
  jq -e -s 'length == 1' "$1" >/dev/null 2>&1
}

# Report removals so setup knows to tell the user to reload permissions.
report_obsolete_init_rules() {
  removed_rules=$(printf '%s' "$2" | jq -r '.removed')
  if [ "$removed_rules" -gt 0 ]; then
    printf 'Removed: %s permissions: %s obsolete Spex init rules\n' "$1" "$removed_rules" >&2
  fi
}

# migrate_file <relpath>: migrate one settings file under $ROOT.
# Never fails the run; problems are reported as warnings.
migrate_file() {
  _rel=$1
  [ -f "$ROOT/$_rel" ] || return 0
  # From here on, every read and write uses the checked canonical path.
  _file=$(project_target "$_rel") || return 0
  if ! is_json_document "$_file"; then
    warn "$_rel is not valid JSON; permission rules not migrated"
    return 0
  fi
  # Shape guard inside JQ_MIGRATE: anything but an object with a
  # permissions object holding an allow array is a silent no-op.
  _personal=false
  _init_command=""
  if [ "$_rel" = "$APPLY_FILE" ]; then
    _personal=true
    # Refresh can replace old Standard rules only in a verified personal file.
    if [ -n "$INIT_COMMAND" ] &&
       jq -e --arg init_command "$INIT_COMMAND" \
         "$JQ_DEFS"'.permissions.allow | arrays | init_approval_migration($init_command).removed > 0' "$_file" >/dev/null 2>&1 &&
       apply_target_is_personal "$_file"; then
      _init_command=$INIT_COMMAND
    fi
  fi
  _res=$(jq -c --argjson personal "$_personal" --arg init_command "$_init_command" \
    "$JQ_DEFS $JQ_MIGRATE" "$_file" 2>/dev/null) || return 0
  [ "$(printf '%s' "$_res" | jq -r '.status')" = migrated ] || return 0
  _pairs=$(printf '%s' "$_res" | jq -r '.pairs') || return 0
  _doc=$(printf '%s' "$_res" | jq '.doc') || return 0
  if ! printf '%s\n' "$_doc" | safe_write "$_file"; then
    warn "could not write $_rel; permission rules not migrated"
    return 0
  fi
  if [ -n "$_pairs" ]; then
    printf 'Migrated: %s permissions: %s\n' "$_rel" "$_pairs" >&2
  fi
  report_obsolete_init_rules "$_rel" "$_res"
}

# downgrade_committed_file: an earlier spex version wrote its security level
# (YOLO or Standard) into the committed .claude/settings.json, where it reaches
# every clone (issue #62). When the allow list there is exactly a known spex
# level, remove those entries and clear defaultMode bypassPermissions (YOLO
# only). In mixed lists, remove just the obsolete init wildcard approvals
# and warn about any remaining Spex-style rules that need review.
downgrade_committed_file() {
  _rel=".claude/settings.json"
  [ -f "$ROOT/$_rel" ] || return 0
  _file=$(project_target "$_rel") || return 0
  if same_file "$_file" "$ROOT/$APPLY_FILE"; then
    warn "$_rel resolves to the personal $APPLY_FILE; spex permissions not removed"
    return 0
  fi
  is_json_document "$_file" || return 0
  _res=$(jq -c "$JQ_DEFS $JQ_DOWNGRADE" "$_file" 2>/dev/null) || return 0
  _status=$(printf '%s' "$_res" | jq -r '.status')
  case "$_status" in
    warn)
      warn "$_rel holds spex-style permissions that match no known spex level; left unchanged. Review it by hand: a committed file reaches every clone of the project"
      return 0
      ;;
    match|obsolete) ;;
    *) return 0 ;;
  esac
  _doc=$(printf '%s' "$_res" | jq '.doc') || return 0
  if ! printf '%s\n' "$_doc" | safe_write "$_file"; then
    warn "could not write $_rel; spex permissions not removed"
    return 0
  fi
  if [ "$_status" = obsolete ]; then
    report_obsolete_init_rules "$_rel" "$_res"
    if [ "$(printf '%s' "$_res" | jq -r '.needs_review')" = true ]; then
      warn "$_rel still holds spex-style permissions that match no known spex level; review the remaining rules by hand"
    fi
    return 0
  fi
  _level=$(printf '%s' "$_res" | jq -r '.level')
  _removed=$(printf '%s' "$_res" | jq -r '.removed')
  _msg="Removed: $_rel permissions: $_removed spex $_level rules"
  if [ "$(printf '%s' "$_res" | jq -r '.mode_cleared')" = true ]; then
    _msg="$_msg, defaultMode bypassPermissions cleared"
  fi
  printf '%s (run /spex:init to set a level in .claude/settings.local.json)\n' "$_msg" >&2
}

do_migrate() {
  for _f in $SETTINGS_FILES; do
    migrate_file "$_f"
  done
  downgrade_committed_file
}

# apply program: settings document -> {status, n, pairs, doc}.
#   $rules  allow rules to append when missing (JSON array, argument order)
#   $mode   value for permissions.defaultMode, or "" to leave it alone
#   status "shape"     unexpected structure (nothing is applied)
#   status "unchanged" nothing to add, mode already set, no legacy rule
#   status "changed"   doc holds the new document
# A missing permissions object or allow list is created. The merged list is
# migrated (see mig), so legacy rules collapse into the bare forms. n counts
# the entries of the result that the migrated original list did not hold.
# shellcheck disable=SC2016
JQ_APPLY='
if type != "object" then {status: "shape"}
elif has("permissions") and ((.permissions | type) != "object") then {status: "shape"}
elif ((.permissions // {}) | has("allow")) and ((.permissions.allow | type) != "array") then {status: "shape"}
else
  (.permissions.allow // []) as $orig
  | ($orig | mig) as $before
  | ($orig | append_missing($rules + exact_init_rules($init_command; init_variants)) | mig) as $after
  | ($after.list | init_approval_migration($init_command).list) as $clean
  | ([$clean[] | . as $e | select(($before.list | any(.[]; . == $e)) | not)] | length) as $n
  | ((if $mode == "" then . else .permissions.defaultMode = $mode end) | .permissions.allow = $clean) as $doc
  | {
      status: (if $doc == . then "unchanged" else "changed" end),
      mode_set: ($mode != "" and ((.permissions // {}).defaultMode != $mode)),
      n: $n,
      removed: ($before.list | init_approval_migration($init_command).removed),
      pairs: ($after.pairs | join(", ")),
      doc: $doc
    }
end
'

# link_count <file>: number of hard links to <file> (GNU stat, then BSD stat).
link_count() {
  stat -c %h "$1" 2>/dev/null || stat -f %l "$1" 2>/dev/null || echo 1
}

# no_git_marker <directory>: confirm that Git's "not a git repository" means
# no checkout is present. Git also prints it for some broken .git directories.
no_git_marker() {
  _probe=$1
  while :; do
    [ -r "$_probe" ] && [ -x "$_probe" ] || return 1
    if [ -e "$_probe/.git" ] || [ -L "$_probe/.git" ]; then
      return 1
    fi
    _parent=$(dirname "$_probe")
    [ "$_parent" != "$_probe" ] || return 0
    _probe=$_parent
  done
}

# apply_target_is_personal <canonical-path>: check the owning work tree and
# any enclosing indexes. Use a subshell to keep the caller's environment intact.
apply_target_is_personal() (
  _rel="$APPLY_FILE"
  _file=$1
  if [ -L "$ROOT/$_rel" ]; then
    warn "$_rel is a symlink; permissions not applied (replace it with a regular file first)"
    return 1
  fi
  if [ -f "$_file" ] && [ "$(link_count "$_file")" -gt 1 ]; then
    warn "$_rel is hard-linked to another file; permissions not applied (replace it with a regular file first)"
    return 1
  fi

  _dir=$(dirname "$_file")
  _path=$(basename "$_file")
  if [ ! -d "$_dir" ]; then
    # A new project may not have .claude yet. Start discovery in its parent.
    _path="$(basename "$_dir")/$_path"
    _dir=$(dirname "$_dir")
  fi
  unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_CEILING_DIRECTORIES

  # Capture diagnostics separately so Git warnings cannot be mistaken for index entries.
  if _git_error_file=$(mktemp 2>/dev/null); then
    trap 'rm -f "$_git_error_file"' EXIT
  else
    _git_error_file=/dev/null
  fi

  warn_git_verification() {
    # Keep Git's first diagnostic so the user can tell what to repair.
    _diagnostic=$1
    if [ -z "$_diagnostic" ]; then
      _diagnostic="check Git access to the destination"
    fi
    warn "$_rel could not be verified by Git; permissions not applied ($_diagnostic)"
  }

  if ! _top=$(LC_ALL=C git -C "$_dir" rev-parse --show-toplevel 2>&1); then
    case "$_top" in
      "fatal: not a git repository"*) no_git_marker "$_dir" && return 0 ;;
    esac
    warn_git_verification "$(printf '%s\n' "$_top" | sed -n '1p')"
    return 1
  fi
  if ! _tracked=$(LC_ALL=C git -C "$_dir" ls-files -- "$_path" 2>"$_git_error_file"); then
    warn_git_verification "$(sed -n '1p' "$_git_error_file")"
    return 1
  fi
  if [ -n "$_tracked" ]; then
    warn "$_rel is tracked by git; permissions not applied (untrack it in the repository that owns it)"
    return 1
  fi

  # A nested checkout does not remove any entries already in a parent index.
  # Inspect each enclosing checkout from its own root using a literal path.
  _probe="$_dir"
  while :; do
    if { [ -e "$_probe/.git" ] || [ -L "$_probe/.git" ]; } && ! [ "$_probe" -ef "$_top" ]; then
      _enclosing_path="${_file#"${_probe%/}"/}"
      if ! _enclosing_root=$(LC_ALL=C git -C "$_probe" rev-parse --show-toplevel 2>"$_git_error_file"); then
        warn_git_verification "$(sed -n '1p' "$_git_error_file")"
        return 1
      fi
      if ! [ "$_probe" -ef "$_enclosing_root" ]; then
        warn_git_verification "could not identify the enclosing work tree $_probe"
        return 1
      fi
      if ! _tracked=$(LC_ALL=C git --literal-pathspecs -C "$_probe" ls-files -- "$_enclosing_path" 2>"$_git_error_file"); then
        warn_git_verification "$(sed -n '1p' "$_git_error_file")"
        return 1
      fi
      if [ -n "$_tracked" ]; then
        warn "$_rel is tracked by git in the enclosing work tree $_probe; permissions not applied"
        return 1
      fi
    fi
    [ "$_probe" != / ] || break
    _probe="${_probe%/*}"
    _probe="${_probe:-/}"
  done

  LC_ALL=C git -C "$_dir" check-ignore -q -- "$_path" 2>"$_git_error_file" && return 0
  case "$?" in
    1) warn "$_rel is not ignored by git; permissions not applied (add it to .gitignore first)" ;;
    *) warn_git_verification "$(sed -n '1p' "$_git_error_file")" ;;
  esac
  return 1
)

# do_apply RULE...: merge the rules into $APPLY_FILE under $ROOT.
# Never fails the run; problems are reported as warnings.
do_apply() {
  _rel="$APPLY_FILE"
  # From here on, every read and write uses the checked canonical path.
  _file=$(project_target "$_rel") || return 0
  apply_target_is_personal "$_file" || return 0
  # One JSON string per argument, in argument order, with argument boundaries
  # kept even for rules that contain a newline (works with jq 1.5, unlike
  # $ARGS.positional).
  _rules='[]'
  for _r in "$@"; do
    _rules=$(jq -cn --argjson a "$_rules" --arg r "$_r" '$a + [$r]') || { warn "could not read the rules; permissions not applied"; return 0; }
  done

  if [ -e "$_file" ]; then
    if ! is_json_document "$_file"; then
      warn "$_rel is not valid JSON; permissions not applied"
      return 0
    fi
    _res=$(jq -c --argjson rules "$_rules" --arg mode "$DEFAULT_MODE" --arg init_command "$INIT_COMMAND" \
      "$JQ_DEFS $JQ_APPLY" "$_file" 2>/dev/null)
  else
    _res=$(printf '{}' | jq -c --argjson rules "$_rules" --arg mode "$DEFAULT_MODE" --arg init_command "$INIT_COMMAND" \
      "$JQ_DEFS $JQ_APPLY" 2>/dev/null)
  fi
  [ -n "$_res" ] || { warn "could not process $_rel; permissions not applied"; return 0; }

  _status=$(printf '%s' "$_res" | jq -r '.status')
  if [ "$_status" = shape ]; then
    warn "$_rel has an unexpected structure; permissions not applied"
    return 0
  fi
  _n=$(printf '%s' "$_res" | jq -r '.n')
  _pairs=$(printf '%s' "$_res" | jq -r '.pairs')

  if [ "$_status" = changed ]; then
    _doc=$(printf '%s' "$_res" | jq '.doc') || { warn "could not process $_rel; permissions not applied"; return 0; }
    if ! mkdir -p "$ROOT/.claude" 2>/dev/null || ! printf '%s\n' "$_doc" | safe_write "$_file"; then
      warn "could not write $_rel; permissions not applied"
      return 0
    fi
    if [ -n "$_pairs" ]; then
      printf 'Migrated: %s permissions: %s\n' "$_rel" "$_pairs" >&2
    fi
    report_obsolete_init_rules "$_rel" "$_res"
    if [ "$(printf '%s' "$_res" | jq -r '.mode_set')" = true ]; then
      printf 'Default mode set to %s in %s\n' "$DEFAULT_MODE" "$_rel" >&2
    fi
  fi
  printf 'Permissions configured in %s (%s rules added)\n' "$_rel" "$_n" >&2
}

# --- Argument parsing ---

[ $# -gt 0 ] || usage
SUBCOMMAND=$1
shift
case "$SUBCOMMAND" in
  migrate|apply) ;;
  --help|-h)
    usage_text
    exit 0
    ;;
  *)
    echo "ERROR: unknown subcommand '$SUBCOMMAND'" >&2
    usage
    ;;
esac

ROOT="."
DEFAULT_MODE=""
INIT_SCRIPT=""
INIT_COMMAND=""
while [ $# -gt 0 ]; do
  case "$1" in
    --root)
      [ $# -ge 2 ] || { echo "ERROR: --root needs a directory" >&2; usage; }
      ROOT=$2
      shift 2
      ;;
    --default-mode)
      [ "$SUBCOMMAND" = apply ] || { echo "ERROR: --default-mode is only valid for apply" >&2; usage; }
      [ $# -ge 2 ] && [ -n "$2" ] || { echo "ERROR: --default-mode needs a value" >&2; usage; }
      DEFAULT_MODE=$2
      shift 2
      ;;
    --init-script)
      [ $# -ge 2 ] && [ -n "$2" ] || { echo "ERROR: --init-script needs a file" >&2; usage; }
      INIT_SCRIPT=$2
      shift 2
      ;;
    --)
      shift
      break
      ;;
    -*)
      echo "ERROR: unknown option '$1'" >&2
      usage
      ;;
    *)
      break
      ;;
  esac
done

[ -d "$ROOT" ] || { echo "ERROR: --root '$ROOT' is not a directory" >&2; usage; }

if [ "$SUBCOMMAND" = migrate ]; then
  [ $# -eq 0 ] || { echo "ERROR: migrate takes no rules" >&2; usage; }
else
  [ $# -gt 0 ] || { echo "ERROR: apply needs at least one rule" >&2; usage; }
fi

if ! command -v jq >/dev/null 2>&1; then
  if [ "$SUBCOMMAND" = migrate ]; then
    # Never fail or print an ERROR for refresh: without settings files there
    # is nothing to do, and with them the files stay as they are.
    for _f in $SETTINGS_FILES; do
      if [ -f "$ROOT/$_f" ]; then
        warn "jq is not installed; permission rules in $_f not migrated"
      fi
    done
    exit 0
  fi
  echo "ERROR: jq is required" >&2
  exit 1
fi

if [ -n "$INIT_SCRIPT" ] && ! INIT_COMMAND=$(init_script_command "$INIT_SCRIPT"); then
  warn "could not approve the installed Spex init script exactly; init commands may prompt"
fi

case "$SUBCOMMAND" in
  migrate) do_migrate ;;
  apply) do_apply "$@" ;;
esac
exit 0
