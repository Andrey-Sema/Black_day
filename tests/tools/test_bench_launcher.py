"""Synthetic POSIX/PowerShell 7 launch. No game, benchmark or real profile is used."""

from pathlib import Path
import csv
import os
import shutil
import subprocess
import sys
import tempfile
import textwrap
import unittest


ROOT = Path(__file__).resolve().parents[2]
RUN = ROOT / "tools/bench/windows/run.ps1"
PWSH = os.environ.get("PWSH") or shutil.which("pwsh")
FAKE_GAME = '''
import csv, hashlib, json, os, sys
from pathlib import Path

args = sys.argv[1:]
assert "--" in args
game = args[args.index("--") + 1:]
def arg(k):
    return next(x.split("=", 1)[1] for x in game if x.startswith("--" + k + "="))
label, run = arg("bench-label"), arg("bench-run")
requested = "--experimental-native-assault" in game
experiment = os.environ.get("BENCH_NATIVE_PAIR") == "1"
assert requested == (experiment and label == "B")
profile = Path(os.environ["APPDATA"])
assert profile == Path(os.environ["LOCALAPPDATA"]) == Path(os.environ["XDG_DATA_HOME"])
assert profile.name == label + "-" + run and not list(profile.iterdir())
scenario = Path(arg("bench"))
data = json.loads(scenario.read_bytes())
save = scenario.parent / data["save"]
assert data["name"] == ("ridge_pass_day1" if experiment else "raven_keep_day1")
folder = Path(arg("bench-out"))
raw = folder / (label + "-" + run)
cpp = requested and os.environ.get("BENCH_FAKE_NO_DLL") != "1"
if os.environ.get("BENCH_FAKE_DRIFT") == "1" and label == "B":
    start = 1101
else:
    start = 1100
meta = dict(label=label, run=int(run), commit=arg("bench-commit"), debug_build=False,
            scenario=data["name"], window="1920x1080", renderer="gl_compatibility",
            gpu="test", cpu="test", os="test", engine="test", gpu_vendor="test",
            gpu_api="test", refresh_hz=60.0, vsync=0, max_fps=0, camera_home=[1.0, 2.0],
            scenario_sha256=hashlib.sha256(scenario.read_bytes()).hexdigest(),
            save_sha256=hashlib.sha256(save.read_bytes()).hexdigest())
bad = os.environ.get("BENCH_BAD_META")
if label == "B" and bad == "save":
    meta["save_sha256"] = "1" * 64
if label == "B" and bad == "debug":
    meta["debug_build"] = True
if label == "A" and bad == "baseline":
    cpp = True
if bad == "windows_dll":
    meta["os"] = "Windows synthetic"
raw.with_suffix(".json").write_text(json.dumps(dict(status="ok", meta=meta)))
row = dict(kind="battle", segment="battle", speed="1.0", start_tick=start, end_tick=start+20,
           sim_path="cpp" if cpp else "mixed", sim_cpp_ticks=20 if cpp else 0,
           worlds=0, ended_early="0", checksum=label + "-stable")
with Path(str(raw) + "-segments.csv").open("w", newline="") as f:
    writer = csv.DictWriter(f, fieldnames=row)
    writer.writeheader()
    writer.writerow(row)
'''


@unittest.skipUnless(PWSH and os.name == "posix", "synthetic executable needs POSIX with pwsh")
class BenchLauncherTest(unittest.TestCase):
    def launch(self, *, missing_dll=False, drift=False, wrong_scenario=False, occupied=False,
               bad_meta="", native_pair=True):
        with tempfile.TemporaryDirectory(prefix="black day test ") as temp:
            out = Path(temp) / "out"
            player = Path(temp) / "real player"
            player.mkdir()
            sentinel = player / "battle-save.json"
            sentinel.write_text("never touch", encoding="utf-8")
            fake = Path(temp) / "fake game"
            fake.write_text(f"#!{sys.executable}\n" + textwrap.dedent(FAKE_GAME), encoding="utf-8")
            fake.chmod(0o755)
            if occupied:
                out.mkdir()
                (out / "keep.json").write_text("do not overwrite", encoding="utf-8")
            args = [
                str(PWSH), "-NoProfile", "-File", str(RUN), "-BuildA", str(fake), "-BuildB",
                str(fake), "-Out", str(out), "-Runs", "2", "-CooldownSeconds", "0",
                "-TimeoutMinutes", "1", "-CommitA", "fake-a", "-CommitB", "fake-b", "-Python",
                sys.executable,
            ]
            if native_pair:
                args.append("-NativeAssaultB")
            if wrong_scenario:
                args.extend(["-Scenario", str(ROOT / "tools/bench/scenarios/raven_keep_day1.json")])
            env = dict(os.environ, APPDATA=str(player), LOCALAPPDATA=str(player),
                       XDG_DATA_HOME=str(player), XDG_CONFIG_HOME=str(player),
                       BENCH_FAKE_NO_DLL=str(int(missing_dll)), BENCH_FAKE_DRIFT=str(int(drift)),
                       BENCH_BAD_META=bad_meta, BENCH_NATIVE_PAIR=str(int(native_pair)))
            p = subprocess.run(args, text=True, capture_output=True, env=env, timeout=30)
            self.assertEqual(sentinel.read_text(encoding="utf-8"), "never touch")
            self.assertEqual(list(player.iterdir()), [sentinel])
            if wrong_scenario or occupied:
                self.assertNotEqual(p.returncode, 0, p.stdout + p.stderr)
                self.assertFalse((out / "runs.csv").exists())
                return
            expected = 2 if (missing_dll or drift or bad_meta) else 0
            self.assertEqual(p.returncode, expected, p.stdout + p.stderr)
            with (out / "runs.csv").open(encoding="utf-8-sig", newline="") as stream:
                manifest = list(csv.DictReader(stream))
            self.assertEqual([(r["label"], r["run"]) for r in manifest],
                             [("A", "1"), ("B", "1"), ("B", "2"), ("A", "2")])
            self.assertEqual([r["native_assault_opt_in"] for r in manifest],
                             ["0", "1", "1", "0"] if native_pair else ["0"] * 4)
            self.assertEqual(len({r["save_sha256"] for r in manifest}), 1)
            self.assertTrue(all(r["status"] == "ok" for r in manifest), p.stdout + p.stderr)
            self.assertEqual((out / "summary.csv").exists(), expected == 0)
            self.assertEqual((out / "comparison.md").exists(), expected == 0)
            if not expected:
                compare = (out / "comparison.md").read_text(encoding="utf-8")
                self.assertEqual("**A/A:" in compare, not native_pair)
            if missing_dll:
                self.assertIn("expected cpp, got mixed", p.stderr)
            if drift:
                self.assertIn("do not cover identical ticks", p.stderr)

    def test_b_only_flag_abba_and_same_executable_not_aa(self):
        self.launch()

    def test_default_raven_keep_aa_does_not_enable_cpp(self):
        self.launch(native_pair=False)

    def test_no_dll_or_different_ticks_reject_pair(self):
        self.launch(missing_dll=True)
        self.launch(drift=True)

    def test_reject_mismatched_save_debug_or_cpp_baseline(self):
        for bad in ("save", "debug", "baseline", "windows_dll"):
            with self.subTest(bad=bad):
                self.launch(bad_meta=bad)

    def test_reject_wrong_scenario_or_reused_directory(self):
        self.launch(wrong_scenario=True)
        self.launch(occupied=True)


if __name__ == "__main__":
    unittest.main()
