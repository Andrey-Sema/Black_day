"""Reproduce sections 03, 04, 08, 09 and 11 from the published CSV files (Python 3.10+)."""
import csv
import sys
from collections import defaultdict
from pathlib import Path
from statistics import correlation, median

ROOT = Path(__file__).resolve().parent
PREFIX = "f9-home-2026-12-13-f7f1363-"
STAGES = "collect_review campaign hud terrain sprites feedback held".split()
PHASES = "unit_ai squad_ai movement siege director".split()


def read(path):
    with path.open(encoding="utf-8-sig", newline="") as stream:
        return list(csv.DictReader(stream))


def number(row, key):
    return float(row[key] or 0)


def total(rows, key):
    return sum(number(row, key) for row in rows)


def weighted(rows, key, weight="frames"):
    valid = [r for r in rows if r[key]]
    return sum(number(r, key) * number(r, weight) for r in valid) / total(valid, weight)


def summary(rows):
    seconds = total(rows, "duration_ms") / 1000
    frames = total(rows, "frames")
    ticks = total(rows, "ticks")
    frame_ms = 1000 * seconds / frames
    stages = [total_weighted_stage(rows, s, frames) for s in STAGES]
    values = [
        seconds, frames / seconds, ticks / seconds, 100 * total(rows, "held_frames") / frames,
        weighted(rows, "draw_calls"), weighted(rows, "render_cpu_ms"), weighted(rows, "render_gpu_ms"),
        *stages, frame_ms - sum(stages), frame_ms,
    ]
    if ticks:
        values.extend([
            weighted(rows, "tick_ms", "ticks"),
            weighted(rows, "after_job_ms", "jobs"),
            weighted(rows, "worker_queue_ms", "jobs"),
        ])
        for phase in PHASES:
            cost = sum(number(r, f"mean_tick_{phase}_ms") * number(r, "ticks") for r in rows)
            values.append(cost / ticks)
    return [round(value, 3) for value in values]


def total_weighted_stage(rows, stage, frames):
    # Empty phase measurements mean this path did not run in that sample.
    return sum(number(r, f"mean_stage_{stage}_ms") * number(r, "frames") for r in rows) / frames


def slow_frames(rows, slow):
    samples = {(r["capture"], r["seconds_ago"]): r for r in rows}
    assert len(samples) == len(rows)
    spikes = [
        {**samples[r["capture"], r["seconds_ago"]], **r}
        for r in slow if number(r, "max_frame_ms") > 100
    ]
    spans = ["frame_process_ms", "frame_to_pre_draw_ms", "frame_draw_span_ms", "frame_after_draw_ms"]
    peak = max(spikes, key=lambda r: number(r, "max_frame_ms"))
    print("Worst frame", peak["mode"], peak["mode_end"], [number(peak, k) for k in spans])
    print("Peaks >100 ms, tick zero", sum(number(r, "frame_tick") == 0 for r in spikes))
    battle = [r for r in slow if r["frame_mode"] == "defense" and number(r, "frame_tick") > 0]
    assert all(r[k] for r in battle for k in spans)
    print("Selected combat peaks", len(battle))
    for key in spans:
        longest = sum(all(number(r, key) > number(r, k) for k in spans if k != key) for r in battle)
        print(key, "longest", longest, "median ms", median(number(r, key) for r in battle))
    stable = [
        r for r in spikes if not number(r, "ticks")
        and all(r[k] == r[k + "_end"] for k in ("mode", "day", "speed"))
    ]
    print("Intervals with peak >100 ms", len(spikes))
    print("Same endpoints, zero ticks", len(stable), total(stable, "frames_over_100ms"))
    print("Worst frames with tick zero", sum(number(r, "frame_tick") == 0 for r in stable))
    for k in ("stage_campaign_ms", "stage_sprites_ms", "max_frame_ms", "frame_draw_span_ms"):
        print(k, median(number(r, k) for r in stable))
    burst = [r for r in spikes if r["capture"] == "d1" and 218 < number(r, "seconds_ago") < 225]
    print("Cluster", len(burst), total(burst, "frames_over_100ms"),
          round(total(burst, "duration_ms"), 3), total(burst, "frames"), total(burst, "ticks"))


def adjacent_changes(rows):
    ordered = sorted(rows, key=lambda r: -number(r, "seconds_ago"))
    pairs = [
        (a, b) for a, b in zip(ordered, ordered[1:])
        if 0 < number(a, "seconds_ago") - number(b, "seconds_ago") <= 1.1
        and a["zoom"] == b["zoom"] and abs(number(a, "units") - number(b, "units")) <= 5
    ]

    def changes(metric):
        return [metric(b) - metric(a) for a, b in pairs]

    print("Adjacent d3 pairs", len(pairs))
    delta_ms = changes(lambda r: number(r, "duration_ms") / number(r, "frames"))
    for key in ("tick_ms", "render_cpu_ms", "render_gpu_ms", "mean_stage_hud_ms",
                "mean_stage_sprites_ms", "draw_calls", "held_frames"):
        print(key, round(correlation(delta_ms, changes(lambda r: number(r, key))), 3))


def home(directory):
    rows = []
    for name in ("day-1", "day-2", "ravens-keep-d3"):
        window = read(directory / (PREFIX + name + ".csv"))
        rows.extend(window)
        full = [r for r in window if r["row_type"] == "sample"]
        fps = 1000 * total(full, "frames") / total(full, "duration_ms")
        print(name, "full samples", len(full), "FPS", round(fps, 3),
              "max ms", max(number(r, "max_frame_ms") for r in window),
              ">100 ms", total(window, "frames_over_100ms"))
    print("s FPS TPS held_pct calls renderCPU GPU", *STAGES,
          "residual frame tick afterJob queue", *PHASES)
    groups = defaultdict(list)
    d3 = []
    for row in rows:
        if row["row_type"] != "sample" or number(row, "mixed") or row["mode"] != "defense":
            continue
        groups[row["capture"], row["day"], row["speed"]].append(row)
        if row["capture"] == "d3":
            d3.append(row)
    for key in sorted(groups):
        print(key, summary(groups[key]))
    print("d3 combat frames", total(d3, "frames"))
    for key in ("frames_over_100ms", "dropped_ticks"):
        print(key, total(rows, key))
    slow_frames(rows, read(directory / (PREFIX + "slow-frames.csv")))
    adjacent_changes(d3)


def stress():
    groups = defaultdict(list)
    for row in read(ROOT / "stress.csv"):
        groups[row["scene"], row["mode"]].append(row)
    keys = ("mean_us", "p95_us", "unit_ai_us", "pack_us", "kernel_us")
    print("Scene, mode, n and medians (ms)", *keys)
    for key, runs in sorted(groups.items()):
        print(key, len(runs), [round(median(number(r, k) for r in runs) / 1000, 3) for k in keys])


if __name__ == "__main__":
    if len(sys.argv) == 2:
        home(Path(sys.argv[1]))
    elif len(sys.argv) > 2:
        sys.exit("One optional argument: folder containing the four published F9 CSV files")
    stress()
