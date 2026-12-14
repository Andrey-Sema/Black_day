"""Ephemeral runner only. No publishing, external accounts, play services or local installs."""
from pathlib import Path
import hashlib
import json
import math
import os
import shutil
import statistics
import subprocess
import sys

assert sys.platform == "win32" and os.environ.get("GITHUB_ACTIONS") == "true"
cwd = Path.cwd()
game = cwd / "game"
patch = cwd / "changes"
lab = game / ".github" / "yard156"
env = {k: os.environ[k] for k in ("APPDATA", "LOCALAPPDATA", "TEMP", "TMP", "PATH", "SystemRoot", "USERPROFILE", "GITHUB_ACTIONS")}
editor = cwd / "editor" / "Godot_v4.7.2-stable_win64_console.exe"
db = Path(env["APPDATA"]) / "BlackDayYardTest156"
assert not db.exists()
def git(p, *args):
    return subprocess.check_output(["git", *args], cwd=p, text=True).strip()

assert git(game, "rev-parse", "HEAD^") == "77556925affc2abfb5e05b3eafc356a48dd7d48b"
assert git(patch, "rev-parse", "HEAD") == "58c55a59fed7455f4b6d6d9c4eb4ac0eeba0e7fe"
assert all(x.startswith((".github/yard156/", ".github/workflows/yard156.yml")) for x in git(game, "diff", "--name-only", "HEAD^", "HEAD").splitlines())
profile = "BlackDayYardTest156"
p = game / "project.godot"
txt = p.read_text(encoding="utf-8")
assert txt.count('run/main_scene="res://scenes/sandbox/battle_sandbox.tscn"') == 1
txt = txt.replace('run/main_scene="res://scenes/sandbox/battle_sandbox.tscn"',
                  f'run/main_scene="res://Yard.tscn"\nconfig/use_custom_user_dir=true\nconfig/custom_user_dir_name="{profile}"')
p.write_text(txt, encoding="utf-8")
for f in ("Yard.gd.txt", "Yard.tscn.txt", "YardRoute.gd.txt", "YardWarm.gd.txt"):
    shutil.copyfile(lab / f, game / f[:-4])
dll = "libblackday.windows.template_release.x86_64.dll"
expected = "25da34f33737ccecde3e78b0a6f75bc06c0d6fddd75dbea808d3c3f3b496c397"
assert hashlib.sha256((game / "bin" / dll).read_bytes()).hexdigest() == expected
def stash(label):
    if db.is_dir():
        db.rename(db.with_name(profile + "-" + label))
    assert not db.exists()

def export(v):
    folder = cwd / v
    folder.mkdir()
    if v == "b":
        for f in ["src/view/art/countryside.gd", "src/view/art/countryside_layout.gd", "tests/sim/test_preparation_rebuild.gd"]:
            shutil.copyfile(patch / f, game / f)
    for m, args in [("import", ["--import"]), ("export", ["--export-release", "Windows", str(folder / "Yard.exe")])]:
        log = cwd / f"{v}-{m}.log"
        run = subprocess.run([editor, "--headless", "--path", game, "--log-file", log, *args], cwd=game, env=env, timeout=480, stdout=subprocess.DEVNULL)
        stash(f"{v}-{m}")
        text = log.read_text(encoding="utf-8", errors="replace")
        errors = [s for s in text.splitlines() if "ERROR:" in s or "Parse Error:" in s]
        if errors or run.returncode:
            print(errors[:8])
            raise RuntimeError((v, m, run.returncode))
    assert (folder / "Yard.exe").stat().st_size > 10_000_000
    assert hashlib.sha256((folder / dll).read_bytes()).hexdigest() == expected
    print("RELEASE", v, expected, flush=True)

def run(i, v, warm=False):
    assert not db.exists()
    folder = cwd / v
    key = f"{'warm' if warm else 'cold'}-{i}-{v}"
    log = cwd / (key + ".log")
    result = subprocess.run([folder / "Yard.exe", "--headless", "--log-file", log, "--quit-after", "140", "--", "--warm" if warm else "--route"], cwd=folder, env=env, timeout=60)
    assert db.is_dir()
    stash(key)
    text = log.read_text(encoding="utf-8", errors="replace")
    errors = [s for s in text.splitlines() if "ERROR:" in s or "Parse Error:" in s]
    if errors or result.returncode or "debug=false" not in text:
        print(errors[:8])
        raise RuntimeError((key, result.returncode))
    start = "AB " if warm else "ROUTE "
    rows = [json.loads(s[len(start):]) for s in text.splitlines() if s.startswith(start)]
    assert len(rows) == (36 if warm else 2), key
    if warm:
        assert sum(r[1] == "valid" and r[2] and r[4] < 0 and r[5] == 0 for r in rows) == 6
        print("WARM", key, [(r[8],r[9]) for r in rows if r[1] == "valid"], flush=True)
    else:
        assert [r["visit"] for r in rows] == ["first","return"]
        assert all(r["seed"] == 1026 and r["ticks"] == 0 for r in rows)
        print("COLD", key, rows[0]["load_us"], rows[0]["construct_us"], rows[0]["mount_us"], rows[0]["process_us"], rows[0]["activity"]["landscape"]["total_us"], rows[1]["process_us"], rows[0]["world"], flush=True)
    return rows

def summarize(values):
    return [len(values), statistics.median(values), sorted(values)[math.ceil(.95*len(values))-1], max(values)]

for v in "ab":
    export(v)
data = {"a":[], "b":[]}
warm = {"a":[], "b":[]}
for i in range(1,41):
    order = "ab" if i % 2 else "ba"
    for v in order:
        data[v].append(run(i,v))
    for j in (0,1):
        x, y = (data[v][-1][j] for v in "ab")
        assert (x["seed"],x["world"],x["ticks"]) == (y["seed"],y["world"],y["ticks"])
for i in range(1,7):
    pair = {}
    for v in "ab" if i % 2 else "ba":
        pair[v] = run(i,v,True)
        warm[v].extend(r[8] for r in pair[v] if r[1] == "valid")
    for x, y in zip(pair["a"],pair["b"]):
        assert x[:6] + x[10:] == y[:6] + y[10:]
for v in "ab":
    for key in ("load_us", "construct_us", "mount_us", "process_us"):
        print("SUMMARY", v, key, summarize([r[0][key] for r in data[v]]))
    print("SUMMARY", v, "landscape_us", summarize([r[0]["activity"]["landscape"]["total_us"] for r in data[v]]))
    print("SUMMARY", v, "return_us", summarize([r[1]["process_us"] for r in data[v]]))
    print("SUMMARY", v, "purchase_us", summarize(warm[v]))
print("Identical initial/return sums and 216 paired action signatures.")
