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
        so it reads at the game's size."""
        p = Vector(pivot)
        f = Vector(factor if isinstance(factor, (tuple, list)) else (factor,) * 3)
        with self._moved(lambda d: p + Vector((d.x * f.x, d.y * f.y, d.z * f.z)), p):
            yield

    @contextmanager
    def turned(self, pivot, angle):
        """Pieces made inside turn by `angle` (radians, counter-clockwise from above) about
        the vertical through `pivot` when the block ends: a dormer built on the south face
        and carried round to the next face of a polygon."""
        p = Vector(pivot)
        c, s = math.cos(angle), math.sin(angle)
        with self._moved(lambda d: p + Vector((d.x * c - d.y * s, d.x * s + d.y * c, d.z)), p):
            yield

    @contextmanager
    def _moved(self, move, pivot):
        """Applies `move` (offset from `pivot` -> new position) to the pieces made inside.
        Pieces are marked in an int layer as they are made (vertex references and index
        ranges do not survive cones and icospheres, which free vertices); a nested block
        hands its pieces to the outer one when it ends."""
        self._blocks += 1
        block = self._blocks
        outer = self._open[-1] if self._open else 0
        self._open.append(block)
        try:
            yield
        finally:
            self._open.pop()
            for bm, _, _ in self._meshes.values():
                mark = bm.verts.layers.int["block"]
                for v in bm.verts:
                    if v[mark] == block:
                        v.co = move(v.co - pivot)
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

    def finish(self, collection=None, bevel=None, soft=None, quiet=None):
        """Makes the objects: heights scaled to Blender z, a thin bevel on every arris so the
        sun catches it, flat shading (the pieces are cut, not moulded). Soft materials (straw,
        hay: `material["soft"]`) are shaded smooth, not bevelled, and go to the `soft`
        collection, which bd.stage leaves without ink: a line on every bundle makes thatch
        read as boards. Quiet materials (`material["quiet"]`: masonry laid block by block)
        go to the `quiet` collection, which bd.stage inks on the outer contour only: a line
        round every stone reads as a brick drawing."""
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
            if mat.get("quiet") and quiet is not None:
                home = quiet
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


def display_rack(b, M, x, y):
    """A yard prop for a range: a low wooden rail and three upright bow silhouettes."""
    for k in (-1, 1):
        b.box(M["dark"], (x + 7 * k, y, 7), (1.6, 1.8, 14))
    for z in (2, 12):
        b.box(M["oak"], (x, y, z), (17, 1.5, 1.4))
    for dx in (-6, -1.5, 3):
        profile = [(x + dx + math.sin(t * math.pi / 12) * 2.9, y - 1.5, 1 + t * 1.38)
                   for t in range(13)]
        for a, c in zip(profile, profile[1:]):
            b.beam(M["yew"], a, c, 1)
        b.beam(M["canvas"], profile[0], profile[-1], .28)


