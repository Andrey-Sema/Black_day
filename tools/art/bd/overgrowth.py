"""Ivy, grape vines and moss grown on baked masonry, for overlay sheets drawn over the stone.

The masonry of the sheet stays in the scene as a shadow catcher: it hides what is behind it and
keeps the shadows the leaves throw on it, but renders transparent. So the bake holds only the
growth and its shade, and the game draws it over the existing sprite of the same cell.

Growth is placed where the camera sees stone: a grid of rays from the battle camera finds the
visible faces, and every hit decides by its place in the cell (u: east, h: world height above
the foot) and its facing what grows there:

- moss: cushions on tops (coping, ledges, rubble) and up the foot of the wall, in patches;
- ivy: colonies (blobs of a low noise) climbing from the ground and spilling down from the
  parapet, on faces only (the walk is trodden); small dark leaves in layers;
- vines: trained stems in sagging festoons along the face, from a twisted trunk, with broad
  lighter leaves and the odd dark grape cluster.

A look (1, 2) fixes the amounts; the same look gives the same layout in every cell of every
sheet (cells line up along the wall, and a rank or damage change does not regrow the ivy).
"""
import math
import random

import bpy
from mathutils import Matrix, Vector, noise
from mathutils.bvhtree import BVHTree

from . import build, paint

LOOKS = {
    # moss: threshold of the patch noise (lower = more); ivy: threshold of the colony noise
    # (lower = more), climb: how high it climbs from the ground, hang: how far it hangs from
    # the top; vines: festoons on the faces; grapes: clusters per festoon.
    1: dict(moss=.18, ivy=.62, climb=38, hang=14, vines=1, grapes=0, seed=11),
    2: dict(moss=.02, ivy=.38, climb=62, hang=26, vines=3, grapes=3, seed=23),
}
IVY = ["35502a", "3f5d2e", "2f4626", "46622f", "52703a"]
VINE = ["6c8538", "778a3c", "86904a", "92894a", "6a7d36"]
STEM = "5a4632"
GRAPE = "3d2a44"
MOSS = ["5d6635", "6b7340", "4d5531", "75704a", "66703c"]


def materials():
    def leaf(name, color, vary=.22):
        return paint.material(name, color, vary=vary, mottle=(.9, 1.08), cavity=.55,
                              cavity_reach=2.5, wear=0, bump=0, rough=.75)
    return {
        "ivy": [leaf(f"ivy {c}", c) for c in IVY],
        "vine": [leaf(f"vine {c}", c) for c in VINE],
        "moss": [paint.material(f"moss {c}", c, vary=.2, mottle=(.8, 1.1), cavity=.6,
                                cavity_reach=1.5, wear=.1, bump=.5, rough=.95) for c in MOSS],
        "stem": paint.material("vine stem", STEM, vary=.15, cavity=.4, wear=.2, bump=0),
        "grape": paint.material("grapes", GRAPE, vary=.15, cavity=.5, wear=.25, rough=.45),
    }


class Layout:
    """One look's growth in cell coordinates: u east of the foot, v north, h world height."""

    def __init__(self, look, span=96.0, top=80.0, variant=0):
        p = LOOKS[look]
        rng = random.Random(p["seed"] + 101 * variant)
        self.p = p
        self.top = top
        self.shift = Vector((rng.uniform(0, 50), rng.uniform(0, 50), rng.uniform(0, 50)))
        self.vines = []
        for _ in range(p["vines"]):
            a = rng.uniform(-span * .7, span * .2)
            b = min(a + rng.uniform(30, 70), span * .72)
            self.vines.append((a, b, rng.uniform(22, 52), rng.uniform(3, 7), rng.random()))

    def vine_height(self, vine, u):
        a, b, level, sag, _ = vine
        t = (u - a) / (b - a)
        return level - sag * math.sin(math.pi * t) if 0 <= t <= 1 else None

    def ivy_cover(self, u, v, h, facing):
        """Colonies are blobs of a low noise; the ground and the top of the wall lower the bar
        (ivy climbs from the earth and spills over the parapet), height raises it."""
        blob = noise.noise(Vector((u * .055, v * .055, h * .03)) + self.shift)
        if not facing:
            return False  # the walk and the copings are trodden: moss only
        climb = max(0.0, 1 - max(h, 0) / self.p["climb"])
        spill = max(0.0, 1 - (self.top - h) / self.p["hang"]) if h <= self.top + 6 else 0.0
        return blob + .55 * max(climb, spill) > self.p["ivy"]


