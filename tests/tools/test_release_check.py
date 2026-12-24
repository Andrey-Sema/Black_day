"""tools/release/release_check.py: stamps, refusals and a whole check with a stand-in game.

python -m unittest discover -s tests/tools -p 'test_release_check.py'
The stand-in game is a small Python script named BlackDay.exe: like the real game it reads
its own stamp and the DLL beside it and writes a bench report, so the whole check runs on
Linux without Windows, Godot or a GPU.
"""
import configparser
import importlib.util
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("release_check", ROOT / "tools/release/release_check.py")
rc = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(rc)

SHA = "0123456789abcdef0123456789abcdef01234567"
OTHER = "fedcba9876543210fedcba9876543210fedcba98"


def exe_bytes(commit=SHA):
    stamp = rc.stamp_text(commit).encode() if commit else b""
    return b"MZ fake exe\x00" + b"\x01" * 64 + stamp + b"\x00tail"


def dll_bytes(commit=SHA, marker=True):
    body = b"MZ fake dll\x00" + b"\x02" * 64
    if marker:
        body += rc.DLL_MARK_PREFIX + (commit.encode() if commit else b"") + b"\x00"
    return body + b"\x00more"


# The stand-in game: reports what the real one reports (BuildIdentity) and the battle path.
GAME = r'''#!/usr/bin/env python3
# "blackday_build_commit" stamp lives below, as the real export carries it in its PCK.
import hashlib, json, os, re, sys
here = os.path.dirname(os.path.abspath(__file__))
args = sys.argv[sys.argv.index("--") + 1:]
opt = dict(a[2:].split("=", 1) for a in args if a.startswith("--bench") and "=" in a)
profile = os.environ["APPDATA"]
assert profile == os.environ["XDG_DATA_HOME"]
os.makedirs(os.path.join(profile, "Godot"), exist_ok=True)
me = open(__file__, "rb").read()
stamp = re.search(rb'"blackday_build_commit"\s*:\s*"([0-9a-f]{40})"', me)
dll = os.path.join(here, "libblackday.windows.template_release.x86_64.dll")
data = open(dll, "rb").read() if os.path.exists(dll) else b""
mark = re.search(rb"blackday-build-commit:([0-9a-f]{40})?\x00", data)
old = b"OLDSOURCES" in data
cpp = "--experimental-native-defense" in args and not old
ticks = 300
meta = {
    "version": "0.27.0", "debug_build": False, "renderer": "gl_compatibility", "gpu": "fake",
    "build_commit": stamp.group(1).decode() if stamp else "dev",
    "native_library": {
        "loaded": bool(data), "file": dll.replace(os.sep, "/"),
        "sha256": hashlib.sha256(data).hexdigest() if data else "",
        "commit": (mark.group(1) or b"").decode() if mark else "",
        "versions": {"NativeKernels": {"expected": 2, "built": 1 if old else 2},
                     "NativeSiegeSession": {"expected": 22, "built": 21 if old else 22}},
    },
}
battle = {"kind": "battle", "start_tick": 305, "end_tick": 305 + ticks, "fps": 60.0,
          "tick_mean_ms": 0.1, "sim_path": "cpp" if cpp else "gdscript",
          "sim_cpp_ticks": ticks if cpp else 0, "sim_separation": "cpp" if cpp else "gdscript",
          "sim_soldiers": "cpp" if cpp else "gdscript", "sim_target_search": "cpp" if cpp else "gdscript",
          "cpp_core_requested": "--experimental-native-defense" in args, "cpp_core_admitted": cpp,
          "cpp_core_status": "running" if cpp else "not_running",
          "cpp_core_reason": "" if cpp else ("native owner version 21, the game expects 22" if old
                                              else "not requested: the C++ core was not enabled")}
out = opt["bench-out"]
os.makedirs(out, exist_ok=True)
report = {"status": "ok", "reason": "", "meta": meta, "segments": [battle]}
json.dump(report, open(os.path.join(out, opt["bench-label"] + "-1.json"), "w"))
sys.exit(0)
'''


