#!/bin/sh
# spex-extension-config.sh - Keep the settings of the spex extensions across a
# reinstall.
#
# Usage (from the project root):
#   spex-extension-config.sh save     # before any extension is uninstalled
#   spex-extension-config.sh restore [EXT...]
#                                     # right after EXT is added again
#   spex-extension-config.sh pending [EXT...]
#                                     # exit 0 when a saved copy waits to be
#                                     # restored into an installed extension
#   spex-extension-config.sh discard-unchanged
#                                     # when setup stops before it reinstalls
#                                     # anything: drop the copies again
#   spex-extension-config.sh report-missing
#                                     # before the reinstall: name every spex
#                                     # extension whose folder is missing
#
# Every action takes extension ids. Without one it covers all spex extensions
# that have a configuration (see config_name). The id of spec-kit's `git`
# extension has to be named: only spex-ensure-git-extension.sh reinstalls it.
#
# `specify extension remove` deletes .specify/extensions/<id>/ with its
# configuration, and `add` installs the template. `save` copies the
# configuration to a place outside the extension directory; `restore` moves it
# back over the template, byte for byte. The preserved file is never merged
# with a newer template.
#
#   save:    config present -> copy to the saved file (exit 1 on failure,
#            nothing changed). Config missing -> keep a saved copy of an
#            interrupted run. Config equal to the template -> the user changed
#            nothing, so nothing is saved and a newer template takes effect;
#            a saved copy that is already there is kept, because it holds the
#            settings of a run that installed the template but did not restore.
#            spex-detach is saved also when it equals the template (FR-009a).
#   restore: saved copy present -> move it over the config (exit 1 on
#            failure, the saved copy stays). No saved copy -> no-op.
#   pending: changes nothing. Exit 1 when no copy waits.
#   discard-unchanged: saved copy identical to the config -> delete the copy.
#            It would replace a configuration that the user resets to the
#            template before the next run. A copy that differs holds the
#            settings of an interrupted run and stays. Always exit 0.
#   report-missing: changes nothing. One NOTE per extension that the registry
#            lists although its folder is missing, also for spex-gates, which
#            has no settings. Always exit 0.
#
# Exit codes: 0 success, 1 save or restore failed (pending: nothing to
# restore), 2 usage error.

set -u

ALL="spex spex-worktrees spex-deep-review spex-teams spex-collab spex-detach"
# This script lives in <spex>/scripts, next to <spex>/extensions.
SOURCE_EXTENSIONS="$(dirname "$0")/../extensions"

usage() {
  echo "Usage: spex-extension-config.sh save|restore|pending|discard-unchanged [EXT...] | report-missing" >&2
  echo "Extensions with a configuration: $ALL" >&2
  exit 2
}

config_name() {
  case "$1" in
    spex) echo spex-config.yml ;;
    spex-worktrees) echo worktree-config.yml ;;
    spex-deep-review) echo deep-review-config.yml ;;
    spex-teams) echo teams-config.yml ;;
    spex-collab) echo collab-config.yml ;;
    spex-detach) echo spex-detach-config.yml ;;
    git) echo git-config.yml ;;
    *) return 1 ;;
  esac
}

# select_ext <id>: set the paths for one extension
select_ext() {
  CONFIG=".specify/extensions/$1/$(config_name "$1")"
  SAVED=".specify/.$1-config.saved.yml"
  LABEL="${1#spex-}"
  INSTALLED_TEMPLATE=".specify/extensions/$1/config-template.yml"
  SOURCE_TEMPLATE="$SOURCE_EXTENSIONS/$1/config-template.yml"
}

# has_copy: a saved copy that may be restored (never through a symlink)
has_copy() {
  [ -f "$SAVED" ] && [ ! -L "$SAVED" ]
}

