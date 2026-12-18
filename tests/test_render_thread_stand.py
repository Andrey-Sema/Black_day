"""Regression checks on the two pinned commits. No GPU, build or write to the active checkout."""

import importlib.util
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "tools/bench/prepare_render_thread.py"
SPEC = importlib.util.spec_from_file_location("rt", SCRIPT)
rt = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(rt)


class RenderStand(unittest.TestCase):
    def test_pinned_overlay(self):
        for sha in (rt.BASE, rt.TRACE):
            if subprocess.run(['git', 'cat-file', '-e', sha + '^{commit}'], cwd=ROOT).returncode:
                self.skipTest('fetch origin main perf/frame-trace for the pinned overlay')
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)
            for sha, files in ((rt.BASE, ["src/view/battle_sandbox.gd", "src/view/battle_session.gd",
                                              "src/view/art/stonewatch_ground.gd"]),
                               (rt.TRACE, rt.FILES)):
                for file in files:
                    payload = subprocess.check_output(["git", "show", f"{sha}:{file}"], cwd=ROOT)
                    (path / file).parent.mkdir(parents=True, exist_ok=True)
                    (path / file).write_bytes(payload)
            rt.instrument(path)
            launch = (path / "tools/bench/windows/run.ps1").read_text(encoding="utf-8")
            split = launch.index("(Quote $log), '--'")
            self.assertLess(launch.index("'--render-thread',$threadMode"), split)
            self.assertLess(launch.index("'--rendering-driver',$RenderDriver"), split)
            self.assertGreater(launch.index("$arguments += '--experimental-native-defense'"), split)
            self.assertIn("$defenseOptIn = 1", launch)
            self.assertNotIn("$arguments += $ExtraB", launch)
            self.assertIn("$windows[0].sim_cpp_ticks -ne 900", launch)
            self.assertIn("$m.main_is_render -ne", launch)
            gd = (path / "src/core/bench/bench_run.gd").read_text(encoding="utf-8")
            self.assertIn("frame_pre_draw.connect(_on_pre_draw)", gd)
            self.assertNotIn("frame_post_draw.connect", gd)
            self.assertIn("DisplayServer.VSYNC_ENABLED if sync", gd)
            self.assertIn('notes["end_checksum"]', gd)
            self.assertIn('Window.MODE_FULLSCREEN', gd)
            self.assertIn('pre_draw_submission', gd)
            self.assertIn('primary_fullscreen', gd)
            self.assertIn("ValidateSet('Off','CaptureOnly','Full')", launch)
            self.assertIn("$banner[0] -match 'OpenGL ES'", launch)
            self.assertIn('actual GL implementation differs', launch)
            self.assertIn('-RedirectStandardOutput $stdout', launch)
            self.assertIn('Select-String -LiteralPath $stdout', launch)
            self.assertIn("logs\\$label-$run.stdout", launch)
            self.assertIn("$exeHash/$dllHash/$pckHash", launch)
            self.assertIn(r"\bWARP\b", launch)
            self.assertIn(r"RX\s*9070\s*XT", launch)
            ground = (path / "src/view/art/stonewatch_ground.gd").read_text(encoding="utf-8")
            self.assertIn('not OS.get_cmdline_user_args().has("--rt-vp=off")', ground)
            history = (path / "src/core/frame_history.gd").read_text(encoding="utf-8")
            self.assertIn("if not _rt_counters:", history)
            self.assertIn("if _rt_counters:", history)
            self.assertIn("RenderingServer.is_on_render_thread()", history)
            with self.assertRaises(RuntimeError):
                rt.instrument(path)  # refuse duplicate injection

    def test_missing_and_ambiguous_anchors(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "fixture"
            for old in ("none", "xx"):
                path.write_text(old, encoding="utf-8")
                with self.assertRaises(RuntimeError):
                    rt.replace(path, "x", "new")
                self.assertEqual(old, path.read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
