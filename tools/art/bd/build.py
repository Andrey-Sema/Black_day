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

    def _bm(self, mat):
        entry = self._meshes.get(mat.name)
        if entry is None:
            bm = bmesh.new()
            entry = (bm, bm.verts.layers.float.new("variation"), mat)
            self._meshes[mat.name] = entry
        return entry

    def _tag(self, verts, layer, variation):
        value = self.rng.random() if variation is None else variation
        for v in verts:
            v[layer] = value
        return verts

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


def pyramid_roof(b, deck, cover, cx, cy, half, z, h, overhang=1.5, kind="slate"):
    """A square spire or tower roof: a dark pyramid and slates in courses on the three faces the
    camera sees (south, east, west), each course shorter towards the apex."""
    rng = b.rng
    r = half + overhang
    low = z - overhang * h / half
    corners = [(cx - r, cy - r, low), (cx + r, cy - r, low), (cx + r, cy + r, low),
               (cx - r, cy + r, low)]
    apex = Vector((cx, cy, z + h))
    b.solid(deck, corners + [tuple(apex)], [(3, 2, 1, 0), (0, 1, 4), (1, 2, 4), (2, 3, 4),
                                             (3, 0, 4)], .5)
    tile_w, course, tile_l, t = (3.0, 2.0, 4.0, .5) if kind == "slate" else (3.0, 2.4, 4.4, .9)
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