def school_porch(b, M, x, y, eave, rise):
    """A gabled entrance bay with a carved oak fascia and the archers' gilded badge."""
    r = 14
    stone_block(b, M["stone"], M["mortar"], x - r, x + r, y, 9, 0, 28, course=2.3)
    arched_opening(b, M, x, y - 1, 12, 20, z0=2, stone="cut")
    for dx in (-1.5, 1.5):
        b.box(M["bronze"], (x + dx, y - 2.4, 10), (1, 1, 1.5))
    b.box(M["plaster"], (x, y + 8, (eave + 28) / 2), (28, 19, eave - 28))
    _prism(b, M["plaster"], [(x - r, eave), (x + r, eave), (x, eave + rise)], y - 1.5, 19)
    timber_frame(b, M["dark"], M["beam"], x - r, x + r, y - 1.5, 28, eave,
                 [x - 13, x - 9, x + 9, x + 13], rails=())
    for side in (-1, 1):
        base = (x + side * (r + 2), y - 4, eave - 1)
        peak = (x, y - 4, eave + rise + 1)
        # A roof beam's local Y is not the depth axis on these mirrored slopes. Define
        # both axes explicitly so the ridge closes, then overlap slate courses up to it.
        up = (Vector(peak) - Vector(base)).normalized()
        along = Vector((0, side, 0))
        out = along.cross(up)
        length = (Vector(peak) - Vector(base)).length
        _oriented(b, M["underlay"], (Vector(peak) + Vector(base)) / 2 + Vector((0, 13, 0)),
                  (25, length + .5, 1.6), along, up)
        for row in range(10):
            for col in range(6):
                pos = Vector(base) + up * (length * (row + .5) / 10)
                pos += Vector((0, 2.5 + col * 4.2, 0)) + out * 1.1
                _oriented(b, M["slate"], pos, (4, 3.4, .65), along, up + out * .09)
        b.beam(M["dark"], base, peak, 2.7, 2.1)
        b.beam(M["oak"], (base[0], y - 5.1, base[2] + .5), (x, y - 5.1, peak[2] + .5), .8)
        b.beam(M["dark"], (x + side * 10, y - 2.5, eave), (x, y - 2.5, eave + 8), 1.4)
    b.box(M["beam"], (x, y - 2.5, eave + rise / 2), (1.8, 1.5, rise))
    b.log(M["slate"], (x, y - 3, eave + rise + 1), (x, y + 22, eave + rise + 1), 1.35)
    b.log(M["oak"], (x, y - 4, eave + rise), (x, y - 4, eave + rise + 5), .9, 8)
    ball(b, M["gold"], (x, y - 4, eave + rise + 5), 1.55)
    banner(b, M["blue"], M["gold"], x, y - 2.5, eave - 1.3, w=16, h=eave - 29)
    z = (29 + eave) / 2 + 1
    profile = [(x - 4 + 6 * math.sin(t * math.pi / 12), y - 5.1, z - 8 + t * 4 / 3)
               for t in range(13)]
    for a, c in zip(profile, profile[1:]):
        b.beam(M["gold"], a, c, 1.35)
    b.beam(M["white"], profile[0], profile[-1], .65)
    b.beam(M["gold"], (x - 6, y - 5.2, z), (x + 5, y - 5.2, z), .95)
    _prism(b, M["gold"], [(x + 3, z - 2), (x + 6, z), (x + 3, z + 2)], y - 5.6, .9)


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


# ------------------------------------------------------------------------ castle towers ---
# Pieces of the ring castle's towers (tools/art/bake_castle.py): straight faces laid in
# coursed stone at any angle (polygonal towers, bastions), string courses, machicolations,
# timber hoardings, many-sided roofs and the gate where a wall walk enters a tower. Outlines
# are lists of (x, y) counter-clockwise seen from above; a face is seen when it turns south.

def face_seen(p0, p1, margin=.35):
    """Whether the straight face p0 -> p1 of a counter-clockwise outline turns to the camera."""
    dx, dy = p1[0] - p0[0], p1[1] - p0[1]
    length = math.hypot(dx, dy) or 1.0
    return -dx / length < math.sin(margin)  # outward normal (dy, -dx): its y below the margin


def face_ashlar(b, mat, p0, p1, z0, z1, course=3.2, gap=.32, depth=1.8, rough=.22,
                long=(1.3, 2.4), lean=0.0, holes=()):
    """Coursed stone on one straight face from p0 to p1 (outward to the right of the run),
    blocks centred on the face line. `lean` sets the face back per unit of height (a battered
    plinth or bastion): the course at height z stands `lean * (z - z0)` inside the line.
    `holes` are functions (z_lo, z_hi) -> (s_lo, s_hi) or None: the span along the face an
    opening (a door and its surround) takes in that course; blocks stop at its edges."""
    rng = b.rng
    a, c = Vector((*p0, 0)), Vector((*p1, 0))
    run = c - a
    length = run.length
    t = run / length
    out = Vector((t.y, -t.x, 0))
    z = z0
    row = 0
    while z < z1 - .5:
        h = min(course * rng.uniform(.85, 1.15), z1 - z)
        inset = lean * (z + h / 2 - z0)
        s = -depth / 2 - (rng.uniform(.25, .75) * course if row % 2 else 0)
        while s < length + depth / 2 - .3:
            piece = course * rng.uniform(*long)
            spans = [(max(s, -depth / 2), min(s + piece, length + depth / 2))]
            for hole in holes:
                cut = hole(z, z + h)
                if cut:
                    spans = [part for lo, hi in spans
                             for part in ((lo, min(hi, cut[0])), (max(lo, cut[1]), hi))]
            for lo, hi in spans:
                if hi - lo > .6:
                    at = a + t * ((lo + hi) / 2) + out * (rng.uniform(-rough, rough) - inset)
                    at.z = z + h / 2
                    up = Vector((0, 0, 1)) - out * lean
                    _oriented(b, mat, at, (hi - lo - gap, h - gap, depth), t, up)
            s += piece
        z += h
        row += 1


