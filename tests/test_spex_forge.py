"""Verify forge routing and review request behavior."""

import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, call, patch


SCRIPT = Path(__file__).resolve().parents[1] / "spex/scripts/spex-forge.py"
spec = importlib.util.spec_from_file_location("spex_forge", SCRIPT)
spex_forge = importlib.util.module_from_spec(spec)
spec.loader.exec_module(spex_forge)


def checkout(target, source, provider="", web_root=""):
    values = {
        ("remote",): "origin\nupstream",
        ("remote", "get-url", "--", "upstream"): target,
        ("remote", "get-url", "--push", "--", "origin"): source,
        ("remote", "get-url", "--push", "--", "upstream"): target,
        ("config", "--local", "--get", "spex.forge"): provider,
        ("config", "--local", "--get", "spex.forge-url"): web_root,
        ("branch", "--show-current"): "feature/review",
        ("rev-parse", "--show-toplevel"): os.getcwd(),
    }
    with patch.object(spex_forge, "git", side_effect=lambda *args, **kw: values.get(args, "")):
        forge = spex_forge.Forge()
        link = forge.link(forge.branch, "specs/Review Guide.md")
    return forge, link


class ForgeTests(unittest.TestCase):
    def test_github_fork_create_and_label_delta(self):
        forge, link = checkout("git@github.com:team/base.git", "https://github.com/dev/fork.git")
        self.assertEqual(forge.push_remote, "origin")
        self.assertEqual(link, "https://github.com/dev/fork/blob/feature/review/specs/Review%20Guide.md")
        review = {"number": 2, "html_url": "https://github.com/team/base/pull/2"}
        forge.request = Mock(return_value=review)
        forge.create("feature/review", "master", "Review", "Body")
        forge.request.assert_called_once_with("POST", "/repos/team/base/pulls", {
            "head": "dev:feature/review", "base": "master", "title": "Review", "body": "Body",
        })
        forge.request.reset_mock()
        forge.pages = Mock(return_value=iter([{"id": 1, "name": "old"}, {"id": 2, "name": "approved"}]))
        forge.update({**review, "labels": [{"name": "old"}, {"name": "unrelated"}]}, replace=["old", "approved"])
        self.assertEqual(forge.request.call_args_list, [
            call("POST", "/repos/team/base/issues/2/labels", {"labels": ["approved"]}),
            call("DELETE", "/repos/team/base/issues/2/labels/old"),
        ])

    def test_gitlab_subgroup_target_and_project_scoped_iid(self):
        forge, link = checkout("https://gitlab.com/group/sub/base.git", "git@gitlab.com:dev/fork.git")
        self.assertEqual(link, "https://gitlab.com/dev/fork/-/blob/feature/review/specs/Review%20Guide.md")
        review = {"id": 510, "iid": 11, "web_url": "https://gitlab.com/group/sub/base/-/merge_requests/11"}
        forge.request = Mock(side_effect=[{"id": 120}, review, review])
        created = forge.create("feature/review", "trunk", "Review", "Body")
        self.assertEqual(forge.result(created, "created")["number"], 11)
        self.assertEqual(forge.request.call_args_list, [
            call("GET", "/projects/group%2Fsub%2Fbase"),
            call("POST", "/projects/dev%2Ffork/merge_requests", {
                "source_branch": "feature/review", "target_branch": "trunk", "target_project_id": 120,
                "title": "Review", "description": "Body",
            }),
        ])
        forge.pages = Mock(return_value=iter([{"id": 1, "name": "old"}, {"id": 2, "name": "approved"}]))
        forge.update({**review, "labels": ["old", "unrelated"]}, replace=["old", "approved"])
        forge.request.assert_called_with("PUT", "/projects/group%2Fsub%2Fbase/merge_requests/11", {
            "add_labels": "approved", "remove_labels": "old",
        })

    def test_forgejo_uses_source_branch_link(self):
        forge, link = checkout("https://codeberg.org/team/base.git", "git@codeberg.org:dev/fork.git")
        self.assertEqual(forge.provider, "forgejo")
        self.assertEqual(link, "https://codeberg.org/dev/fork/src/branch/feature/review/specs/Review%20Guide.md")

    def test_distinct_http_ports_do_not_match(self):
        forge, _ = checkout("http://localhost:3000/team/base.git", "http://localhost:4000/dev/fork.git", "gitea")
        self.assertEqual(forge.push_remote, "upstream")

    def test_custom_web_root_maps_same_ssh_endpoint(self):
        forge, link = checkout("git@git.example.test:team/base.git",
                               "ssh://git@git.example.test:22/dev/fork.git",
                               "gitea", "https://review.example.test/forge")
        self.assertEqual(forge.push_remote, "origin")
        self.assertEqual(forge.source_repo, "dev/fork")
        self.assertEqual(link, "https://review.example.test/forge/dev/fork/src/branch/feature/review/specs/Review%20Guide.md")
        self.assertEqual(forge.source_location("git@different.test:dev/fork.git"), ("", ""))
        self.assertEqual(forge.source_location("ssh://git@git.example.test:2222/dev/fork.git"), ("", ""))

    def test_http_forks_must_share_the_configured_instance_path(self):
        forge, link = checkout("https://git.example.test/a/team/base.git",
                               "https://git.example.test/a/dev/fork.git",
                               "gitea", "https://review.example.test/a")
        self.assertEqual(forge.push_remote, "origin")
        self.assertEqual(link, "https://review.example.test/a/dev/fork/src/branch/feature/review/specs/Review%20Guide.md")
        self.assertEqual(forge.source_location("https://git.example.test/another/dev/fork.git"), ("", ""))
        self.assertEqual(forge.source_location("https://review.example.test/b/dev/fork.git"), ("", ""))

    def test_short_forge_page_can_still_have_more_results(self):
        forge, _ = checkout("https://gitea.com/team/base.git", "https://gitea.com/dev/fork.git")
        review = {"number": 2, "head": {"ref": "feature/review", "repo": {"full_name": "dev/fork"}},
                  "base": {"ref": "master"}}
        forge.request = Mock(side_effect=[
            [{**review, "head": {"ref": "other"}}], [review], [],
        ])
        self.assertEqual(forge.find("feature/review", "master"), review)
        self.assertEqual(forge.request.call_count, 2)
        self.assertIn("page=2", forge.request.call_args.args[1])

    def test_live_base_is_fetched_with_no_tracking_ref_and_cached_head_is_not_used(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            remote = root / "remote"
            local = root / "local"
            subprocess.run(["git", "init", "--initial-branch=trunk", str(remote)], check=True, capture_output=True)
            subprocess.run(["git", "-C", str(remote), "-c", "user.name=Spex Test",
                            "-c", "user.email=spex@example.com", "commit", "--allow-empty", "-m", "Base"],
                           check=True, capture_output=True)
            subprocess.run(["git", "init", str(local)], check=True, capture_output=True)
            subprocess.run(["git", "-C", str(local), "remote", "add", "upstream", str(remote)],
                           check=True, capture_output=True)
            command = [sys.executable, str(SCRIPT)]
            context = subprocess.check_output([*command, "context"], cwd=local, text=True)
            self.assertEqual(json.loads(context)["default_branch"], "trunk")
            commit = subprocess.check_output([*command, "base-ref", "--base", "trunk"], cwd=local, text=True).strip()
            expected = subprocess.check_output(["git", "-C", str(remote), "rev-parse", "HEAD"], text=True).strip()
            self.assertEqual(commit, expected)
            subprocess.run(["git", "-C", str(local), "symbolic-ref", "refs/remotes/upstream/HEAD",
                            "refs/remotes/upstream/trunk"], check=True)
            subprocess.run(["git", "-C", str(local), "remote", "set-url", "upstream", str(root / "missing")],
                           check=True)
            context = subprocess.check_output([*command, "context"], cwd=local, text=True)
            self.assertEqual(json.loads(context)["default_branch"], "")
            failed = subprocess.run([*command, "base-ref", "--base", "trunk"], cwd=local,
                                    text=True, capture_output=True)
            self.assertNotEqual(failed.returncode, 0)
            self.assertIn("Git fetch failed", failed.stderr)

    def test_http_is_rejected_before_credentials_or_transport(self):
        for provider in ("github", "gitlab", "gitea", "forgejo"):
            with self.subTest(provider=provider):
                forge, _ = checkout(
                    "http://127.0.0.1:3000/team/base.git",
                    "http://127.0.0.1:3000/dev/fork.git",
                    provider,
                )
                forge.token = Mock()
                with patch.object(spex_forge, "build_opener") as opener, \
                     patch.object(spex_forge.subprocess, "run") as command:
                    with self.assertRaisesRegex(spex_forge.ForgeError, "requires HTTPS"):
                        forge.request("GET", "/reviews")
                forge.token.assert_not_called()
                opener.assert_not_called()
                command.assert_not_called()

    def test_publish_update_failure_is_fatal_and_skips_labels(self):
        forge, _ = checkout("https://github.com/team/base.git", "https://github.com/dev/fork.git")
        review_url = "https://github.com/team/base/pull/2"
        forge.find = Mock(return_value={"number": 2, "html_url": review_url})
        forge.request = Mock(side_effect=spex_forge.ForgeError("PATCH rejected"))
        with tempfile.TemporaryDirectory() as temp:
            body_file = Path(temp) / "body.md"
            body_file.write_text("New body", encoding="utf-8")
            with patch.object(spex_forge, "git", return_value="ok"), \
                 patch.object(spex_forge, "Forge", return_value=forge), \
                 patch.object(sys, "argv", ["spex-forge", "publish", "--base", "main",
                                            "--title", "New title", "--body-file", str(body_file),
                                            "--update", "--label", "review"]), \
                 patch("sys.stdout") as stdout, patch("sys.stderr") as stderr:
                self.assertEqual(spex_forge.main(), 1)
        stdout.write.assert_not_called()
        self.assertIn(f"Could not update {review_url}: PATCH rejected", stderr.write.call_args_list[0].args[0])
        forge.request.assert_called_once_with("PATCH", "/repos/team/base/pulls/2", {
            "title": "New title", "body": "New body",
        })

    def test_publish_label_timeout_keeps_created_review(self):
        forge, _ = checkout("https://github.com/team/base.git", "https://github.com/dev/fork.git")
        review_url = "https://github.com/team/base/pull/2"
        forge.find = Mock(return_value=None)
        forge.create = Mock(return_value={"number": 2, "html_url": review_url})
        with tempfile.TemporaryDirectory() as temp:
            body_file = Path(temp) / "body.md"
            body_file.write_text("Review", encoding="utf-8")
            args = SimpleNamespace(head=None, base="main", title="Review", body_file=body_file,
                                   update=False, label=["review"], replace_label=())
            with patch.object(spex_forge, "git", return_value="ok"), \
                 patch.object(spex_forge.shutil, "which", return_value="gh"), \
                 patch.object(spex_forge.subprocess, "run", side_effect=subprocess.TimeoutExpired("gh", 30)), \
                 patch("sys.stderr") as stderr:
                result = forge.publish(args)
        self.assertEqual(result, {"action": "created", "provider": "github", "number": 2, "url": review_url})
        self.assertIn("GitHub GET timed out", stderr.write.call_args_list[0].args[0])

    def test_plain_git_pushes_and_reports_master(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            bare, clone = root / "remote.git", root / "checkout"
            env = {**os.environ, "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": os.devnull}

            def run(*args, cwd=root):
                return subprocess.run(args, cwd=cwd, env=env, check=True, text=True, capture_output=True)

            run("git", "init", "--bare", "--initial-branch=master", str(bare))
            run("git", "clone", str(bare), str(clone))
            run("git", "-c", "user.name=Spex Test", "-c", "user.email=spex@example.com",
                "commit", "--allow-empty", "-m", "Initial", cwd=clone)
            run("git", "push", "origin", "master", cwd=clone)
            run("git", "switch", "-c", "feature/manual", cwd=clone)
            body = root / "body.md"
            body.write_text("Review", encoding="utf-8")
            result = run(sys.executable, str(SCRIPT), "publish", "--title", "Review",
                         "--body-file", str(body), cwd=clone)
            self.assertEqual(json.loads(result.stdout), {
                "action": "manual", "provider": "none", "head": "feature/manual", "base": "master",
            })
            self.assertIn("origin:feature/manual into origin:master", result.stderr)
            run("git", "--git-dir", str(bare), "show-ref", "--verify", "refs/heads/feature/manual")


if __name__ == "__main__":
    unittest.main()
