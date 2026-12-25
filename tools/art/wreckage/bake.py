"""Debris for the damaged and ruined courtyard buildings, in Blender (bd components, the battle
camera and sun). One sheet of five cells per building, 4 px per world px like the pictures:

    blender -b -t 2 -P tools/art/wreckage/bake.py -- --out=/tmp/wreck [--only=smithy,guild]

Cells: battens in the light hole, broken trusses of the heavy stage, its pile at the foot, the
ruin's mound behind the standing walls, the ruin's low rubble in front of them. A cell has the
size of the picture, so compose.py lays it on without any fitting. sizes.json (the pictures'
sizes) is written by compose.py --sizes: Blender has no Pillow.
"""
import json
import math
import random
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parent)]
import bpy  # noqa: E402,F401
from bd import build, look, paint, stage  # noqa: E402
from specs import SPECS  # noqa: E402

PX = 4.0  # picture px per world px
RISE = .75 * PX  # picture px per world height
MARGIN = 10  # picture px left free under the foot


def shade(color, k):
    """`color` (hex) lighter (k > 1) or darker."""
    return "".join(f"{min(255, round(int(color[i:i + 2], 16) * k)):02x}" for i in (0, 2, 4))


def materials(spec):
    wood = dict(vary=.24, grain=(.3, .3, 3.0), cavity=.6, wear=.4, scan="logs", scan_size=20)
    dust = paint.material("dust " + spec["stone"], shade(spec["stone"], .42), vary=.12, cavity=.8,
                          wear=0)
    dust["quiet"] = True  # no ink round the pieces of the heart: they are not meant to be seen
    return {
        "stone": paint.material("stone " + spec["stone"], shade(spec["stone"], .9), vary=.34,
                                mottle=(.78, 1.08), cavity=.8, wear=.4, scan="stone", scan_size=40),
        "dust": dust,
        "roof": paint.material("roof " + spec["roof"], shade(spec["roof"], 1.1), vary=.24,
                               cavity=.7, wear=.35),
        "wood": paint.material("wood " + spec["wood"], shade(spec["wood"], 1.12), **wood),
        "dark": paint.material("char " + spec["wood"], shade(spec["wood"], .5), **wood),
    }


