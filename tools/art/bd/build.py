"""Geometry for constructed buildings: pieces (blocks, boards, slates, straw courses) merged
into one mesh per material, so a house of two thousand stones is a handful of objects.

Units are world px: x east, y north (away from the camera), z up in world height (the camera
shows it at HEIGHT like BattleSpace.project). Every piece carries a `variation` value 0..1
that the material (bd.paint) turns into its own tone: no two stones, boards or slates alike.

Only the south face, the roofs and the tops are seen by the battle camera (it looks north;
east and west faces are edge-on), so the components lay their detail there and leave a plain
core behind for the shadow.
"""
import math
import random
from contextlib import contextmanager

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

DEPTH = .66
HEIGHT = .75
COS = math.sqrt(1 - DEPTH ** 2)
Z = HEIGHT / COS  # world height to Blender z


class Builder:
    """Collects pieces per material; `finish()` makes one object per material."""

    def __init__(self, seed=7, offset=(0.0, 0.0, 0.0), bevel=.22, scale_z=True):
        """scale_z False: the pieces are given in Blender space already (bd.overgrowth)."""
        self.rng = random.Random(seed)
        self.scale_z = scale_z
        self.offset = Vector(offset)
        self.bevel = bevel
        self._meshes = {}
        self._blocks = 0
        self._open = []
        self._last = None

    def _bm(self, mat):
        entry = self._meshes.get(mat.name)
        if entry is None:
            bm = bmesh.new()
            entry = (bm, bm.verts.layers.float.new("variation"), mat)
            bm.verts.layers.int.new("block")
            self._meshes[mat.name] = entry
        self._last = entry[0]
        return entry

    def _tag(self, verts, layer, variation):
        value = self.rng.random() if variation is None else variation
        for v in verts:
            v[layer] = value
        if self._open:
            mark = self._last.verts.layers.int["block"]
            for v in verts:
                v[mark] = self._open[-1]
        return verts

    @contextmanager
    def scaled(self, pivot, factor):
        """Pieces made inside grow by `factor` (a number or x, y, z) about `pivot` when the
        block ends: a trade's sign prop drawn larger than life, as the painted buildings do,
        so it reads at the game's size. Pieces are marked in an int layer as they are made
        (vertex references and index ranges do not survive cones and icospheres, which free
        vertices); a nested block hands its pieces to the outer one when it ends."""
        self._blocks += 1
        block = self._blocks
        outer = self._open[-1] if self._open else 0
        self._open.append(block)
        try:
            yield
        finally:
            self._open.pop()
            p = Vector(pivot)
            f = Vector(factor if isinstance(factor, (tuple, list)) else (factor,) * 3)
            for bm, _, _ in self._meshes.values():
                mark = bm.verts.layers.int["block"]
                for v in bm.verts:
                    if v[mark] == block:
                        d = v.co - p
                        v.co = p + Vector((d.x * f.x, d.y * f.y, d.z * f.z))
                        v[mark] = outer

    def box(self, mat, center, size, rot=(0.0, 0.0, 0.0), variation=None):
        """A block `size` (x, y, z) around `center`, turned by Euler `rot` (radians)."""
        bm, layer, _ = self._bm(mat)
        m = (Matrix.Translation(Vector(center)) @ Euler(rot).to_matrix().to_4x4()
             @ Matrix.Diagonal((*size, 1.0)))
        return self._tag(bmesh.ops.create_cube(bm, size=1.0, matrix=m)["verts"], layer,
                         variation)

    def beam(self, mat, a, b, width, depth=None, variation=None):
        """A squared timber from a to b (braces, rafters, verge boards)."""
        a, b = Vector(a), Vector(b)
        axis = b - a
        bm, layer, _ = self._bm(mat)
        m = (Matrix.Translation((a + b) / 2) @ axis.to_track_quat('Z', 'Y').to_matrix().to_4x4()
             @ Matrix.Diagonal((width, depth or width, axis.length, 1.0)))
        return self._tag(bmesh.ops.create_cube(bm, size=1.0, matrix=m)["verts"], layer,
                         variation)

    def log(self, mat, a, b, radius, sides=9, variation=None):
        """A round timber or a ridge roll from a to b."""
        a, b = Vector(a), Vector(b)
        axis = b - a
        bm, layer, _ = self._bm(mat)
        m = Matrix.Translation((a + b) / 2) @ axis.to_track_quat('Z', 'Y').to_matrix().to_4x4()
        verts = bmesh.ops.create_cone(bm, cap_ends=True, segments=sides, radius1=radius,
                                      radius2=radius, depth=axis.length, matrix=m)["verts"]
        return self._tag(verts, layer, variation)

    def solid(self, mat, verts, faces, variation=None):
        """Any closed shape from explicit vertices and faces (normals are fixed later)."""
        bm, layer, _ = self._bm(mat)
        made = [bm.verts.new(Vector(v)) for v in verts]
        for face in faces:
            bm.faces.new([made[i] for i in face])
        return self._tag(made, layer, variation)

    def finish(self, collection=None, bevel=None, soft=None):
        """Makes the objects: heights scaled to Blender z, a thin bevel on every arris so the
        sun catches it, flat shading (the pieces are cut, not moulded). Soft materials (straw,
        hay: `material["soft"]`) are shaded smooth, not bevelled, and go to the `soft`
        collection, which bd.stage leaves without ink: a line on every bundle makes thatch
        read as boards."""
        width = self.bevel if bevel is None else bevel
        objects = []
        for name, (bm, _, mat) in self._meshes.items():
            for v in bm.verts:
                v.co += self.offset
                if self.scale_z:
                    v.co.z *= Z
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
            mesh = bpy.data.meshes.new(name)
            bm.to_mesh(mesh)
            bm.free()
            obj = bpy.data.objects.new(name, mesh)
            mesh.materials.append(mat)
            is_soft = bool(mat.get("soft"))
            home = soft if is_soft and soft is not None else collection
            (home or bpy.context.scene.collection).objects.link(obj)
            if is_soft:
                for poly in mesh.polygons:
                    poly.use_smooth = True
            elif width > 0:
                mod = obj.modifiers.new("Arris", 'BEVEL')
                mod.width = width
                mod.segments = 1
                mod.limit_method = 'ANGLE'
                mod.angle_limit = math.radians(40)
            objects.append(obj)
        self._meshes.clear()
        return objects


