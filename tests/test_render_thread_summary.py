import csv
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest


def load_tool():
    path = Path(__file__).resolve().parents[1] / "tools/bench/summarize_render_thread.py"
    spec = importlib.util.spec_from_file_location("summary", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


rt = load_tool()


def write_csv(path, rows):
    with path.open("w", newline="", encoding="utf-8-sig") as stream:
        writer = csv.DictWriter(stream, fieldnames=rows[0].keys())
        writer.writeheader()
        writer.writerows(rows)


def fixture(root, separate):
    (root / "raw").mkdir(parents=True)
    rows = []
    banners = []
    for run in range(1, 4):
        for label in ("A", "B"):
            banners.append(f"{label},{run},OpenGL API 4.6 - Compatibility - Using Device: AMD")
            rows.append({
                "label": label, "run": run, "status": "ok", "exe_sha256": "e" * 64,
                "native_library_sha256": "d" * 64, "scenario_sha256": "c" * 64,
                "save_sha256": "b" * 64,
            })
            stem = root / "raw" / f"{label}-{run}"
            sample = 5 if label == "A" else (4.6 if separate else 5.01)
            stem.with_suffix(".json").write_text(json.dumps({
                "status": "ok",
                "meta": {"debug_build": False, "driver": "opengl3", "vsync": 0,
                         "frame_clock": "pre_draw_submission", "primary_fullscreen": True,
                         "viewport_probe": "off", "deep_probes": False, "window": "2560x1440",
                         "max_fps": 0, "screen_refresh": 200, "cpu": "Ryzen",
                         "main_is_render": label == "A" or not separate},
                "segments": [{"kind": "battle", "segment": "contact", "start_tick": 400,
                              "end_tick": 1300, "sim_cpp_ticks": 900, "sim_path": "cpp",
                              "dropped_ticks": 0, "frames": 100, "checksum": "start",
                              "end_checksum": "finish"}],
            }), encoding="utf-8")
            write_csv(stem.with_name(stem.name + "-frames.csv"), [
                {"label": label, "run": run, "segment": "contact", "kind": "battle",
                 "frame": i, "frame_ms": sample} for i in range(100)
            ])
    write_csv(root / "runs.csv", rows)
    (root / "actual-renderer.txt").write_text("\n".join(banners), encoding="utf-8")


class RenderSummary(unittest.TestCase):
    def test_nearest_rank_and_exact_threshold(self):
        row = rt.metrics([4.] * 94 + [20.] * 3 + [33., 33.001, 40.])
        self.assertEqual((row["p95_ms"], row["p99_ms"]), (20., 33.001))
        self.assertEqual(row["over_33ms"], 2)
        self.assertEqual(row["low_1pct_fps"], 25)
        for samples in ([], [0.], [float("nan")]):
            with self.assertRaises(ValueError):
                rt.metrics(samples)

    def test_matches_and_rejects_changed_workload(self):
        with tempfile.TemporaryDirectory() as directory:
            aa, ab = (Path(directory) / mode for mode in ("aa", "ab"))
            fixture(aa, False)
            fixture(ab, True)
            report = rt.compare(ab, aa)
            self.assertEqual(report["mode"], "ab")
            self.assertTrue(report["fps_screen_pass"])
            self.assertAlmostEqual(report["median_fps_delta_pct"], 8.69565217)
            run = ab / "raw/B-1.json"
            data = json.loads(run.read_text())
            data["segments"][0]["end_checksum"] = "changed"
            run.write_text(json.dumps(data))
            with self.assertRaisesRegex(ValueError, "inconsistent"):
                rt.compare(ab, aa)


if __name__ == "__main__":
    unittest.main()
