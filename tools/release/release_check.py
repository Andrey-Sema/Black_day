#!/usr/bin/env python3
"""Release check of a Windows build of Black Day (docs/release/WINDOWS_RELEASE_CHECK.md).

Ties one Git SHA to the executable and the native DLL of a release ZIP, refuses an old or
foreign DLL, and plays a short regular battle from the unpacked ZIP on its own fresh user
folder. The report shows how many measured ticks actually ran in C++ and, when the battle
fell back to GDScript, the reason the game gave. Nothing is published and nothing outside
--out (and the temporary user folders inside it) is written.

  release_check.py check --zip BlackDay-X-Windows-x64.zip --commit <sha> --out <dir>
      [--manifest windows-x64.json] [--bench tools/bench] [--scenario <json>]
      [--native defense|assault|none] [--expect-cpp] [--old-dll <dll>] [--dynamic-controls]
  release_check.py inspect --commit <sha> --exe BlackDay.exe --dll <dll>
  release_check.py stamp --commit <sha> [--project <dir>]

The SHA is proved from inside the files: the export carries res://data/build_stamp.json in
its embedded PCK (written by the "stamp" command before the export) and the DLL carries the
marker NativeKernels.build_commit compiles in (scons blackday_commit=<sha>). The running game
reports the same two stamps and the native class versions it expects and finds
(BuildIdentity), so a DLL built from other sources is refused even when its stamp was forged.

Exit code 0: every check passed; 1: a check failed; 2: bad arguments or unreadable input.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import subprocess
import sys
import time
import zipfile

EXE = "BlackDay.exe"
DLL = "libblackday.windows.template_release.x86_64.dll"
UPDATER = "BlackDayUpdater.exe"
FILES = (EXE, DLL, UPDATER)
STAMP_FILE = "data/build_stamp.json"
STAMP_KEY = "blackday_build_commit"
LIBRARIES_KEY = "blackday_libraries"
EXE_STAMP = re.compile(rb'"' + STAMP_KEY.encode() + rb'"\s*:\s*"([0-9a-f]{40})"')
DLL_MARK_PREFIX = b"blackday-build-commit:"
DLL_MARK = re.compile(re.escape(DLL_MARK_PREFIX) + rb"([0-9a-f]{40})?\x00")
SHA = re.compile(r"[0-9a-f]{40}")
USER_DATA = ("Godot", "app_userdata", "Black Day")
ERRORS = re.compile(r"SCRIPT ERROR|Parse Error|ERROR:")
NATIVE_FLAGS = {"defense": "--experimental-native-defense", "assault": "--experimental-native-assault"}


class CheckError(Exception):
    """Input the check cannot work with (exit code 2)."""


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def full_sha(text):
    if not SHA.fullmatch(text or ""):
        raise CheckError(f"not a full lowercase Git SHA: {text!r}")
    return text


# --- Stamps -------------------------------------------------------------------------------


def library_digest(data):
    """SHA-256 of a native library without its Authenticode signature: what IntegrityProbes.library_digest
    of the running game computes for the file beside it."""
    data = bytearray(data)
    if len(data) > 0x40 and data[:2] == b"MZ":
        header = int.from_bytes(data[0x3C:0x40], "little") + 24
        if header + 152 <= len(data) and data[header:header + 2] == b"\x0b\x02":
            entry = header + 112 + 4 * 8
            signature = int.from_bytes(data[entry:entry + 4], "little")
            data[header + 64:header + 68] = bytes(4)
            data[entry:entry + 8] = bytes(8)
            if 0 < signature < len(data):
                del data[signature:]
    return hashlib.sha256(bytes(data)).hexdigest()


def library_stamps(project):
    """Fingerprints of the release libraries an export of this project takes along."""
    return {path.name: library_digest(path.read_bytes())
            for path in sorted(Path(project, "bin").glob("libblackday.*")) if path.suffix in (".dll", ".so")}


def stamp_text(commit, libraries=None):
    stamp = {"schema": 1, STAMP_KEY: full_sha(commit)}
    if libraries:
        stamp[LIBRARIES_KEY] = libraries
    return json.dumps(stamp, indent=2) + "\n"


def exe_stamps(data):
    """The distinct commits stamped into an executable (its embedded PCK)."""
    return sorted({m.group(1).decode() for m in EXE_STAMP.finditer(data)})


def dll_stamps(data):
    """Every stamp marker of a DLL: a SHA, or "" for a build without blackday_commit."""
    return [(m.group(1) or b"").decode() for m in DLL_MARK.finditer(data)]


def exe_problem(data, commit):
    found = exe_stamps(data)
    if not found:
        return "the executable carries no build stamp (an export made without the stamp step)"
    if len(found) > 1:
        return "the executable carries several build stamps: " + ", ".join(found)
    if found[0] != commit:
        return f"the executable was exported from {found[0]}, not {commit}"
    return ""


def dll_problem(data, commit):
    marks = dll_stamps(data)
    if not marks:
        return "the DLL has no build stamp marker: it is older than NativeKernels.build_commit"
    if len(marks) > 1:
        return "the DLL has several build stamp markers"
    if not marks[0]:
        return "the DLL was built without blackday_commit (no SHA in its stamp)"
    if marks[0] != commit:
        return f"the DLL was built from {marks[0]}, not {commit}"
    return ""


def identity(exe_data, dll_data, commit):
    """Static facts and problems of one EXE and DLL pair against the SHA under test."""
    facts = {
        "exe_sha256": sha256(exe_data),
        "exe_stamp": exe_stamps(exe_data),
        "dll_sha256": sha256(dll_data),
        "dll_stamp": dll_stamps(dll_data),
    }
    problems = [p for p in (exe_problem(exe_data, commit), dll_problem(dll_data, commit)) if p]
    return facts, problems


def other_commit(commit):
    """A different, valid SHA of the same length (a stand-in for "another commit")."""
    flipped = "".join("0123456789abcdef"[15 - int(c, 16)] for c in commit)
    return flipped if flipped != commit else "0" * 40


def restamp_dll(data, commit):
    """The DLL with its stamp replaced by [commit] ("" makes it an unstamped build)."""
    match = DLL_MARK.search(data)
    if match is None or not match.group(1):
        raise CheckError("the DLL has no SHA stamp to replace")
    start = match.start(1)
    sha = commit.encode() if commit else b"\x00" * 40
    return data[:start] + sha + data[start + 40:]


def restamp_exe(data, commit):
    match = EXE_STAMP.search(data)
    if match is None:
        raise CheckError("the executable has no stamp to replace")
    return data[:match.start(1)] + commit.encode() + data[match.end(1):]


# --- The ZIP ------------------------------------------------------------------------------


def read_zip(path, manifest):
    """Facts of the ZIP and its members; problems with its contents or its manifest."""
    data = Path(path).read_bytes()
    facts = {"name": Path(path).name, "size": len(data), "sha256": sha256(data)}
    problems = []
    if manifest is not None:
        facts["manifest"] = manifest
        if manifest.get("sha256") != facts["sha256"] or int(manifest.get("size", -1)) != len(data):
            problems.append("the ZIP does not match its windows-x64.json (size or SHA-256)")
        expected = f'BlackDay-{manifest.get("version")}-Windows-x64.zip'
        if facts["name"] != expected:
            problems.append(f"the ZIP is named {facts['name']}, the manifest says {expected}")
    with zipfile.ZipFile(path) as bundle:
        names = bundle.namelist()
        for name in names:
            pure = PurePosixPath(name)
            if pure.is_absolute() or ".." in pure.parts or "\\" in name or len(pure.parts) != 1:
                raise CheckError(f"unsafe or nested path in the ZIP: {name!r}")
        facts["members"] = sorted(names)
    if sorted(names) != sorted(FILES):
        problems.append("the ZIP must hold exactly " + ", ".join(FILES) + "; it holds " + ", ".join(sorted(names)))
    return facts, problems


def unpack(path, folder):
    folder = Path(folder)
    if folder.exists():
        raise CheckError(f"{folder} exists: give a fresh --out")
    folder.mkdir(parents=True)
    with zipfile.ZipFile(path) as bundle:
        for name in bundle.namelist():
            (folder / name).write_bytes(bundle.read(name))
    if os.name != "nt" and (folder / EXE).exists():
        (folder / EXE).chmod(0o755)  # a stand-in game in the tests; Windows ignores modes
    return folder


# --- The battle ---------------------------------------------------------------------------


def write_scenario(source, out, name, measure_s, skip_to_tick):
    """A short copy of a bench scenario that ends right after its measured window."""
    data = json.loads(Path(source).read_text(encoding="utf-8"))
    save = Path(data["save"])
    if not save.is_absolute():
        save = (Path(source).parent / save).resolve()
    if not save.is_file():
        raise CheckError(f"the scenario's save is missing: {save}")
    data["name"] = f'{data.get("name", "scenario")}_{name}'
    data["save"] = str(save)
    data["window"] = [640, 360]  # CI machines without a GPU draw in software
    battle = data.setdefault("battle", {})
    if skip_to_tick is not None:
        battle["skip_to_tick"] = skip_to_tick
    battle["warmup_s"] = min(float(battle.get("warmup_s", 5)), 2.0)
    battle["measure_s"] = measure_s
    battle["stop_after_window"] = True
    data.setdefault("day_change", {})["switch_max_s"] = 600
    data["max_s"] = 3600
    path = Path(out) / f"scenario-{name}.json"
    path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    return path


def profile_env(folder):
    """The environment of one launch: every user folder the engine may use points inside it."""
    env = dict(os.environ)
    for key in ("APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME"):
        env[key] = str(folder)
    return env


def player_folder():
    if os.name == "nt":
        return Path(os.environ.get("APPDATA", "")).joinpath(*USER_DATA)
    base = os.environ.get("XDG_DATA_HOME") or str(Path.home() / ".local" / "share")
    return Path(base, "godot", "app_userdata", "Black Day")


def listing(folder):
    if not folder.is_dir():
        return "<none>"
    rows = []
    for path in sorted(folder.rglob("*")):
        if path.is_file():
            stat = path.stat()
            rows.append(f"{path}|{stat.st_size}|{stat.st_mtime_ns}")
    return "\n".join(rows)


def play(exe, scenario, out, label, commit, native, timeout_s):
    """One run of the game's bench mode in a fresh user folder; the run's facts."""
    profile = Path(out) / "profiles" / label
    if profile.exists():
        raise CheckError(f"profile folder already exists: {profile}")
    profile.mkdir(parents=True)
    raw = Path(out) / "raw"
    raw.mkdir(parents=True, exist_ok=True)
    log = Path(out) / "logs" / f"{label}.log"
    log.parent.mkdir(parents=True, exist_ok=True)
    args = [str(exe), "--audio-driver", "Dummy", "--log-file", str(log), "--",
            f"--bench={scenario}", f"--bench-out={raw}", f"--bench-label={label}",
            "--bench-run=1", f"--bench-commit={commit}"]
    if native in NATIVE_FLAGS:
        args.append(NATIVE_FLAGS[native])
    started = time.monotonic()
    try:
        done = subprocess.run(args, cwd=Path(exe).parent, env=profile_env(profile),
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              timeout=timeout_s, check=False)
        code, output = done.returncode, done.stdout
    except subprocess.TimeoutExpired as expired:
        code, output = -1, expired.stdout or b""
    (Path(out) / "logs" / f"{label}.console.txt").write_bytes(output or b"")
    report_path = raw / f"{label}-1.json"
    report = json.loads(report_path.read_text(encoding="utf-8")) if report_path.is_file() else None
    text = log.read_text(encoding="utf-8", errors="replace") if log.is_file() else ""
    return {
        "label": label,
        "exe": str(exe),
        "exit_code": code,
        "seconds": round(time.monotonic() - started, 1),
        "report": report,
        "errors": [line for line in text.splitlines() if ERRORS.search(line)][:5],
        "profile": str(profile),
        # Printed only after Godot confirms the real export's custom demo feature.
        "demo_build": "Black Day Demo: Act I" in text or b"Black Day Demo: Act I" in (output or b""),
    }


def battle_of(report):
    for segment in (report or {}).get("segments", []):
        if segment.get("kind") == "battle":
            return segment
    return None


def fallback_reason(battle, meta):
    """Why the measured window did not run entirely in C++ ("" when it did)."""
    if battle is None:
        return "no battle window was measured"
    observed = int(battle.get("end_tick", 0)) - int(battle.get("start_tick", 0))
    cpp = int(battle.get("sim_cpp_ticks", 0) or 0)
    if battle.get("sim_path") == "cpp" and cpp == observed > 0:
        return ""
    reason = str(battle.get("cpp_core_reason") or "")
    if not reason:
        library = (meta or {}).get("native_library") or {}
        if not library.get("loaded"):
            reason = "native library not loaded"
        else:
            reason = f'C++ core status {battle.get("cpp_core_status", "unknown")}'
    return f"{cpp} of {observed} measured ticks in C++: {reason}"


def run_problems(run, commit, version, dll_sha, folder, expect_cpp):
    """What a launch of the build under test must show; returns (facts, problems)."""
    report = run["report"]
    problems = []
    if report is None:
        return {"exit_code": run["exit_code"]}, [f'no bench report (exit code {run["exit_code"]})']
    meta = report.get("meta", {})
    library = meta.get("native_library") or {}
    battle = battle_of(report)
    facts = {
        "exit_code": run["exit_code"],
        "seconds": run["seconds"],
        "status": report.get("status"),
        "reason": report.get("reason"),
        "version": meta.get("version"),
        "debug_build": meta.get("debug_build"),
        "build_commit": meta.get("build_commit"),
        "native_library": library,
        "renderer": meta.get("renderer"),
        "gpu": meta.get("gpu"),
    }
    if run["exit_code"] != 0 or report.get("status") != "ok":
        problems.append(f'the run did not finish: exit {run["exit_code"]}, {report.get("status")} {report.get("reason")}')
    if run["errors"]:
        problems.append("script errors in the log: " + " / ".join(run["errors"][:3]))
    if version and meta.get("version") != version:
        problems.append(f'the game reports version {meta.get("version")}, expected {version}')
    if meta.get("debug_build") is not False:
        problems.append("not a release build")
    if meta.get("build_commit") != commit:
        problems.append(f'the running game reports commit {meta.get("build_commit")}, not {commit}')
    if not library.get("loaded"):
        problems.append("the game did not load the native library")
    if library.get("commit") != commit:
        problems.append(f'the loaded DLL reports commit {library.get("commit")!r}, not {commit}')
    if str(library.get("sha256", "")).lower() != dll_sha:
        problems.append("the DLL the game read is not the DLL of the ZIP (SHA-256 differs)")
    loaded_from = Path(str(library.get("file", ""))).parent
    if os.path.normcase(os.path.abspath(loaded_from)) != os.path.normcase(os.path.abspath(folder)):
        problems.append(f'the game looked for its DLL in {loaded_from}, not beside the executable')
    stale = {name: v for name, v in (library.get("versions") or {}).items() if v.get("built") != v.get("expected")}
    if not library.get("versions"):
        problems.append("the game reported no native class versions")
    elif stale:
        problems.append("native classes built from other sources: " + ", ".join(
            f'{name} {v.get("built")} (game expects {v.get("expected")})' for name, v in sorted(stale.items())))
    if battle is None or int(battle.get("end_tick", 0)) <= int(battle.get("start_tick", 0)):
        problems.append("no battle ticks were measured")
    else:
        observed = int(battle["end_tick"]) - int(battle["start_tick"])
        facts["battle"] = {
            "from_tick": battle.get("start_tick"),
            "to_tick": battle.get("end_tick"),
            "ticks_observed": observed,
            "sim_path": battle.get("sim_path"),
            "cpp_ticks": battle.get("sim_cpp_ticks"),
            "separation": battle.get("sim_separation"),
            "soldiers": battle.get("sim_soldiers"),
            "target_search": battle.get("sim_target_search"),
            "cpp_core_requested": battle.get("cpp_core_requested"),
            "cpp_core_admitted": battle.get("cpp_core_admitted"),
            "cpp_core_status": battle.get("cpp_core_status"),
            "fallback": fallback_reason(battle, meta),
            "fps": battle.get("fps"),
            "tick_mean_ms": battle.get("tick_mean_ms"),
        }
        if expect_cpp and facts["battle"]["fallback"]:
            problems.append("expected every measured tick in C++; " + facts["battle"]["fallback"])
    return facts, problems


# --- The whole check ----------------------------------------------------------------------


class Checks:
    def __init__(self):
        self.rows = []

    def add(self, name, ok, detail=""):
        self.rows.append({"name": name, "ok": bool(ok), "detail": detail})
        print(f'{"PASS" if ok else "FAIL"}  {name}  {detail}', flush=True)

    def failed(self):
        return sum(1 for row in self.rows if not row["ok"])


def private_demo_workflow(env):
    return (env.get("GITHUB_ACTIONS") == "true"
            and env.get("GITHUB_EVENT_NAME") == "workflow_dispatch"
            and env.get("GITHUB_REF") == "refs/heads/release/act1-demo-windows"
            and env.get("GITHUB_WORKFLOW") == "Windows release check")


def check(options):
    commit = full_sha(options.commit)
    out = Path(options.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    if any(out.iterdir()):
        raise CheckError(f"{out} is not empty: give a fresh --out")
    bench = Path(options.bench).resolve()
    scenario_source = Path(options.scenario) if options.scenario else bench / "scenarios" / "raven_keep_day1.json"
    if not scenario_source.is_file():
        raise CheckError(f"no scenario at {scenario_source}")
    manifest = json.loads(Path(options.manifest).read_text(encoding="utf-8")) if options.manifest else None
    checks = Checks()
    facts = {"commit": commit, "native": options.native, "expect_cpp": options.expect_cpp}
    player = player_folder()
    player_before = listing(player)

    # 1. The ZIP and its manifest.
    zip_facts, problems = read_zip(options.zip, manifest)
    facts["zip"] = zip_facts
    checks.add("ZIP holds exactly the three runtime files and matches its manifest", not problems,
               "; ".join(problems) or f'{zip_facts["sha256"]} ({zip_facts["size"]} bytes)')
    version = options.version or (manifest or {}).get("version", "")
    facts["version_expected"] = version
    folder = unpack(options.zip, out / "unpacked")
    exe = folder / EXE
    dll = folder / DLL
    if not exe.is_file() or not dll.is_file():
        checks.add("the unpacked ZIP has the executable and the DLL", False, "missing file")
        return finish(out, facts, checks)
    exe_data, dll_data = exe.read_bytes(), dll.read_bytes()

    # 2. The SHA from inside the files.
    ident, problems = identity(exe_data, dll_data, commit)
    facts["identity"] = ident
    checks.add("executable exported from this commit", not exe_problem(exe_data, commit),
               exe_problem(exe_data, commit) or f'stamp {commit}, SHA-256 {ident["exe_sha256"]}')
    checks.add("DLL built from this commit", not dll_problem(dll_data, commit),
               dll_problem(dll_data, commit) or f'stamp {commit}, SHA-256 {ident["dll_sha256"]}')

    # 3. Controls: the same files with a foreign or missing stamp, and an old DLL, are refused.
    controls = []
    foreign = other_commit(commit)
    variants = []
    if DLL_MARK.search(dll_data) and dll_stamps(dll_data)[:1] == [commit]:
        variants.append(("foreign DLL (stamped with another commit)", exe_data, restamp_dll(dll_data, foreign)))
        variants.append(("unstamped DLL (built without blackday_commit)", exe_data, restamp_dll(dll_data, "")))
    if exe_stamps(exe_data) == [commit]:
        variants.append(("executable exported from another commit", restamp_exe(exe_data, foreign), dll_data))
    if options.old_dll:
        variants.append((f"old DLL {Path(options.old_dll).name}", exe_data, Path(options.old_dll).read_bytes()))
    for name, exe_variant, dll_variant in variants:
        _, refused = identity(exe_variant, dll_variant, commit)
        controls.append({"control": name, "refused": bool(refused), "reason": "; ".join(refused)})
        checks.add(f"refuses: {name}", refused, "; ".join(refused) or "accepted")
    facts["controls"] = controls

    # 4. A short regular battle from the unpacked ZIP, in a fresh user folder.
    runs = out / "runs"
    scenario = write_scenario(scenario_source, out, "release", options.measure_s, options.skip_to_tick)
    run = play(exe, scenario, runs, "release", commit, options.native, options.timeout_min * 60)
    run_facts, problems = run_problems(run, commit, version, ident["dll_sha256"], folder, options.expect_cpp)
    facts["release_run"] = run_facts
    if getattr(options, "expect_demo", False) or private_demo_workflow(os.environ):
        checks.add("Windows archive actually starts in Demo mode", run.get("demo_build"),
                   "the running export logged Act I demo mode" if run.get("demo_build")
                   else "missing Act I demo marker in the running export")
    battle = run_facts.get("battle", {})
    checks.add("the battle ran from the unpacked ZIP and the game confirms SHA, EXE and DLL",
               not [p for p in problems if not p.startswith("expected every measured tick")],
               "; ".join(problems) or f'{battle.get("ticks_observed")} ticks, {run_facts.get("seconds")} s')
    if options.expect_cpp:
        checks.add("every measured tick ran in C++", battle and not battle.get("fallback"),
                   battle.get("fallback") or f'{battle.get("cpp_ticks")} of {battle.get("ticks_observed")} ticks')

    # 5. Optional: the game itself, run with a foreign (and an old) DLL, reports it.
    if options.dynamic_controls and controls and controls[0]["refused"]:
        wrong = [("foreign", restamp_dll(dll_data, foreign))]
        if options.old_dll:
            wrong.append(("old", Path(options.old_dll).read_bytes()))
        for label, data in wrong:
            copy = out / label
            shutil.copytree(folder, copy)
            (copy / DLL).write_bytes(data)
            bad = play(copy / EXE, scenario, runs, label, commit, options.native, options.timeout_min * 60)
            bad_facts, bad_problems = run_problems(bad, commit, version, sha256(data), copy, False)
            facts[f"{label}_run"] = bad_facts
            caught = [p for p in bad_problems if "loaded DLL reports commit" in p or "native classes built" in p]
            checks.add(f"the running game exposes the {label} DLL", caught, "; ".join(caught) or "not detected")

    checks.add("the player's own user folder untouched", listing(player) == player_before, str(player))
    return finish(out, facts, checks)


def finish(out, facts, checks):
    facts["checks"] = checks.rows
    facts["failed"] = checks.failed()
    (out / "report.json").write_text(json.dumps(facts, indent=2) + "\n", encoding="utf-8")
    (out / "report.md").write_text(markdown(facts), encoding="utf-8")
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as stream:
            stream.write(markdown(facts))
    print(f'{len(checks.rows) - checks.failed()} of {len(checks.rows)} checks passed; report: {out / "report.md"}')
    return 1 if checks.failed() else 0


def markdown(facts):
    lines = [f'# Windows release check: {facts.get("zip", {}).get("name", "?")}', ""]
    ident = facts.get("identity", {})
    lines.append(f'- Commit: `{facts["commit"]}`; version {facts.get("version_expected") or "?"}')
    if ident:
        lines.append(f'- BlackDay.exe: SHA-256 `{ident["exe_sha256"]}`, stamp {", ".join(ident["exe_stamp"]) or "none"}')
        lines.append(f'- {DLL}: SHA-256 `{ident["dll_sha256"]}`, stamp '
                     f'{", ".join(s or "empty" for s in ident["dll_stamp"]) or "none"}')
    run = facts.get("release_run", {})
    library = run.get("native_library") or {}
    if library.get("versions"):
        lines.append("- Native classes (built / expected): " + ", ".join(
            f'{name} {v.get("built")}/{v.get("expected")}' for name, v in sorted(library["versions"].items())))
    battle = run.get("battle")
    if battle:
        lines += ["", "## Battle", "",
                  f'- Measured ticks {battle["from_tick"]}..{battle["to_tick"]}: {battle["ticks_observed"]}',
                  f'- Ticks in C++: **{battle["cpp_ticks"]}** (path {battle["sim_path"]}; separation '
                  f'{battle["separation"]}, soldiers {battle["soldiers"]}, target search {battle["target_search"]})',
                  f'- C++ core ({facts["native"]}): requested {battle["cpp_core_requested"]}, admitted '
                  f'{battle["cpp_core_admitted"]}, status {battle["cpp_core_status"]}',
                  f'- Fallback: {battle["fallback"] or "none, every measured tick ran in C++"}',
                  f'- Renderer {run.get("renderer")} on {run.get("gpu")}; {battle.get("fps")} FPS, '
                  f'tick {battle.get("tick_mean_ms")} ms']
    lines += ["", "| Check | Result | Detail |", "| --- | --- | --- |"]
    for row in facts.get("checks", []):
        detail = str(row["detail"]).replace("|", "/").replace("\n", " ")
        lines.append(f'| {row["name"]} | {"pass" if row["ok"] else "**FAIL**"} | {detail} |')
    return "\n".join(lines) + "\n"


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    stamp = commands.add_parser("stamp", help="write data/build_stamp.json before an export")
    stamp.add_argument("--commit", required=True)
    stamp.add_argument("--project", default=".")
    inspect = commands.add_parser("inspect", help="compare the stamps of an EXE and a DLL with a SHA")
    inspect.add_argument("--commit", required=True)
    inspect.add_argument("--exe")
    inspect.add_argument("--dll")
    run = commands.add_parser("check", help="check a release ZIP and play a short battle from it")
    run.add_argument("--zip", required=True)
    run.add_argument("--commit", required=True)
    run.add_argument("--out", required=True)
    run.add_argument("--manifest", default="")
    run.add_argument("--version", default="", help="by default the manifest's")
    run.add_argument("--bench", default=str(Path(__file__).resolve().parent.parent / "bench"))
    run.add_argument("--scenario", default="", help="by default <bench>/scenarios/raven_keep_day1.json")
    run.add_argument("--native", choices=["defense", "assault", "none"], default="defense",
                     help="which C++ core the battle asks for (the game's own opt-in flag)")
    run.add_argument("--expect-cpp", action="store_true", help="fail unless every measured tick ran in C++")
    run.add_argument("--old-dll", default="", help="a DLL from older sources that must be refused")
    run.add_argument("--dynamic-controls", action="store_true",
                     help="also run the battle with a foreign DLL to show the game reports it")
    run.add_argument("--expect-demo", action="store_true", help="require the running Windows Demo preset")
    run.add_argument("--measure-s", type=float, default=15.0)
    run.add_argument("--skip-to-tick", type=int, default=300)
    run.add_argument("--timeout-min", type=int, default=60)
    options = parser.parse_args(argv)
    try:
        if options.command == "stamp":
            path = Path(options.project, STAMP_FILE)
            path.write_text(stamp_text(options.commit, library_stamps(options.project)), encoding="utf-8")
            print(path)
            return 0
        if options.command == "inspect":
            commit = full_sha(options.commit)
            problems = []
            if options.exe:
                problems.append(exe_problem(Path(options.exe).read_bytes(), commit))
            if options.dll:
                problems.append(dll_problem(Path(options.dll).read_bytes(), commit))
            problems = [p for p in problems if p]
            for problem in problems:
                print(problem, file=sys.stderr)
            return 1 if problems else 0
        return check(options)
    except (CheckError, OSError, ValueError, KeyError, zipfile.BadZipFile) as error:
        print(f"release check: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
