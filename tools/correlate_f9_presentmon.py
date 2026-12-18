#!/usr/bin/env python3
"""Find PresentMon intervals near a Black Day F9 hitch. Never assigns a cause."""
import argparse
from bisect import bisect_left, bisect_right
import csv
from datetime import datetime, timedelta, timezone
import json
import math
from pathlib import Path
import re

EPOCH = datetime(1970, 1, 1, tzinfo=timezone.utc)
METRICS = (
    "FrameTime", "MsCPUBusy", "MsCPUWait", "MsGPULatency", "MsGPUTime", "MsGPUBusy", "MsGPUWait",
    "MsBetweenPresents", "MsBetweenDisplayChange", "MsInPresent", "MsInPresentAPI",
    "MsUntilDisplayed", "MsRenderPresentLatency", "DisplayLatency", "DisplayedTime",
)
STAGES = ("process_us", "to_pre_draw_us", "draw_signal_span_us", "after_draw_us")


def offset_timezone(value):
    match = re.fullmatch(r"([+-])(\d{2}):(\d{2})", value)
    if not match:
        raise ValueError("UTC offset must look like +02:00")
    sign, hours, minutes = match.groups()
    if int(hours) > 23 or int(minutes) > 59:
        raise ValueError("Invalid UTC offset")
    return timezone((1 if sign == "+" else -1) * timedelta(hours=int(hours), minutes=int(minutes)))


def date_usec(value, assumed_zone):
    dt = datetime.fromisoformat(value.strip().replace("Z", "+00:00"))
    if dt.tzinfo is None:
        if assumed_zone is None:
            raise ValueError("CSV local time has no offset; pass --utc-offset=+02:00 or correct offset")
        dt = dt.replace(tzinfo=assumed_zone)
    delta = dt - EPOCH
    return (delta.days * 86400 + delta.seconds) * 1_000_000 + delta.microseconds


def number(value):
    try:
        value = float(value)
    except (ValueError, TypeError):
        return None
    return value if math.isfinite(value) and value >= 0 else None


def read_present(file, pid, chain, assumed_zone):
    reader = csv.DictReader(file)
    needed = {"CPUStartDateTime", "ProcessID", "SwapChainAddress"}
    if not needed.issubset(reader.fieldnames or []):
        raise ValueError("Need PresentMon v2 CSV captured with --date_time")
    chains = {}
    count_bad_times = 0
    for row in reader:
        if row["ProcessID"].strip() != str(pid):
            continue
        address = row["SwapChainAddress"].strip().lower()
        if chain and chain.lower() != address:
            continue
        try:
            at = date_usec(row["CPUStartDateTime"], assumed_zone)
        except ValueError as exc:
            if "has no offset" in str(exc):
                raise
            count_bad_times += 1
            continue
        timings = {key: val for key in METRICS if (val := number(row.get(key))) is not None}
        chains.setdefault(address, []).append(
            (at, timings, row.get("PresentMode"), row.get("Dropped"), row.get("FrameType"))
        )
    if not chains:
        raise ValueError("No valid timestamps for the requested process and swap chain")
    if len(chains) > 1:
        raise ValueError("Multiple swap chains. Choose --swap-chain: " + ", ".join(
            f"{key} ({len(value)} frames)" for key, value in sorted(chains.items())
        ))
    address, rows = next(iter(chains.items()))
    return address, sorted(rows, key=lambda item: item[0]), count_bad_times


def correlate(flight, presents, margin_us, min_frame_us):
    if flight.get("schema") != 1:
        raise ValueError("Unsupported F9 flight schema")
    unix = flight.get("trigger_unix_s")
    if not isinstance(unix, (int, float)) or not math.isfinite(unix) or unix <= 0:
        raise ValueError("F9 report has no valid Unix time anchor")
    anchor = round(unix * 1_000_000)
    stamps = [row[0] for row in presents]
    out = []
    for index, frame in enumerate(flight["slowest_frames_readable"], 1):
        duration = frame["frame_us"]
        if duration < min_frame_us:
            continue
        end = anchor + frame["end_relative_us"]
        start = end - duration
        left = bisect_left(stamps, start - margin_us)
        right = bisect_right(stamps, end + margin_us)
        has_coverage = stamps[0] <= start - margin_us and stamps[-1] >= end + margin_us
        nearby = presents[max(0, left - 1):min(len(presents), right + 1)]
        points = [{
            "cpu_start_ms_from_f9_frame_start": round((stamp - start) / 1000, 3),
            "metrics_ms": metrics,
            "present_mode": mode,
            "dropped": dropped,
            "frame_type": frame_type,
        } for stamp, metrics, mode, dropped, frame_type in nearby]
        nearby_intervals = [
            (a, b, (b - a) / 1000) for a, b in zip(
                [p[0] for p in nearby], [p[0] for p in nearby][1:]
            )
            if a <= end + margin_us and b >= start - margin_us
        ]
        largest = max(nearby_intervals, key=lambda item: item[2], default=None)
        measured = {key: frame.get(key) for key in STAGES if frame.get(key) is not None}
        out.append({
            "rank": index,
            "f9": frame,
            "unix_start_us_approx": start,
            "unix_end_us_approx": end,
            "largest_f9_segment": max(measured, key=measured.get) if measured else None,
            "csv_covers_f9_window": has_coverage,
            "presentmon_cpu_start_candidates_in_window": right - left,
            "largest_cpu_start_gap_ms": None if not has_coverage or largest is None else largest[2],
            "presentmon_neighbors_and_brackets": points,
        })
    return out


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    parser.add_argument("presentmon", type=Path)
    parser.add_argument("--pid", type=int, required=True)
    parser.add_argument("--swap-chain")
    parser.add_argument("--utc-offset", help="Explicit offset of timezone-less CSV wall time")
    parser.add_argument("--margin-ms", type=float, default=8.0)
    parser.add_argument("--min-frame-ms", type=float, default=33.0)
    opts = parser.parse_args()
    try:
        if not all(math.isfinite(x) and x >= 0 for x in (opts.margin_ms, opts.min_frame_ms)):
            raise ValueError("margin and minimum frame must be finite non-negative durations")
        flight = json.loads(opts.report.read_text(encoding="utf-8"))["performance"]["f9_flight"]
        zone = offset_timezone(opts.utc_offset) if opts.utc_offset else None
        with opts.presentmon.open(encoding="utf-8-sig", newline="") as file:
            chain, rows, malformed = read_present(file, opts.pid, opts.swap_chain, zone)
        out = correlate(flight, rows, round(opts.margin_ms * 1000), round(opts.min_frame_ms * 1000))
    except (KeyError, TypeError, ValueError, OSError) as exc:
        parser.error(str(exc))
    print(json.dumps({
        "pid": opts.pid,
        "swap_chain": chain,
        "presentmon_rows": len(rows),
        "malformed_timestamp_rows": malformed,
        "timestamp_margin_ms": opts.margin_ms,
        "warning": "Approximate wall clock alignment. Candidate intervals are not one-to-one GPU frame IDs. A CPU start gap is not a display gap.",
        "matches": out
    }, indent=2, allow_nan=False))


if __name__ == "__main__":
    main()
