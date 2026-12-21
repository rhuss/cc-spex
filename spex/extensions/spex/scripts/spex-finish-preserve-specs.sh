#!/bin/sh
# spex-finish-preserve-specs.sh - Copy a feature's spec dir back to the main
# checkout before a worktree is removed, when detach mode is on (research R9).
#
# In detach mode the spec artifacts are excluded from git and exist only on
# disk; worktree creation copies them in, but nothing copies them back. This
# guards against that data loss before `finish` removes the worktree.
#
# Usage: spex-finish-preserve-specs.sh <worktree-path> <main-worktree> <feature-dir>
# Prints PRESERVED <feature-dir>, or PRESERVE_SKIPPED reason=<detach-off|no-spec-dir>.
# Exit 0 in both cases, 1 if detach detection or copying failed, 2 usage.

WORKTREE="${1:-}"
MAIN="${2:-}"
FEATURE_DIR="${3:-}"

if [ -z "$WORKTREE" ] || [ -z "$MAIN" ] || [ -z "$FEATURE_DIR" ]; then
  echo "usage: spex-finish-preserve-specs.sh <worktree-path> <main-worktree> <feature-dir>" >&2
  exit 2
fi

DETACH="$WORKTREE/.specify/extensions/spex-detach/scripts/spex-detach.sh"
SRC="$WORKTREE/$FEATURE_DIR"
DEST="$MAIN/$FEATURE_DIR"
SCRIPT_DIR=$(dirname "$0")

# A pending handoff lives with the worktree until Git removes it.
if RECORD_DIR=$(git -C "$WORKTREE" rev-parse --absolute-git-dir 2>/dev/null); then
  RECORD_PREFIX="spex-finish"
else
  RECORD_DIR="$WORKTREE/.specify"
  RECORD_PREFIX=".spex-finish"
fi
PENDING="$RECORD_DIR/$RECORD_PREFIX-pending"
RETRY_JOURNAL="$RECORD_DIR/$RECORD_PREFIX-retry.json"

mark_pending() {
  if [ -e "$PENDING" ] || [ -e "$RETRY_JOURNAL" ]; then
    return 0
  fi
  mkdir -p "$RECORD_DIR" && printf '%s\n' "$FEATURE_DIR" > "$PENDING"
}

if [ -f "$PENDING" ] && [ "$(cat "$PENDING")" != "$FEATURE_DIR" ]; then
  echo 'preserve: Finish already has a pending handoff for a different spec directory.' >&2
  exit 1
fi

enabled=false
if [ -f "$DETACH" ]; then
  if detail=$( (cd "$WORKTREE" && sh "$DETACH" is-enabled) 2>&1 ); then
    enabled=true
  elif [ "$?" -ne 1 ] || [ -n "$detail" ]; then
    mark_pending || exit 1
    printf 'preserve: could not determine whether detach is enabled in %s\n%s\n' "$WORKTREE" "$detail" >&2
    exit 1
  fi
fi

if [ "$enabled" != true ]; then
  if [ -e "$PENDING" ] || [ -e "$RETRY_JOURNAL" ]; then
    echo 'preserve: spec handoff is pending. Restore detach mode before retrying.' >&2
    exit 1
  fi
  echo "PRESERVE_SKIPPED reason=detach-off"
  exit 0
fi

if [ ! -d "$SRC" ]; then
  if [ -e "$PENDING" ] || [ -e "$RETRY_JOURNAL" ]; then
    echo 'preserve: spec handoff is pending, but the source directory is missing.' >&2
    exit 1
  fi
  echo "PRESERVE_SKIPPED reason=no-spec-dir"
  exit 0
fi

# Record the handoff before validating the destination or writing the journal.
mark_pending || exit 1

PYTHON=""
for command in py python3 python; do
  if command -v "$command" >/dev/null 2>&1; then
    PYTHON=$command
    break
  fi
done
if [ -z "$PYTHON" ]; then
  echo 'preserve: Python is needed to check Finish retries.' >&2
  exit 1
fi
check_spec_copy() {
  "$PYTHON" "$SCRIPT_DIR/spex-finish-retry.py" "$1" "$DEST" "$RETRY_JOURNAL" "$MAIN"
}

# Record the pre-copy state. A completed handoff needs no writes or staging.
copy_status=$(check_spec_copy "$SRC") || exit 1
if [ "$copy_status" = UP_TO_DATE ]; then
  echo "PRESERVED $FEATURE_DIR"
  exit 0
fi

# A real copy still rechecks the destination after the source reads finish.
check_staged_copy() {
  check_spec_copy "$1" >/dev/null
}

. "$SCRIPT_DIR/spex-copy-tree.sh"
if spex_copy_tree preserve "$SRC" "$DEST" check_staged_copy; then
  echo "PRESERVED $FEATURE_DIR"
  exit 0
fi
printf 'preserve: copy failed from %s to %s\n' "$SRC" "$DEST" >&2
exit 1
