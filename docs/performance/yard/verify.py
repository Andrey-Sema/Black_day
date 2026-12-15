"""Check the archived paired samples. Uses only Python 3.10+ standard library."""

import csv
import math
from pathlib import Path
from statistics import mean, median


def rows(name):
    with Path(__file__).with_name(name).open(encoding="utf8") as f:
        return list(csv.DictReader(f))


def p95(data):
    return sorted(data)[math.ceil(len(data) * 0.95) - 1]


def split(name, n):
    data = rows(name)
    a, b = ([row for row in data if row["arm"] == arm] for arm in ("A", "B"))
    assert len(data) == n * 2 and len(a) == len(b) == n
    return a, b


def compare(a, b, keys):
    for left, right in zip(a, b, strict=True):
        for key in keys.split():
            assert left[key] == right[key], (key, left, right)


def verify():
    if not __debug__:
        raise RuntimeError("Run without -O")
    a, b = split("layouts.csv", 36)
    compare(a, b, "west scene rank sha256")
    for row in a:
        assert len(row["sha256"]) == 64
    a, b = split("preparation.csv", 216)
    compare(a, b, "pair index action world_changed gold_delta tick new_textures batches units")
    for i, row in enumerate(a):
        assert int(row["pair"]) == i // 36 + 1 and int(row["index"]) == i % 36 + 1
        assert row["action"] == "idle reject reject idle reject valid".split()[i % 6]
        assert int(row["new_textures"]) == int(row["tick"]) == 0
        bought = row["action"] == "valid"
        assert int(row["world_changed"]) == int(bought)
        assert int(row["gold_delta"]) < 0 if bought else int(row["gold_delta"]) == 0
    for arm in (a, b):
        for action in ("valid", "reject", "idle"):
            values = [row for row in arm if row["action"] == action]
            proc = [int(row["process_us"]) for row in values]
            interval = [int(row["interval_us"]) for row in values]
            print(arm[0]["arm"], action, len(values), median(proc), p95(proc), median(interval), p95(interval))
    a, b = split("series.csv", 30)
    compare(a, b, "pair details")
    for arm in (a, b):
        for i, row in enumerate(arm, 1):
            assert i == int(row["pair"])
            assert bool(row["village6_us"]) == (i <= 6)
            assert bool(row["samples"]) == (i <= 4)
            if i <= 4:
                assert int(row["elapsed_us"]) >= 1_000_000 * (30 if i == 4 else 10)
                assert int(row["samples"]) == int(row["prop_draws"]) > 0
                assert int(row["detail_draws"]) == (int(row["samples"]) if arm is a else 0)
        print(arm[0]["arm"], "village mean", round(mean(int(r["village6_us"]) for r in arm[:6]) / 6, 1))
        print("10s median p50", median(int(r["p50_us"]) for r in arm[:3]))
        print("30s p50/p95/p99", *(arm[3][key] for key in ("p50_us", "p95_us", "p99_us")))
    for group in (slice(0, 10), slice(10, 30), slice(None)):
        print("Cold pairs:", len(a[group]))
        for key in ("first_morning_us", "first_landscape_us", "return_us"):
            old, new = ([int(row[key]) for row in data[group]] for data in (a, b))
            deltas = [y - x for x, y in zip(old, new, strict=True)]
            print(key, "medians", median(old), median(new), "p95", p95(old), p95(new),
                  "paired median", median(deltas), "B slower", sum(d > 0 for d in deltas))
    states = rows("parity.csv")
    assert len(states) == 90
    for i, row in enumerate(states):
        assert int(row["seed"]) == 1337 + i // 3 and int(row["step"]) == i % 3
        assert len(row["A_sha256"]) == 64 and row["A_sha256"] == row["B_sha256"]
        if i % 3 == 0:
            before, built, sold = states[i:i + 3]
            assert int(before["gold"]) > int(built["gold"]) < int(sold["gold"])
            assert int(before["reserve"]) < int(built["reserve"]) == int(sold["reserve"])
    battle = rows("battle.csv")
    assert [int(row["tick"]) for row in battle] == [1, *range(100, 1201, 100)]
    for row in battle:
        assert int(row["A_checksum"]) == int(row["B_checksum"])
    print("Parity OK")


if __name__ == "__main__":
    verify()