save_one() { # <id>
  [ -f "$CONFIG" ] || return 0

  if cmp -s "$CONFIG" "$SOURCE_TEMPLATE" ||
     { [ "$1" != spex-detach ] && cmp -s "$CONFIG" "$INSTALLED_TEMPLATE"; }; then
    # The template is in place. A saved copy left by a run that installed the
    # template but did not restore (interrupted, or restore failed) holds the
    # user's real configuration. Never overwrite it with the template.
    if has_copy && ! cmp -s "$SAVED" "$CONFIG"; then
      echo "Keeping the $LABEL configuration saved by an earlier run ($SAVED)" >&2
      return 0
    fi
    [ "$1" = spex-detach ] || return 0
  fi

  # Stage the copy in a fresh temporary file and move it into place, so an
  # existing saved copy survives a failed copy and a symlink planted at the
  # fixed saved-copy name is replaced, never written through.
  # A directory at the saved-copy name would swallow the copy (mv moves into
  # it), and restore would then find nothing.
  if [ -d "$SAVED" ] && [ ! -L "$SAVED" ]; then
    echo "ERROR: cannot save $CONFIG to $SAVED ($SAVED is a directory); nothing was changed" >&2
    return 1
  fi
  tmp=$(mktemp "$(dirname "$SAVED")/.$1-config.XXXXXX" 2>/dev/null) || tmp=""
  if [ -z "$tmp" ] || ! cp -p "$CONFIG" "$tmp" 2>/dev/null || ! mv -f "$tmp" "$SAVED" 2>/dev/null; then
    [ -z "$tmp" ] || rm -f "$tmp" 2>/dev/null
    echo "ERROR: cannot save $CONFIG to $SAVED; nothing was changed" >&2
    return 1
  fi
}

restore_one() {
  if [ -L "$SAVED" ]; then
    echo "WARNING: $SAVED is a symlink; not restoring it (the template stays)" >&2
    rm -f "$SAVED" 2>/dev/null || true
    return 0
  fi
  [ -f "$SAVED" ] || return 0
  if ! mkdir -p "$(dirname "$CONFIG")" 2>/dev/null || ! mv -f "$SAVED" "$CONFIG" 2>/dev/null; then
    echo "ERROR: cannot restore $CONFIG from $SAVED; your configuration is kept in $SAVED" >&2
    return 1
  fi
}

discard_one() {
  if has_copy && [ -f "$CONFIG" ] && cmp -s "$SAVED" "$CONFIG"; then
    rm -f "$SAVED" 2>/dev/null || true
  fi
}

report_missing() {
  for ext in $ALL spex-gates; do
    [ ! -d ".specify/extensions/$ext" ] || continue
    jq -e --arg id "$ext" '.extensions[$id] != null' .specify/extensions/.registry >/dev/null 2>&1 || continue
    settings=" with default settings"
    if [ "$ext" = spex-gates ]; then
      settings=""
    else
      select_ext "$ext"
      ! has_copy || settings=" with the settings saved by an earlier run"
    fi
    echo "NOTE: the folder of $ext was missing; setup installs it again$settings" >&2
  done
}

[ $# -ge 1 ] || usage
ACTION="$1"
shift
[ $# -gt 0 ] || set -- $ALL
for ext in "$@"; do
  config_name "$ext" >/dev/null || usage
done

rc=0
case "$ACTION" in
  save)
    for ext in "$@"; do
      select_ext "$ext"
      save_one "$ext" || { rc=1; break; }
    done
    if [ "$rc" -ne 0 ]; then
      # Setup stops here, so the copies made so far are not needed.
      for ext in "$@"; do select_ext "$ext"; discard_one; done
    fi
    ;;
  restore)
    for ext in "$@"; do
      select_ext "$ext"
      restore_one || rc=1
    done
    ;;
  pending)
    rc=1
    for ext in "$@"; do
      select_ext "$ext"
      if has_copy && [ -f "$(dirname "$CONFIG")/extension.yml" ]; then rc=0; fi
    done
    ;;
  discard-unchanged)
    for ext in "$@"; do select_ext "$ext"; discard_one; done
    ;;
  report-missing) report_missing ;;
  *) usage ;;
esac
exit "$rc"
