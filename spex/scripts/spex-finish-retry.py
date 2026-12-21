"""Detect edits in the main checkout between Finish copy attempts."""

from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import stat
from string import ascii_letters
import sys
import tempfile


ASCII_CASE_SWAP = str.maketrans(ascii_letters, ascii_letters.swapcase())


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


def ignores_case(directory: str) -> bool | None:
    """Check an existing name without writing into the destination directory."""
    names = set(os.listdir(directory))
    for name in sorted(names):
        alternate = name.translate(ASCII_CASE_SWAP)
        if alternate == name:
            continue
        if alternate in names:
            # Two directory entries can share an inode on case-sensitive disks.
            return False
        try:
            existing = (Path(directory) / name).lstat()
            alternate_entry = (Path(directory) / alternate).lstat()
        except FileNotFoundError:
            return False
        return os.path.samestat(existing, alternate_entry)
    # An empty directory or one with no cased names gives us no evidence.
    return None


def directory_case_rules(destination: Path, entries: dict) -> dict:
    """Record each directory separately because case handling can vary by directory."""
    rules = {}
    for path, entry in entries.items():
        if entry == ["directory"]:
            rules[path] = ignores_case(str(destination / path))
    return rules


def same_destination_name(
    destination: Path, first: str, second: str, current_case: dict, original_case: dict
) -> bool:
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

    recorded_parent = Path()
    for first_part, second_part in zip(first.split("/"), second.split("/")):
        if first_part != second_part:
            parent_name = recorded_parent.as_posix()
            ignores_letter_case = current_case.get(parent_name)
            if ignores_letter_case is None:
                ignores_letter_case = original_case.get(parent_name)
            if ignores_letter_case is False:
                return False
            # An older journal may lack evidence for a now-empty directory.
            # Treat it as a possible alias so a deletion still needs reconciliation.
        recorded_parent = recorded_parent / second_part
    return True


def find_destination_entry(
    entries: dict, aliases: dict, destination: Path, path: str, current_case: dict, original_case: dict
):
    """Find a recorded entry by exact name or a destination filesystem alias."""
    if path in entries:
        return entries[path]
    for candidate in aliases.get(path.casefold(), []):
        if same_destination_name(destination, path, candidate, current_case, original_case):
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


def start_or_check_retry(source: Path, destination: Path, journal: Path) -> tuple[bool, bool]:
    """Return whether it is safe to proceed and whether copying can be skipped."""
    current = snapshot_tree(destination)
    current_case = directory_case_rules(destination, current)
    destination_key = os.path.normcase(os.path.abspath(destination))
    if not journal.exists():
        baseline = {"destination": destination_key, "entries": current, "directory_case": current_case}
        if publish_baseline(journal, baseline):
            return True, False

    saved = json.loads(journal.read_text(encoding="utf-8"))
    if saved["destination"] != destination_key:
        raise ValueError("saved Finish destination differs from this attempt")

    original = saved["entries"]
    original_case = saved.get("directory_case", {})
    original_spellings = index_spellings(original)
    current_spellings = index_spellings(current)
    source_entries = snapshot_tree(source)
    conflicts = []
    up_to_date = True
    for path, source_entry in sorted(source_entries.items()):
        now = find_destination_entry(current, current_spellings, destination, path, current_case, {})
        if now == source_entry:
            continue
        up_to_date = False
        before = find_destination_entry(
            original, original_spellings, destination, path, current_case, original_case
        )
        if now == before:
            continue
        if now is None and before == ["directory"] and source_entry != ["directory"]:
            # Removing a directory that blocked a file replacement permits a retry.
            continue
        conflicts.append(path)

    for path in conflicts:
        print(f"preserve: {path} changed in the main checkout. Reconcile it before retrying.", file=sys.stderr)
    return not conflicts, up_to_date


if __name__ == "__main__":
    try:
        source, destination, journal, main = map(Path, sys.argv[1:])
        validate_destination(destination, main)
        allowed, up_to_date = start_or_check_retry(source, destination, journal)
        if allowed and up_to_date:
            print("UP_TO_DATE")
    except (OSError, ValueError, KeyError, RuntimeError) as error:
        print(f"preserve: could not verify the retry: {error}", file=sys.stderr)
        allowed = False
    sys.exit(0 if allowed else 1)
