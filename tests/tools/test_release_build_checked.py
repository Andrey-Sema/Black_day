"""tools/release/build_checked_windows.sh with stand-in SCons and Godot export.

The wrapper runs in a throwaway Git repository holding the real wrapper, release_check.py and
windows_channel.py; SCons and tools/release/build.sh are small scripts that write what the
real ones would (a DLL with the compiled-in stamp, an executable embedding data/*.json).
Run: python -m unittest discover -s tests/tools -p 'test_release*.py'
"""

import json
import os
import shutil
import stat
import subprocess
import tempfile
import unittest
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DLL = "libblackday.windows.template_release.x86_64.dll"
PAD = b"\x00" * 5000

FAKE_SCONS = """#!/usr/bin/env python3
import sys
from pathlib import Path
args = dict(a.split("=", 1) for a in sys.argv[1:] if "=" in a)
print("g++ -O2 -ffp-contract=off -fno-fast-math")
commit = args.get("blackday_commit", "")
body = b"MZ" + b"\\x00" * 5000 + b"blackday-build-commit:" + commit.encode() + b"\\x00"
Path("../bin/%s").write_bytes(body)
""" % DLL

# Exports the way the presets do: data/*.json embedded raw in the executable, the DLL beside it.
FAKE_BUILD = """#!/usr/bin/env bash
set -euo pipefail
out="$BLACK_DAY_OUTPUT"
mkdir -p "$out"
{ printf 'MZ'; head -c 5000 /dev/zero; cat data/*.json 2>/dev/null || true; } > "$out/BlackDay.exe"
cp "bin/%s" "$out/%s"
{ printf 'MZ'; head -c 5000 /dev/zero; } > "$out/BlackDayUpdater.exe"
for f in BlackDay.exe %s BlackDayUpdater.exe; do (cd "$out" && sha256sum "$f" > "$f.sha256"); done
""" % (DLL, DLL, DLL)


def _executable(path, text):
    path.write_text(text, encoding="utf-8")
    path.chmod(path.stat().st_mode | stat.S_IEXEC)


class BuildCheckedWindowsTest(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp, True)
        repo = self.tmp / "repo"
        (repo / "tools" / "release").mkdir(parents=True)
        (repo / "native").mkdir()
        (repo / "bin").mkdir()
        (repo / "data").mkdir()
        for name in ("build_checked_windows.sh", "release_check.py", "windows_channel.py"):
            shutil.copy2(ROOT / "tools" / "release" / name, repo / "tools" / "release" / name)
        _executable(repo / "tools" / "release" / "build.sh", FAKE_BUILD)
        (repo / "project.godot").write_text('config/version="0.26.2"\n', encoding="utf-8")
        (repo / "data" / "rules.json").write_text("{}\n", encoding="utf-8")
        (repo / ".gitignore").write_text("/data/build_stamp.json\n", encoding="utf-8")
        (repo / "bin" / DLL).write_bytes(b"MZ" + PAD + b"an old library")
        scons = self.tmp / "scons"
        _executable(scons, FAKE_SCONS)
        self.repo = repo
        self.env = dict(os.environ, SCONS=str(scons), PYTHON="python3")
        git = ["git", "-c", "user.name=t", "-c", "user.email=t@example.invalid"]
        subprocess.run(["git", "init", "-q"], cwd=repo, check=True)
        subprocess.run(["git", "add", "-A"], cwd=repo, check=True)
        subprocess.run(git + ["commit", "-qm", "base"], cwd=repo, check=True)
        self.git = git
        self.commit = self._head()

    def _head(self):
        return subprocess.run(
            ["git", "rev-parse", "HEAD"], cwd=self.repo, check=True, capture_output=True, text=True
        ).stdout.strip()

    def _run(self, commit, out):
        script = self.repo / "tools" / "release" / "build_checked_windows.sh"
        return subprocess.run(
            [str(script), commit, str(out)],
            cwd=self.repo,
            env=self.env,
            capture_output=True,
            text=True,
        )

    def test_the_candidate_carries_the_commit_in_exe_dll_and_zip(self):
        out = self.tmp / "out"
        result = self._run(self.commit, out)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        stamp = '"blackday_build_commit": "%s"' % self.commit
        self.assertIn(stamp.encode(), (out / "files" / "BlackDay.exe").read_bytes())
        marker = b"blackday-build-commit:" + self.commit.encode() + b"\x00"
        self.assertIn(marker, (out / "files" / DLL).read_bytes())
        self.assertEqual((out / "release" / "commit.txt").read_text().strip(), self.commit)
        archive = next((out / "release").glob("*.zip"))
        with zipfile.ZipFile(archive) as z:
            self.assertEqual(
                sorted(z.namelist()), sorted(["BlackDay.exe", DLL, "BlackDayUpdater.exe"])
            )
        manifest = json.loads((out / "release" / "windows-x64.json").read_text())
        self.assertEqual(manifest["version"], "0.26.2")
        # The stamp is gone again and the checkout is clean but for the rebuilt DLL.
        self.assertFalse((self.repo / "data" / "build_stamp.json").exists())
        status = subprocess.run(
            ["git", "status", "--porcelain"], cwd=self.repo, capture_output=True, text=True
        ).stdout
        self.assertEqual(status.strip(), "M bin/%s" % DLL)
        # The static check accepts the pair for this commit and refuses it for another.
        check = [
            "python3",
            str(self.repo / "tools" / "release" / "release_check.py"),
            "inspect",
            "--exe",
            str(out / "files" / "BlackDay.exe"),
            "--dll",
            str(out / "files" / DLL),
            "--commit",
        ]
        self.assertEqual(subprocess.run(check + [self.commit], capture_output=True).returncode, 0)
        other = "f" * 40
        self.assertEqual(subprocess.run(check + [other], capture_output=True).returncode, 1)

    def test_refuses_another_commit_a_dirty_tree_or_a_used_folder(self):
        self.assertNotEqual(self._run("abc", self.tmp / "a").returncode, 0, "short SHA")
        result = self._run("e" * 40, self.tmp / "b")
        self.assertEqual(result.returncode, 1)
        self.assertIn("clean checkout", result.stderr)
        (self.repo / "data" / "rules.json").write_text('{"x": 1}\n', encoding="utf-8")
        result = self._run(self.commit, self.tmp / "c")
        self.assertEqual(result.returncode, 1, "uncommitted change")
        subprocess.run(["git", "checkout", "-q", "--", "."], cwd=self.repo, check=True)
        used = self.tmp / "used"
        used.mkdir()
        (used / "old.zip").write_bytes(b"x")
        result = self._run(self.commit, used)
        self.assertEqual(result.returncode, 1)
        self.assertIn("new or empty output folder", result.stderr)

    def test_a_left_over_stamp_is_refused(self):
        (self.repo / "data" / "build_stamp.json").write_text("{}", encoding="utf-8")
        result = self._run(self.commit, self.tmp / "out")
        self.assertEqual(result.returncode, 1)
        self.assertIn("already exists", result.stderr)


if __name__ == "__main__":
    unittest.main()
