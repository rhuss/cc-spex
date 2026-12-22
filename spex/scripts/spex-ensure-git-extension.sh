#!/bin/sh
# spex-ensure-git-extension.sh - Make sure spex-worktrees has the git extension
#
# Usage (from the project root):
#   spex-ensure-git-extension.sh <comma-separated selection>
#
# spex-worktrees needs the spec-kit git extension for branch creation. Without
# it, specify would fall back to a hand-made branch in the main checkout, so a
# selection with spex-worktrees is refused when the git extension cannot be
# enabled or added.
#
# Setup runs this once the selection is known and before it reinstalls or
# changes any extension, so a refusal leaves the project as it was. The script
# changes nothing but the git extension.
#
# Exit codes: 0 the selection has no spex-worktrees, or git is enabled
#             1 refused, with the reason and the fixes on stderr
#             2 usage error

set -u

REGISTRY=".specify/extensions/.registry"

if [ $# -ne 1 ]; then
  echo "Usage: spex-ensure-git-extension.sh <comma-separated selection>" >&2
  exit 2
fi

case ",$1," in
  *,spex-worktrees,*) ;;
  *) exit 0 ;;
esac

git_enabled() {
  jq -e '.extensions.git.enabled == true' "$REGISTRY" >/dev/null 2>&1
}

git_enabled && exit 0

# Enable it, or install the bundled git extension when it is missing.
specify extension enable git >/dev/null 2>&1 || specify extension add git >/dev/null 2>&1 || true
if git_enabled; then
  echo "Enabled git extension (required by spex-worktrees for branch creation)" >&2
  exit 0
fi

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
