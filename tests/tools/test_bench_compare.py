"""Exercise the comparison CLI using synthetic benchmark output."""
import csv
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


COMPARE = Path(__file__).resolve().parents[2] / "tools/bench/compare.py"


class BenchCompareTest(unittest.TestCase):
    def run_comparison(self, rows, strict=True, expected_runs=(1,), console_encoding=None):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)
            raw = path / "raw"
            raw.mkdir()
            (raw / "B-1.json").write_text(
                json.dumps({"status": "ok", "meta": {"label": "B", "run": 1}}),
                encoding="utf-8",
            )
            # Windows PowerShell can emit a UTF-8 BOM in the manifest.
            (path / "runs.csv").write_text(
                "label,run,exe_sha256\n" + "".join(f"B,{n},test\n" for n in expected_runs),
                encoding="utf-8-sig",
            )
            with (raw / "B-1-segments.csv").open("w", newline="", encoding="utf-8") as stream:
                writer = csv.DictWriter(
                    stream, ["kind", "segment", "sim_path", "sim_cpp_ticks", "start_tick", "end_tick"],
                )
                writer.writeheader()
                for segment, mode, ticks, start, end in rows:
                    writer.writerow(dict(kind="battle", segment=segment, sim_path=mode,
                                         sim_cpp_ticks=ticks, start_tick=start, end_tick=end))
            flags = ["--require-cpp", "B"] if strict else []
            env = os.environ.copy()
            if console_encoding:
                env["PYTHONIOENCODING"] = console_encoding
            result = subprocess.run(
                [sys.executable, str(COMPARE), str(path), *flags],
                encoding="utf-8", capture_output=True, check=False, env=env,
            )
            self.assertEqual((path / "comparison.md").exists(), result.returncode == 0)
            self.assertEqual((path / "summary.csv").exists(), result.returncode == 0)
            return result

    def test_fallback_rejected_but_allowed_for_generic_comparison(self):
        for mode in ("mixed", "gdscript", ""):
            with self.subTest(mode=mode):
                rows = [("battle", mode, 0, 100, 120)]
                self.assertEqual(self.run_comparison(rows).returncode, 2)
                self.assertEqual(self.run_comparison(rows, strict=False).returncode, 0)

    def test_label_without_full_tick_proof_is_rejected(self):
        for ticks in ("", 0, 19, 21, "invalid"):
            with self.subTest(ticks=ticks):
                self.assertEqual(
                    self.run_comparison([("battle", "cpp", ticks, 100, 120)]).returncode, 2
                )

    def test_rejects_missing_window_or_run(self):
        self.assertEqual(self.run_comparison([]).returncode, 2)
        result = self.run_comparison([("battle", "cpp", 20, 100, 120)], expected_runs=(1, 2))
        self.assertEqual(result.returncode, 2)
        self.assertIn("runs.csv", result.stderr)

    def test_prints_utf8_report_on_legacy_windows_pipe(self):
        outcome = self.run_comparison([("battle", "cpp", 20, 100, 120)], console_encoding="cp1252")
        self.assertEqual(outcome.returncode, 0)
        self.assertIn("путь симуляции", outcome.stdout)

    def test_every_battle_window_must_match(self):
        rows = [("battle", "cpp", 20, 100, 120), ("raid", "mixed", 0, 0, 10)]
        self.assertEqual(self.run_comparison(rows).returncode, 2)
        rows[-1] = ("raid", "cpp", 10, 0, 10)
        self.assertEqual(self.run_comparison(rows).returncode, 0)


if __name__ == "__main__":
    unittest.main()
