"""Exercise the comparison CLI using synthetic benchmark output."""
import csv
import json
import os
from pathlib import Path
import runpy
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

    def test_journal_requires_applied_metadata_on_both_arms(self):
        require = runpy.run_path(str(COMPARE))["require_journal"]
        a = dict(label="A", run=1, status="ok",
                 meta=dict(journal_orders=8.0, battle_seed=1026.0, journal_sha256="a" * 64))
        b = dict(a, label="B", meta=a["meta"].copy())
        data = {"runs": [a, b], "executables": {("A", 1): {}, ("B", 1): {}}}
        self.assertEqual(require(data, 8, 1026), [])
        b["meta"].clear()
        self.assertIn("B-1: no valid applied journal hash", require(data, 8, 1026))
        b["meta"].update(a["meta"], journal_sha256="b" * 64, journal_orders=7, battle_seed=208)
        self.assertEqual(len(require(data, 8, 1026)), 3)
        data["runs"].pop()
        self.assertEqual(require(data, 8, 1026), ["journal verification requires all recorded benchmark runs"])

    def test_matched_defense_requires_the_right_opt_in_in_b_only(self):
        compare = runpy.run_path(str(COMPARE))
        digest = "b" * 64
        meta = {field: "same" for field in compare["MATCHED"]}
        meta.update(scenario_sha256=digest, save_sha256=digest, debug_build=False, os="Windows")
        common = dict(kind="battle", segment="battle", start_tick="100", end_tick="120",
                      worlds="0", ended_early="0", speed="1", checksum="101")
        a = dict(common, sim_path="mixed", sim_cpp_ticks="0")
        b = dict(common, sim_path="cpp", sim_cpp_ticks="20", checksum="102")
        shared = dict(run=1, status="ok", meta=meta)
        entry = dict(status="ok", exit_code="0", scenario_sha256=digest,
                     save_sha256=digest, exe_sha256=digest, native_library_sha256=digest)
        data = {
            "runs": [dict(shared, label="A", segments=[a]), dict(shared, label="B", segments=[b])],
            "executables": {
                ("A", 1): dict(entry, native_assault_opt_in="0", native_defense_opt_in="0"),
                ("B", 1): dict(entry, native_assault_opt_in="0", native_defense_opt_in="1"),
            },
            "manifest_count": 2,
        }
        self.assertEqual(compare["require_matched"](data, "defense"), [])
        self.assertEqual(compare["require_cpp"](data, "B"), [])
        self.assertTrue(compare["require_matched"](data, "assault"))
        data["executables"][("A", 1)]["native_defense_opt_in"] = "1"
        self.assertTrue(compare["require_matched"](data, "defense"))
        data["executables"][("A", 1)]["native_defense_opt_in"] = "0"
        data["executables"][("B", 1)]["native_assault_opt_in"] = "1"
        self.assertTrue(compare["require_matched"](data, "defense"))
        data["executables"][("B", 1)]["native_assault_opt_in"] = "0"
        b.update(sim_path="mixed", sim_cpp_ticks="0")
        self.assertTrue(compare["require_cpp"](data, "B"))

    def test_every_battle_window_must_match(self):
        rows = [("battle", "cpp", 20, 100, 120), ("raid", "mixed", 0, 0, 10)]
        self.assertEqual(self.run_comparison(rows).returncode, 2)
        rows[-1] = ("raid", "cpp", 10, 0, 10)
        self.assertEqual(self.run_comparison(rows).returncode, 0)


if __name__ == "__main__":
    unittest.main()
