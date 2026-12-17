#!/bin/sh
# Merge directory contents without removing destination-only files. Git Bash
# uses its bundled tools because native cwRsync treats C:/ paths as remote.
spex_copy_tree() (
  mode=$1 src=$2 dst=$3
  mkdir -p -- "$dst" || return 1

  case "$(uname -s)" in
    MINGW*|MSYS*)
      case "$mode" in
        specify)
          set -- --exclude='.git' --anchored --no-wildcards-match-slash \
            --exclude='./.spex-state' --exclude='./.pr-triage-state.json' --exclude='./.*-state*'
          ;;
        claude) set -- --anchored --exclude='./worktrees' ;;
        merge|preserve)
          # Copy every file, including changes with identical sizes and mtimes.
          cp -a --remove-destination -- "$src/." "$dst/"
          return $?
          ;;
        *) return 2 ;;
      esac
      # Git Bash also provides GNU tar for filtered trees. Archive and extract
      # separately in the pipeline so either side's failure is reported.
      set -o pipefail
      tar -C "$src" "$@" -cf - . | tar -C "$dst" -xf -
      ;;
    *)
      case "$mode" in
        specify)
          set -- --exclude='.git' --exclude='/.spex-state' \
            --exclude='/.pr-triage-state.json' --exclude='/.*-state*'
          ;;
        claude) set -- --exclude='/worktrees/' ;;
        preserve) set -- --checksum ;;
        merge) set -- ;;
        *) return 2 ;;
      esac
      rsync -a "$@" -- "$src/" "$dst/"
      ;;
  esac
)
