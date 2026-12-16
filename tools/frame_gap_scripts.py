#!/usr/bin/env python3
"""Sum Godot's local script profiler over the battle window of tools/profile_frame_gap.gd.

Run the probe with `godot -d --profiling --ignore-error-breaks ... -s
res://tools/profile_frame_gap.gd ...` and pass its stdout log here. Godot prints one
"FRAME:" block per frame (its slowest functions only); this sums the blocks between
GAP_WINDOW_BEGIN and GAP_WINDOW_END and prints the mean per frame in milliseconds.
Times are inflated by profiling; compare them with each other, not with the game.
"""

from __future__ import annotations

import argparse
import re
import sys
from collections import defaultdict

FRAME = re.compile(r"^FRAME: total: ([\d.e-]+) script: ([\d.e-]+)/")
NAME = re.compile(r"^\d+:(.+)$")
STATS = re.compile(r"total: ([\d.e-]+)/.*self: ([\d.e-]+)/.*calls: (\d+)")


def parse(lines: list[str]) -> tuple[int, float, dict[str, list[float]]]:
    inside = False
    frames = 0
    script = 0.0
    funcs: dict[str, list[float]] = defaultdict(lambda: [0.0, 0.0, 0.0])
    name = ""
    for line in lines:
        text = line.rstrip("\n")
        if text.startswith("GAP_WINDOW_BEGIN"):
            inside = True
            continue
        if text.startswith("GAP_WINDOW_END"):
            break
        if not inside:
            continue
        match = FRAME.match(text)
        if match:
            frames += 1
            script += float(match.group(2))
            continue
        match = NAME.match(text)
        if match:
            name = match.group(1)
            continue
        match = STATS.search(text)
        if match and name and frames > 0:
            item = funcs[name]
            item[0] += float(match.group(1))
            item[1] += float(match.group(2))
            item[2] += float(match.group(3))
            name = ""
    return frames, script, funcs


def short(signature: str) -> str:
    path, _, rest = signature.partition("::")
    return f"{path.removeprefix('res://')}:{rest}"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("log")
    parser.add_argument("--top", type=int, default=30)
    parser.add_argument("--match", default="", help="only functions containing this text")
    args = parser.parse_args()
    with open(args.log, encoding="utf-8", errors="replace") as handle:
        frames, script, funcs = parse(handle.readlines())
    if frames == 0:
        print("no profiler frames between GAP_WINDOW_BEGIN and GAP_WINDOW_END")
        return 1
    print(f"{frames} frames, script {script * 1000 / frames:.3f} ms/frame (profiled)")
    chosen = {k: v for k, v in funcs.items() if args.match in k}
    for title, column in (("by self time", 1), ("by total time", 0)):
        print(f"\n{title} (ms/frame, calls/frame):")
        ranked = sorted(chosen.items(), key=lambda kv: -kv[1][column])
        for signature, (total, own, calls) in ranked[: args.top]:
            print(
                f"  {own * 1000 / frames:7.3f} self {total * 1000 / frames:7.3f} total"
                f" {calls / frames:8.1f}  {short(signature)}"
            )
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except BrokenPipeError:  # piped into head
        sys.exit(0)
