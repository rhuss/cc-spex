#!/bin/sh
# Load the shared forge command from the installed spex extension.
SCRIPT_DIR=$(CDPATH= cd "$(dirname "$0")" && pwd) || exit 1
for cmd in python3 py python; do
  command -v "$cmd" >/dev/null 2>&1 && exec "$cmd" "$SCRIPT_DIR/spex-forge.py" "$@"
done
echo "ERROR: No Python interpreter found (tried python3, py, python)" >&2
exit 1
