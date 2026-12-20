"""Detect edits in the main checkout between Finish copy attempts."""

import hashlib
import json
import os
from pathlib import Path
import stat
import sys
import tempfile
from functools import lru_cache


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


def publish_baseline(journal: Path, baseline: dict) -> bool:
    """Make the first complete journal visible without replacing another writer."""
    with tempfile.TemporaryDirectory(prefix=".spex-finish-", dir=journal.parent) as staging:
        staged_journal = Path(staging) / "journal"
        with staged_journal.open("w", encoding="utf-8") as output:
            json.dump(baseline, output)
            output.flush()
            os.fsync(output.fileno())
        try:
            if os.name == "nt":
                os.rename(staged_journal, journal)
            else:
                os.link(staged_journal, journal)
        except FileExistsError:
            return False
    return True


@lru_cache(maxsize=None)
def ignores_case(directory: str) -> bool:
    """Probe the destination directory, since Windows can vary this by directory."""
    with tempfile.TemporaryDirectory(prefix=".spex-case-", dir=directory) as probe:
        return Path(probe).with_name(Path(probe).name.upper()).is_dir()


def same_destination_name(destination: Path, first: str, second: str) -> bool:
    """Check case-only differences according to the directory containing each name."""
    try:
        first_entry = (destination / first).lstat()
        second_entry = (destination / second).lstat()
    except (FileNotFoundError, NotADirectoryError):
        # The original spelling may have been removed since the last attempt.
        pass
    else:
        if first_entry.st_dev != second_entry.st_dev or first_entry.st_ino != second_entry.st_ino:
            return False

    directory = destination
    while directory.is_symlink() or not directory.is_dir():
        if directory == directory.parent:
            return False
        directory = directory.parent
    actual_parent = destination
    for first_part, second_part in zip(first.split("/"), second.split("/")):
        if first_part != second_part and not ignores_case(str(directory)):
            return False
        actual_parent = actual_parent / first_part
        # Use the closest real directory when a component has been removed.
        if actual_parent.parent == directory and not actual_parent.is_symlink() and actual_parent.is_dir():
            directory = actual_parent
    return True


def find_destination_entry(entries: dict, aliases: dict, destination: Path, path: str):
    """Find a recorded entry by exact name or a destination filesystem alias."""
    if path in entries:
        return entries[path]
    for candidate in aliases.get(path.casefold(), []):
        if same_destination_name(destination, path, candidate):
            return entries[candidate]
    return None


def index_spellings(entries: dict) -> dict:
    spellings = {}
    for path in entries:
        spellings.setdefault(path.casefold(), []).append(path)
    return spellings


def validate_destination(destination: Path, main: Path) -> None:
    """Keep the snapshot and copier inside the same main-checkout directory."""
    relative_path = Path(os.path.abspath(destination)).relative_to(os.path.abspath(main))
    if not relative_path.parts:
        raise ValueError("spec destination must be a subdirectory of the main checkout")

    # Check each component so the copier cannot follow a link the snapshot skipped.
    directory = main.resolve()
    for part in relative_path.parts:
        directory = directory / part
        if directory.is_symlink() or directory.resolve() != directory:
            raise ValueError(f"spec destination is reached through a symlink or junction: {directory}")


def start_or_check_retry(source: Path, destination: Path, journal: Path) -> bool:
    """Allow copies over the original destination or already copied bytes."""
    current = snapshot_tree(destination)
    destination_key = os.path.normcase(os.path.abspath(destination))
    if not journal.exists():
        baseline = {"destination": destination_key, "entries": current}
        if publish_baseline(journal, baseline):
            return True

    saved = json.loads(journal.read_text(encoding="utf-8"))
    if saved["destination"] != destination_key:
        raise ValueError("saved Finish destination differs from this attempt")

    original = saved["entries"]
    original_spellings = index_spellings(original)
    current_spellings = index_spellings(current)
    source_entries = snapshot_tree(source)
    conflicts = []
    for path, source_entry in sorted(source_entries.items()):
        before = find_destination_entry(original, original_spellings, destination, path)
        now = find_destination_entry(current, current_spellings, destination, path)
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
        source, destination, journal, main = map(Path, sys.argv[1:])
        validate_destination(destination, main)
        allowed = start_or_check_retry(source, destination, journal)
    except (OSError, ValueError, KeyError, RuntimeError) as error:
        print(f"preserve: could not verify the retry: {error}", file=sys.stderr)
        allowed = False
    sys.exit(0 if allowed else 1)