# ------------------------------------------------------------------------------ masonry ---

def ashlar(b, mat, x0, x1, y, z0, z1, course=3.2, gap=.32, face=-1, depth=2.4, rough=.25,
           along='x', long=(1.3, 2.4)):
    """Fills one wall face with coursed stone: blocks of random length per course, joints
    staggered, each block a little proud or sunk. Along x the blocks stand on the south side
    of `y` (face -1); along y, `y` is the face's x and `face` picks west (-1) or east (1)."""
    rng = b.rng
    z = z0
    row = 0
    while z < z1 - .5:
        h = min(course * rng.uniform(.82, 1.15), z1 - z)
        x = x0 - (rng.uniform(.2, .8) * course if row % 2 else 0)
        while x < x1 - .3:
            length = course * rng.uniform(*long)
            a, c = max(x, x0), min(x + length, x1)
            if c - a > .6:
                proud = rng.uniform(-rough, rough)
                mid_v = y + face * (depth / 2 + proud)
                if along == 'x':
                    b.box(mat, ((a + c) / 2, mid_v, z + h / 2), (c - a - gap, depth, h - gap))
                else:
                    b.box(mat, (mid_v, (a + c) / 2, z + h / 2), (depth, c - a - gap, h - gap))
            x += length
        z += h
        row += 1