def grow(masonry, look, cells, origin, frame, foot_height, spacing=.8, catch=True, variant=0):
    """Grows `look` over the `masonry` objects and returns the growth objects.

    cells: cell indices to grow on; origin(index): the cell's foot in Blender space;
    frame(index): its screen rect (x0, x1, up0, up1) in camera units; foot_height: Blender z
    per world height unit; variant: another layout of the same look, for the modules of a
    long run (WallGrowth.dress mixes them). The camera looks along (0, COS, -DEPTH)."""
    view = Vector((0, build.COS, -build.DEPTH))
    up_axis = Vector((0, build.DEPTH, build.COS))
    verts, polys = [], []
    for obj in masonry:
        mesh = obj.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
        base = len(verts)
        verts.extend(obj.matrix_world @ v.co for v in mesh.vertices)
        polys.extend([base + i for i in p.vertices] for p in mesh.polygons)
    tree = BVHTree.FromPolygons(verts, polys)
    if catch:
        for obj in masonry:
            obj.is_shadow_catcher = True
    M = materials()
    layout = Layout(look, variant=variant)
    made = []
    for index in cells:
        o = origin(index)
        x0, x1, s0, s1 = frame(index)
        rng = random.Random(1000 * look + 7 * variant)  # same layout in every cell
        b = build.Builder(seed=index, bevel=0, scale_z=False)
        columns = {}

        def key_of(sx, x0=x0):
            return round((sx - x0) / spacing)
        su = s0
        while su < s1:
            sx = x0
            while sx < x1:
                start = Vector((sx, 0, 0)) + up_axis * su - view * 4000
                hit = tree.ray_cast(start, view, 9000)
                if hit[0] is not None:
                    columns.setdefault(key_of(sx), []).append(hit)
                sx += spacing
            su += spacing
        for column in columns.values():
            for p, n, _, _ in column:
                if n.dot(view) > 0:
                    n = -n
                local = p - o
                u, v, h = local.x, local.y, local.z / foot_height
                q = Vector((u * .11, v * .11, h * .11)) + layout.shift
                place(b, M, layout, rng, p, n, u, v, h, q)
        stems(b, M, layout, rng, columns, o, foot_height, key_of)
        made += b.finish()
    return made


def place(b, M, layout, rng, p, n, u, v, h, q):
    facing = n.z < .55
    if layout.ivy_cover(u, v, h, facing) and rng.random() < .6:
        leaf(b, rng.choice(M["ivy"]), rng, p, n, rng.uniform(1.3, 2.1), rng.uniform(.3, 1.6))
        return
    # Moss: tops and the damp foot, in patches.
    patch = noise.fractal(q * 1.3, 1.0, 2.0, 3)
    damp = (.35 if not facing else 0) + (.4 if h < 9 else 0) + (.15 if h < 3 else 0)
    if patch + damp > .45 + layout.p["moss"] * 2 and rng.random() < .42:
        cushion(b, rng.choice(M["moss"]), rng, p, n, rng.uniform(.6, 1.5))
        return
    if not facing:
        return
    wobble = noise.noise(q * 1.7)
    for vine in layout.vines:
        level = layout.vine_height(vine, u)
        if level is not None and abs(h - level - 1.5) < 3.4 + wobble * 1.2 \
                and rng.random() < .5:
            leaf(b, rng.choice(M["vine"]), rng, p, n, rng.uniform(2.0, 3.0),
                 rng.uniform(.6, 2.0))
            return


