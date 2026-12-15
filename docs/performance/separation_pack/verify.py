"""Rebuild the tables from results/*.jsonl or check the published, anonymous CSVs."""
import csv
import json
import statistics
import sys
from collections import defaultdict
from pathlib import Path

HERE = Path(__file__).resolve().parent
ENDPOINTS = [
    "layout", "n", "initial", "initial_checksum", "warm", "end", "tick", "checksum",
    "batch", "native", "fallbacks", "notes",
]
MEASURES = ["mean_us", "p50_us", "p95_us", "p99_us"]
TIMES = [f"{phase}_{k}" for phase in ["step", "movement", "units"] for k in MEASURES]
SPAN = ["pack_sum_us", "kernel_sum_us", "copy_sum_us", "size_changes"]
CHANGED = ["rows", "ids", "radii", "positions", "heights", "flags", "radius_runs"]
PAIR = [
    f"{key}_{m}" for key in ["step_a", "step_b", "movement_a", "movement_b",
                             "unit_a", "unit_b", "step_delta", "movement_delta"]
    for m in MEASURES
]


def export(results):
    def write(name, columns, rows):
        with (HERE / name).open("w", newline="") as f:
            w = csv.DictWriter(f, columns, extrasaction="ignore", lineterminator="\n")
            w.writeheader()
            w.writerows(rows)

    windows, proofs, pairs, spans, changes = [], [], [], [], []
    for file in sorted(results.glob("*.jsonl")):
        tag = file.stem
        if not tag.startswith(("short-", "stock-", "long-", "now-", "proof-", "pairs-", "phases-", "columns-")):
            continue
        for row in map(json.loads, file.read_text().splitlines()):
            row["tag"] = tag
            for key, value in list(row.items()):
                if isinstance(value, dict):
                    row.update({f"{key}_{k}": v for k, v in value.items()})
            if "digest" in row:
                proofs.append(row)
            elif "split" in row:
                row.update(zip(SPAN, row["split"]))
                spans.append(row)
            elif "changed" in row:
                row.update(zip(CHANGED, row["changed"]))
                changes.append(row)
            elif "wins" in row:
                pairs.append(row)
            else:
                windows.append(row)
    write("windows.csv", ["tag", *ENDPOINTS, "samples", *TIMES, "gt50ms", "gt100ms",
                          "static_bytes", "peak_bytes"], windows)
    write("proof.csv", ["tag", *ENDPOINTS, "mode", "digest"], proofs)
    write("phases.csv", ["tag", "run", "layout", "n", "samples", "checksum", *SPAN], spans)
    write("columns.csv", ["tag", "layout", "n", "samples", "checksum", *CHANGED], changes)
    write("pairs.csv", ["tag", "mode", "run", "layout", "n", "samples", "tick", "initial_checksum",
                        "checksum", "wins", *PAIR], pairs)


def rows(name):
    with (HERE / (name + ".csv")).open(newline="") as f:
        yield from csv.DictReader(f)


def check():
    def index(records):
        data = {(r["tag"], r["layout"], int(r["n"])): r for r in records}
        assert len(data) == len(records)
        return data

    windows = index(list(rows("windows")))
    proof = index(list(rows("proof")))
    spans = list(rows("phases"))
    columns = index(list(rows("columns")))
    pairs = list(rows("pairs"))
    assert len(pairs) == 35
    assert len(windows) == 110 and len(proof) == 30
    assert len(spans) == 24 and len(columns) == 8
    cells = [(layout, size) for size in (300, 600, 1200)
             for layout in ("spread", "dense", "siege", "ridge")]
    cells += [("ridge", 0)]
    print("Whole tick and movement: median of window means in ms; p95/p99: medians of window percentiles")
    for layout, n in cells:
        suffix = "" if n else "-stock"
        control = proof["proof" + suffix + "-a", layout, n]
        current = proof["proof" + suffix + "-b", layout, n]
        assert control["digest"] == current["digest"] and len(control["digest"]) == 64
        if n in (300, 1200):
            for t in "ab":
                latest = windows["now-" + t, layout, n]
                assert all(latest[k] == control[k] for k in ENDPOINTS)
                assert int(latest["samples"]) == 200
        if n == 1200:
            reference = proof["proof-ref", layout, n]
            assert reference["mode"] == "script" and reference["digest"] == control["digest"]
        for duration, repeats in [(("short" if n else "stock"), 3), ("long", 2)]:
            if duration == "long" and n != 1200:
                continue
            anchor = windows[f"{duration}-1-a", layout, n]
            if duration != "long":
                assert all(anchor[k] == current[k] == control[k] for k in ENDPOINTS)
            samples = defaultdict(list)
            for i in range(1, repeats + 1):
                for variant in "ab":
                    row = windows[f"{duration}-{i}-{variant}", layout, n]
                    assert all(anchor[k] == row[k] for k in ENDPOINTS)
                    assert int(row["samples"]) == (600 if duration == "long" else 200)
                    assert int(row["tick"]) == int(row["samples"]) + (40 if n else 980)
                    for k in TIMES:
                        samples[variant, k].append(float(row[k]) / 1000)
            out = []
            for k in ["step_mean_us", "movement_mean_us", "step_p95_us", "step_p99_us"]:
                vals = [statistics.median(samples[v, k]) for v in "ab"]
                out.append("%.3f -> %.3f" % tuple(vals))
            print(duration, layout, n, *out, sep=" | ")
        if n == 1200:
            c1, c2 = [columns["columns-" + v, layout, n] for v in "ab"]
            assert all(c1[k] == c2[k] for k in CHANGED)
            assert c1["checksum"] == c2["checksum"] == control["checksum"]
            for variant in "ab":
                matching = [r for r in spans if r["tag"] == "phases-" + variant and r["layout"] == layout]
                assert len(matching) == 3
                assert all(r["checksum"] == control["checksum"] for r in matching)
                print("  pack/kernel/copy (us)", variant, *(
                    round(statistics.median(int(r[k]) / int(r["samples"]) for r in matching), 2)
                    for k in SPAN[:3]))
    print("Tick-alternating controls (mean and matched median B-A in us)")
    for r in pairs:
        tag, layout, n = r["tag"], r["layout"], int(r["n"])
        src = proof["proof-a" if n else "proof-stock-a", layout, n]
        assert all(r[k] == src[k] for k in ("tick", "initial_checksum", "checksum"))
        assert int(r["samples"]) == 200
        print(tag, layout, n, r["mode"], r["step_delta_mean_us"], r["step_delta_p50_us"])
    print("Verified", len(windows), "windows and", len(proof), "proofs")


if __name__ == "__main__":
    if len(sys.argv) > 1:
        export(Path(sys.argv[1]))
    check()