def stone_block(b, mat, mortar, x0, x1, y0, y1, z0, z1, course=3.2):
    """A solid of coursed stone (ground floor, plinth, chimney, pier): a mortar core, the
    south, east and west faces laid in blocks."""
    b.box(mortar, ((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2),
          (x1 - x0 - .6, y1 - y0 - .6, z1 - z0))
    ashlar(b, mat, x0, x1, y0 + .9, z0, z1, course, face=-1, depth=1.8)
    ashlar(b, mat, y0, y1, x0 + .9, z0, z1, course, face=-1, depth=1.8, along='y')
    ashlar(b, mat, y0, y1, x1 - .9, z0, z1, course, face=1, depth=1.8, along='y')


# ------------------------------------------------------------------------------- timber ---

def timber_frame(b, post, beam, x0, x1, y, z0, z1, posts, rails=(.5,), braces=True):
    """Posts, sill, rails, head plate and two corner braces laid on a south face at `y`."""
    for px in posts:
        b.box(post, (px, y - .45, (z0 + z1) / 2), (1.8, 1.2, z1 - z0))
    b.box(beam, ((x0 + x1) / 2, y - .5, z0 + .8), (x1 - x0, 1.3, 1.6))
    b.box(beam, ((x0 + x1) / 2, y - .6, z1 - .8), (x1 - x0 + 1.6, 1.5, 1.6))
    for r in rails:
        b.box(beam, ((x0 + x1) / 2, y - .4, z0 + (z1 - z0) * r), (x1 - x0, 1.1, 1.4))
    if braces and len(posts) > 2:
        a, c = posts[0], posts[1]
        b.beam(post, (a + .8, y - .4, z0 + 1.6), (c - .8, y - .4, z1 - 1.6), 1.4, 1.0)
        a, c = posts[-2], posts[-1]
        b.beam(post, (c - .8, y - .4, z0 + 1.6), (a + .8, y - .4, z1 - 1.6), 1.4, 1.0)


def boards(b, mat, x0, x1, y, z0, z1, width=(3.0, 4.4)):
    """Vertical boards on a south face: uneven widths, a dark gap between, the odd one
    sprung."""
    rng = b.rng
    x = x0
    while x < x1 - .5:
        c = min(x + rng.uniform(*width), x1)
        b.box(mat, ((x + c) / 2, y - .2 - rng.uniform(0, .25), (z0 + z1) / 2),
              (c - x - .3, .8, z1 - z0 - rng.uniform(0, .6)), (0, rng.uniform(-.01, .01), 0))
        x = c


def window(b, M, x, y, zc, w=5.0, h=6.0, shutters=True):
    """A casement on a south face at `y`: dark opening, frame and cross, sill, open shutters."""
    b.box(M["void"], (x, y + .2, zc), (w, 1.0, h))
    for dx in (-w / 2 - .5, w / 2 + .5):
        b.box(M["dark"], (x + dx, y - .3, zc), (1.0, 1.0, h + 2.0))
    for dz in (-h / 2 - .5, h / 2 + .5):
        b.box(M["dark"], (x, y - .3, zc + dz), (w + 2.0, 1.0, 1.0))
    b.box(M["dark"], (x, y - .1, zc), (.6, .6, h))
    b.box(M["dark"], (x, y - .1, zc + .6), (w, .6, .6))
    b.box(M["oak"], (x, y - 1.0, zc - h / 2 - 1.2), (w + 3.0, 2.0, .9))
    if shutters:
        for side in (-1, 1):
            for k in range(2):
                b.box(M["shutter"], (x + side * (w / 2 + 1.6 + k * 1.3), y - .6, zc),
                      (1.2, .6, h + 1.2))


def door(b, M, x, y, w=8.0, h=16.0, z0=0.0, leaves=1):
    """A boarded door in a frame with strap hinges; `leaves` 2 for barn doors with Z braces."""
    b.box(M["void"], (x, y + .3, z0 + h / 2), (w + .4, 1.0, h))
    per = 4 if leaves == 1 else 8
    for i in range(per):
        bx = x - w / 2 + (i + .5) * w / per
        b.box(M["dark"], (bx, y - .2, z0 + h / 2 - .3), (w / per - .25, .8, h - .6))
    if leaves == 1:
        for dz in (h * .25, h * .72):
            b.box(M["iron"], (x - .8, y - .75, z0 + dz), (w * .8, .35, .7))
        b.box(M["iron"], (x + w * .3, y - .8, z0 + h * .5), (.8, .4, .8))
    else:
        for leaf in (-1, 1):
            cx = x + leaf * w / 4
            for z in (z0 + 2.5, z0 + h - 2.5):
                b.box(M["oak"], (cx, y - .8, z), (w / 2 - .8, .7, 1.8))
            b.beam(M["oak"], (cx - leaf * (w / 4 - 1.2), y - .8, z0 + 3.4),
                   (cx + leaf * (w / 4 - 1.2), y - .8, z0 + h - 3.4), 1.6, .7)
    for dx in (-w / 2 - .7, w / 2 + .7):
        b.box(M["oak"], (x + dx, y - .5, z0 + h / 2 + .5), (1.4, 1.6, h + 1.0))
    b.box(M["oak"], (x, y - .5, z0 + h + 1.0), (w + 3.0, 1.6, 1.4))


def log_stack(b, mat, x, y, rows=(3, 2), r=2.6, length=14):
    """Split logs stacked north-south against a wall (their cut ends face the camera)."""
    for row, count in enumerate(rows):
        for i in range(count):
            px = x + (i - (count - 1) / 2) * r * 2.05
            z = r + row * r * 1.75
            b.log(mat, (px, y - length / 2, z), (px, y + length / 2, z), r, 9)


# -------------------------------------------------------------------------------- roofs ---

def gable_roof(b, deck, cover, x0, x1, y_south, y_north, z_eave, z_ridge, overhang=3.0,
               thick=1.4, kind="slate", ridge=None, verge=None):
    """A gable roof, ridge along x: a dark deck `thick` with `overhang` past the walls and a
    covering laid course by course from the eave: "slate", "tile" or "thatch". The deck shows
    between slates as shadow, so give it the dark underlay material, not the timber."""
    yc = (y_south + y_north) / 2
    rise = z_ridge - z_eave
    run = (y_north - y_south) / 2 + overhang
    angle = math.atan2(rise, run)
    length = math.hypot(run, rise + overhang * rise / run)
    gx0, gx1 = x0 - overhang, x1 + overhang
    z_low = z_eave - overhang * rise / run
    for y_eave, side in ((y_south - overhang, -1), (y_north + overhang, 1)):
        eave = Vector((0, y_eave, z_low))
        top = Vector((0, yc, z_ridge))
        up = (top - eave).normalized()
        out = up.cross(Vector((1, 0, 0))).normalized()
        if out.z < 0:
            out = -out
        mid = (eave + top) / 2 - out * thick / 2
        b.box(deck, ((gx0 + gx1) / 2, mid.y, mid.z), (gx1 - gx0, length, thick),
              (angle if side < 0 else -angle, 0, 0), .5)
        if side > 0:
            continue  # the north slope is out of sight: its deck is enough for the shadow
        if kind == "thatch":
            thatch_courses(b, cover, gx0, gx1, eave, up, out, length)
        else:
            tile_courses(b, cover, gx0, gx1, eave, up, out, length, angle, kind)
        if verge is not None:
            for gx in (gx0 - .4, gx1 + .4):
                b.beam(verge, Vector((gx, eave.y, eave.z)) + out * 1.2,
                       Vector((gx, top.y, top.z)) + out * 1.2, 1.1, 2.6)
    if ridge is not None:
        z_top = z_ridge + thick * .6
        if kind == "thatch":
            b.log(ridge, (gx0 - .6, yc, z_top + .6), (gx1 + .6, yc, z_top + .6), 2.4, 10)
        else:
            x = gx0
            while x < gx1:
                piece = min(5.0, gx1 - x)
                b.log(ridge, (x + .15, yc, z_top), (x + piece - .15, yc, z_top), 1.25, 8)
                x += piece


def tile_courses(b, mat, gx0, gx1, eave, up, out, length, angle, kind="slate"):
    """Slates (random widths) or tiles (even) in courses from the eave, each lifted at its
    tail so every course casts a thin shadow line."""
    rng = b.rng
    tile_w, course, tile_l, t = (3.2, 2.1, 4.2, .55) if kind == "slate" else (3.0, 2.4, 4.4, .9)
    kick = .09
    s = 0.0
    row = 0
    while s < length - .8:
        x = gx0 - (tile_w / 2 if row % 2 else 0) - rng.uniform(0, .6)
        while x < gx1:
            w = tile_w * rng.uniform(.8, 1.2) if kind == "slate" else tile_w
            a, c = max(x, gx0), min(x + w, gx1)
            if c - a > .8:
                at = eave + up * (s + tile_l / 2) + out * (t / 2 + .15)
                at += out * (tile_l / 2 * math.sin(kick))
                b.box(mat, ((a + c) / 2, at.y, at.z), (c - a - .28, tile_l, t),
                      (angle - kick, rng.uniform(-.03, .03), rng.uniform(-.04, .04)))
            x += w
        s += course * rng.uniform(.94, 1.06)
        row += 1


def thatch_courses(b, mat, gx0, gx1, eave, up, out, length):
    """Straw laid in bundles: every course is broken into pieces of uneven length, each set a
    little higher or lower than its neighbours, so no lap runs straight across the roof; the
    whole coat swells and sags in broad lumps. The eave course is thick and trimmed nearly
    straight, so the wall under it sits in shade. Courses overlap deeply: their steps are
    shallow, the roof reads as one thick mass, not as boards."""
    rng = b.rng
    seeds = [rng.uniform(0, 6.3) for _ in range(4)]

    def lump(x, s):
        return .55 * (math.sin(x * .13 + seeds[0]) * math.sin(s * .21 + seeds[1])
                      + .6 * math.sin(x * .31 + s * .17 + seeds[2]))

    s = 0.0
    row = 0
    while s < length - 1.0:
        x = gx0 - 1.4
        while x < gx1 + 1.4:
            piece = rng.uniform(7.0, 20.0) if row else gx1 - gx0 + 2.8
            x_end = min(x + piece, gx1 + 1.4)
            shift = 0.0 if row == 0 else rng.uniform(-1.3, 1.3)
            start = max(0.0, s + shift)
            lay = min(9.5, length - start)
            if lay > 1.0:
                thick = 3.8 if row == 0 else rng.uniform(1.0, 1.5)
                drop = 1.6 if row == 0 else .35
                segs = max(2, int((x_end - x) / 1.5))
                verts, faces = [], []
                for i in range(segs + 1):
                    px = x + (x_end - x) * i / segs
                    if row == 0:
                        ragged = -drop + .25 * math.sin(px * .5) + rng.uniform(-.15, .15)
                    else:
                        ragged = -drop * rng.uniform(.3, 1.0)
                    taper = min(1.0, min(i, segs - i) / 1.5) if row else 1.0
                    base = Vector((px, 0, 0)) + eave + up * start \
                        + out * (.4 + lump(px, start))
                    for depth, along in ((0, ragged), (0, lay), (thick * .3, lay),
                                         (thick * (.55 + .45 * taper), ragged + thick * .4)):
                        verts.append(base + up * along + out * depth)
                for i in range(segs):
                    q, r = i * 4, (i + 1) * 4
                    for k in range(4):
                        faces.append((q + k, r + k, r + (k + 1) % 4, q + (k + 1) % 4))
                last = segs * 4
                faces.append((3, 2, 1, 0))
                faces.append((last, last + 1, last + 2, last + 3))
                b.solid(mat, verts, faces)
            if x_end >= gx1 + 1.4:
                break
            x = x_end - rng.uniform(.3, 1.2)
        s += 4.2 * rng.uniform(.8, 1.15)
        row += 1


# ---------------------------------------------------------------------------- round work ---

def _oriented(b, mat, center, size, x_axis, y_axis, variation=None):
    """A block with its local x along `x_axis` and y along `y_axis` (z completes the frame)."""
    x = Vector(x_axis).normalized()
    y = Vector(y_axis).normalized()
    z = x.cross(y).normalized()
    y = z.cross(x)
    m = Matrix((x, y, z)).transposed().to_4x4()
    m = Matrix.Translation(Vector(center)) @ m @ Matrix.Diagonal((*size, 1.0))
    bm, layer, _ = b._bm(mat)
    return b._tag(bmesh.ops.create_cube(bm, size=1.0, matrix=m)["verts"], layer, variation)


def _seen(a, margin=.35):
    """Whether the angle `a` (0 = east, counter-clockwise seen from above) faces the camera:
    the south half of a round building, a little past east and west for the silhouette."""
    return math.sin(a) < math.sin(margin)


def round_ashlar(b, mat, mortar, cx, cy, r0, r1, z0, z1, course=3.0, gap=.3, long=(1.3, 2.2)):
    """A round tower or mill body in coursed stone, tapering from radius r0 at z0 to r1 at z1:
    a mortar core and blocks on the half the camera sees."""
    rng = b.rng
    bm, layer, _ = b._bm(mortar)
    core = bmesh.ops.create_cone(bm, cap_ends=True, segments=18, radius1=r0 - .9,
                                 radius2=r1 - .9, depth=z1 - z0,
                                 matrix=Matrix.Translation((cx, cy, (z0 + z1) / 2)))
    b._tag(core["verts"], layer, None)
    z = z0
    row = 0
    while z < z1 - .5:
        h = min(course * rng.uniform(.85, 1.15), z1 - z)
        r = r0 + (r1 - r0) * (z + h / 2 - z0) / (z1 - z0)
        a = math.pi * (1.0 if row % 2 else 1.04) - .4
        while a < math.tau + .4:
            step = course * rng.uniform(*long) / r
            mid = a + step / 2
            if _seen(mid):
                out = Vector((math.cos(mid), math.sin(mid), 0))
                at = Vector((cx, cy, z + h / 2)) + out * (r - .9 + rng.uniform(-.2, .2))
                _oriented(b, mat, at, (step * r - gap, h - gap, 1.8),
                          (-math.sin(mid), math.cos(mid), 0), (0, 0, 1))
            a += step
        z += h
        row += 1


def merlons(b, mat, cx, cy, r, z, count=10, size=(5.0, 3.0, 5.0)):
    """A crenellated ring: `count` merlons (width, radial depth, height) on a parapet of
    radius r at height z."""
    for i in range(count):
        a = i * math.tau / count + .2
        out = Vector((math.cos(a), math.sin(a), 0))
        _oriented(b, mat, Vector((cx, cy, z + size[2] / 2)) + out * (r - size[1] / 2),
                  (size[0], size[2], size[1]), (-math.sin(a), math.cos(a), 0), (0, 0, 1))


def cone_roof(b, deck, cover, cx, cy, z, r, h, kind="slate", overhang=2.0):
    """A conical roof on a round body: a dark cone and, on the seen half, slates in rings from
    the eave up, or straw in ragged rings (kind "thatch")."""
    rng = b.rng
    r += overhang
    b.solid(deck, [(cx + r * math.cos(i * math.tau / 20), cy + r * math.sin(i * math.tau / 20),
                    z - overhang * h / r) for i in range(20)] + [(cx, cy, z + h)],
            [tuple(range(19, -1, -1))] + [(i, (i + 1) % 20, 20) for i in range(20)], .5)
    slant = math.hypot(r, h + overhang * h / r)
    s = 0.0
    row = 0
    tile_l, course = (4.0, 2.0) if kind == "slate" else (6.5, 3.4)
    while s < slant - 2.0:
        t = s / slant
        rr = r * (1 - t)
        zz = z - overhang * h / r + (h + overhang * h / r) * t
        width = (3.0 if kind == "slate" else 5.0) * rng.uniform(.85, 1.15)
        a = math.pi - .5 + (width / max(rr, 1) / 2 if row % 2 else 0)
        while a < math.tau + .5:
            step = width / max(rr, 1.0)
            mid = a + step / 2
            if _seen(mid):
                out = Vector((math.cos(mid), math.sin(mid), 0))
                upslope = (Vector((0, 0, h)) - out * r).normalized()
                normal = Vector((-math.sin(mid), math.cos(mid), 0)).cross(upslope)
                lift = .45 if kind == "slate" else 1.1
                at = Vector((cx, cy, zz)) + out * rr + upslope * tile_l / 2 \
                    + normal.normalized() * lift
                thick = .5 if kind == "slate" else 1.8
                _oriented(b, cover, at, (step * rr * (1.05 if kind == "thatch" else .92),
                                         tile_l, thick),
                          (-math.sin(mid), math.cos(mid), 0), upslope)
            a += step
        s += course * rng.uniform(.94, 1.06)
        row += 1


def lancet(b, M, x, y, z0, w=3.2, h=11.0):
    """A tall pointed window in a stone surround on a south face."""
    b.box(M["void"], (x, y + .3, z0 + h / 2), (w, 1.0, h))
    for side in (-1, 1):
        b.box(M["stone"], (x + side * (w / 2 + .8), y - .3, z0 + h * .45), (1.6, 1.4, h * .9))
        b.beam(M["stone"], (x + side * (w / 2 + .8), y - .3, z0 + h * .88),
               (x, y - .3, z0 + h + 1.6), 1.5, 1.4)
    b.box(M["stone"], (x, y - .6, z0 - .5), (w + 3.4, 1.8, 1.0))


def pyramid_roof(b, deck, cover, cx, cy, half, z, h, overhang=1.5, kind="slate", tile=None):
    """A square spire or tower roof: a dark pyramid and slates in courses on the three faces the
    camera sees (south, east, west), each course shorter towards the apex. `tile` (width,
    course, length, thickness) overrides the slate size: bigger slates for a small sprite,
    where small ones read as a net of ink."""
    rng = b.rng
    r = half + overhang
    low = z - overhang * h / half
    corners = [(cx - r, cy - r, low), (cx + r, cy - r, low), (cx + r, cy + r, low),
               (cx - r, cy + r, low)]
    apex = Vector((cx, cy, z + h))
    b.solid(deck, corners + [tuple(apex)], [(3, 2, 1, 0), (0, 1, 4), (1, 2, 4), (2, 3, 4),
                                             (3, 0, 4)], .5)
    tile_w, course, tile_l, t = (3.0, 2.0, 4.0, .5) if kind == "slate" else (3.0, 2.4, 4.4, .9)
    if tile:
        tile_w, course, tile_l, t = tile
    for i, j in ((0, 1), (1, 2), (3, 0)):
        p0, p1 = Vector(corners[i]), Vector(corners[j])
        along = (p1 - p0).normalized()
        mid = (p0 + p1) / 2
        up = (apex - mid)
        slant = up.length
        up.normalize()
        normal = along.cross(up)
        if normal.dot(mid - Vector((cx, cy, mid.z))) < 0:
            normal = -normal
        s, row = 0.0, 0
        while s < slant - 1.5:
            half_w = (p1 - p0).length / 2 * (1 - (s + tile_l / 2) / slant)
            u = -half_w - (tile_w / 2 if row % 2 else 0)
            while u < half_w:
                w = tile_w * rng.uniform(.8, 1.2)
                a, c = max(u, -half_w), min(u + w, half_w)
                if c - a > .7:
                    at = mid + up * (s + tile_l / 2) + along * ((a + c) / 2) + normal * (t / 2 + .2)
                    _oriented(b, cover, at, (c - a - .25, tile_l, t), along, up)
                u += w
            s += course * rng.uniform(.94, 1.06)
            row += 1


def slit(b, mat, cx, cy, r, a, z, h=6.0, w=1.3):
    """An arrow slit on a round wall at angle `a`."""
    out = Vector((math.cos(a), math.sin(a), 0))
    _oriented(b, mat, Vector((cx, cy, z)) + out * (r + .15), (w, h, 1.2),
              (-math.sin(a), math.cos(a), 0), (0, 0, 1))


# ------------------------------------------------------------------- courtyard details ---
# Pieces of the courtyard's upgraded buildings (tools/art/bake_citadel_upgrades.py): arches,
# yard goods, cloth, training gear, tents, domes. The camera shows heights at COS, so a shape
# meant to read round on screen (an arch, a target) is drawn ROUND times taller in the world.

ROUND = 1 / COS


def _prism(b, mat, outline, y, depth, variation=None):
    """A flat shape drawn in the x-z plane (`outline`, counter-clockwise seen from the south)
    pushed `depth` north from `y`."""
    n = len(outline)
    verts = [(x, y, z) for x, z in outline] + [(x, y + depth, z) for x, z in outline]
    faces = [tuple(range(n - 1, -1, -1)), tuple(range(n, 2 * n))]
    faces += [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)]
    return b.solid(mat, verts, faces, variation)


