"""Detect edits in the main checkout between Finish copy attempts."""

import hashlib
import json
import os
from pathlib import Path
import stat
import sys


def snapshot_tree(root: Path) -> dict:
    """Record contents and entry types without following symlinks."""
    entries = {}

    def visit(path: Path) -> None:
        try:
            mode = path.lstat().st_mode
        except FileNotFoundError:
            return

        relative_path = path.relative_to(root).as_posix()
        if stat.S_ISLNK(mode):
            entries[relative_path] = ["link", os.readlink(path)]
        elif stat.S_ISDIR(mode):
            entries[relative_path] = ["directory"]
            for child in path.iterdir():
                visit(child)
        elif stat.S_ISREG(mode):
            digest = hashlib.sha256()
            with path.open("rb") as source:
                for chunk in iter(lambda: source.read(65536), b""):
                    digest.update(chunk)
            entries[relative_path] = ["file", digest.hexdigest()]
        else:
            raise ValueError(f"unsupported spec entry {path}")

    visit(root)
    return entries


def start_or_check_retry(source: Path, destination: Path, journal: Path) -> bool:
    """Allow copies over the original destination or already copied bytes."""
    current = snapshot_tree(destination)
    destination_key = os.path.normcase(os.path.abspath(destination))
    if not journal.exists():
        # Exclusive creation keeps a second attempt from resetting the baseline.
        baseline = json.dumps({"destination": destination_key, "entries": current})
        try:
            with journal.open("x", encoding="utf-8") as new_journal:
                new_journal.write(baseline)
        except FileExistsError:
            pass
        else:
            return True

    saved = json.loads(journal.read_text(encoding="utf-8"))
    if saved["destination"] != destination_key:
        raise ValueError("saved Finish destination differs from this attempt")

    original = saved["entries"]
    source_entries = snapshot_tree(source)
    conflicts = []
    for path, source_entry in sorted(source_entries.items()):
        before = original.get(path)
        now = current.get(path)
        if now == before or now == source_entry:
            continue
        if now is None and before == ["directory"] and source_entry != ["directory"]:
            # Removing a directory that blocked a file replacement permits a retry.
            continue
        conflicts.append(path)

    for path in conflicts:
        print(f"preserve: {path} changed in the main checkout. Reconcile it before retrying.", file=sys.stderr)
    return len(conflicts) == 0


if __name__ == "__main__":
    try:
        source, destination, journal = sys.argv[1:]
        allowed = start_or_check_retry(Path(source), Path(destination), Path(journal))
    except (OSError, ValueError, KeyError) as error:
        print(f"preserve: could not verify the retry: {error}", file=sys.stderr)
        allowed = False
    sys.exit(0 if allowed else 1)
