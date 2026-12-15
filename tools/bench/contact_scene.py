"""Exercise the actual campaign scene without a rendering server. No performance data."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[2]
SESSIONS = {
    "raven_keep": ("--experimental-native-defense", 400, 8),
    "ridge_pass": ("--experimental-native-assault", 1100, 16),
}


def check(engine: str, mission: str, native: bool) -> str:
    flag, start, orders = SESSIONS[mission]
    label = "B" if native else "A"
    with tempfile.TemporaryDirectory(prefix="bd-contact-") as profile:
        cmd = [
            engine, "--headless", "--fixed-fps", "5", "--path", str(ROOT),
            "res://tools/bench/contact_scene.tscn", "--",
            f"--bench=res://tools/bench/scenarios/{mission}_contact.json",
            f"--bench-label={label}",
        ]
        if native:
            cmd.append(flag)
        run = subprocess.run(
            cmd, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            env=dict(os.environ, APPDATA=profile, XDG_DATA_HOME=profile, HOME=profile),
            encoding="utf-8", errors="replace", timeout=240, check=False,
        )
        lines = run.stdout.splitlines()
        failed = [line for line in lines if any(
            marker in line for marker in ("ERROR:", "[ERROR]", "BENCH_FAILED", "bug report saved:")
        )]
        proofs = [line.removeprefix("CONTACT_SCENE ") for line in lines
                  if line.startswith("CONTACT_SCENE ")]
        if failed or run.returncode != 0 or len(proofs) != 1:
            detail = (failed or lines[-8:])[:8]
            raise RuntimeError(f"{mission}/{label} exit={run.returncode}: {detail}")
        row = json.loads(proofs[0])
        if not (
            row["ok"] and row["name"] == f"{mission}_contact"
            and row["from"] == start and row["to"] == start + 1200
            and row["orders"] == orders and len(row["journal"]) == 64
            and row["meta"]["sim_cpp_ticks"] == (1200 if native else 0)
            and not row["meta"]["ended_early"]
        ):
            raise RuntimeError(f"Invalid scene proof: {row}")
        print(mission, label, start, start + 1200, orders, row["meta"]["sim_path"])
        return row["journal"]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.getenv("GODOT", "godot"))
    parser.add_argument("--mission", choices=SESSIONS)
    args = parser.parse_args()
    for scenario in [args.mission] if args.mission else SESSIONS:
        if check(args.godot, scenario, False) != check(args.godot, scenario, True):
            raise RuntimeError("Different journals")