def arch(b, mat, x, y, spring, r, ring=1.9, depth=1.8, count=9):
    """A round arch of `count` voussoirs on a south face at `y` over an opening of half width
    `r`, springing at height `spring`; round on screen."""
    rr = r + ring / 2
    for i in range(count):
        a0, a1 = math.pi * i / count, math.pi * (i + 1) / count
        mid = (a0 + a1) / 2
        tangent = Vector((-math.sin(mid), 0, math.cos(mid) * ROUND))
        at = Vector((x + rr * math.cos(mid), y - depth / 2 + .2,
                     spring + rr * math.sin(mid) * ROUND))
        _oriented(b, mat, at, (tangent.length * rr * (a1 - a0) - .25, depth, ring),
                  tangent, (0, 1, 0))
    b.box(mat, (x, y - depth / 2, spring + rr * ROUND + .2), (2.4, depth + .4, ring + 1.0))


def arched_opening(b, M, x, y, w, h, z0=0.0, fill="void", leaves=True, stone="stone"):
    """A round-headed doorway on a south face: the dark opening, plank leaves with iron
    straps (`leaves`), stone jambs and an arch of voussoirs."""
    r = w / 2
    spring = z0 + h - r * ROUND
    outline = [(x - r, z0), (x + r, z0)]
    outline += [(x + r * math.cos(a), spring + r * math.sin(a) * ROUND)
                for a in (math.pi * k / 12 for k in range(13))]
    _prism(b, M[fill], outline, y - .2, 1.2)
    if leaves:
        count = max(4, int(w / 2.2))
        for i in range(count):
            bx = x - r + (i + .5) * w / count
            top = spring + math.sqrt(max(0.0, r * r - (bx - x) ** 2)) * ROUND - .4
            b.box(M["dark"], (bx, y - .5, (z0 + top) / 2), (w / count - .25, .8, top - z0))
        for dz in (h * .22, h * .55):
            b.box(M["iron"], (x, y - 1.0, z0 + dz), (w - 1.0, .35, .7))
        b.box(M["iron"], (x, y - 1.0, z0 + (spring - z0) * .5), (.5, .35, spring - z0 - 2))
    for side in (-1, 1):
        b.box(M[stone], (x + side * (r + .95), y - .7, (z0 + spring) / 2),
              (1.9, 1.8, spring - z0))
    arch(b, M[stone], x, y, spring, r)


