#!/usr/bin/env python3
"""Style check of the GDScript in src/, tests/ and tools/ (gdformat --check, then gdlint).

Run through tools/lint.sh. The files are checked in parallel batches, one process per core.
A file that passed both checks is remembered by its content hash in .godot/lint_cache.json
and skipped next time until it changes; a change of gdtoolkit, gdlintrc or this script
forgets them all. --no-cache checks every file (CI starts without a cache anyway).
"""

import argparse
import concurrent.futures
import hashlib
import json
import os
import subprocess
import sys

ROOTS = ("src", "tests", "tools")
LINE_LENGTH = "100"
CACHE = os.path.join(".godot", "lint_cache.json")


def _sha1(path: str) -> str:
    with open(path, "rb") as handle:
        return hashlib.sha1(handle.read()).hexdigest()


def _files() -> list:
    found = []
    for root in ROOTS:
        for folder, dirs, names in os.walk(root):
            dirs[:] = sorted(d for d in dirs if d not in (".git", ".godot", "addons"))
            found.extend(os.path.join(folder, n) for n in names if n.endswith(".gd"))
    return sorted(p.replace(os.sep, "/") for p in found)


def _fingerprint() -> str:
    import gdtoolkit  # noqa: F401  (the installed version decides the rules)
    from importlib.metadata import version

    parts = [version("gdtoolkit"), LINE_LENGTH, _sha1("gdlintrc"), _sha1(__file__)]
    return hashlib.sha1("|".join(parts).encode()).hexdigest()


def _run(tool: str, args: list, files: list) -> tuple:
    command = [sys.executable, "-m", "gdtoolkit." + tool] + args + files
    done = subprocess.run(command, capture_output=True, text=True)
    return done.returncode, done.stdout + done.stderr


def _check(batch: list) -> tuple:
    """(ok, output) of both checks of one batch of files."""
    code, out = _run("formatter", ["--check", "--line-length", LINE_LENGTH], batch)
    report = ""
    if code != 0:
        # What gdformat reported, then the change it wants, so that CI logs show the fix.
        report += "gdformat --check exited with %d:\n%s" % (code, out)
        _, diff = _run("formatter", ["--diff", "--line-length", LINE_LENGTH], batch)
        report += diff
    lint_code, lint_out = _run("linter", [], batch)
    if lint_code != 0:
        report += lint_out
    return code == 0 and lint_code == 0, report


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--no-cache", action="store_true", help="check every file")
    parser.add_argument("--jobs", type=int, default=os.cpu_count() or 1)
    options = parser.parse_args()
    os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

    files = _files()
    hashes = {path: _sha1(path) for path in files}
    fingerprint = _fingerprint()
    known = {}
    if not options.no_cache and os.path.exists(CACHE):
        try:
            with open(CACHE, encoding="utf-8") as handle:
                cached = json.load(handle)
            if cached.get("fingerprint") == fingerprint:
                known = cached.get("files", {})
        except (OSError, ValueError):
            known = {}
    todo = [p for p in files if known.get(p) != hashes[p]]

    jobs = max(1, options.jobs)
    size = max(1, -(-len(todo) // (jobs * 3)))  # about three batches per process
    batches = [todo[i : i + size] for i in range(0, len(todo), size)]
    passed = {p: h for p, h in known.items() if hashes.get(p) == h}
    failed = False
    results = []
    if batches:
        # gdtoolkit builds its parser cache (~/.cache/gdtoolkit) on first use; parallel first
        # runs on a fresh machine race on it and fail. The first batch runs alone to build it.
        results.append(_check(batches[0]))
    with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
        results.extend(pool.map(_check, batches[1:]))
        for batch, (ok, report) in zip(batches, results):
            if ok:
                passed.update((p, hashes[p]) for p in batch)
            else:
                failed = True
                sys.stdout.write(report)

    os.makedirs(os.path.dirname(CACHE), exist_ok=True)
    with open(CACHE, "w", encoding="utf-8") as handle:
        json.dump({"fingerprint": fingerprint, "files": passed}, handle)
    skipped = len(files) - len(todo)
    note = " (%d unchanged since the last clean check)" % skipped if skipped else ""
    if failed:
        print("Lint failed: see above.%s" % note)
        return 1
    print("Lint: %d files clean%s." % (len(files), note))
    return 0


if __name__ == "__main__":
    sys.exit(main())