def _frame(n, rng, tilt):
    """An orthonormal frame on the surface normal `n`, tipped by up to `tilt` radians."""
    t = n.cross(Vector((0, 0, 1)))
    if t.length < .1:
        t = n.cross(Vector((1, 0, 0)))
    t.normalize()
    bt = n.cross(t)
    spin = Matrix.Rotation(rng.uniform(0, math.tau), 3, n)
    t, bt = spin @ t, spin @ bt
    tip = Matrix.Rotation(rng.uniform(-tilt, tilt), 3, t)
    return t, tip @ bt, tip @ n


def leaf(b, mat, rng, p, n, size, lift):
    """A pointed leaf standing off the stone by `lift`, tipped down like ivy in sun."""
    t, bt, nn = _frame(n, rng, .7)
    droop = Vector((0, 0, -.35))
    c = p + n * lift
    tip = c + (bt + droop).normalized() * size * .6
    back = c - bt * size * .45
    side = t * size * .38
    b.solid(mat, [back, c + side, tip, c - side], [(0, 1, 2, 3)])


def cushion(b, mat, rng, p, n, r):
    """A flattened clump of moss sitting on the stone."""
    t, bt, nn = _frame(n, rng, .2)
    ring = []
    for i in range(6):
        a = i * math.tau / 6 + rng.uniform(-.2, .2)
        k = r * rng.uniform(.75, 1.15)
        ring.append(p + (t * math.cos(a) + bt * math.sin(a)) * k + n * .1)
    top = p + n * r * rng.uniform(.35, .6)
    faces = [(i, (i + 1) % 6, 6) for i in range(6)]
    b.solid(mat, ring + [top], faces)


def stems(b, M, layout, rng, columns, o, foot_height, key_of):
    """Woody stems where they show: vine festoons and trunks, the foot of ivy colonies."""
    def surface_at(u, h):
        best = None
        for p, n, _, _ in columns.get(key_of(o.x + u), ()):
            if n.z > .55:
                continue
            hh = (p - o).z / foot_height
            if best is None or abs(hh - h) < abs(best[1] - h):
                best = (p, hh, -n if n.dot(Vector((0, build.COS, -build.DEPTH))) > 0 else n)
        return best if best is not None and abs(best[1] - h) < 1.2 else None

    def run(points, radius, mat):
        for a, c in zip(points, points[1:]):
            if a is not None and c is not None and (a - c).length < 3.5:
                b.log(mat, a, c, radius, 5)

    for vine in layout.vines:
        a, c, level, sag, trunk_at = vine
        points = []
        u = a
        while u <= c:
            s = surface_at(u, layout.vine_height(vine, u))
            points.append(s[0] + s[2] * .5 if s else None)
            u += 1.2
        run(points, .35, M["stem"])
        trunk_u = a + (c - a) * (.15 + .3 * trunk_at)
        top = layout.vine_height(vine, trunk_u)
        trunk = []
        h = 0.5
        while top is not None and h < top:
            s = surface_at(trunk_u + math.sin(h * .5) * .8, h)
            trunk.append(s[0] + s[2] * .6 if s else None)
            h += 1.2
        run(trunk, .55, M["stem"])
        for _ in range(layout.p["grapes"]):
            gu = rng.uniform(a + 4, c - 4)
            s = surface_at(gu, layout.vine_height(vine, gu) - 2.0)
            if s:
                base = s[0] + s[2] * 1.2
                for k in range(5):
                    off = Vector((rng.uniform(-.5, .5), 0, -k * .45 + rng.uniform(-.2, .2)))
                    b.log(M["grape"], base + off, base + off + s[2] * .5, .55 - k * .05, 6)
