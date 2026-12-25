#!/bin/sh
# spex-ensure-git-extension.sh - Make sure the git extension works: spex-worktrees
# has it, its files are there, and its hooks are registered
#
# Usage (from the project root):
#   spex-ensure-git-extension.sh <comma-separated selection>
#
# spex-worktrees needs the spec-kit git extension for branch creation. Without
# it, specify would fall back to a hand-made branch in the main checkout, so a
# selection with spex-worktrees is refused when the git extension cannot be
# enabled or added.
#
# spec-kit creates the branch of a new feature through a hook of the git
# extension in .specify/extensions.yml. When that file is lost, the registry
# still lists the extension as enabled, but no hook is left. The hooks of an
# enabled git extension are then registered again, with or without
# spex-worktrees. The same goes for its files, when the folder
# .specify/extensions/git is lost. Hooks that the user switched off or deleted
# stay that way, and without spex-worktrees a disabled or missing git extension
# stays as it is.
#
# Installing the extension replaces its git-config.yml with the template when the
# registry does not list it, and registers all of its hooks as switched on. The
# settings and the hook entries of the user are put back afterwards.
#
# Setup runs this once the selection is known and before it reinstalls or
# changes any extension, so a refusal leaves the project as it was. The script
# changes nothing but the git extension.
#
# Exit codes: 0 nothing to do, or git is enabled and complete
#             1 refused, with the reason and the fixes on stderr
#             2 usage error

set -u

REGISTRY=".specify/extensions/.registry"
HOOKS=".specify/extensions.yml"
GIT_FOLDER=".specify/extensions/git"

if [ $# -ne 1 ]; then
  echo "Usage: spex-ensure-git-extension.sh <comma-separated selection>" >&2
  exit 2
fi

refuse_without_git() {
  SPEX_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
  {
    echo "ERROR: spex-worktrees requires the spec-kit git extension"
    echo "The git extension creates the feature branch inside the worktree; without it the branch would be made in the main checkout."
    echo "Setup stopped before it changed any extension or the stored selection."
    echo "Fix it with one of:"
    echo "  specify extension add git      (or: specify extension enable git), then run setup again (/spex:init or \$cc-spex-init)"
    echo "  re-run setup with an extension selection that leaves out spex-worktrees, for example:"
    echo "    specify workflow run \"$SPEX_ROOT/setup.yml\" -i extensions=spex-gates,spex-deep-review"
    echo "    (Codex: \$cc-spex-init --extensions spex-gates,spex-deep-review)"
    echo "  After a direct specify workflow run, sh \"$SPEX_ROOT/scripts/spex-setup-report.sh\" prints the extension changes and errors."
  } >&2
  exit 1
}

git_enabled() {
  jq -e '.extensions.git.enabled == true' "$REGISTRY" >/dev/null 2>&1
}

# hooks_unreadable: the file exists but is not valid YAML. spec-kit then starts
# with an empty one. Needs a yq that can read YAML; without it, answers no.
hooks_unreadable() {
  [ -f "$HOOKS" ] && echo 'a: 1' | yq . >/dev/null 2>&1 && ! yq . "$HOOKS" >/dev/null 2>&1
}

# git_hooks_lost: extensions.yml knows nothing of the git extension. When its
# hooks are gone but `installed` still lists it, the user deleted them.
git_hooks_lost() {
  [ -f "$HOOKS" ] || return 0
  ! hooks_unreadable || return 0
  ! awk '
    /^[^ \t#-]/ { list = /^installed:/ }
    list && /(^|[^A-Za-z0-9_-])git([^A-Za-z0-9_-]|$)/ { known = 1 }
    /extension:[ \t]*["\047]?git["\047]?([ \t,}]|$)/ { known = 1 }
    END { exit !known }' "$HOOKS"
}

git_files_lost() {
  [ ! -f "$GIT_FOLDER/extension.yml" ]
}

# git_hooks_off: the git extension has hooks, and all are switched off. That is
# what `specify extension disable git` leaves.
git_hooks_off() {
  awk '
    function entry() { if (git) { if (off) some = 1; else on = 1 } git = 0; off = 0 }
    /^[ \t]*-([ \t]|$)/ { entry() }
    /extension:[ \t]*["\047]?git["\047]?([ \t,}]|$)/ { git = 1 }
    /enabled:[ \t]*(false|False|FALSE|no|off)([ \t,}]|$)/ { off = 1 }
    END { entry(); exit !(some && !on) }' "$HOOKS"
}

git_config() {
  sh "$(dirname "$0")/spex-extension-config.sh" "$1" git
}

# add_git [--force]: install the git extension and keep the choices of the user.
# Sets `message` to the output of the command.
add_git() {
  git_config save || exit 1
  kept_hooks=""
  if hooks_unreadable; then
    cp "$HOOKS" "$HOOKS.broken" || exit 1
    echo "NOTE: $HOOKS is not valid YAML and is written anew; the old file is kept as $HOOKS.broken" >&2
  elif ! git_hooks_lost && { git_enabled || ! git_hooks_off; }; then
    kept_hooks=$(mktemp "$HOOKS.XXXXXX") && cp -p "$HOOKS" "$kept_hooks" || exit 1
  fi
  message=$(specify extension add git "$@" 2>&1) || true
  if [ -n "$kept_hooks" ]; then
    cp "$kept_hooks" "$HOOKS" && rm -f "$kept_hooks" || exit 1
  fi
  git_config restore || exit 1
}

# An interrupted run left the settings of the user in a saved copy. Settings
# that were changed since then win.
if git_config pending; then
  git_config save && git_config restore || exit 1
fi

# With spex-worktrees, enable the git extension, or install the bundled one when
# it is missing.
case ",$1," in
  *,spex-worktrees,*)
    if ! git_enabled; then
      specify extension enable git >/dev/null 2>&1 || add_git
      if git_enabled; then
        echo "Enabled git extension (required by spex-worktrees for branch creation)" >&2
      else
        refuse_without_git
      fi
    fi
    ;;
esac

git_enabled || exit 0
lost=""
settings="are back to the defaults"
if git_files_lost; then
  lost="files"
  # A saved copy is left by an interrupted run.
  if [ -f "$GIT_FOLDER/git-config.yml" ] || [ -f .specify/.git-config.saved.yml ]; then
    settings="are kept"
  fi
fi
! git_hooks_lost || lost="${lost:+$lost and }hooks"
[ -n "$lost" ] || exit 0

# Only a reinstall registers the hooks and brings the files back.
add_git --force
if git_enabled && ! git_files_lost && ! git_hooks_lost; then
  case "$lost" in
    files*) echo "NOTE: reinstalled the git extension, whose $lost were missing; its settings $settings" >&2 ;;
    *) echo "NOTE: restored the hooks of the git extension, which were missing from $HOOKS" >&2 ;;
  esac
  exit 0
fi

{
  case "$lost" in
    files) echo "ERROR: the files of the git extension are missing from $GIT_FOLDER and could not be restored" ;;
    files*) echo "ERROR: the files and hooks of the git extension are missing and could not be restored" ;;
    *) echo "ERROR: the hooks of the git extension are missing from $HOOKS and could not be restored" ;;
  esac
  echo "Without them, a new feature does not get its own branch."
  [ -z "$message" ] || printf '%s\n' "$message" | sed 's/^/  /'
  echo "Setup stopped before it changed any spex extension or the stored selection."
  echo "Run specify extension add git --force, then run setup again (/spex:init or \$cc-spex-init)."
} >&2
exit 1
