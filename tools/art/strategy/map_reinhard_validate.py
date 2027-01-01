#!/usr/bin/env python3
"""Validate the painter's five registrations against live chapter geometry (never gameplay balance)."""

import json
from math import dist, hypot
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[3]
ART = ROOT / "assets/art/strategy"
# These pin locations are a registration contract of this specific world painting.
REGISTER = {
    "west_fork": (930, 275),
    "river_post": (700, 180),
    "river_mill": (690, 410),
    "quarry_post": (420, 300),
    "reinhard_lands": (140, 260),
}
BRIDGES = {
    # Low timber decking is southwest of the mill; the northern stone span is at the post.
    ("quarry_post", "river_mill"): ((565, 359), (614, 379)),
    ("west_fork", "river_post"): ((700, 180),),
}


def segment_distance(p, a, b):
    x, y = b[0] - a[0], b[1] - a[1]
    t = max(0., min(1., ((p[0] - a[0]) * x + (p[1] - a[1]) * y) / (x*x + y*y)))
    return hypot(p[0] - a[0] - x*t, p[1] - a[1] - y*t)


def main():
    chapter = json.loads((ROOT / "data/strategy.json").read_text(encoding="utf-8"))
    points = {n["id"]: tuple(n["at"]) for n in chapter["nodes"]}
    roads = {frozenset((r["a"], r["b"])) for r in chapter["roads"]}
    # The illustration can't forbid future expansion. Only these registered sites and crossings
    # are checked: new places/roads may be added without invalidating old ones.
    for key, anchor in REGISTER.items():
        assert key in points and dist(points[key], anchor) <= 3, f"Register painting again: {key}"
    for edge, samples in BRIDGES.items():
        assert frozenset(edge) in roads, f"Check painted crossing after road change: {edge}"
        for point in samples:
            assert segment_distance(point, points[edge[0]], points[edge[1]]) < 4
    with Image.open(ART / "map_reinhard.webp") as art:
        assert art.size == (1672, 880) and art.width * 550 == art.height * 1045
        assert art.mode == "RGB"
    with Image.open(ART / "map_windrose.png") as compass:
        assert compass.size == (192, 192) and compass.mode == "RGBA"
        assert compass.getpixel((0, 0))[3] == 0
    print("OK: 5 pin registrations; 2 authored river crossing registrations; chart and compass formats")


if __name__ == "__main__":
    main()
