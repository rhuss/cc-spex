#!/usr/bin/env python3
"""Atomically configure Spex guidance and permissions for a Codex project.

With --guidance-only it merges just the AGENTS.md block of one harness. OpenCode
uses that too: AGENTS.md belongs to the project, and setup owns only its block.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile


CONFIG_BEGIN = "# >>> spex managed Codex permissions >>>"
CONFIG_END = "# <<< spex managed Codex permissions <<<"
GUIDANCE_MARKERS = {
    name: (
        f"<!-- >>> spex managed {label} guidance >>>",
        f"<!-- <<< spex managed {label} guidance <<< -->",
    )
    for name, label in (("codex", "Codex"), ("opencode", "OpenCode"))
}
# Up to 6.5.0 setup wrote the OpenCode guidance as the whole AGENTS.md, without
# markers. These are the SHA-256 sums of the two texts it had.
UNMARKED_GUIDANCE = re.compile(
    r"^# spex: Spec-Driven Development Plugin$.*?^- `/speckit-implement` - Execute implementation$",
    re.MULTILINE | re.DOTALL,
)
UNMARKED_GUIDANCE_SUMS = (
    "c040562e8fdbf74c3ea982d37095f73d83abd20357a24aa719c9bdb2c095c6d6",
    "a148e7466b953729b007af7edd1f644b7f599fdae1da5cd1fd4e566076bbff3c",
)
TOML_KEY_TOKEN = r'''(?:[A-Za-z0-9_-]+|"(?:\\["\\btnfr]|\\u[0-9A-Fa-f]{4}|\\U[0-9A-Fa-f]{8}|[^"\\])*"|'[^']*')'''
ROOT_ASSIGNMENT = re.compile(r"^\s*(" + TOML_KEY_TOKEN + r")\s*=", re.MULTILINE)
PROFILE_TABLE = re.compile(
    r"^\s*\[\s*(" + TOML_KEY_TOKEN + r")\s*\.\s*(" + TOML_KEY_TOKEN + r")(?:\s*\.|\s*\])",
    re.MULTILINE,
)


class ConfigurationError(Exception):
    """Refuse an unsafe or ambiguous project configuration change."""


def absolute_root(raw):
    """Return an existing absolute project directory."""
    root = Path(raw)
    if not root.is_absolute() or not root.is_dir():
        raise argparse.ArgumentTypeError("--root must be an existing absolute directory")
    return root.resolve()


def git_common_dir(root):
    """Resolve the shared Git metadata directory, including linked worktrees."""
    result = subprocess.run(
        ["git", "-C", str(root), "rev-parse", "--path-format=absolute", "--git-common-dir"],
        capture_output=True,
        text=True,
        timeout=5,
        check=False,
    )
    if result.returncode != 0 or not result.stdout.strip():
        raise ConfigurationError(result.stderr.strip() or "YOLO requires a Git repository")
    path = Path(result.stdout.strip())
    if not path.is_absolute():
        path = root / path
    return path.resolve(strict=True)


def replace_block(existing, begin, end, replacement):
    """Replace one managed block while preserving all user-owned content."""
    if existing.count(begin) != existing.count(end) or existing.count(begin) > 1:
        raise ConfigurationError("malformed Spex-managed block")
    if begin not in existing:
        if not existing:
            return replacement.rstrip() + "\n"
        separator = "\n" if existing.endswith("\n") else "\n\n"
        return existing + separator + replacement.rstrip() + "\n"
    if existing.index(begin) > existing.index(end):
        raise ConfigurationError("malformed Spex-managed block")
    pattern = re.compile(re.escape(begin) + r".*?" + re.escape(end), re.DOTALL)
    updated, count = pattern.subn(replacement.rstrip(), existing)
    if count != 1:
        raise ConfigurationError("could not isolate Spex-managed block")
    return updated


def remove_block(existing, begin, end):
    """Remove one managed block while preserving user-owned content."""
    if existing.count(begin) != existing.count(end) or existing.count(begin) > 1:
        raise ConfigurationError("malformed Spex-managed block")
    if begin not in existing:
        return existing
    pattern = re.compile(r"(?:^|\n)" + re.escape(begin) + r".*?" + re.escape(end) + r"(?:\n|$)", re.DOTALL)
    updated, count = pattern.subn("\n", existing)
    if count != 1:
        raise ConfigurationError("could not isolate Spex-managed block")
    return updated.lstrip("\n")


def decode_toml_key(token):
    """Decode a bare, literal, or basic TOML key segment without third parties."""
    if not token.startswith(('"', "'")):
        return token
    if token.startswith("'"):
        return token[1:-1]
    escapes = {'"': '"', "\\": "\\", "b": "\b", "t": "\t", "n": "\n", "f": "\f", "r": "\r"}
    content = token[1:-1]
    decoded = []
    index = 0
    while index < len(content):
        if content[index] != "\\":
            decoded.append(content[index])
            index += 1
            continue
        marker = content[index + 1]
        if marker in escapes:
            decoded.append(escapes[marker])
            index += 2
            continue
        digits = 4 if marker == "u" else 8
        try:
            decoded.append(chr(int(content[index + 2:index + 2 + digits], 16)))
        except (ValueError, OverflowError):
            return None
        index += 2 + digits
    return "".join(decoded)


def merge_permissions(existing, block):
    """Prepend managed root keys or refresh their existing owned block."""
    if CONFIG_BEGIN in existing:
        return replace_block(existing, CONFIG_BEGIN, CONFIG_END, block)
    root_region = re.split(r"^\s*\[", existing, maxsplit=1, flags=re.MULTILINE)[0]
    conflicts = []
    managed_keys = {"sandbox_mode", "default_permissions", "approval_policy", "approvals_reviewer"}
    for match in ROOT_ASSIGNMENT.finditer(root_region):
        key = decode_toml_key(match.group(1))
        if key in managed_keys:
            conflicts.append(key)
    if any(
        decode_toml_key(match.group(1)) == "permissions"
        and decode_toml_key(match.group(2)) == "spex-project"
        for match in PROFILE_TABLE.finditer(existing)
    ):
        conflicts.append("permissions.spex-project")
    if conflicts:
        raise ConfigurationError(
            "refusing to override user-owned Codex settings: " + ", ".join(conflicts)
        )
    return block.rstrip() + "\n" + ("\n" + existing if existing else "")


def permission_block(root, security):
    """Render current Codex permission-profile configuration."""
    if security == "safe":
        return ""
    if security == "yolo":
        return "\n".join(
            [
                CONFIG_BEGIN,
                '# Generated from .specify/spex.json; edit that declaration, not this block.',
                'sandbox_mode = "danger-full-access"',
                'approval_policy = "never"',
                CONFIG_END,
            ]
        )
    common = json.dumps(str(git_common_dir(root)))
    return "\n".join(
        [
            CONFIG_BEGIN,
            '# Generated from .specify/spex.json; edit that declaration, not this block.',
            'default_permissions = "spex-project"',
            'approval_policy = "on-request"',
            'approvals_reviewer = "auto_review"',
            "",
            '[permissions.spex-project.filesystem]',
            '":minimal" = "read"',
            '":tmpdir" = "write"',
            '":slash_tmp" = "write"',
            '":workspace_roots" = { "." = "write" }',
            common + ' = "write"',
            "",
            "[permissions.spex-project.network]",
            "enabled = false",
            CONFIG_END,
        ]
    )


def atomic_write(path, content):
    """Replace a file atomically without changing its existing mode."""
    path.parent.mkdir(parents=True, exist_ok=True)
    mode = path.stat().st_mode & 0o777 if path.exists() else 0o644
    descriptor, temporary = tempfile.mkstemp(dir=path.parent, prefix=".spex.")
    try:
        with os.fdopen(descriptor, "w", encoding="utf-8") as stream:
            stream.write(content)
            stream.flush()
            os.fsync(stream.fileno())
        os.chmod(temporary, mode)
        os.replace(temporary, path)
    finally:
        Path(temporary).unlink(missing_ok=True)


def merge_guidance(existing, harness):
    """Add or refresh the managed AGENTS.md block of one harness."""
    template_path = (
        Path(__file__).resolve().parent.parent / "templates" / "agents-md" / f"{harness}.md"
    )
    template = template_path.read_text(encoding="utf-8")
    begin, end = GUIDANCE_MARKERS[harness]
    if harness == "opencode" and begin not in existing:
        match = UNMARKED_GUIDANCE.search(existing)
        if match and hashlib.sha256(match.group().encode()).hexdigest() in UNMARKED_GUIDANCE_SUMS:
            return existing[:match.start()] + template.rstrip() + existing[match.end():]
    return replace_block(existing, begin, end, template)


def configure_guidance(args):
    """Apply only the AGENTS.md guidance of one harness."""
    path = args.root / "AGENTS.md"
    guidance = path.read_text(encoding="utf-8") if path.exists() else ""
    updated = merge_guidance(guidance, args.guidance_only)
    if updated != guidance:
        atomic_write(path, updated)
    return {"status": "configured", "guidance_changed": updated != guidance}


def configure(args):
    """Apply the selected security mapping and managed Codex guidance."""
    config_path = args.root / ".codex" / "config.toml"
    agents_path = args.root / "AGENTS.md"
    config = config_path.read_text(encoding="utf-8") if config_path.exists() else ""
    guidance = agents_path.read_text(encoding="utf-8") if agents_path.exists() else ""
    block = permission_block(args.root, args.security)
    updated_config = (
        merge_permissions(config, block)
        if block
        else remove_block(config, CONFIG_BEGIN, CONFIG_END)
    )
    updated_guidance = merge_guidance(guidance, "codex")
    changes = []
    if updated_config != config:
        changes.append((config_path, updated_config))
    if updated_guidance != guidance:
        changes.append((agents_path, updated_guidance))
    for path, content in changes:
        atomic_write(path, content)
    return {
        "status": "configured",
        "security": args.security,
        "permissions": {
            "safe": "unchanged",
            "autonomous": "spex-project",
            "yolo": "danger-full-access",
        }[args.security],
        "config_changed": updated_config != config,
        "guidance_changed": updated_guidance != guidance,
    }


def main():
    """Run the Codex project configurator."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", required=True, type=absolute_root)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--security", choices=("safe", "autonomous", "yolo"))
    mode.add_argument("--guidance-only", choices=tuple(GUIDANCE_MARKERS))
    args = parser.parse_args()
    try:
        payload = configure_guidance(args) if args.guidance_only else configure(args)
    except (ConfigurationError, OSError, subprocess.SubprocessError) as error:
        payload = {"status": "refused", "error": str(error), "config_changed": False}
        json.dump(payload, sys.stdout, sort_keys=True)
        sys.stdout.write("\n")
        return 1
    json.dump(payload, sys.stdout, sort_keys=True)
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
