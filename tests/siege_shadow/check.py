"""Build, exercise and verify the opt-in geometry observer outside the game."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def checked(command, **kwargs):
    subprocess.run(command, check=True, cwd=ROOT, **kwargs)


def inspect(lab, label, *args, exit_code=0):
    env = os.environ.copy()
    env["XDG_DATA_HOME"] = str(lab.parent / "profile")
    command = [os.getenv("GODOT", "godot"), "--headless", "--path", str(lab),
               "-s", "res://shadow.gd", "--", label, *args]
    result = subprocess.run(command, cwd=ROOT, env=env, text=True, timeout=600,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if result.returncode != exit_code or any(x in result.stdout for x in
                                             ("ERROR:", "leaked", "Sanitizer:", "runtime error:")):
        raise RuntimeError(f"{command}: status {result.returncode}\n{result.stdout}")
    if exit_code == 2:
        if "NO_KERNEL:" not in result.stdout:
            raise RuntimeError(result.stdout)
        return None
    summaries = [json.loads(x.removeprefix("SHADOW ")) for x in result.stdout.splitlines()
                 if x.startswith("SHADOW ")]
    if len(summaries) != 1:
        raise RuntimeError(result.stdout)
    row = summaries[0]
    if (row["case"] != label or row["mismatches"] != exit_code
            or row["queries"] != sum(row["operations"].values())
            or row["queries"] != sum(row["routes"].values())
            or row["routes"].get("refused", 0) or row["queries"] <= 0):
        raise RuntimeError(result.stdout)
    return row


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--edges-only", action="store_true")
    args = parser.parse_args()
    fixture = ROOT / "docs/performance/siege_cpp/baseline_v2/results.jsonl"
    stage_zero = {row["case"]: row for row in map(json.loads, fixture.read_text().splitlines())}
    with tempfile.TemporaryDirectory() as temp:
        lab = Path(temp) / "lab"
        checked([sys.executable, "tools/siege_baseline.py", lab])
        checked([sys.executable, "tools/prepare_siege_shadow.py", lab])
        inspect(lab, "edges", exit_code=2)
        checked(["bash", "tools/siege_shadow/build.sh", lab])
        wrong = inspect(lab, "edges", "--corrupt", exit_code=1)
        cases = ["edges"] if args.edges_only else ["edges", "siege", "stress", "ridge", "defense"]
        for label in cases:
            a = inspect(lab, label)
            b = inspect(lab, label, "--no-native")
            if label == "edges" and a["signature"] != wrong["signature"]:
                raise RuntimeError("Corrupt expected answer changed the native input/output")
            for key in ("operations", "routes", "hash", "tick", "signature", "epochs"):
                if a[key] != b[key]:
                    raise RuntimeError(f"{label}: different {key}: {a[key]} vs {b[key]}")
            if label != "edges":
                ref = stage_zero[label]
                if (ref["version"] != 2 or not ref["ok"] or ref["end_hash"] != a["hash"]
                        or ref["ticks"] != a["tick"] or ref["calls"] != a["operations"]):
                    raise RuntimeError(f"{label}: stage-0 fixture changed; investigate before rebaselining")
            for mode, row in (("native", a), ("script", b)):
                print(json.dumps(dict(row, mode=mode), sort_keys=True), flush=True)


if __name__ == "__main__":
    main()
