#!/usr/bin/env python3
"""Technical P6 chart registration, source localization and texture format checks."""

import hashlib
from itertools import pairwise
from math import dist

import numpy as np
from PIL import Image

from map_reinhard_p6_bake import compose, NEW_POINTS, TEXTURE, OUTPUT, read_nodes
from map_reinhard_validate import REGISTER, BRIDGES, segment_distance

# Keep every old place and every old travel corridor; these are drawing invariants, not prices.
CHAINS = [
    ("west_fork", "north_track", "river_post"),
    ("river_post", "north_ridge", "quarry_post"),
    ("west_fork", "south_track", "river_mill"),
    ("river_mill", "south_bank", "quarry_post"),
    ("quarry_post", "west_road", "reinhard_lands"),
]


def main():
    points, roads = read_nodes()
    edges = set(map(frozenset, roads))
    expected = REGISTER | NEW_POINTS
    for key, anchor in expected.items():
        assert key in points and dist(points[key], anchor) <= 3, f"Pin moved off painting: {key}"
    for chain in CHAINS:
        for a, b in pairwise(chain):
            assert frozenset((a, b)) in edges, f"Missing chapter road segment {a}, {b}"
    for original, samples in BRIDGES.items():
        chain = next(c for c in CHAINS if {c[0], c[-1]} == set(original))
        for p in samples:
            assert min(segment_distance(p, points[a], points[b]) for a,b in pairwise(chain)) < 4
    before, after = compose()
    diff = np.any(np.asarray(before) != np.asarray(after), axis=2)
    changed = int(diff.sum())
    assert 0 < changed < diff.size * 0.01, f"Local art scope grew: {changed} pixels"
    # Bridges and previously accepted landmarks are not editable in the second pass.
    for logical in REGISTER.values():
        x = int(logical[0] * before.width / 1045)
        y = int(logical[1] * before.height / 550)
        assert not diff[y-15:y+15, x-15:x+15].any()
    assert not diff[282:370, 1050:1250].any()
    assert not diff[562:674, 880:1110].any()
    with Image.open(TEXTURE) as art:
        assert art.mode == "RGB" and art.size == OUTPUT
    print("OK 10 pins / 10 registered segments / 2 intact bridge drawings;",
          f"{changed}/{diff.size} source pixels changed;",
          TEXTURE.stat().st_size, "B", hashlib.sha256(TEXTURE.read_bytes()).hexdigest())


if __name__ == "__main__":
    main()
