"""Process-level regression checks for tools/run_tests.sh, no Godot import or game run.

Run: python3 -m unittest discover -s tests/tools -p test_run_tests_shards.py
"""

import json
import os
import pathlib
import shutil
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
MOCK = """#!/usr/bin/env python3
import json, os, sys
if "--import" in sys.argv:
    sys.exit(0)
shard = next(x.split("=")[1] for x in sys.argv if x.startswith("--shard="))
default = {"exit": 0, "lines": ["Godot Engine", "2 passed, 0 failed in 0.12s"]}
spec = json.loads(os.environ["SHARD_MOCK"]).get(shard, default)
for line in spec["lines"]:
    print(line)
sys.exit(spec["exit"])
"""


class RunnerShards(unittest.TestCase):
    def run_mock(self, overrides, jobs=4, part="3/4", *args):
        if shutil.which("bash") is None:
            self.skipTest("bash is needed by the runner")
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            for dirname in ("tools", "tests", "src", "scenes", "assets", "data", "bin", ".godot"):
                (root / dirname).mkdir()
            shutil.copy2(ROOT / "tools/run_tests.sh", root / "tools/run_tests.sh")
            (root / "project.godot").touch()
            (root / ".godot/run_tests_import.stamp").touch()
            mock = root / "fake-godot"
            mock.write_text(MOCK, encoding="utf-8")
            mock.chmod(0o755)
            env = dict(os.environ, GODOT=str(mock), SHARD_MOCK=json.dumps(overrides))
            return subprocess.run(
                [
                    "bash",
                    str(root / "tools/run_tests.sh"),
                    f"--jobs={jobs}",
                    f"--part={part}",
                    *args,
                ],
                env=env,
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                check=False,
                timeout=30,
            )

    def test_four_valid_children_are_counted(self):
        result = self.run_mock({})
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn("8 passed, 0 failed (4 processes)", result.stdout)
        for k in range(4):
            self.assertIn(
                f"Shard {12 + k}/16 (process {k}): exit=0, summaries=1, passed=2, failed=0",
                result.stdout,
            )

    def test_silent_launch_failure_reports_exact_child_and_exit(self):
        result = self.run_mock({"15/16": {"exit": 127, "lines": []}})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Shard 15/16 (process 3): missing or empty child log.", result.stdout)
        self.assertIn(
            "Shard 15/16 (process 3): exit=127, summaries=0, passed=0, failed=0",
            result.stdout,
        )
        self.assertIn("6 passed, 0 failed (4 processes)", result.stdout)

    def test_crash_after_banner_reports_child_and_summary(self):
        result = self.run_mock({"14/16": {"exit": 139, "lines": ["Godot Engine"]}})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Shard 14/16 (process 2): expected one terminal summary, found 0.", result.stdout)
        self.assertIn("Shard 14/16 (process 2): exit=139, summaries=0", result.stdout)

    def test_success_without_summary_is_not_a_green_shard(self):
        result = self.run_mock({"13/16": {"exit": 0, "lines": ["Godot Engine"]}})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("exit=0, summaries=0", result.stdout)

    def test_duplicate_summaries_are_not_silently_aggregated(self):
        result = self.run_mock(
            {"15/16": {"exit": 0, "lines": ["2 passed, 0 failed in 1.0s"] * 2}}
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("expected one terminal summary, found 2", result.stdout)

    def test_individually_empty_filtered_shard_allowed(self):
        result = self.run_mock(
            {"15/16": {"exit": 0, "lines": ["0 passed, 0 failed in 0.0s"]}},
            4,
            "3/4",
            "--filter=small",
        )
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn("Shard 15/16 (process 3): exit=0, summaries=1, passed=0, failed=0", result.stdout)
        self.assertIn("6 passed, 0 failed (4 processes)", result.stdout)

    def test_all_empty_shards_still_fail(self):
        result = self.run_mock(
            {f"{k}/16": {"exit": 0, "lines": ["0 passed, 0 failed in 0.0s"]} for k in range(12, 16)}
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("No test ran -> failing.", result.stdout)

    def test_failed_test_and_engine_error_still_fail(self):
        result = self.run_mock({"15/16": {"exit": 1, "lines": ["2 passed, 1 failed in 1.0s"]}})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("8 passed, 1 failed (4 processes)", result.stdout)
        result = self.run_mock(
            {"15/16": {"exit": 0, "lines": ["ERROR: actual engine error", "2 passed, 0 failed in 1s"]}}
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Engine reported errors", result.stdout)

    def test_expected_engine_error_still_allowed(self):
        result = self.run_mock(
            {"15/16": {"exit": 0, "lines": ["ERROR: EXPECTED_IN_TEST", "2 passed, 0 failed in 1s"]}}
        )
        self.assertEqual(result.returncode, 0, result.stdout)

    def test_one_process_keeps_summary_and_reports_exit(self):
        result = self.run_mock({}, 1, "0/1")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn("2 passed, 0 failed in 0.12s", result.stdout)
        self.assertIn("Shard 0/1 (process 0): exit=0, summaries=1, passed=2, failed=0", result.stdout)
        result = self.run_mock({"0/1": {"exit": 0, "lines": ["Godot Engine"]}}, 1, "0/1")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("expected one terminal summary, found 0", result.stdout)


if __name__ == "__main__":
    unittest.main()
