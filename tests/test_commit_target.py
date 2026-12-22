#!/usr/bin/env python3
"""Tests for spex/scripts/hooks/shared/commit_target.py (spec 063 FR-009)."""

import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "spex/scripts/hooks/shared/commit_target.py"
sys.path.insert(0, str(SCRIPT.parent))

import commit_target  # noqa: E402

HEREDOC = """git commit -F - <<'EOF'
Don't stop here
cd wt && git commit
git -C wt add .
EOF"""

HEREDOC_IN_QUOTES = """git commit -m "$(cat <<'EOF'
Say "hello", it's fine
cd wt && git -C other commit
EOF
)" """


class CommitTargetTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.base = Path(cls.tmp.name).resolve()
        cls.session = cls.base / "p"
        # Checkouts next to and inside of the session's checkout
        for repo in ("p", "wt", "my dir", "p/a", "p/a/b", "home/repo"):
            path = cls.base / repo
            path.mkdir(parents=True, exist_ok=True)
            subprocess.run(["git", "init", "-q", str(path)], check=True)
        (cls.session / "src").mkdir()
        for name in ("[slug]", "a$b", "{x}", "~"):
            (cls.base / "wt" / name).mkdir()
        (cls.base / "plain").mkdir()  # not a checkout

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def check(self, command, kind, directory="", stages=False):
        command = command.replace("@", str(self.base))
        expected_dir = str(self.base / directory) if directory else ""
        with self.subTest(command=command):
            with mock.patch.dict(os.environ, {"HOME": str(self.base / "home")}):
                result = commit_target.commit_target(command, str(self.session))
            self.assertEqual((kind, expected_dir, stages), result)

    def test_contract_table(self):
        self.check("git commit -m x", "session")
        self.check("git -C ../wt commit -m x", "target", "wt")
        self.check("git -C a -C b commit", "target", "p/a/b")
        self.check('cd "@/my dir" && git add -A && git commit', "target", "my dir", True)
        self.check("cd a && git -C b commit", "target", "p/a/b")
        self.check("cd a && cd b && git commit", "session")
        self.check('cd "$X" && git commit', "session")
        self.check('git -C "$X" commit', "none")
        self.check("git -C /missing commit", "none")
        self.check('echo "git commit"', "session")
        self.check("git status", "none")
        self.check("git commit-graph write", "none")
        self.check("git commit -C HEAD", "session")

    def test_global_options(self):
        self.check("git -c k=v commit", "session")
        self.check("git --no-pager commit", "session")
        self.check("git -c user.name='A B' -C ../wt -c k=v commit", "target", "wt")
        self.check("git --git-dir=x commit", "none")
        self.check("git --git-dir x commit", "none")
        self.check("git --work-tree=x commit", "none")
        self.check("git -C ../wt log && git commit", "session")
        self.check('git -C "" commit', "session")
        self.check("git -c k=v add . && git commit", "session", stages=True)

    def test_wrappers_and_other_commands(self):
        self.check("rtk git commit -m x", "session")
        self.check("rtk git -C ../wt commit -m x", "target", "wt")
        self.check("GIT_EDITOR=true git -C ../wt commit", "target", "wt")
        self.check("/usr/bin/git -C ../wt commit", "target", "wt")
        self.check("git commit-tree HEAD", "none")
        self.check("git -C ../wt commit-graph write", "none")
        self.check("legit commit", "none")
        self.check("ls", "none")
        self.check("", "none")

    def test_paths(self):
        self.check("git -C '@/my dir' commit", "target", "my dir")
        self.check("git -C @/my\\ dir commit", "target", "my dir")
        self.check("cd ../my\\ dir && git commit", "target", "my dir")
        self.check("cd ~/repo && git commit", "target", "home/repo")
        self.check("git -C ~/repo commit", "target", "home/repo")
        self.check("git -C ../wt -C @/p/a commit", "target", "p/a")
        self.check("cd src && git commit", "target", "p")
        self.check("git -C src commit", "target", "p")
        self.check("cd ../plain && git commit", "none")
        self.check("cd /missing && git commit", "none")
        self.check("git -C ../w* commit", "none")
        self.check("git -C `pwd` commit", "none")
        self.check("cd ../w* && git commit", "session")
        self.check("cd $(pwd) && git commit", "session")
        self.check("cd - && git commit", "session")
        self.check("cd && git commit", "session")

    def test_quoted_characters_are_literal(self):
        self.check('git -C "../wt/[slug]" commit', "target", "wt")
        self.check("git -C '../wt/[slug]' commit", "target", "wt")
        self.check("git -C ../wt/\\[slug] commit", "target", "wt")
        self.check('cd "../wt/[slug]" && git commit', "target", "wt")
        self.check("cd '../wt/a$b' && git commit", "target", "wt")
        self.check('git -C "../wt/a\\$b" commit', "target", "wt")
        self.check("git -C '../wt/{x}' commit", "target", "wt")
        self.check("git -C ../wt/[slug] commit", "none")
        self.check('git -C "../wt/a$b" commit', "none")
        self.check('git -C "../wt/`pwd`" commit', "none")
        self.check('cd "~/repo" && git commit', "none")
        self.check("cd ../wt && git -C '~' commit", "target", "wt")

    def test_cd_rules(self):
        self.check("cd ../wt && git status && git commit", "target", "wt")
        self.check("cd ../wt &&\n  git commit", "target", "wt")
        self.check("cd ../wt && \\\n  git commit", "target", "wt")
        self.check("cd ../wt; git commit", "session")
        self.check("cd ../wt || true && git commit", "session")
        self.check("git status && cd ../wt && git commit", "session")
        self.check("(cd ../wt && git commit)", "session")
        self.check("cd ../wt && git commit && cd ../p", "session")
        self.check("cd ../wt && grep -n cd file && git commit", "target", "wt")
        self.check("cd ../wt && git commit -m cd", "target", "wt")
        self.check("cd ../wt && X=1 cd a && git commit", "session")
        self.check("cd ../wt && { cd a; git commit; }", "session")
        self.check("cd ../wt && pushd a && git commit", "session")
        self.check("cd ../wt 2>/dev/null && git commit", "target", "wt")
        self.check("cd ../wt >/dev/null 2>&1 && git commit", "target", "wt")
        self.check("cd a && cd b && git -C ../wt commit", "none")
        self.check("cd a && cd b && git -C @/wt commit", "target", "wt")
        self.check("cd $X && git -C @/wt commit", "target", "wt")

    def test_comments_newlines_and_messages(self):
        self.check("git add -A # note\ngit commit", "session", stages=True)
        self.check("git add -A\ngit commit -m x", "session", stages=True)
        self.check("git -C ../wt commit -m x  # don't push", "target", "wt")
        self.check("# don't push yet\ngit -C ../wt commit -m x", "target", "wt")
        self.check("cd ../wt && git commit -m x  # it's done", "target", "wt")
        self.check("git status # git -C ../wt commit", "none")
        self.check("git -C ../wt commit -m 'fix #12' -a # it's", "target", "wt", True)
        self.check("git -C ../wt commit -m \"# it's\" -a", "target", "wt", True)
        self.check("echo ${#X} $# a#b && git -C ../wt commit", "target", "wt")
        self.check(HEREDOC, "session")
        self.check(HEREDOC_IN_QUOTES, "session")
        self.check("cd ../wt && " + HEREDOC, "target", "wt")
        self.check("cat > notes <<EOF\ndon't\nEOF\ngit -C ../wt commit", "target", "wt")
        self.check('git commit -m "cd wt && git -C other commit"', "session")
        self.check("git commit -m '#12 -a' 2>&1 | tail -3", "session")
        self.check("git commit -m x > log 2>&1 && git push", "session")

    def test_unbalanced_quotes_fall_back(self):
        self.check("git commit -m \"it's", "session")
        self.check("git add . && git commit -m \"it's", "session", stages=True)
        self.check("git commit -am \"it's", "session", stages=True)
        self.check("git -C ../wt commit -m \"it's", "none")
        self.check("git commit-graph write \"", "none")

    def test_two_commits(self):
        self.check("git -C ../wt commit && git commit", "target", "wt")
        self.check("git commit && git -C ../wt commit", "session")
        self.check('git -C "$X" commit && git commit', "none")

    def test_stages(self):
        self.check("git -C a add . && git commit", "session")
        self.check("git -C a add . && git -C a commit", "target", "p/a", True)
        self.check("git add . && git -C a commit", "target", "p/a")
        self.check("git -C src add . && git commit", "session", stages=True)
        self.check("cd ../wt && git -C @/p add . && git commit", "target", "wt")
        self.check('git -C "$X" add . && git commit', "session")
        self.check("git commit -am x", "session", stages=True)
        self.check("git commit --all -m x", "session", stages=True)
        self.check("git commit -sam x", "session", stages=True)
        self.check("git -C a commit -a", "target", "p/a", True)
        self.check("git commit --amend --no-edit", "session")
        self.check("git commit -m -a", "session")
        self.check("git commit -ma", "session")
        self.check("git commit --message -a", "session")
        self.check("git commit --author 'A B' -a", "session", stages=True)
        self.check("git commit -- -a", "session")
        self.check("git commit -m x && git add .", "session")
        self.check('git commit -m "a" -m ";" --all', "session", stages=True)
        self.check("git commit -m '&&' -a", "session", stages=True)
        self.check("git commit -m \\; -a", "session", stages=True)
        self.check("git commit -m 'two\n\nlines' -a", "session", stages=True)

    def test_command_line(self):
        def run(command, *args):
            result = subprocess.run(
                [sys.executable, str(SCRIPT), *args], input=command,
                capture_output=True, text=True, cwd=str(self.base),
            )
            self.assertEqual(0, result.returncode, result.stderr)
            return result.stdout

        session = str(self.session)
        self.assertEqual("session\n\nfalse\n", run("git commit -m x\n", session))
        self.assertEqual(
            f"target\n{self.base / 'wt'}\ntrue\n",
            run("cd ../wt && git add -A && git commit", session),
        )
        self.assertEqual("none\n\nfalse\n", run("git status", session))
        self.assertEqual(f"target\n{self.base / 'wt'}\nfalse\n", run("git -C wt commit"))


if __name__ == "__main__":
    unittest.main()
