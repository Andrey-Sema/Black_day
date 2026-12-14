"""Rebuild the two-scenario table in the current directory. Python 3.10+."""

import csv
import json
import statistics
from pathlib import Path

MODES = ("default", "native", "script")
FIELDS = (
    "mode", "repeat", "seed", "tick", "samples", "initial", "sample_units",
    "end_units", "works", "end_works", "checksum", "target_queries", "target_fallbacks",
)


def read_scene(scene):
    lines = Path(scene + ".log").read_text(encoding="utf-8").splitlines()
    release = any("debug=false native=true template=true" in line for line in lines)
    records = [json.loads(line.removeprefix("ASSAULT_PERF ")) for line in lines
               if line.startswith("ASSAULT_PERF ")]
    repeats = 2 if scene == "stock" and not release else 3
    expected = {(mode, i) for mode in MODES for i in range(1, repeats + 1)}
    if len(records) != len(expected) or {(r["mode"], r["repeat"]) for r in records} != expected:
        raise ValueError(f"{scene}: missing or duplicate runs")
    if any(r.get("error") or r["validation"] for r in records):
        raise ValueError(f"{scene}: failed validation")
    constant = ("seed", "initial", "works", "samples", "tick", "end_units", "checksum")
    if len({tuple(r[k] for k in constant) for r in records}) != 1:
        raise ValueError(f"{scene}: inconsistent scenario or final state")
    for record in records:
        yield {
            "scene": scene,
            **{key: record[key] for key in FIELDS},
            **record["result"],
            **{k + "_avg_ms": v["avg_ms"] for k, v in record["phases"].items()},
        }


def main():
    runs = []
    for scene in ("stock", "stress"):
        records = list(read_scene(scene))
        runs.extend(records)
        for mode in MODES:
            rows = [row for row in records if row["mode"] == mode]
            print(scene, mode, {
                key: round(statistics.median(row[key] for row in rows), 3)
                for key in rows[0] if key.endswith("_ms") or key in (
                    "target_queries", "target_fallbacks", "initial", "sample_units",
                    "end_units", "checksum",
                )
            })
    with open("results.csv", "w", encoding="utf-8", newline="") as output:
        writer = csv.DictWriter(output, fieldnames=runs[0].keys(), lineterminator="\n")
        writer.writeheader()
        writer.writerows(runs)


if __name__ == "__main__":
    main()