def barrel(b, M, x, y, r=2.3, h=5.4, z=0.0):
    """A barrel standing on end: oak staves, two iron hoops, a dark lid."""
    b.log(M["oak"], (x, y, z), (x, y, z + h), r, 12)
    for dz in (h * .2, h * .8):
        b.log(M["iron"], (x, y, z + dz - .3), (x, y, z + dz + .3), r + .15, 12)
    b.log(M["dark"], (x, y, z + h - .1), (x, y, z + h + .25), r - .3, 12)


def crate(b, M, x, y, s=4.4, z=0.0, turn=0.0):
    """A plank crate with dark corner battens."""
    b.box(M["planks"], (x, y, z + s / 2), (s, s, s), (0, 0, turn))
    for k in (-1, 1):
        b.box(M["dark"], (x + k * (s / 2 - .2) * math.cos(turn),
                          y - s / 2 - .1 + k * (s / 2 - .2) * math.sin(turn), z + s / 2),
              (.7, .5, s + .1), (0, 0, turn))
    b.box(M["dark"], (x, y - s / 2 - .1, z + s / 2), (s, .4, .7), (0, 0, turn))


def sack(b, mat, x, y, s=2.6, lie=False):
    """A filled sack: a soft body and a tied neck (or lying on its side)."""
    if lie:
        b.log(mat, (x - s, y, s * .55), (x + s, y, s * .55), s * .6, 10)
        return
    b.box(mat, (x, y, s * .75), (s * 1.3, s * 1.1, s * 1.5), (0, 0, b.rng.uniform(-.4, .4)))
    b.box(mat, (x, y, s * 1.7), (s * .5, s * .5, s * .6))


