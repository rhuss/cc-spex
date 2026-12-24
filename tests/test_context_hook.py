#!/usr/bin/env python3
"""Tests for the spex context hook's uninitialized-checkout warning.

Every case runs the real hook script against a throwaway git fixture, so
the real checkout is never touched. Fixtures commit .specify/spex.json
(tracked declaration) and keep .specify/extensions.yml untracked, which is
what a manually created worktree inherits: declaration present, setup
missing.
"""

import json
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
HOOK = REPO_ROOT / "spex" / "scripts" / "hooks" / "context-hook.py"

DECLARATION = '{"extensions":["spex-gates","spex-worktrees"],"security":"safe"}'


class ContextHookWarningTest(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.root = Path(self._tmp.name)
        self.repo = self.root / "proj"
        (self.repo / ".specify").mkdir(parents=True)
        self._git("init", "-q", "-b", "main")
        (self.repo / ".specify" / "spex.json").write_text(DECLARATION)
        (self.repo / "README.md").write_text("hello\n")
        self._git("add", "-f", ".specify/spex.json")
        self._git("add", "README.md")
        self._git("commit", "-qm", "init")

    def tearDown(self):
        self._tmp.cleanup()

    def _git(self, *args, cwd=None):
        subprocess.run(
            [
                "git",
                "-c", "user.email=t@t",
                "-c", "user.name=t",
                "-c", "commit.gpgsign=false",
                "-c", "core.excludesFile=/dev/null",
            ]
            + list(args),
            cwd=str(cwd or self.repo),
            check=True,
            capture_output=True,
        )

    def _run_hook(self, prompt, cwd):
        payload = json.dumps(
            {
                "prompt": prompt,
                "session_id": "ctx-hook-test",
                "cwd": str(cwd),
                "hook_event_name": "UserPromptSubmit",
            }
        )
        result = subprocess.run(
            ["python3", str(HOOK)], input=payload, capture_output=True, text=True
        )
        self.assertEqual(0, result.returncode, result.stderr)
        out = result.stdout.strip()
        return json.loads(out) if out else {}

    def _context(self, prompt, cwd):
        response = self._run_hook(prompt, cwd)
        return response.get("hookSpecificOutput", {}).get("additionalContext", "")

    def _broken_worktree(self):
        """A linked worktree whose main checkout has the untracked setup."""
        (self.repo / ".specify" / "extensions.yml").write_text("extensions: []\n")
        wt = self.root / "wt"
        self._git("worktree", "add", str(wt), "-b", "001-hook-test")
        return wt

    def test_warns_in_broken_worktree(self):
        wt = self._broken_worktree()
        ctx = self._context("hello", wt)
        self.assertIn("<spex-warning>", ctx)
        self.assertIn("manage repair", ctx)
        self.assertIn("scripts/spex-worktree.sh", ctx)

    def test_printed_repair_command_works(self):
        """spex-worktree.sh needs bash: sh is dash on Linux and bash in POSIX
        mode on macOS, and neither can parse it."""
        wt = self._broken_worktree()
        ctx = self._context("hello", wt)
        self.assertIn("Run: /speckit-spex-worktrees-manage repair\n", ctx)
        command = ctx.split("Or directly: ", 1)[1].splitlines()[0]
        result = subprocess.run(command, shell=True, cwd=wt, capture_output=True, text=True)
        self.assertEqual(0, result.returncode, result.stderr)
        self.assertIn("WORKTREE_REPAIRED", result.stdout)
        self.assertEqual("", self._context("hello", wt))

    def test_warns_in_plain_clone_naming_init(self):
        ctx = self._context("hello", self.repo)
        self.assertIn("<spex-warning>", ctx)
        self.assertIn("/spex:init", ctx)
        self.assertNotIn("manage repair", ctx)

    def test_silent_when_healthy(self):
        (self.repo / ".specify" / "extensions.yml").write_text("extensions: []\n")
        ctx = self._context("hello", self.repo)
        self.assertEqual("", ctx)

    def test_no_warning_without_declared_extensions(self):
        (self.repo / ".specify" / "spex.json").write_text('{"extensions":[],"security":"safe"}')
        ctx = self._context("hello", self.repo)
        self.assertEqual("", ctx)

    def test_invalid_spex_json_is_silent(self):
        (self.repo / ".specify" / "spex.json").write_text("not json")
        ctx = self._context("hello", self.repo)
        self.assertEqual("", ctx)

    def test_spex_prompt_gets_warning_and_context(self):
        wt = self._broken_worktree()
        ctx = self._context("/spex:extensions", wt)
        self.assertIn("<spex-warning>", ctx)
        self.assertIn("<spex-context>", ctx)


if __name__ == "__main__":
    unittest.main()
