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
enabled=false
if [ -f "$DETACH" ]; then
  if detail=$( (cd "$WORKTREE" && sh "$DETACH" is-enabled) 2>&1 ); then
    enabled=true
  elif [ "$?" -ne 1 ] || [ -n "$detail" ]; then
    printf 'preserve: could not determine whether detach is enabled in %s\n%s\n' "$WORKTREE" "$detail" >&2
    exit 1
  fi
fi

if [ "$enabled" != true ]; then
  echo "PRESERVE_SKIPPED reason=detach-off"
  exit 0
fi

SRC="$WORKTREE/$FEATURE_DIR"
if [ ! -d "$SRC" ]; then
  echo "PRESERVE_SKIPPED reason=no-spec-dir"
  exit 0
fi

DEST="$MAIN/$FEATURE_DIR"
SCRIPT_DIR=$(dirname "$0")

# Keep the first destination snapshot with the worktree until Git removes it.
if GIT_DIR_PATH=$(git -C "$WORKTREE" rev-parse --absolute-git-dir 2>/dev/null); then
  RETRY_JOURNAL="$GIT_DIR_PATH/spex-finish-retry.json"
else
  mkdir -p "$WORKTREE/.specify" || exit 1
  RETRY_JOURNAL="$WORKTREE/.specify/.spex-finish-retry.json"
fi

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
"$PYTHON" "$SCRIPT_DIR/spex-finish-retry.py" "$SRC" "$DEST" "$RETRY_JOURNAL" || exit 1

. "$SCRIPT_DIR/spex-copy-tree.sh"
if spex_copy_tree preserve "$SRC" "$DEST"; then
  echo "PRESERVED $FEATURE_DIR"
  exit 0
fi
printf 'preserve: copy failed from %s to %s\n' "$SRC" "$DEST" >&2
exit 1
