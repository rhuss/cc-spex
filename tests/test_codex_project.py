#!/usr/bin/env python3
"""Contract tests for current Codex project setup."""

import json
from pathlib import Path
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
TOOL = ROOT / "spex/scripts/configure-codex-project.py"


class CodexProjectTests(unittest.TestCase):
    """Verify security-mode configuration and ownership behavior."""

    def run_tool(self, root, security="yolo"):
        """Run the configurator and require a successful JSON response."""
        result = subprocess.run(
            ["python3", str(TOOL), "--root", str(root), "--security", security],
            capture_output=True, text=True, check=False,
        )
        self.assertEqual(result.returncode, 0, result.stderr or result.stdout)
        return json.loads(result.stdout)

    def test_yolo_is_unrestricted_without_prompts(self):
        """YOLO uses Codex's unrestricted sandbox and never asks for approval."""
        with tempfile.TemporaryDirectory() as raw:
            root = Path(raw)
            payload = self.run_tool(root)
            config = (root / ".codex/config.toml").read_text()
            self.assertEqual(payload["security"], "yolo")
            self.assertEqual(payload["permissions"], "danger-full-access")
            self.assertIn('sandbox_mode = "danger-full-access"', config)
            self.assertIn('approval_policy = "never"', config)
            self.assertNotIn("[permissions.spex-project", config)
            self.assertNotIn("enabled = false", config)

    def test_autonomous_covers_linked_worktree_git_with_bounded_permissions(self):
        """Autonomous bounds writes while auto-reviewing requests beyond them."""
        with tempfile.TemporaryDirectory() as raw:
            repository = Path(raw) / "repository"
            worktree = Path(raw) / "feature"
            subprocess.run(["git", "init", "-q", str(repository)], check=True)
            subprocess.run(["git", "-C", str(repository), "config", "user.name", "Test"], check=True)
            subprocess.run(["git", "-C", str(repository), "config", "user.email", "test@example.invalid"], check=True)
            subprocess.run(["git", "-C", str(repository), "commit", "--allow-empty", "-q", "-m", "initial"], check=True)
            subprocess.run(["git", "-C", str(repository), "worktree", "add", "-q", "-b", "feature", str(worktree)], check=True)
            payload = self.run_tool(worktree, "autonomous")
            config = (worktree / ".codex/config.toml").read_text()
            self.assertEqual(payload["security"], "autonomous")
            self.assertEqual(payload["permissions"], "spex-project")
            self.assertIn('approval_policy = "on-request"', config)
            self.assertIn('approvals_reviewer = "auto_review"', config)
            self.assertIn(json.dumps(str((repository / ".git").resolve())) + ' = "write"', config)
            self.assertIn("enabled = false", config)

    def test_refresh_preserves_user_guidance_and_is_idempotent(self):
        """Refresh only owns sentinel blocks and produces stable bytes."""
        with tempfile.TemporaryDirectory() as raw:
            root = Path(raw)
            subprocess.run(["git", "init", "-q", str(root)], check=True)
            (root / "AGENTS.md").write_text("# Team rules\n")
            self.run_tool(root, "autonomous")
            first_config = (root / ".codex/config.toml").read_bytes()
            first_agents = (root / "AGENTS.md").read_bytes()
            self.run_tool(root, "autonomous")
            self.assertEqual(first_config, (root / ".codex/config.toml").read_bytes())
            self.assertEqual(first_agents, (root / "AGENTS.md").read_bytes())
            self.assertTrue((root / "AGENTS.md").read_text().startswith("# Team rules\n"))

    def test_safe_removes_only_managed_permissions(self):
        """Safe mode removes Spex permissions and retains user configuration."""
        with tempfile.TemporaryDirectory() as raw:
            root = Path(raw)
            subprocess.run(["git", "init", "-q", str(root)], check=True)
            self.run_tool(root)
            path = root / ".codex/config.toml"
            path.write_text(path.read_text() + '\nmodel = "user-choice"\n')
            self.run_tool(root, "safe")
            self.assertEqual(path.read_text(), 'model = "user-choice"\n')

    def test_refuses_user_owned_permission_selector(self):
        """Setup never silently replaces a user's existing Codex policy."""
        with tempfile.TemporaryDirectory() as raw:
            root = Path(raw)
            subprocess.run(["git", "init", "-q", str(root)], check=True)
            path = root / ".codex/config.toml"
            path.parent.mkdir()
            path.write_text('approval_policy = "on-request"\n')
            result = subprocess.run(
                ["python3", str(TOOL), "--root", str(root), "--security", "yolo"],
                capture_output=True, text=True, check=False,
            )
            self.assertEqual(result.returncode, 1)
            self.assertIn("refusing to override", result.stdout)
            self.assertEqual(path.read_text(), 'approval_policy = "on-request"\n')

    def test_refuses_quoted_user_owned_permission_selectors(self):
        """Quoted TOML keys and table segments retain user ownership."""
        configurations = (
            '"sandbox_mode" = "workspace-write"\n',
            '[permissions."spex-project"]\n',
            '"approval\\u005fpolicy" = "on-request"\n',
            '[permissions."spex\\u002dproject"]\n',
        )
        for configuration in configurations:
            with self.subTest(configuration=configuration), tempfile.TemporaryDirectory() as raw:
                root = Path(raw)
                path = root / ".codex/config.toml"
                path.parent.mkdir()
                path.write_text(configuration)
                result = subprocess.run(
                    ["python3", str(TOOL), "--root", str(root), "--security", "yolo"],
                    capture_output=True, text=True, check=False,
                )
                self.assertEqual(result.returncode, 1)
                self.assertIn("refusing to override", result.stdout)
                self.assertEqual(path.read_text(), configuration)

    def merge_guidance(self, root, harness, expected=0):
        """Merge only the AGENTS.md guidance of one harness."""
        result = subprocess.run(
            ["python3", str(TOOL), "--root", str(root), "--guidance-only", harness],
            capture_output=True, text=True, check=False,
        )
        self.assertEqual(result.returncode, expected, result.stderr or result.stdout)
        return json.loads(result.stdout)

    def test_opencode_guidance_keeps_user_content(self):
        """OpenCode guidance is a managed block; text around it is the user's."""
        with tempfile.TemporaryDirectory() as raw:
            root = Path(raw)
            path = root / "AGENTS.md"
            path.write_text("# Team rules\n\nBe kind.\n")
            self.merge_guidance(root, "opencode")
            path.write_text(path.read_text() + "\n# More rules\n")
            first = path.read_text()
            self.merge_guidance(root, "opencode")
            self.assertEqual(first, path.read_text())
            self.assertTrue(first.startswith("# Team rules\n\nBe kind.\n"))
            self.assertTrue(first.endswith("\n# More rules\n"))
            self.assertEqual(1, first.count("# spex: Spec-Driven Development Plugin"))
            self.assertFalse((root / ".codex").exists())

    def test_codex_and_opencode_guidance_live_side_by_side(self):
        """Each harness owns its own block."""
        with tempfile.TemporaryDirectory() as raw:
            root = Path(raw)
            self.merge_guidance(root, "codex")
            self.merge_guidance(root, "opencode")
            both = (root / "AGENTS.md").read_text()
            self.merge_guidance(root, "codex")
            self.assertEqual(both, (root / "AGENTS.md").read_text())
            self.assertIn("## Spex workflow in Codex", both)
            self.assertIn("# spex: Spec-Driven Development Plugin", both)

    def test_guidance_of_earlier_setups_is_replaced(self):
        """Up to 6.5.0 setup wrote the OpenCode guidance without markers."""
        current = (ROOT / "tests/fixtures/agents-md/opencode-6.5.0.md").read_text()
        older = current.replace(
            "(specify through review-code; finish or submit then verifies)",
            "(specify through verify)",
        )
        self.assertNotEqual(current, older)
        for text in (current, older):
            with self.subTest(older=text is older), tempfile.TemporaryDirectory() as raw:
                root = Path(raw)
                path = root / "AGENTS.md"
                path.write_text(text + "\n# Added by the team\n")
                self.merge_guidance(root, "opencode")
                merged = path.read_text()
                self.assertEqual(1, merged.count("# spex: Spec-Driven Development Plugin"))
                self.assertTrue(merged.startswith("<!-- >>> spex managed OpenCode guidance"))
                self.assertTrue(merged.endswith("\n# Added by the team\n"))

    def test_edited_guidance_of_earlier_setups_is_kept(self):
        """A text that the user changed is not replaced."""
        with tempfile.TemporaryDirectory() as raw:
            root = Path(raw)
            path = root / "AGENTS.md"
            text = (ROOT / "tests/fixtures/agents-md/opencode-6.5.0.md").read_text()
            edited = text.replace("## Worktrees\n", "## Worktrees\n\nOur own rule.\n")
            path.write_text(edited)
            self.merge_guidance(root, "opencode")
            self.assertTrue(path.read_text().startswith(edited))

    def test_malformed_opencode_block_is_refused(self):
        """A damaged block is never guessed at."""
        with tempfile.TemporaryDirectory() as raw:
            root = Path(raw)
            path = root / "AGENTS.md"
            path.write_text("<!-- >>> spex managed OpenCode guidance >>>\nmine\n")
            payload = self.merge_guidance(root, "opencode", expected=1)
            self.assertEqual("refused", payload["status"])
            self.assertTrue(path.read_text().endswith("mine\n"))


if __name__ == "__main__":
    unittest.main()