def banner(b, cloth, trim, x, y, top, w=7.0, h=16.0, emblem=None):
    """A banner hung from an iron rod on a south face: swallow-tailed hem, gold edge, an
    emblem (a material) crossed in its middle."""
    b.box(trim, (x, y - 1.2, top + .3), (w + 2.4, .6, .6))
    outline = [(x - w / 2, top - h), (x, top - h + h * .18), (x + w / 2, top - h),
               (x + w / 2, top), (x - w / 2, top)]
    _prism(b, cloth, outline, y - 1.6, .5)
    for side in (-1, 1):
        b.box(trim, (x + side * (w / 2 - .5), y - 1.75, top - h * .45), (.6, .3, h * .85))
    if emblem is not None:
        cz = top - h * .42
        b.box(emblem, (x, y - 1.8, cz), (w * .55, .3, .9))
        b.box(emblem, (x, y - 1.8, cz), (.9, .3, h * .42))


def pennant(b, cloth, pole, x, y, z0, h, length=11.0, depth=2.6):
    """A pole with a tapering streamer blowing east, in two waves."""
    b.log(pole, (x, y, z0), (x, y, z0 + h), .55, 8)
    b.log(pole, (x, y, z0 + h), (x, y, z0 + h + 1.0), .9, 8)
    top = z0 + h - .6
    steps = 10
    verts, faces = [], []
    for i in range(steps + 1):
        t = i / steps
        px = x + .6 + length * t
        wave = math.sin(t * math.tau * 1.1) * 1.1 * t
        half = depth * (1 - t * .8)
        verts += [(px, y + wave, top), (px, y + wave, top - half * 2)]
    for i in range(steps):
        q = i * 2
        faces.append((q, q + 2, q + 3, q + 1))
    b.solid(cloth, verts, faces)


