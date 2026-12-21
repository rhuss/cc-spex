"""Exercise publication failures and the destination filesystem's name rules."""

from concurrent.futures import ThreadPoolExecutor
import importlib.util
import json
import os
from pathlib import Path
import stat
import tempfile
import unittest
from unittest.mock import patch


script = Path(__file__).resolve().parents[1] / "spex/scripts/spex-finish-retry.py"
spec = importlib.util.spec_from_file_location("spex_finish_retry", script)
retry = importlib.util.module_from_spec(spec)
spec.loader.exec_module(retry)


class FinishRetryTests(unittest.TestCase):
    def test_case_probe_reads_a_read_only_directory(self):
        with tempfile.TemporaryDirectory() as scratch:
            directory = Path(scratch)
            (directory / "Plan.md").write_text("up to date", encoding="utf-8")
            expected = (directory / "plan.md").exists()
            previous_mode = directory.stat().st_mode
            directory.chmod(stat.S_IRUSR | stat.S_IXUSR)
            try:
                # Windows chmod does not enforce read-only directory access.
                with patch.object(retry.tempfile, "TemporaryDirectory", side_effect=PermissionError):
                    self.assertEqual(retry.ignores_case(str(directory)), expected)
            finally:
                directory.chmod(previous_mode)

    def test_case_probe_distinguishes_two_hard_link_names(self):
        with tempfile.TemporaryDirectory() as scratch:
            directory = Path(scratch)
            original = directory / "Plan.md"
            original.write_text("same inode", encoding="utf-8")
            alias = directory / "plan.md"
            if alias.exists():
                self.skipTest("requires a case-sensitive filesystem")
            os.link(original, alias)
            self.assertFalse(retry.ignores_case(str(directory)))

    def test_failed_write_leaves_no_partial_journal(self):
        def fail_after_partial_write(_baseline, output):
            output.write("{")
            raise OSError("simulated write failure")

        with tempfile.TemporaryDirectory() as scratch:
            root = Path(scratch)
            journal = root / "retry.json"
            with patch.object(retry.json, "dump", side_effect=fail_after_partial_write):
                with self.assertRaisesRegex(OSError, "simulated write failure"):
                    retry.publish_baseline(journal, {"entries": {"plan": "old"}})
            self.assertEqual(list(root.iterdir()), [])
            self.assertTrue(retry.publish_baseline(journal, {"entries": {"plan": "old"}}))
            self.assertEqual(json.loads(journal.read_text(encoding="utf-8")), {"entries": {"plan": "old"}})

    def test_concurrent_publications_leave_one_complete_baseline(self):
        with tempfile.TemporaryDirectory() as scratch:
            root = Path(scratch)
            journal = root / "retry.json"
            with ThreadPoolExecutor(max_workers=2) as workers:
                first = workers.submit(retry.publish_baseline, journal, {"owner": "first"})
                second = workers.submit(retry.publish_baseline, journal, {"owner": "second"})
                first_won = first.result()
                second_won = second.result()
            self.assertNotEqual(first_won, second_won)
            owner = "first" if first_won else "second"
            self.assertEqual(json.loads(journal.read_text(encoding="utf-8")), {"owner": owner})
            self.assertEqual(list(root.iterdir()), [journal])

    def test_case_only_names_follow_real_destination_lookup(self):
        with tempfile.TemporaryDirectory() as scratch:
            root = Path(scratch)
            source = root / "source"
            destination = root / "destination"
            journal = root / "retry.json"
            source.mkdir()
            destination.mkdir()
            (source / "plan.md").write_text("source", encoding="utf-8")
            main_plan = destination / "Plan.md"
            main_plan.write_text("original", encoding="utf-8")
            destination_matches_case_alias = (destination / "plan.md").exists()
            self.assertEqual(retry.start_or_check_retry(source, destination, journal), (True, False))

            main_plan.write_text("new main edit", encoding="utf-8")
            with patch("sys.stderr"):
                accepted, up_to_date = retry.start_or_check_retry(source, destination, journal)
            self.assertEqual(accepted, not destination_matches_case_alias)
            self.assertFalse(up_to_date)
            self.assertEqual(main_plan.read_text(encoding="utf-8"), "new main edit")

            main_plan.unlink()
            with patch("sys.stderr"):
                accepted, up_to_date = retry.start_or_check_retry(source, destination, journal)
            self.assertEqual(accepted, not destination_matches_case_alias)
            self.assertFalse(up_to_date)


if __name__ == "__main__":
    unittest.main()
