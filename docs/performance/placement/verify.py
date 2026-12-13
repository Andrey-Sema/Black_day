"""Check the published measurements, or compare your own Godot logs in memory."""
import csv
import json
import sys
from pathlib import Path
from statistics import median

ROOT = Path(__file__).resolve().parent


def records(path, prefix):
    lines = Path(path).read_text(encoding="utf-8").splitlines()
    assert not any("ERROR:" in line for line in lines), path
    return [json.loads(line[len(prefix):]) for line in lines if line.startswith(prefix)]


def saved(name):
    with (ROOT / name).open(encoding="utf-8", newline="") as stream:
        return list(csv.DictReader(stream))


def placements(frames):
    baseline = frames["before"]
    for build, rows in frames.items():
        assert len(rows) == len(baseline) == 36
        for row, old in zip(rows, baseline):
            assert row[:2] == old[:2] and row[3:6] == old[3:6] and row[11:] == old[11:]
            action = row[1]
            changed = action == "valid" or (build == "before" and action == "reject")
            assert row[2] == changed and row[5] == 0
            assert row[10] == (row[11] if changed and build == "before" else 0)
            if action == "reject":
                assert row[3] and row[4] == 0
            if action == "valid":
                assert not row[3] and row[4] < 0
        for action, count in [("idle", 12), ("reject", 18), ("valid", 6)]:
            group = [r for r in rows if r[1] == action]
            assert len(group) == count
            times = [round(median(r[j] for r in group) / 1000, 4) for j in (6, 7, 8, 9)]
            print(build, action, "n", count, "campaign/sprites/process/interval ms", times)


def layouts(pairs):
    assert len(pairs) == 36
    for i, (a, b) in enumerate(pairs):
        assert a[:4] == b[:4], (i, a, b)
    for j, name in enumerate(["before", "complete"]):
        warm = [pair[j][4] for i, pair in enumerate(pairs) if i % 6]
        print(name, "30 repeated updates, median ms", median(warm) / 1000)


if len(sys.argv) == 5:
    placements({"before": records(sys.argv[1], "AB "), "complete": records(sys.argv[2], "AB ")})
    layouts(list(zip(records(sys.argv[3], "PLAN "), records(sys.argv[4], "PLAN "), strict=True)))
elif len(sys.argv) == 1:
    frames = {}
    for r in saved("ab.csv"):
        build, frame, action, change, notice, *nums = r.values()
        frames.setdefault(build, []).append(
            [int(frame), action, change == "True", notice, *map(int, nums)]
        )
    assert set(frames) == {"before", "after", "complete"}
    placements(frames)
    pairs = []
    for r in saved("layouts.csv"):
        seq, west, name, rank, old, new, t0, t1 = r.values()
        pairs.append(((west, name, rank, old, int(t0)), (west, name, rank, new, int(t1))))
    layouts(pairs)
    probe = saved("valid-probe.csv")
    assert len(probe) == 6
    for key in ("countryside_us", "scenario_panel_us"):
        ratios = [int(row[key]) / int(row["process_us"]) for row in probe]
        print(key, "median share %", round(median(ratios) * 100, 2))
else:
    sys.exit("Use Python 3.10+. Optional arguments: before.log complete.log old-plan.log new-plan.log")