class Fixture:
    def __init__(self, exe_commit=SHA, dll_commit=SHA, extra=None, old=False):
        self.dir = Path(tempfile.mkdtemp())
        game = GAME + "# " + rc.stamp_text(exe_commit).replace("\n", " ") + "\n" if exe_commit else GAME
        dll = dll_bytes(dll_commit) + (b"OLDSOURCES" if old else b"")
        files = {rc.EXE: game.encode(), rc.DLL: dll, rc.UPDATER: b"MZ updater" * 500}
        files.update(extra or {})
        self.zip = self.dir / "BlackDay-0.27.0-Windows-x64.zip"
        with zipfile.ZipFile(self.zip, "w") as bundle:
            for name, data in files.items():
                bundle.writestr(name, data)
        data = self.zip.read_bytes()
        self.manifest = self.dir / "windows-x64.json"
        self.manifest.write_text(json.dumps({"schema": 1, "version": "0.27.0",
                                             "sha256": rc.sha256(data), "size": len(data)}))
        bench = self.dir / "bench"
        (bench / "scenarios").mkdir(parents=True)
        (bench / "saves").mkdir()
        (bench / "saves" / "s.json").write_text("{}")
        (bench / "scenarios" / "raven_keep_day1.json").write_text(json.dumps(
            {"schema": 1, "name": "raven", "save": "../saves/s.json", "battle": {"measure_s": 60}}))
        self.bench = bench
        self.out = self.dir / "out"

    def run(self, *extra):
        args = ["check", "--zip", str(self.zip), "--commit", SHA, "--out", str(self.out),
                "--manifest", str(self.manifest), "--bench", str(self.bench), "--timeout-min", "1"]
        return rc.main(args + list(extra))

    def report(self):
        return json.loads((self.out / "report.json").read_text())

    def check(self, name):
        return next(row for row in self.report()["checks"] if row["name"].startswith(name))

    def close(self):
        shutil.rmtree(self.dir, ignore_errors=True)


class DemoWorkflowTest(unittest.TestCase):
    def test_only_the_named_windows_preset_carries_the_demo_feature(self):
        presets = configparser.ConfigParser()
        presets.read(ROOT / "export_presets.cfg", encoding="utf-8")
        exports = {json.loads(presets[key]["name"]): json.loads(presets[key]["custom_features"])
                   for key in presets if presets[key].get("name")}
        self.assertEqual(exports.pop("Windows Demo"), "demo")
        self.assertEqual(exports["Windows"], "")
        self.assertFalse(any("demo" in features.split(",") for features in exports.values()))

    def test_demo_gate_requires_the_private_ref_and_exact_workflow(self):
        env = {"GITHUB_ACTIONS": "true", "GITHUB_EVENT_NAME": "workflow_dispatch",
               "GITHUB_REF": "refs/heads/release/act1-demo-windows",
               "GITHUB_WORKFLOW": "Windows release check"}
        self.assertTrue(rc.private_demo_workflow(env))
        for key in env:
            self.assertFalse(rc.private_demo_workflow(dict(env, **{key: "other"})), key)


