#!/bin/sh
# Merge directory contents without removing destination-only files. Git Bash
# uses its bundled tools because native cwRsync treats C:/ paths as remote.

# Move staged entries into place. Recurse only into real directories so a
# destination symlink is either replaced by a file or left alone on failure.
spex_install_staged_tree() (
  staged_dir=$1
  destination_dir=$2
  source_dir=$3

  # Staging can inherit a read-only directory mode. Only this copy is temporary.
  chmod u+w -- "$staged_dir" || return 1
  for staged_entry in "$staged_dir"/* "$staged_dir"/.[!.]* "$staged_dir"/..?*; do
    if [ ! -e "$staged_entry" ] && [ ! -L "$staged_entry" ]; then
      continue
    fi
    name=${staged_entry##*/}
    destination="$destination_dir/$name"
    if [ -d "$staged_entry" ] && [ ! -L "$staged_entry" ] &&
       [ -d "$destination" ] && [ ! -L "$destination" ]; then
      source_entry="$source_dir/$name"
      spex_install_staged_tree "$staged_entry" "$destination" "$source_entry" || return 1
      rmdir -- "$staged_entry" || return 1
      chmod --reference="$source_entry" -- "$destination" || return 1
      touch --reference="$source_entry" -- "$destination" || return 1
    else
      mv -fT -- "$staged_entry" "$destination" || return 1
    fi
  done
)

spex_copy_tree() (
  mode=$1 src=$2 dst=$3
  mkdir -p -- "$dst" || return 1

  platform=$(uname -s)
  if [ "$mode" = preserve ]; then
    # Finish checks the staged bytes against the journal once source reads are
    # complete, before the first destination file can be replaced.
    check_staged_copy=$4
    staging_dir=$(mktemp -d -- "${dst%/*}/.spex-copy.XXXXXX") || return 1
    trap 'rm -rf -- "$staging_dir"' EXIT
    case "$platform" in
      MINGW*|MSYS*) cp -a -- "$src/." "$staging_dir/tree" || return 1 ;;
      *) rsync -a -- "$src/" "$staging_dir/tree/" || return 1 ;;
    esac
    "$check_staged_copy" "$staging_dir/tree" || return 1
    case "$platform" in
      MINGW*|MSYS*)
        spex_install_staged_tree "$staging_dir/tree" "$dst" "$src" || return 1
        chmod --reference="$src" -- "$dst" || return 1
        touch --reference="$src" -- "$dst"
        ;;
      *) rsync -a --checksum -- "$staging_dir/tree/" "$dst/" ;;
    esac
    return $?
  fi

  case "$platform" in
    MINGW*|MSYS*)
      case "$mode" in
        specify)
          set -- --exclude='.git' --anchored --no-wildcards-match-slash \
            --exclude='./.spex-state' --exclude='./.pr-triage-state.json' --exclude='./.*-state*'
          ;;
        claude) set -- --anchored --exclude='./worktrees' ;;
        merge)
          # Read every source before touching existing files. Stage on the
          # destination filesystem so installing files uses rename.
          staging_dir=$(mktemp -d -- "$dst/.spex-copy.XXXXXX") || return 1
          trap 'rm -rf -- "$staging_dir"' EXIT
          cp -a -- "$src/." "$staging_dir/tree" || return 1
          spex_install_staged_tree "$staging_dir/tree" "$dst" "$src" || return 1
          # Remove staging before restoring the destination directory's timestamp.
          rmdir -- "$staging_dir/tree" "$staging_dir" || return 1
          chmod --reference="$src" -- "$dst" || return 1
          touch --reference="$src" -- "$dst"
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
        merge) set -- ;;
        *) return 2 ;;
      esac
      rsync -a "$@" -- "$src/" "$dst/"
      ;;
  esac
)
