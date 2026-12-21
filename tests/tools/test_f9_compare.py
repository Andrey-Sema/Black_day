"""Fixture checks for ordinary captures and strict mismatches."""
import copy
import importlib.util
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

TOOL = Path(__file__).resolve().parents[2] / "tools" / "compare_f9.py"
SPEC = importlib.util.spec_from_file_location("compare_f9", TOOL)
AB = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(AB)


def report():
    return {
        "schema": 1, "version": "0.26.2", "revision": "abcdef0",
        "engine": "abc", "build_kind": "release", "battle": "raven_keep",
        "seed": 1026, "setup_hash": "same", "orders_hash": "same",
        "simulation": "cpp_core",
        "display": {
            "kind": "Windows", "width": 2560, "height": 1440, "refresh_hz": 200,
            "vsync_mode": 0, "frame_ceiling": 0, "renderer": "gl_compatibility",
            "driver": "opengl3",
        },
        "measurement": {
            "frames": 2000, "ticks": 200, "seconds": 10.0, "fps": 200,
            "one_percent_low_fps": 100, "render_cpu_ms": 1.0, "render_cpu_samples": 2000,
            "sim_tick_ms": 1.0, "frame_p99_ms": 10.0,
            "window": {"mode": "defense", "day": 1, "speed": 1, "camera": [0, 0, 1, 1, 1],
                       "units_min_max": [200, 260], "tick_start": 700, "tick_end": 900},
        },
    }


class CheckF9(unittest.TestCase):
    def test_build_change_is_allowed_without_inventing_gain(self):
        a = report()
        b = copy.deepcopy(a)
        b["version"] = "0.26.3"
        b["revision"] = "feed001"
        b["measurement"].update({"frames": 2020, "fps": 202, "sim_tick_ms": 0.5})
        reasons, rows = AB.compare(a, b, None)
        self.assertFalse(reasons)
        rows = dict(rows)
        self.assertIn("меньше порога", rows["Средний FPS"])
        self.assertIn("-50.0%", rows["Симуляция, мс/тик"])
        self.assertIn("нет сопоставимых", rows["Рендер GPU, мс"])

    def test_camera_seed_options_load_and_backend_gate(self):
        a = report()
        for modify in (
            lambda b: b.update(seed=1027),
            lambda b: b.update(simulation="gdscript"),
            lambda b: b["display"].update(vsync_mode=1),
            lambda b: b["measurement"]["window"].update(camera=[1, 0, 1, 1, 1]),
            lambda b: b["measurement"]["window"].update(units_min_max=[180, 235]),
            lambda b: b["measurement"].update(frames=299),
        ):
            b = copy.deepcopy(a)
            modify(b)
            self.assertTrue(AB.compare(a, b, None)[0])

    def test_explicit_factor_does_not_waive_other_checks(self):
        a = report()
        b = copy.deepcopy(a)
        b["simulation"] = "gdscript"
        self.assertFalse(AB.compare(a, b, "simulation")[0])
        b["display"]["frame_ceiling"] = 60
        self.assertTrue(AB.compare(a, b, "simulation")[0])
        self.assertTrue(AB.compare(a, a, "simulation")[0])

    def test_cli_shows_explicit_base_and_refuses_legacy_or_same_report(self):
        with tempfile.TemporaryDirectory() as tmp:
            a, b = Path(tmp) / "A.json", Path(tmp) / "B.json"
            for p in (a, b):
                p.write_text(json.dumps({"performance": {"f9_comparison": report()}}))
            args = [sys.executable, str(TOOL), str(a), str(b)]
            duplicate = subprocess.run(args, capture_output=True, text=True)
            self.assertEqual(2, duplicate.returncode)
            self.assertIn("A (база): A.json", duplicate.stdout)
            self.assertIn("один и тот же замер", duplicate.stdout)
            b.write_text("{}")
            legacy = subprocess.run(args, capture_output=True, text=True)
            self.assertEqual(2, legacy.returncode)
            self.assertIn("Нет сравнимой базы", legacy.stdout)


if __name__ == "__main__":
    unittest.main()