class StampTest(unittest.TestCase):
    def test_matching_stamps_pass(self):
        facts, problems = rc.identity(exe_bytes(), dll_bytes(), SHA)
        self.assertEqual(problems, [])
        self.assertEqual(facts["exe_stamp"], [SHA])
        self.assertEqual(facts["dll_stamp"], [SHA])

    def test_foreign_dll_is_refused(self):
        _, problems = rc.identity(exe_bytes(), dll_bytes(OTHER), SHA)
        self.assertEqual(problems, [f"the DLL was built from {OTHER}, not {SHA}"])

    def test_unstamped_and_old_dlls_are_refused(self):
        self.assertIn("without blackday_commit", rc.dll_problem(dll_bytes(""), SHA))
        self.assertIn("older than", rc.dll_problem(dll_bytes(marker=False), SHA))
        twice = dll_bytes() + dll_bytes()
        self.assertIn("several", rc.dll_problem(twice, SHA))

    def test_executable_stamp(self):
        self.assertIn("no build stamp", rc.exe_problem(exe_bytes(None), SHA))
        self.assertIn(f"exported from {OTHER}", rc.exe_problem(exe_bytes(OTHER), SHA))
        both = exe_bytes(SHA) + exe_bytes(OTHER)
        self.assertIn("several", rc.exe_problem(both, SHA))

    def test_restamped_copies_keep_their_size_and_are_refused(self):
        data = dll_bytes()
        foreign = rc.restamp_dll(data, rc.other_commit(SHA))
        self.assertEqual(len(foreign), len(data))
        self.assertIn("built from", rc.dll_problem(foreign, SHA))
        unstamped = rc.restamp_dll(data, "")
        self.assertEqual(len(unstamped), len(data))
        self.assertIn("without blackday_commit", rc.dll_problem(unstamped, SHA))
        exe = rc.restamp_exe(exe_bytes(), OTHER)
        self.assertIn("exported from", rc.exe_problem(exe, SHA))
        self.assertNotEqual(rc.other_commit(SHA), SHA)

    def test_short_or_upper_case_sha_is_rejected(self):
        with self.assertRaises(rc.CheckError):
            rc.full_sha(SHA[:12])
        with self.assertRaises(rc.CheckError):
            rc.stamp_text(SHA.upper())

    def test_a_library_keeps_its_fingerprint_when_it_is_signed(self):
        # The same bytes and the same digest as in tests/unit/test_integrity_guard.gd.
        data = bytearray(600)
        header = 0x80 + 24
        data[:2], data[0x3C], data[header:header + 2], data[500] = b"MZ", 0x80, b"\x0b\x02", 7
        self.assertEqual(rc.library_digest(data), "595f8194a784a2e1f753dac5195d349deda357b9160871bb4f0b1c4d44f70e85")
        signed = bytearray(data) + b"certificate12345"
        signed[header + 64:header + 68] = b"\1\2\3\4"
        signed[header + 144:header + 148] = (600).to_bytes(4, "little")
        signed[header + 148] = 16
        self.assertEqual(rc.library_digest(signed), rc.library_digest(data))
        signed[500] = 8
        self.assertNotEqual(rc.library_digest(signed), rc.library_digest(data))

    def test_stamp_command_writes_the_file_the_game_reads(self):
        folder = Path(tempfile.mkdtemp())
        try:
            (folder / "data").mkdir()
            (folder / "bin").mkdir()
            (folder / "bin/libblackday.x.dll").write_bytes(b"library")
            self.assertEqual(rc.main(["stamp", "--commit", SHA, "--project", str(folder)]), 0)
            text = (folder / rc.STAMP_FILE).read_text()
            self.assertEqual(json.loads(text)[rc.STAMP_KEY], SHA)
            self.assertEqual(rc.exe_stamps(text.encode()), [SHA])
            libraries = json.loads(text)[rc.LIBRARIES_KEY]
            self.assertEqual(libraries, {"libblackday.x.dll": rc.library_digest(b"library")})
        finally:
            shutil.rmtree(folder)


class FallbackTest(unittest.TestCase):
    def test_all_ticks_in_cpp_is_no_fallback(self):
        battle = {"start_tick": 10, "end_tick": 310, "sim_path": "cpp", "sim_cpp_ticks": 300}
        self.assertEqual(rc.fallback_reason(battle, {}), "")

    def test_reason_comes_from_the_game(self):
        battle = {"start_tick": 10, "end_tick": 310, "sim_path": "mixed", "sim_cpp_ticks": 0,
                  "cpp_core_reason": "resumed at tick 400: a battle in progress continues on GDScript"}
        self.assertEqual(rc.fallback_reason(battle, {}),
                         "0 of 300 measured ticks in C++: resumed at tick 400: a battle in progress "
                         "continues on GDScript")

    def test_reason_without_the_library(self):
        battle = {"start_tick": 0, "end_tick": 20, "sim_path": "gdscript", "sim_cpp_ticks": 0}
        meta = {"native_library": {"loaded": False}}
        self.assertIn("native library not loaded", rc.fallback_reason(battle, meta))
        self.assertEqual(rc.fallback_reason(None, {}), "no battle window was measured")