def crenels(b, mat, x0, x1, y, z, size=(4.4, 3.0, 4.2), gap=3.2):
    """Merlons along a straight parapet on a south face at `y`."""
    x = x0
    while x + size[0] <= x1 + .1:
        b.box(mat, (x + size[0] / 2, y + size[1] / 2, z + size[2] / 2), size)
        x += size[0] + gap


def disc(b, mat, x, y, z, r, thick=1.0, sides=24, lean=0.0):
    """A disc facing the camera, round on screen (a target face, a rose window, a shield),
    leaning back by `lean` radians."""
    outline = [(x + r * math.cos(a), z + r * math.sin(a) * ROUND)
               for a in (math.tau * k / sides for k in range(sides))]
    verts = _prism(b, mat, outline, y, thick)
    if lean:
        for v in verts:
            v.co = Vector((v.co.x, y + (v.co.y - y) + (v.co.z - z) * math.tan(lean), v.co.z))
    return verts


def target(b, M, x, y, r=5.0, colours=("straw", "cloth", "plaster", "gold")):
    """An archery butt on a trestle: a straw face with coloured rings, leaning back."""
    for k, dx in ((-1, -r * .7), (1, r * .7)):
        b.beam(M["oak"], (x + dx, y - 1.5, 0), (x + dx * .4, y + 1.0, r * ROUND * 1.9), .9)
    b.beam(M["oak"], (x, y + 3.5, 0), (x, y + .8, r * ROUND * 1.8), .9)
    cz = r * ROUND + 1.6
    for i, name in enumerate(colours):
        disc(b, M[name], x, y - i * .35, cz, r * (1 - i * .27), 1.2 if i == 0 else .4,
             lean=.25)


def dummy(b, M, x, y, h=16.0):
    """A pell for sword drill: a post, a crossbar of arms, a stuffed sack body and head."""
    b.log(M["oak"], (x, y, 0), (x, y, h), .8, 8)
    b.box(M["oak"], (x, y - .8, h * .72), (9.0, 1.0, 1.0))
    b.box(M["hay"], (x, y - .6, h * .62), (4.2, 2.6, 6.0))
    b.box(M["canvas"], (x, y - .7, h + .8), (2.6, 2.4, 3.0))
    b.box(M["dark"], (x, y - 1.4, h * .62), (4.4, .4, .8))


def spear_rack(b, M, x, y, count=5, h=20.0, w=12.0, head="steel"):
    """A rack of spears or halberds leaning on a rail: two posts, a rail, shafts with steel
    heads."""
    for k in (-1, 1):
        b.box(M["oak"], (x + k * w / 2, y, h * .3), (1.2, 1.2, h * .6))
    b.box(M["oak"], (x, y - .4, h * .52), (w + 2, 1.0, 1.0))
    b.box(M["oak"], (x, y - .4, .8), (w + 2, 2.4, .8))
    for i in range(count):
        px = x - w / 2 + 1.2 + i * (w - 2.4) / max(1, count - 1)
        b.beam(M["beam"], (px, y - 1.6, .6), (px + .6, y + .4, h), .55)
        b.beam(M[head], (px + .6, y + .4, h), (px + .66, y + .5, h + 3.2), .9, .3)


def anvil(b, M, x, y):
    """An anvil on its block: a squat stump, a waisted iron body, a horn to the east."""
    b.log(M["log"], (x, y, 0), (x, y, 4.0), 2.4, 10)
    b.box(M["iron"], (x, y, 5.0), (3.0, 2.0, 2.0))
    b.box(M["iron"], (x, y, 6.6), (5.4, 2.4, 1.4))
    b.beam(M["iron"], (x + 2.7, y, 6.6), (x + 5.2, y, 6.9), 1.2, 1.0)


