"""Isolated Linux Release A/B for siege soldiers. Supply the official 4.7.2
linux_release.x86_64 template. The editor exports only; timings come from the template.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def export(out, template, env):
    game, run = out / "game", out / "run"
    game.mkdir()
    run.mkdir()
    for folder in ("src", "bin", "data", "scenes", "assets"):
        shutil.copytree(ROOT / folder, game / folder)
    for name in ("default_bus_layout.tres", "icon.svg", "icon.svg.import"):
        shutil.copy(ROOT / name, game)
    if (ROOT / ".godot/imported").is_dir():
        shutil.copytree(ROOT / ".godot/imported", game / ".godot/imported")
    tools = game / "tools"
    (tools / "siege_baseline").mkdir(parents=True)
    for name in ("profile_sim.gd", "profile_story_assault.gd",
                 "profile_performance_matrix.gd", "siege_baseline/snapshot.gd"):
        shutil.copy(ROOT / "tools" / name, tools / name)
    shutil.copy(ROOT / "tools/siege_baseline/fighters_release.in", game / "fighters.gd")
    project = (ROOT / "project.godot").read_text()
    if project.count("run/main_scene=") != 1 or "run/main_loop_type=" in project:
        raise RuntimeError("Review project entry point")
    (game / "project.godot").write_text(project.replace(
        "run/main_scene=", 'run/main_loop_type="SiegeFightersAB"\nrun/main_scene='))
    preset = (ROOT / "export_presets.cfg").read_text()
    (game / "export_presets.cfg").write_text(preset.replace("tests/*,tools/*,", "tests/*,", 1))
    library = run / "libblackday.linux.template_release.x86_64.so"
    shutil.copy(game / "bin" / library.name, library)
    shutil.copy(template, run / "battle.x86_64")
    engine = os.environ.get("GODOT", "godot")
    pack = run / "battle.pck"
    for name, args in [("import", ["--import"]), ("export", ["--export-pack", "Linux", str(pack)])]:
        log_path = out / (name + ".log")
        with log_path.open("w") as log:
            subprocess.run([engine, "--headless", "--path", game, *args], check=True,
                           env=env, stdout=log, stderr=subprocess.STDOUT, timeout=900)
        if "ERROR:" in log_path.read_text():
            raise RuntimeError(f"Engine errors in {name}.log")
    manifest = {p.name: hashlib.sha256(p.read_bytes()).hexdigest()
                for p in (library, pack, run / "battle.x86_64")}
    (out / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    parser.add_argument("template", type=Path)
    parser.add_argument("options", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    out = args.out.resolve()
    if out.is_relative_to(ROOT):
        parser.error("Use a fresh directory outside the project")
    out.mkdir()
    home = out / "home"
    home.mkdir()
    env = dict(os.environ, HOME=str(home), XDG_DATA_HOME=str(home / "data"))
    export(out, args.template.resolve(), env)
    command = [out / "run/battle.x86_64", "--headless", "--quit-after", "8", "--", *args.options]
    result = subprocess.run(command, cwd=out / "run", env=env, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True, timeout=3600)
    (out / "runs.log").write_text(result.stdout)
    print(result.stdout, end="")
    result.check_returncode()
    rows = [json.loads(s.removeprefix("FIGHTER_AB ")) for s in result.stdout.splitlines()
            if s.startswith("FIGHTER_AB ")]
    expected = next((int(arg[9:]) for arg in args.options if arg.startswith("--repeat=")), 3)
    sequence = [(i + 1, arm) for i in range(expected) for arm in ("AB" if i % 2 == 0 else "BA")]
    if ("ERROR:" in result.stdout or result.stdout.count("FIGHTER_PREFLIGHT ") != 1
            or [(r["pair"], r["arm"]) for r in rows] != sequence
            or any("error" in r or r["debug"] or r["samples"] != len(r["raw_us"]) for r in rows)):
        raise RuntimeError("Incomplete or invalid Release A/B")


if __name__ == "__main__":
    main()