class WholeCheckTest(unittest.TestCase):
    @unittest.skipIf(os.name == "nt", "the stand-in game is a script with a shebang")
    def test_a_good_build_passes_and_reports_cpp_ticks(self):
        fixture = Fixture()
        try:
            self.assertEqual(fixture.run("--expect-cpp", "--dynamic-controls"), 0)
            report = fixture.report()
            battle = report["release_run"]["battle"]
            self.assertEqual(battle["cpp_ticks"], 300)
            self.assertEqual(battle["fallback"], "")
            self.assertTrue(all(c["refused"] for c in report["controls"]))
            self.assertEqual(len(report["controls"]), 3)
            self.assertTrue(fixture.check("the running game exposes the foreign DLL")["ok"])
            scenario = json.loads((fixture.out / "scenario-release.json").read_text())
            self.assertTrue(scenario["battle"]["stop_after_window"])
            self.assertTrue(Path(scenario["save"]).is_absolute())
            self.assertIn("Ticks in C++: **300**", (fixture.out / "report.md").read_text())
        finally:
            fixture.close()

    @unittest.skipIf(os.name == "nt", "the stand-in game is a script with a shebang")
    def test_foreign_dll_in_the_zip_fails(self):
        fixture = Fixture(dll_commit=OTHER)
        try:
            self.assertEqual(fixture.run(), 1)
            self.assertFalse(fixture.check("DLL built from this commit")["ok"])
            run = fixture.check("the battle ran")
            self.assertFalse(run["ok"])
            self.assertIn(f"the loaded DLL reports commit '{OTHER}'", run["detail"])
        finally:
            fixture.close()

    @unittest.skipIf(os.name == "nt", "the stand-in game is a script with a shebang")
    def test_old_dll_with_a_forged_stamp_is_caught_by_its_versions(self):
        fixture = Fixture(old=True)
        try:
            self.assertEqual(fixture.run(), 1)
            self.assertTrue(fixture.check("DLL built from this commit")["ok"])  # forged stamp
            run = fixture.check("the battle ran")
            self.assertIn("NativeSiegeSession 21 (game expects 22)", run["detail"])
            battle = fixture.report()["release_run"]["battle"]
            self.assertIn("native owner version 21", battle["fallback"])
        finally:
            fixture.close()

    @unittest.skipIf(os.name == "nt", "the stand-in game is a script with a shebang")
    def test_gdscript_fallback_is_reported_and_fails_only_with_expect_cpp(self):
        fixture = Fixture()
        try:
            self.assertEqual(fixture.run("--native", "none"), 0)
            battle = fixture.report()["release_run"]["battle"]
            self.assertEqual(battle["fallback"],
                             "0 of 300 measured ticks in C++: not requested: the C++ core was not enabled")
        finally:
            fixture.close()
        fixture = Fixture()
        try:
            self.assertEqual(fixture.run("--native", "none", "--expect-cpp"), 1)
            self.assertFalse(fixture.check("every measured tick ran in C++")["ok"])
        finally:
            fixture.close()

    @unittest.skipIf(os.name == "nt", "the stand-in game is a script with a shebang")
    def test_old_dll_argument_is_refused(self):
        fixture = Fixture()
        old = fixture.dir / "old.dll"
        old.write_bytes(dll_bytes(marker=False) + b"OLDSOURCES")
        try:
            self.assertEqual(fixture.run("--old-dll", str(old), "--dynamic-controls"), 0)
            self.assertTrue(fixture.check("refuses: old DLL old.dll")["ok"])
            exposed = fixture.check("the running game exposes the old DLL")
            self.assertIn("NativeSiegeSession 21 (game expects 22)", exposed["detail"])
            run = fixture.report()["old_run"]["battle"]
            self.assertEqual(run["cpp_ticks"], 0)
            self.assertIn("native owner version 21", run["fallback"])
        finally:
            fixture.close()

    def test_zip_contents_and_manifest(self):
        fixture = Fixture(extra={"readme.txt": b"x"})
        try:
            facts, problems = rc.read_zip(fixture.zip, json.loads(fixture.manifest.read_text()))
            self.assertIn("readme.txt", facts["members"])
            self.assertTrue(any("exactly" in p for p in problems))
            facts, problems = rc.read_zip(fixture.zip, {"version": "0.27.0", "sha256": "0", "size": 1})
            self.assertTrue(any("does not match" in p for p in problems))
        finally:
            fixture.close()
        folder = Path(tempfile.mkdtemp())
        try:
            unsafe = folder / "unsafe.zip"
            with zipfile.ZipFile(unsafe, "w") as bundle:
                bundle.writestr("../BlackDay.exe", b"x")
            with self.assertRaises(rc.CheckError):
                rc.read_zip(unsafe, None)
        finally:
            shutil.rmtree(folder)

    def test_out_must_be_fresh(self):
        fixture = Fixture()
        try:
            fixture.out.mkdir()
            (fixture.out / "old").write_text("x")
            self.assertEqual(fixture.run(), 2)
        finally:
            fixture.close()


if __name__ == "__main__":
    unittest.main()
