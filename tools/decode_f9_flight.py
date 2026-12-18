#!/usr/bin/env python3
"""Expand a local Black Day F9 report to readable per-frame/event JSON."""
import argparse
import base64
import gzip
import json
from pathlib import Path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    args = parser.parse_args()
    report = json.loads(args.report.read_text(encoding="utf-8"))
    flight = report.get("performance", {}).get("f9_flight")
    if not flight or flight["payload_encoding"] != "base64+gzip+json":
        parser.error("no supported F9 flight recording in this file")
    raw = json.loads(gzip.decompress(base64.b64decode(flight["payload"], validate=True)))
    output = {
        "summary": {key: value for key, value in flight.items() if key != "payload"},
        "frames": [dict(zip(flight["frame_columns"], row, strict=True)) for row in raw["frames"]],
        "events": [dict(zip(flight["event_columns"], row, strict=True)) for row in raw["events"]],
    }
    print(json.dumps(output, ensure_ascii=False, separators=(",", ":")))


if __name__ == "__main__":
    main()