def outline_core(b, mat, outline, z0, z1, inset=.9, top=None):
    """A prism core on a polygon (the mortar behind the blocks), `top` its outline at z1 if
    the body tapers (battered)."""
    n = len(outline)
    lower = _inset(outline, inset)
    upper = _inset(top, inset) if top else lower
    verts = [(x, y, z0) for x, y in lower] + [(x, y, z1) for x, y in upper]
    faces = [tuple(range(n - 1, -1, -1)), tuple(range(n, 2 * n))]
    faces += [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)]
    return b.solid(mat, verts, faces)


def _inset(outline, d):
    """The outline moved `d` inwards along each corner's mitre (negative: outwards)."""
    n = len(outline)
    out = []
    for i in range(n):
        a, p, c = (Vector((*outline[k], 0)) for k in (i - 1, i, (i + 1) % n))
        e1, e2 = (p - a).normalized(), (c - p).normalized()
        n1, n2 = Vector((e1.y, -e1.x, 0)), Vector((e2.y, -e2.x, 0))
        mitre = (n1 + n2).normalized()
        cos = max(.3, mitre.dot(n1))
        q = p - mitre * d / cos
        out.append((q.x, q.y))
    return out


def grown(outline, d):
    """The outline pushed out by `d` (eaves, parapets on corbels, galleries)."""
    return _inset(outline, -d)


def polygon_tower(b, mat, mortar, outline, z0, z1, course=3.2, lean=0.0, long=(1.3, 2.4)):
    """A polygonal body in coursed stone: a core and blocks on the faces the camera sees.
    `lean` batters every face (set back per unit of height)."""
    top = _inset(outline, lean * (z1 - z0)) if lean else None
    outline_core(b, mortar, outline, z0, z1, top=top)
    n = len(outline)
    for i in range(n):
        p0, p1 = outline[i], outline[(i + 1) % n]
        if face_seen(p0, p1):
            face_ashlar(b, mat, p0, p1, z0, z1, course, lean=lean, long=long)


def circle(r, n=40, phase=0.0, cx=0.0, cy=0.0):
    """A regular outline (a drum with n large, an octagon with 8), counter-clockwise."""
    angles = [phase + math.tau * i / n for i in range(n)]
    return [(cx + r * math.cos(a), cy + r * math.sin(a)) for a in angles]


def band(b, mat, outline, z, height=2.2, proud=1.2, block=5.0):
    """A string course or cordon: a row of projecting dressed blocks round the seen faces."""
    n = len(outline)
    for i in range(n):
        p0, p1 = Vector((*outline[i], 0)), Vector((*outline[(i + 1) % n], 0))
        if not face_seen(outline[i], outline[(i + 1) % n], .6):
            continue
        run = p1 - p0
        t = run.normalized()
        out = Vector((t.y, -t.x, 0))
        pieces = max(1, round(run.length / block))
        for k in range(pieces):
            at = p0 + run * ((k + .5) / pieces) + out * (proud / 2)
            at.z = z + height / 2
            _oriented(b, mat, at, (run.length / pieces + .5, height, 1.8 + proud), t, (0, 0, 1))


