"""Offline replay of mark_jobs windows; no window here certifies a device."""
import csv
import sys
from collections import defaultdict
from pathlib import Path
from statistics import median
from math import isfinite


def read(folder, trial=False):
    cases = defaultdict(dict)
    with (folder / "samples.csv").open(encoding="utf-8") as f:
        for row in csv.DictReader(f):
            prefix, repeat, arm = row["run"].split("-")
            count, view, ticks = int(row["n"]), row["view"], int(row["ticks"])
            assert arm == row["arm"] and int(row["warm"]) == 40
            assert ((prefix, ticks) == ("trial", 600) if trial else
                    (prefix, ticks) in {("screen", 200), ("confirm", 600)})
            assert view in {"normal", "pan"}
            assert count in ({600} if trial else {300, 600, 1200} if ticks == 200 else {1200})
            key = count, view, ticks, arm
            assert repeat not in cases[key]
            cases[key][repeat] = row
    assert len(cases) == (4 if trial else 28)
    signatures = defaultdict(dict)
    with (folder / "signatures.csv").open(encoding="utf-8") as f:
        for row in csv.DictReader(f):
            key = int(row["n"]), row["view"]
            assert row["arm"] not in signatures[key]
            assert len(bytes.fromhex(row["sha256"])) == 32
            signatures[key][row["arm"]] = row["sha256"]
    assert len(signatures) == (2 if trial else 6)
    for (count, view, ticks, arm), runs in cases.items():
        assert set(runs) == {"1", "2", "3"}
        assert arm in ({"ref", "2"} if trial else
                       {"ref", "0", "1", "2"} if ticks == 200 else {"ref", "1"})
        reference = cases[count, view, ticks, "ref"]
        assert len(set(signatures[count, view].values())) == 1
        assert set(signatures[count, view]) == ({"ref", "2"} if trial else {"ref", "0", "1", "2"})
        for repeat, row in runs.items():
            for k in ("initial", "checksum", "events", "seen", "changed", "missed"):
                assert row[k] == reference[repeat][k]
    return cases


METRICS = ("pair_mean_us", "end_mean_us", "end_p95_us", "end_p99_us",
           "step_p95_us", "step_p99_us")


def ratios(control, proposal, runs):
    result = {}
    for metric in METRICS:
        values = []
        for i in runs:
            before, after = float(control[i][metric]), float(proposal[i][metric])
            assert isfinite(before) and isfinite(after) and min(before, after) > 0
            values.append(after / before)
        result[metric] = median(values)
    return result


def eligible(r):
    # Conservative lab-only screen, NOT an OS trace, device test or certificate.
    return (r["pair_mean_us"] < 1 and r["end_mean_us"] < 1
            and r["end_p99_us"] <= 0.90 and max(r.values()) <= 1)


def replay(folder, output, trial=False):
    cases = read(folder, trial)
    out = csv.writer(output, lineterminator="\n")
    out.writerow(["n", "view", "ticks", "extra", "fit3", "mean_only3",
                  "fit2_votes", "fit2_reproduced", "fast2_votes", "fast2_losses",
                  *[k.removesuffix("_us")+"_pct" for k in METRICS]])
    for (count, view, ticks, arm), rows in sorted(cases.items()):
        if arm not in {"1", "2"}:
            continue
        ref = cases[count, view, ticks, "ref"]
        r = ratios(ref, rows, sorted(rows))
        admitted = reproduced = fast_votes = losses = 0
        for held in sorted(rows):
            train = ratios(ref, rows, sorted(set(rows) - {held}))
            test = ratios(ref, rows, [held])
            if eligible(train):
                admitted += 1
                reproduced += int(eligible(test))
            if train["end_mean_us"] < 1:
                fast_votes += 1
                losses += int(test["end_mean_us"] >= 1)
        out.writerow([count, view, ticks, arm, int(eligible(r)), int(r["end_mean_us"] < 1),
                      admitted, reproduced, fast_votes, losses,
                      *[round(100 * (r[k] - 1), 3) for k in METRICS]])


if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("Validation requires enabled assertions")
    replay(Path(sys.argv[1]), sys.stdout, sys.argv[2:] == ["--trial"])