def tent(b, canvas, stripe, pole, cx, cy, r, wall, h, stripes=12, door=None):
    """A round pavilion: a canvas wall, a cone roof in alternating gores, a scalloped
    valance, the king pole through the apex; `door` a material for the open flap."""
    b.log(canvas, (cx, cy, 0), (cx, cy, wall), r, stripes * 2)
    apex = (cx, cy, wall + h)
    eave = []
    for i in range(stripes * 2):
        a = math.tau * i / (stripes * 2)
        eave.append((cx + (r + 1.4) * math.cos(a), cy + (r + 1.4) * math.sin(a), wall - .6))
    for i in range(stripes * 2):
        j = (i + 1) % (stripes * 2)
        b.solid(stripe if i % 2 else canvas, [eave[i], eave[j], apex], [(0, 1, 2)], .5)
        a = math.tau * (i + .5) / (stripes * 2)
        if math.sin(a) < .3:
            mid = Vector(((eave[i][0] + eave[j][0]) / 2, (eave[i][1] + eave[j][1]) / 2,
                          wall - 1.6))
            b.box(stripe if i % 2 else canvas, mid, (r * math.tau / (stripes * 2) * .95, .3,
                                                     2.2), (0, 0, a + math.pi / 2))
    b.log(pole, (cx, cy, wall + h - 1), (cx, cy, wall + h + 4), .5, 8)
    if door is not None:
        b.solid(door, [(cx - r * .3, cy - r - .2, 0), (cx + r * .3, cy - r - .2, 0),
                       (cx, cy - r - .2, wall * .95)], [(0, 1, 2)])


def dome_roof(b, deck, cover, cx, cy, z, r, rise, course=2.0, tile=3.0):
    """A dome on a drum: a dark shell and slates in rings on the seen half, each ring
    shorter towards the crown."""
    bm, layer, _ = b._bm(deck)
    shell = bmesh.ops.create_uvsphere(bm, u_segments=24, v_segments=12, radius=1.0,
                                      matrix=Matrix.Translation((cx, cy, z))
                                      @ Matrix.Diagonal((r, r, rise, 1.0)))
    b._tag(shell["verts"], layer, .5)
    rng = b.rng
    t = 0.0
    row = 0
    while t < math.pi / 2 - .18:
        rr = r * math.cos(t) + .35
        zz = z + rise * math.sin(t)
        step = tile / max(rr, 1.0)
        a = math.pi - .4 + (step / 2 if row % 2 else 0)
        up = Vector((0, 0, 1))
        while a < math.tau + .4:
            mid = a + step / 2
            if _seen(mid):
                out = Vector((math.cos(mid), math.sin(mid), 0))
                upslope = (out * -r * math.sin(t) + up * rise * math.cos(t)).normalized()
                at = Vector((cx, cy, zz)) + out * rr + upslope * 1.6
                _oriented(b, cover, at, (step * rr * .92, 3.6, .5),
                          (-math.sin(mid), math.cos(mid), 0), upslope)
            a += step
        dt = course / math.hypot(r * math.sin(t), rise * math.cos(t))
        t += dt * rng.uniform(.94, 1.06)
        row += 1


def palisade(b, mat, x0, x1, y, h, r=1.3):
    """Pointed stakes side by side along a south line, uneven heights, a binding rail."""
    rng = b.rng
    x = x0
    while x <= x1:
        top = h * rng.uniform(.9, 1.05)
        b.log(mat, (x, y, 0), (x, y, top), r, 7)
        bm, layer, _ = b._bm(mat)
        cone = bmesh.ops.create_cone(bm, cap_ends=True, segments=7, radius1=r, radius2=.05,
                                     depth=2.6, matrix=Matrix.Translation((x, y, top + 1.3)))
        b._tag(cone["verts"], layer, None)
        x += r * 2.05
    b.box(mat, ((x0 + x1) / 2, y - r, h * .7), (x1 - x0 + 2, .8, 1.2))


def ball(b, mat, center, r):
    """A sphere: a cannonball, a finial, a bush."""
    bm, layer, _ = b._bm(mat)
    made = bmesh.ops.create_icosphere(bm, subdivisions=2, radius=r,
                                      matrix=Matrix.Translation(Vector(center)))
    return b._tag(made["verts"], layer, None)


def shot_pile(b, mat, x, y, r=1.3):
    """Cannonballs stacked in a pyramid."""
    for layer, n in enumerate((3, 2, 1)):
        for i in range(n):
            for j in range(n):
                ball(b, mat, (x + (i - (n - 1) / 2) * r * 2, y + (j - (n - 1) / 2) * r * 2,
                              r + layer * r * 1.4), r)


def bed(b, soil, plant, x, y, w, d, clumps=6, flower=None):
    """A raised herb bed: a plank kerb, dark soil, clumps of leaves (some in flower)."""
    rng = b.rng
    b.box(soil, (x, y, .9), (w, d, 1.8))
    for i in range(clumps):
        px = x - w / 2 + (i + .5) * w / clumps + rng.uniform(-.5, .5)
        py = y + rng.uniform(-d / 4, d / 4)
        size = rng.uniform(1.6, 2.4)
        ball(b, plant, (px, py, 2.2 + size * .4), size)
        if flower is not None and i % 2 == 0:
            ball(b, flower, (px + rng.uniform(-.5, .5), py - .6, 3.4 + size * .5), size * .45)