class Picture:
    """Places debris by the picture's own pixels: x from the left, y from the top."""

    def __init__(self, b, m, size, seed):
        self.b, self.m, self.size = b, m, size
        self.rng = random.Random(seed)

    def at(self, x, y, depth=0.0):
        """World point that is seen at pixel (x, y) and stands `depth` behind the front."""
        up = (self.size[1] - MARGIN - y) / RISE - depth * .66 / .75
        return ((x - self.size[0] / 2) / PX, depth, up)

    def timber(self, a, c, width, dark=False, depth=0.0, lean=0.0):
        """A squared beam between two pixels, its ends snapped to splinters."""
        p, q = self.at(*a, depth), self.at(*c, depth + lean)
        mat = self.m["dark" if dark else "wood"]
        tone = self.rng.random()
        self.b.beam(mat, p, q, width / PX, width / PX * .8, tone)
        for end, other in ((p, q), (q, p)):
            d = [e - o for e, o in zip(end, other)]
            size = math.sqrt(sum(k * k for k in d)) or 1
            d = [k / size for k in d]
            for _ in range(3):
                side = [self.rng.uniform(-.3, .3) * width / PX for _ in range(3)]
                start = [e + s - k * .6 for e, s, k in zip(end, side, d)]
                long = self.rng.uniform(.5, 1.5) * width / PX
                self.b.beam(mat, start, [s + k * long for s, k in zip(start, d)],
                            width / PX * .36, width / PX * .34, tone)

    def battens(self, polygon):
        """Rafters and battens under a hole in the covering."""
        xs, ys = [p[0] for p in polygon], [p[1] for p in polygon]
        x0, x1, y0, y1 = min(xs) - 6, max(xs) + 6, min(ys) - 6, max(ys) + 6
        for y in range(int(y0) + 10, int(y1), 17):
            self.timber((x0, y + self.rng.uniform(-2, 2)), (x1, y + self.rng.uniform(-2, 2)), 5,
                        True, 3)
        x = x0 + 9
        while x < x1:
            cut = self.rng.random() < .3
            self.timber((x, y0), (x + self.rng.uniform(-3, 3), (y0 + y1) / 2 if cut else y1), 7)
            x += self.rng.uniform(18, 25)

    def trusses(self, polygon):
        """What is left of a roof that has come down: leaning rafters, a sagging purlin."""
        xs, ys = [p[0] for p in polygon], [p[1] for p in polygon]
        x0, x1, y0, y1 = min(xs), max(xs), min(ys), max(ys)
        w, h = x1 - x0, y1 - y0
        r = self.rng.uniform
        for k in range(3):  # stumps of the rafters along the wall plate, behind
            x = x0 + w * (.2 + .3 * k) + r(-6, 6)
            self.timber((x, y0 + h * .86), (x + r(-12, 12), y0 + h * r(.42, .6)), 7, True, 8)
        self.timber((x0 + w * .02, y0 + h * .5), (x0 + w * .72, y0 + h * .95), 10, False, 4)
        self.timber((x1 - w * .02, y0 + h * .42), (x0 + w * .34, y0 + h * .98), 11, False, 1)
        self.timber((x0 + w * .1, y0 + h * .22), (x0 + w * .42, y0 + h * .82), 9, False, 3)
        self.timber((x1 - w * .1, y0 + h * .24), (x0 + w * .74, y0 + h * .94), 9, False, 2)
        self.timber((x0 + w * .06, y0 + h * .84), (x1 - w * .06, y0 + h * .9), 9, True, 5)

    def mound(self, x0, x1, tall, deep, spec, timbers, share=(.46, .8), front=0.0,
              dense=1.0):
        """A heap of blocks, roof pieces and beams; `tall` (0..1 along it) -> height in px."""
        b, m, rng = self.b, self.m, self.rng
        scale = max(.8, min(1.35, self.size[0] / 380))
        top = lambda x: tall((x - x0) / (x1 - x0)) / RISE  # noqa: E731
        base = lambda x, y: (x - self.size[0] / 2) / PX  # noqa: E731
        x = x0 + 4
        area = 0.0
        while x < x1 - 2:  # the dark heart, so no gap shows the grass
            t = top(x)
            area += t * RISE * 7
            for k in range(3 if t * RISE > 12 else 0):
                b.box(m["dust"], (base(x, 0), front + 1.6 + deep * (k + .5) / 3, t * (k + .5) / 6),
                      (2.6, deep / 3, t * (k + .7) / 3), (0, rng.uniform(-.1, .1), 0))
            x += 7
        kinds = {"none": (1.0, 1.0)}.get(spec["cover"], spec.get("share", share))
        # Pieces lie over the whole face of the heap that the camera sees, foot to crest.
        for _ in range(round(area / 72 / scale ** 2 * dense)):
            u = rng.random()
            x = x0 + (x1 - x0) * u
            back = rng.random()
            if rng.random() > min(1.0, top(x) * RISE / 14):
                continue
            y = front + deep * back
            z = max(.7, top(x) * back + rng.uniform(-.5, .6))
            turn = [rng.gauss(0, .22), rng.gauss(0, .26), rng.uniform(-.8, .8)]
            kind = rng.random()
            at = (base(x, y), y, z)
            if kind < kinds[0]:
                s = 1.7 * scale * (1 + 1.5 * rng.random() ** 2)
                b.box(m["stone"], at, (s * rng.uniform(1.2, 1.9), s, s * rng.uniform(.75, 1.05)),
                      turn)
            elif kind < kinds[1]:
                self.covering(at, spec["cover"], scale, turn)
            else:
                long = rng.uniform(5, 11) * scale
                a = rng.uniform(0, math.pi)
                end = (at[0] + math.cos(a) * long, at[1] + math.sin(a) * 3, z + rng.uniform(-1, 3))
                b.beam(m["wood" if rng.random() < .7 else "dark"], at, end, 1.5 * scale,
                       1.0 * scale)
        for _ in range(timbers):
            x = x0 + (x1 - x0) * rng.uniform(.08, .92)
            foot = self.size[1] - MARGIN - tall((x - x0) / (x1 - x0)) * .55
            lean = rng.choice((-1, 1)) * rng.uniform(18, 46)
            self.timber((x, foot), (x + lean, foot - rng.uniform(26, 52)), rng.uniform(7, 10),
                        rng.random() < .3, front + deep * .5)

    def covering(self, at, cover, scale, turn):
        b, m, rng = self.b, self.m, self.rng
        if cover == "tile":
            b.box(m["roof"], at, (rng.uniform(2.6, 4.2) * scale, 2.8 * scale, .8), turn)
        elif cover == "sheet":  # a torn metal sheet with its seam
            w = rng.uniform(4, 7) * scale
            b.box(m["roof"], at, (w, 3.4 * scale, .45), turn)
            b.box(m["roof"], (at[0], at[1], at[2] + .4), (w, .5, .7), turn)
        elif cover == "cloth":
            w = rng.uniform(5, 9) * scale
            b.box(m["roof"], at, (w, 4.5 * scale, .5), [k * .6 for k in turn])


