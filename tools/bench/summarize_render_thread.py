"""Summarize matched #262 Windows pairs from the raw pre→pre intervals."""

import argparse
import csv
import json
from math import ceil, isfinite
from pathlib import Path
from statistics import fmean, median


def metrics(samples):
    if not samples or any(not isfinite(x) or x <= 0 for x in samples):
        raise ValueError("expected positive finite frame times")
    ordered = sorted(samples)
    n = len(ordered)
    slowest = ordered[-ceil(n * .01):]
    return {
        "frames": n,
        "fps": 1000 / fmean(ordered),
        "low_1pct_fps": 1000 / fmean(slowest),
        "p95_ms": ordered[ceil(n * .95) - 1],
        "p99_ms": ordered[ceil(n * .99) - 1],
        "over_33ms": sum(x > 33 for x in ordered),
    }


def read_csv(path):
    with path.open(newline="", encoding="utf-8-sig") as stream:
        return list(csv.DictReader(stream))


def read_pair(root):
    manifest = read_csv(root / "runs.csv")
    if not manifest or len(manifest) % 2:
        raise ValueError("missing A/B manifest rows")
    banners = {}
    for line in (root / "actual-renderer.txt").read_text(encoding="utf-8-sig").splitlines():
        label, run, banner = line.split(",", 2)
        key = (label, int(run))
        if key in banners or " - Compatibility - Using Device:" not in banner:
            raise ValueError(f"invalid actual renderer banner: {label}-{run}")
        banners[key] = banner
    if len(banners) != len(manifest):
        raise ValueError("missing actual GPU/driver evidence")
    pairs = {}
    controls = set()
    for row in manifest:
        label, run = row["label"], int(row["run"])
        if run <= 0 or label not in ("A", "B") or row["status"] != "ok":
            raise ValueError(f"bad manifest row: {label}-{run}")
        cols = ("exe_sha256", "native_library_sha256", "scenario_sha256", "save_sha256")
        hashes = tuple(row[key] for key in cols)
        if any(len(value) != 64 for value in hashes):
            raise ValueError(f"missing artifact/workload hashes: {label}-{run}")
        raw = root / "raw"
        payload = json.loads((raw / f"{label}-{run}.json").read_text(encoding="utf-8-sig"))
        battles = [s for s in payload["segments"] if s["kind"] == "battle"]
        meta = payload["meta"]
        if payload["status"] != "ok" or len(battles) != 1 or meta["debug_build"]:
            raise ValueError(f"invalid release run: {label}-{run}")
        s = battles[0]
        if (
            (s["start_tick"], s["end_tick"], s["sim_cpp_ticks"]) != (400, 1300, 900)
            or s["sim_path"] != "cpp"
            or s["dropped_ticks"] != 0
            or s.get("ended_early")
            or not s.get("checksum")
            or not s.get("end_checksum")
            or meta["frame_clock"] != "pre_draw_submission"
            or not meta["primary_fullscreen"]
            or meta["viewport_probe"] != "off"
            or meta["deep_probes"]
            or meta["window"] != "2560x1440"
            or meta["max_fps"] != 0
        ):
            raise ValueError(f"run does not match the primary protocol: {label}-{run}")
        key = (*hashes, s["checksum"], s["end_checksum"], meta["driver"], meta["vsync"],
               meta["screen_refresh"], banners[(label, run)], meta["cpu"])
        controls.add(key)
        frames = [f for f in read_csv(raw / f"{label}-{run}-frames.csv") if f["kind"] == "battle"]
        if (len(frames) != s["frames"] or any(f["segment"] != s["segment"] for f in frames)
                or any(f["label"] != label or int(f["run"]) != run or int(f["frame"]) != i
                       for i, f in enumerate(frames))):
            raise ValueError(f"missing or mismatched frame rows: {label}-{run}")
        pair = pairs.setdefault(run, {})
        if label in pair:
            raise ValueError(f"duplicate run in manifest: {label}-{run}")
        pair[label] = (metrics([float(f["frame_ms"]) for f in frames]), meta["main_is_render"])
    if len(controls) != 1 or any(set(pair) != {"A", "B"} for pair in pairs.values()):
        raise ValueError("unmatched runs or inconsistent engine/workload across runs")
    modes = {(pair["A"][1], pair["B"][1]) for pair in pairs.values()}
    if modes not in ({(True, True)}, {(True, False)}):
        raise ValueError("unexpected or mixed render modes")
    _, same_mode = next(iter(modes))
    return ("aa" if same_mode else "ab"), next(iter(controls)), pairs


def compare(root, noise=None):
    mode, control, pairs = read_pair(root)
    rows = []
    for run, pair in sorted(pairs.items()):
        a, b = pair["A"][0], pair["B"][0]
        gain = 100 * (b["fps"] / a["fps"] - 1)
        rows.append({"run": run, "A": a, "B": b, "fps_delta_pct": gain})
    gains = [row["fps_delta_pct"] for row in rows]
    report = {"mode": mode, "runs": rows, "median_fps_delta_pct": median(gains)}
    if noise is not None:
        noise_mode, noise_control, noise_pairs = read_pair(noise)
        if mode != "ab" or noise_mode != "aa" or control != noise_control:
            raise ValueError("A/A must use the same artifact, scenario, API and display settings")
        spread = max(abs(100 * (p["B"][0]["fps"] / p["A"][0]["fps"] - 1))
                     for p in noise_pairs.values())
        report["aa_max_abs_fps_delta_pct"] = spread
        report["fps_screen_pass"] = (
            len(gains) >= 3 and sum(gain > 0 for gain in gains) * 3 >= 2 * len(gains)
            and median(gains) >= 5 and median(gains) > spread
        )
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("results", type=Path)
    parser.add_argument("--noise", type=Path, help="Optional identical Safe/Safe result folder")
    args = parser.parse_args()
    try:
        print(json.dumps(compare(args.results, args.noise), indent=2, allow_nan=False))
    except (OSError, ValueError, KeyError) as exc:
        parser.exit(2, f"Invalid render comparison: {exc}\n")