def battlements(b, mat, outline, z, merlon=5.0, gap=3.4, height=5.5, thick=2.6):
    """A parapet with merlons round a polygon's edge at height z: a low breast wall and
    merlons spaced along every seen face (and the back ones, which show over the deck)."""
    n = len(outline)
    for i in range(n):
        p0, p1 = Vector((*outline[i], 0)), Vector((*outline[(i + 1) % n], 0))
        run = p1 - p0
        t = run.normalized()
        out = Vector((t.y, -t.x, 0))
        mid = (p0 + p1) / 2 - out * (thick / 2)
        _oriented(b, mat, Vector((mid.x, mid.y, z + 1.4)), (run.length + thick, 2.8, thick),
                  t, (0, 0, 1))
        count = max(1, int((run.length + gap) // (merlon + gap)))
        span = count * merlon + (count - 1) * gap
        for k in range(count):
            s = (run.length - span) / 2 + k * (merlon + gap) + merlon / 2
            at = p0 + t * s - out * (thick / 2)
            at.z = z + 2.8 + height / 2
            _oriented(b, mat, at, (merlon, height, thick), t, (0, 0, 1))


def machicolations(b, mat, void, outline, z, out=4.5, drop=7.0, spacing=6.5):
    """A parapet carried on stepped corbels over the face (machicolation): corbels of three
    courses, the dark slots between them, and the deck's edge on top. Returns the parapet's
    outline (where battlements stand)."""
    n = len(outline)
    for i in range(n):
        p0, p1 = Vector((*outline[i], 0)), Vector((*outline[(i + 1) % n], 0))
        if not face_seen(outline[i], outline[(i + 1) % n], .6):
            continue
        run = p1 - p0
        t = run.normalized()
        normal = Vector((t.y, -t.x, 0))
        count = max(1, round(run.length / spacing))
        for k in range(count + 1):
            base = p0 + run * (k / count)
            for step in range(3):
                reach = out * (step + 1) / 3
                at = base + normal * (reach / 2)
                at.z = z - drop + step * drop / 3 + drop / 6
                _oriented(b, mat, at, (2.0, drop / 3 - .2, reach + .4), t, (0, 0, 1))
        slot = (p0 + p1) / 2 + normal * (out * .55)
        slot.z = z - 1.2
        _oriented(b, void, slot, (run.length, 2.2, out * .9), t, (0, 0, 1))
    ring = grown(outline, out)
    outline_core(b, mat, ring, z - .4, z + 2.2, inset=0)
    return ring


def hoarding(b, M, outline, z, height=16.0, out=4.0, wood="planks", beam="beam", post="dark"):
    """A timber gallery hung over the wall head (hourd): putlog beams out of the masonry,
    a boarded skin with posts and a sill, loopholes. Returns the gallery's outline."""
    rng = b.rng
    ring = grown(outline, out)
    outline_core(b, M[wood], ring, z, z + height, inset=.6)
    n = len(ring)
    for i in range(n):
        p0, p1 = Vector((*ring[i], 0)), Vector((*ring[(i + 1) % n], 0))
        if not face_seen(ring[i], ring[(i + 1) % n], .6):
            continue
        run = p1 - p0
        t = run.normalized()
        normal = Vector((t.y, -t.x, 0))
        boards = max(1, round(run.length / 2.4))
        for k in range(boards):
            at = p0 + run * ((k + .5) / boards) + normal * .2
            at.z = z + height / 2 + rng.uniform(-.2, .2)
            _oriented(b, M[wood], at, (run.length / boards - .22, height - .4, .9), t, (0, 0, 1))
        posts = max(1, round(run.length / 9.0))
        for k in range(posts + 1):
            at = p0 + run * (k / posts) + normal * .7
            at.z = z + height / 2
            _oriented(b, M[post], at, (1.4, height + .4, 1.2), t, (0, 0, 1))
            low = p0 + run * (k / posts) - normal * (out * .6)
            low.z = z - 1.0
            _oriented(b, M[beam], low + normal * (out * .55), (1.6, 1.8, out * 1.9), t,
                      (0, 0, 1))
        for zz in (z + .6, z + height - .6):
            at = (p0 + p1) / 2 + normal * .8
            at.z = zz
            _oriented(b, M[post], at, (run.length + .6, 1.2, 1.0), t, (0, 0, 1))
        for k in range(posts):
            at = p0 + run * ((k + .5) / posts) + normal * .65
            at.z = z + height * .55
            _oriented(b, M["void"], at, (1.1, 3.6, .6), t, (0, 0, 1))
    return ring


def polygon_roof(b, deck, cover, outline, z, h, overhang=2.0, kind="slate", tile=None,
                 ridges=None):
    """A many-sided roof (octagonal spire, pyramid on a square) on `outline` from eave height
    z to an apex h above its centre: a dark core and tiles in courses on the seen faces, each
    course shorter towards the apex; `ridges` lays a roll on every hip."""
    rng = b.rng
    cx = sum(p[0] for p in outline) / len(outline)
    cy = sum(p[1] for p in outline) / len(outline)
    eave = grown(outline, overhang)
    reach = max(math.hypot(x - cx, y - cy) for x, y in outline)
    low = z - overhang * h / max(reach, 1)
    n = len(eave)
    apex = Vector((cx, cy, z + h))
    b.solid(deck, [(x, y, low) for x, y in eave] + [tuple(apex)],
            [tuple(range(n - 1, -1, -1))] + [(i, (i + 1) % n, n) for i in range(n)], .5)
    tile_w, course, tile_l, t = {"slate": (3.4, 2.2, 4.4, .5), "tile": (3.4, 2.4, 4.8, .9),
                                 "shingle": (4.2, 2.4, 5.4, .7)}[kind]
    if tile:
        tile_w, course, tile_l, t = tile
    for i in range(n):
        p0, p1 = Vector((*eave[i], low)), Vector((*eave[(i + 1) % n], low))
        if not face_seen(eave[i], eave[(i + 1) % n], .8):
            continue
        along = (p1 - p0).normalized()
        mid = (p0 + p1) / 2
        up = apex - mid
        slant = up.length
        up.normalize()
        normal = along.cross(up).normalized()
        if normal.dot(mid - Vector((cx, cy, mid.z))) < 0:
            normal = -normal
        s, row = 0.0, 0
        while s < slant - 1.2:
            half_w = (p1 - p0).length / 2 * (1 - (s + tile_l / 2) / slant)
            u = -half_w - (tile_w / 2 if row % 2 else 0)
            while u < half_w:
                w = tile_w * rng.uniform(.8, 1.2)
                if half_w - (u + w) < .9:
                    w = half_w - u  # no sliver left at the hip: the last slate takes it
                a, c = max(u, -half_w), min(u + w, half_w)
                if c - a > .5:
                    # Each slate lies on the one below: its foot lifted, its head under the
                    # next course (coplanar courses shade each other black in the joints).
                    at = mid + up * (s + tile_l / 2) + along * ((a + c) / 2) \
                        + normal * (t / 2 + .45)
                    _oriented(b, cover, at, (c - a - .2, tile_l, t), along,
                              (up - normal * .14).normalized())
                u += w
            s += course * rng.uniform(.94, 1.06)
            row += 1
        if ridges is not None:
            b.log(ridges, p0 + normal * .6, apex + normal * .6, .9, 6)
    return apex


def gate_door(b, M, x, y, w=20.0, h=28.0, z0=0.0, stone="stone", recess=3.0):
    """The gate where a wall walk enters a tower: a round-headed doorway set `recess` deep
    in the face at `y`, two oak leaves of vertical planks on ledges, iron straps with studs
    and ring pulls, jambs of long and short dressed stones, an arch of voussoirs with a
    keystone, a hood mould over it and a threshold slab. Round on screen."""
    r = w / 2
    spring = z0 + h - r * ROUND
    back = y + recess
    outline = [(x - r, z0), (x + r, z0)]
    outline += [(x + r * math.cos(a), spring + r * math.sin(a) * ROUND)
                for a in (math.pi * k / 16 for k in range(17))]
    _prism(b, M["void"], outline, back - .2, 1.2)
    # The reveal: dark stone lining the recess, so the door reads set into the wall.
    for side in (-1, 1):
        b.box(M["mortar"], (x + side * (r + .3), (y + back) / 2, (z0 + spring) / 2),
              (.8, recess, spring - z0))
    count = max(6, int(w / 2.0))
    for i in range(count):
        bx = x - r + (i + .5) * w / count
        top = spring + math.sqrt(max(0.0, r * r - (bx - x) ** 2)) * ROUND - .3
        b.box(M["dark"], (bx, back - .5, (z0 + top) / 2), (w / count - .3, .9, top - z0))
    b.box(M["void"], (x, back - .95, (z0 + spring) / 2 + 1), (.5, .3, spring - z0 + 2))
    for leaf in (-1, 1):
        cx = x + leaf * r / 2
        for dz in (.2, .5, .78):
            zz = z0 + (spring - z0 + r * ROUND * .4) * dz
            b.box(M["iron"], (cx, back - 1.2, zz), (r - 1.4, .4, 1.0))
            for k in range(4):
                b.box(M["iron"], (cx - r / 2 + 1.4 + k * (r - 2.8) / 3, back - 1.45, zz),
                      (.55, .4, .55))
            # The strap's split end (a hinge on the jamb side).
            b.box(M["iron"], (x + leaf * (r - .7), back - 1.25, zz), (1.2, .4, 1.9))
        b.box(M["gold"], (x + leaf * 1.6, back - 1.6, z0 + (spring - z0) * .55), (.9, .5, 1.6))
    # Jambs: long and short dressed stones in turn, and the impost blocks at the springing.
    rng = b.rng
    zz = z0
    k = 0
    while zz < spring - .4:
        hh = min(3.6 * rng.uniform(.9, 1.1), spring - zz)
        for side in (-1, 1):
            wide = 3.4 if (k + (side > 0)) % 2 else 2.2
            b.box(M[stone], (x + side * (r + wide / 2), y - .4, zz + hh / 2),
                  (wide - .25, 2.4, hh - .25))
        zz += hh
        k += 1
    for side in (-1, 1):
        b.box(M[stone], (x + side * (r + 1.6), y - .8, spring + .5), (4.2, 3.0, 1.2))
    arch(b, M[stone], x, y - .2, spring, r, ring=3.0, depth=2.6, count=11)
    b.box(M[stone], (x, y - 1.2, spring + (r + 3.0) * ROUND + .6), (3.0, 3.2, 4.2))
    # A hood mould: a thin projecting arc over the voussoirs.
    hood = r + 3.9
    for i in range(13):
        a0, a1 = math.pi * i / 13, math.pi * (i + 1) / 13
        mid = (a0 + a1) / 2
        tangent = Vector((-math.sin(mid), 0, math.cos(mid) * ROUND))
        at = Vector((x + hood * math.cos(mid), y - 1.6, spring + hood * math.sin(mid) * ROUND))
        _oriented(b, M[stone], at, (tangent.length * hood * (a1 - a0) + .2, 2.0, 1.1),
                  tangent, (0, 1, 0))
    b.box(M[stone], (x, y - 2.0, z0 - .5), (w + 6.0, 4.4, 1.0))


def lancet_window(b, M, x, y, z0, w=4.0, h=9.0, stone="stone", glass="void"):
    """A small round-headed window with a dressed surround and a sill on a flat face."""
    r = w / 2
    spring = z0 + h - r * ROUND
    outline = [(x - r, z0), (x + r, z0)]
    outline += [(x + r * math.cos(a), spring + r * math.sin(a) * ROUND)
                for a in (math.pi * k / 10 for k in range(11))]
    _prism(b, M[glass], outline, y + .6, 1.0)
    for side in (-1, 1):
        b.box(M[stone], (x + side * (r + .8), y - .2, (z0 + spring) / 2), (1.6, 1.8, spring - z0))
    arch(b, M[stone], x, y, spring, r, ring=1.5, depth=1.8, count=7)
    b.box(M[stone], (x, y - .6, z0 - .4), (w + 3.0, 2.4, .9))


def loop(b, M, x, y, z, h=8.0, stone="stone"):
    """A cross-shaped arrow loop with oillets in a dressed slab on a flat face."""
    b.box(M[stone], (x, y - .1, z), (3.6, 1.4, h + 2.0))
    b.box(M["void"], (x, y - .9, z), (.9, .6, h))
    b.box(M["void"], (x, y - .9, z + h * .1), (3.2, .6, .8))
    for dz in (-h / 2, h / 2):
        b.box(M["void"], (x, y - .9, z + dz), (1.5, .6, 1.2))


def gate_hole(s_mid, w, h, z0, jamb=3.4, ring=3.0):
    """The span a gate_door (`w` wide, `h` high from z0, centred `s_mid` along the face)
    takes from the face's stone in a course: the jambs straight up, the arch's extrados over
    them."""
    r = w / 2
    spring = z0 + h - r * ROUND
    outer = r + ring

    def span(z_lo, z_hi):
        if z_hi <= z0:
            return None
        if z_lo < spring:
            return (s_mid - r - jamb, s_mid + r + jamb)
        dz = (z_lo - spring) / ROUND
        if dz >= outer + 1.2:
            return None
        half = math.sqrt(max(0.0, (outer + 1.2) ** 2 - dz * dz))
        return (s_mid - max(half, 2.0), s_mid + max(half, 2.0))
    return span
