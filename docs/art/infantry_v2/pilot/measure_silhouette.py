#!/usr/bin/env python3
"""Measure exact idle-frame alpha rows. Old and pilot images must share 192x144 coordinates.
Alpha >100; y=round(y_min+fraction*(y_max-y_min)); width is number of opaque pixels, not span.
Pass a candidate file of either 192x144 or an atlas whose first cell is 192x144.
Optional body-only candidate masks use the FULL candidate's row coordinates, not re-normalized
body height, so measuring a horizontally crossing weapon cannot inflate the body result.
"""
import argparse
import csv
import json
from pathlib import Path
import numpy as np
from PIL import Image

CELL = (192, 144)
TARGETS = {"side50": 30, "side78": 15, "front50": 30}


def frame(path):
    im = Image.open(path).convert("RGBA")
    if im.width < CELL[0] or im.height < CELL[1]:
        raise ValueError(f"not a logical cell: {path}")
    return np.array(im.crop((0, 0, *CELL)))


def metrics(im, body=None):
    a = im[:, :, 3] > 100
    yy, xx = np.where(a)
    if len(yy) == 0:
        raise ValueError("empty silhouette")
    m = {"top": int(yy.min()), "bottom": int(yy.max()),
         "height_with_gear": int(yy.max() - yy.min() + 1)}
    for k, q in (("50", .50), ("78", .78)):
        y = round(int(yy.min()) + q * int(yy.max() - yy.min()))
        m["row" + k] = y
        m["width" + k] = int(a[y].sum())
        if body is not None:
            ba = body[:, :, 3] > 100
            m["body_width" + k] = int(ba[y].sum())
    return m


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--manifest", type=Path, required=True,
                   help="JSON array entries: kind, view, old, rejected, candidate, optional body")
    p.add_argument("--out", type=Path, required=True)
    opt = p.parse_args()
    records = json.loads(opt.manifest.read_text())
    out = []
    for x in records:
        base = {}
        for n in ("old", "rejected", "candidate"):
            if x.get(n):
                im = frame(opt.manifest.parent / x[n])
                body = frame(opt.manifest.parent / x["body"]) if n == "candidate" and x.get("body") else None
                base[n] = metrics(im, body)
        for q in ("50", "78"):
            key = x["view"] + q
            if key not in TARGETS:
                continue
            row = {"kind": x["kind"], "view": x["view"], "fraction": q,
                   "target": TARGETS[key]}
            for n, z in base.items():
                row[n] = z["width" + q]
                row[n+"_y"] = z["row" + q]
                row[n+"_alpha_top"] = z["top"]
                row[n+"_alpha_bottom"] = z["bottom"]
            if "candidate" in base:
                cand = base["candidate"]
                row["body_only"] = cand.get("body_width" + q)
                row["pass_full"] = row["candidate"] >= row["target"]
                row["pass_body"] = row["body_only"] is not None and row["body_only"] >= row["target"]
            out.append(row)
    fields = list(dict.fromkeys(k for r in out for k in r))
    opt.out.parent.mkdir(parents=True, exist_ok=True)
    with opt.out.open("w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fields)
        writer.writeheader()
        writer.writerows(out)


if __name__ == "__main__":
    main()
