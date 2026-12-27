#!/usr/bin/env python3
"""Check version metadata for a consolidated native package before its build/push.

Usage: python tools/release/check_core_package.py <base-ref> [<head-ref>]
The default head is the working tree so the check also works before committing.
The base must be the exact main commit used for integration, not the previous
binary-only commit. This checks metadata, not binary provenance or test results.
"""
from pathlib import Path
import re
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[2]
PROJECT = "project.godot"
EXPORTS = "export_presets.cfg"
CPP = "native/src/native_siege_session.h"
GD = "src/sim/siege/siege_session.gd"
CHANGELOG = "docs/release/CHANGELOG.md"
VERSION = r"([0-9]+\.[0-9]+\.[0-9]+)"


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT, text=True)


def one(pattern, content, label):
    matches = re.findall(pattern, content, re.MULTILINE)
    if len(matches) != 1:
        raise ValueError(f"{label}: expected one version, found {len(matches)}")
    return matches[0]


def numbers(version):
    return tuple(map(int, version.split(".")))


def snapshot(read):
    game = one(r'^config/version="' + VERSION + r'"$', read(PROJECT), PROJECT)
    preset_names = re.findall(r'^version/name="' + VERSION + r'"$', read(EXPORTS), re.MULTILINE)
    codes = [int(n) for n in re.findall(r"^version/code=([0-9]+)$", read(EXPORTS), re.MULTILINE)]
    cpp = int(one(r"\bOWNER_VERSION\s*=\s*([0-9]+)\s*;", read(CPP), CPP))
    gd = int(one(r"^const VERSION:\s*int\s*=\s*([0-9]+)$", read(GD), GD))
    changelog = re.findall(r"^## " + VERSION + r"\b", read(CHANGELOG), re.MULTILINE)
    if not preset_names or len(codes) != len(preset_names):
        raise ValueError("export_presets.cfg: missing version names or codes")
    if not changelog:
        raise ValueError("CHANGELOG.md: no release heading")
    return game, preset_names, codes, cpp, gd, changelog[0]


def validate(old, new):
    game, names, codes, cpp, gd, heading = new
    errors = []
    if cpp != gd:
        errors.append("C++ and GDScript owner version differ")
    if any(name != game for name in names) or heading != game:
        errors.append("project, exports and newest changelog version differ")
    if numbers(game) <= numbers(old[0]):
        errors.append("game version did not increase")
    if len(codes) != len(old[2]) or any(n <= o for n, o in zip(codes, old[2])):
        errors.append("export version/code did not increase for each existing preset")
    if cpp <= old[3] or gd <= old[4]:
        errors.append("native owner version did not increase")
    return errors


def native_changed(paths):
    return any(
        (path.startswith("native/src/") and Path(path).suffix in {".cpp", ".cc", ".c", ".h", ".hpp"})
        or path == "native/SConstruct"
        for path in paths
    )


def main(args):
    if not 1 <= len(args) <= 2:
        print(__doc__)
        return 2
    base, *head = args
    git("rev-parse", "--verify", f"{base}^{{commit}}")
    if head:
        git("rev-parse", "--verify", f"{head[0]}^{{commit}}")
    paths = git("diff", "--name-only", base, *head, "--").splitlines()
    if not native_changed(paths):
        print("Core package: no native source changes")
        return 0
    old = snapshot(lambda path: git("show", f"{base}:{path}"))
    if head:
        new = snapshot(lambda path: git("show", f"{head[0]}:{path}"))
    else:
        new = snapshot(lambda path: (ROOT / path).read_text())
    errors = validate(old, new)
    if errors:
        for error in errors:
            print(f"Core package: {error}", file=sys.stderr)
        return 1
    print(f"Core package: game {old[0]} -> {new[0]}, owner {old[3]} -> {new[3]}")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except (ValueError, OSError, subprocess.CalledProcessError) as exc:
        print(f"Core package: {exc}", file=sys.stderr)
        sys.exit(1)