def ruin_height(spec, size, share, floor):
    """The heap fills what the walls lost: high where the walls are low, a dip at a feature."""
    line = spec["ruin"]

    def tall(u):
        x = u * size[0]
        for (ax, ay), (bx, by) in zip(line, line[1:]):
            if ax <= x <= bx:
                y = ay + (by - ay) * (x - ax) / max(1, bx - ax)
                break
        else:
            y = line[-1][1]
        wall = size[1] - MARGIN - y
        rim = min(1.0, min(u, 1 - u) / .14)
        return max(floor, wall * share) * (.35 + .65 * rim)

    return tall


def bake(name, size, out, samples):
    spec = SPECS[name]
    cell = (size[0] / PX, size[1] / PX)
    st = stage.Stage(5, 1, *cell, MARGIN / PX, density=PX, samples=samples)
    paint._cache.clear()  # the stage of the last building took its materials along
    m = materials(spec)
    for i in range(5):
        b = build.Builder(seed=31 + i, offset=st.cell(i), bevel=.3)
        pic = Picture(b, m, size, seed=len(name) * 13 + i)
        if i == 0 and spec["light"]:
            pic.battens(spec["light"])
        elif i in (1, 2) and "atlas" in spec:
            pass  # a hut has its ruin only
        elif i == 1 and spec["cover"] not in ("none", "cloth"):
            pic.trusses(spec["heavy"])
        elif i == 1:
            x0, x1 = spec["pile"]
            for k in range(3):
                pic.timber((x0 + 14 * k, size[1] - 34 - 9 * k), (x1 - 8 * k, size[1] - 70 + 18 * k), 9)
        elif i == 2:
            x0, x1 = spec["pile"]
            high = min(40, size[1] * .12)
            pic.mound(x0, x1, lambda u: 8 + high * math.sin(math.pi * min(1, max(0, u))) ** 1.3,
                      8, spec, 2, share=(.36, .8))
        elif i == 3:
            pic.mound(8, size[0] - 8, ruin_height(spec, size, .74, 40), 12,
                      spec, round(size[0] / 34), front=6.0)
        elif i == 4:
            pic.mound(10, size[0] - 10,
                      lambda u: 2 + 24 * max(0, math.sin(u * 13 + len(name))) ** .8, 5, spec, 2,
                      share=(.44, .8), dense=1.35)
        b.finish(st.inked, soft=st.soft, quiet=st.quiet)
    for ground in st.catchers:  # the game lays its own shadow under a building
        ground.location.z -= 400
    raw = out / f"{name}_raw.png"
    st.bake(raw, ink=True, shadow=0.0)
    look.finish(raw, out / f"{name}.png", size, 1.2, 1.12)
    raw.unlink()


def main():
    args = dict(a[2:].split("=", 1) for a in sys.argv if a.startswith("--") and "=" in a)
    out = Path(args["out"])
    sizes = json.loads((out / "sizes.json").read_text())
    for name in args.get("only", ",".join(SPECS)).split(","):
        bake(name, tuple(sizes[name]), out, int(args.get("samples", 24)))


if __name__ == "__main__":
    main()
