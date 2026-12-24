"""The ditches and traps before the walls (assets/art/fortress/march/traps/): dug ground, not a
mat laid on the grass. Each fills the footprint of its simulation radius (R field px round its
middle) as the battle camera sees it, faces the enemy in the east and has the states the game
shows: water and ice, pitch and its burnt pit, the hidden mine and its crater.

    for each name:  <blender python> tools/art/bake_fieldworks.py --raw=DIR --only=NAME
    python3 tools/art/bake_fieldworks.py --pack=DIR

The ground is a relief (relief()) painted by height and slope; the pack feathers its edge into
the field. The renderer stretches a picture over the trap's own radius (MarchFieldworks).
"""
import math
import sys
from pathlib import Path

ART = Path(__file__).resolve().parent
sys.path.insert(0, str(ART))
import bake_homesteads as BHS  # noqa: E402  (options and palette are shared)

OUT = ART.parents[1] / "assets/art/fortress/march/traps"
R = 64.0
DEPTH = .66
DENSITY = 4
STEP = 1.0


def _B():
    from bd import build
    return build


def wave(x, y, seed):
    """A smooth rolling value, about -1..1."""
    return (math.sin(x * .071 + seed) * math.sin(y * .063 + seed * 1.7)
            + .5 * math.sin(x * .153 + y * .11 + seed * 2.3)
            + .3 * math.sin(x * .31 - y * .27 + seed * .7)) / 1.5


SOIL = {"earth": "8a6f4b", "dug": "6b5136", "mud": "3b2f22", "scorched": "352b24", "crust": "1d1917"}


def relief(b, M, height, kind):
    """The ground `height(x, y)` in the soils `kind(x, y, z, slope)` names. One smooth surface
    whose colours run into each other; "turf" is left out, so the field's own grass (or snow)
    shows round the work."""
    import bpy
    from bd import build, paint
    n = int(2 * R / STEP) + 1
    at = [-R + k * STEP for k in range(n)]
    z = [[height(x, y) for y in at] for x in at]
    verts, colours = [], []
    for i, x in enumerate(at):
        for j, y in enumerate(at):
            i1, j1 = min(i + 1, n - 1), min(j + 1, n - 1)
            slope = max(abs(z[i1][j] - z[i][j]), abs(z[i][j1] - z[i][j])) / STEP
            total, seen = [0.0, 0.0, 0.0], 0
            for _ in range(9):
                name = kind(x + b.rng.uniform(-2.4, 2.4), y + b.rng.uniform(-2.4, 2.4), z[i][j], slope)
                if name != "turf":
                    seen += 1
                    total = [t + c for t, c in zip(total, paint.linear(SOIL[name]))]
            rim = 1.0 - max(0.0, min(1.0, (math.hypot(x, y) / R - .86) / .12))
            colours.append((*[t / max(1, seen) for t in total], seen / 9 * rim))
            verts.append((x + b.offset[0], y + b.offset[1], z[i][j] * (build.Z if b.scale_z else 1)))
    faces = []
    for i in range(n - 1):
        for j in range(n - 1):
            corners = (i * n + j, (i + 1) * n + j, (i + 1) * n + j + 1, i * n + j + 1)
            if any(colours[k][3] > .02 for k in corners):
                faces.append(corners)
    mesh = bpy.data.meshes.new("relief")
    mesh.from_pydata(verts, [], faces)
    layer = mesh.color_attributes.new("soil", 'FLOAT_COLOR', 'POINT')
    for k, colour in enumerate(colours):
        layer.data[k].color = colour
        mesh.vertices[k].co.z += 0.0
    for poly in mesh.polygons:
        poly.use_smooth = True
    mesh.materials.append(_soil())
    b.ground = bpy.data.objects.new("relief", mesh)
    for _ in range(170):  # crumbs of the spoil
        x, y = b.rng.uniform(-R, R) * .9, b.rng.uniform(-R, R) * .9
        i, j = int((x + R) / STEP), int((y + R) / STEP)
        if colours[i * n + j][3] > .75 and z[i][j] > -2.0:
            size = b.rng.uniform(.5, 1.0) * (1.9 if b.rng.random() < .12 else 1.0)
            _B().ball(b, M["earth" if b.rng.random() < .4 else "dug"], (x, y, z[i][j] + size * .3), size)


def _soil():
    """Crumbly soil in the colours of the "soil" attribute, its alpha a ragged edge."""
    import bpy
    mat = bpy.data.materials.new("soil")
    mat.use_nodes = True
    n, link = mat.node_tree.nodes, mat.node_tree.links.new
    bsdf, out = n.get("Principled BSDF"), n.get("Material Output")
    bsdf.inputs["Roughness"].default_value = .95
    bsdf.inputs["Specular IOR Level"].default_value = .15
    where = n.new("ShaderNodeNewGeometry").outputs["Position"]
    colour = n.new("ShaderNodeAttribute")
    colour.attribute_name = "soil"

    def noise(scale, detail, low, high):
        node = n.new("ShaderNodeTexNoise")
        node.inputs["Scale"].default_value = scale
        node.inputs["Detail"].default_value = detail
        node.inputs["Roughness"].default_value = .65
        link(where, node.inputs["Vector"])
        span = n.new("ShaderNodeMapRange")
        span.inputs["From Min"].default_value = .3
        span.inputs["From Max"].default_value = .7
        span.inputs["To Min"].default_value = low
        span.inputs["To Max"].default_value = high
        link(node.outputs["Fac"], span.inputs["Value"])
        return span.outputs["Result"]

    def math_(kind, p, q):
        node = n.new("ShaderNodeMath")
        node.operation = kind
        for k, value in enumerate((p, q)):
            if isinstance(value, float):
                node.inputs[k].default_value = value
            else:
                link(value, node.inputs[k])
        return node.outputs[0]
    tone = math_('MULTIPLY', noise(.09, 4, .72, 1.25), noise(.7, 5, .62, 1.35))
    scale = n.new("ShaderNodeVectorMath")
    scale.operation = 'SCALE'
    link(colour.outputs["Color"], scale.inputs[0])
    link(tone, scale.inputs["Scale"])
    link(scale.outputs[0], bsdf.inputs["Base Color"])
    bump = n.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = .9
    bump.inputs["Distance"].default_value = 1.1
    link(noise(.55, 6, 0.0, 1.0), bump.inputs["Height"])
    link(bump.outputs[0], bsdf.inputs["Normal"])
    ragged = math_('ADD', colour.outputs["Alpha"], noise(.28, 5, -.42, .30))
    edge = n.new("ShaderNodeMapRange")
    edge.interpolation_type = 'SMOOTHSTEP'
    edge.inputs["From Min"].default_value = .28
    edge.inputs["From Max"].default_value = .62
    link(ragged, edge.inputs["Value"])
    clear = n.new("ShaderNodeBsdfTransparent")
    mix = n.new("ShaderNodeMixShader")
    link(edge.outputs["Result"], mix.inputs[0])
    link(clear.outputs[0], mix.inputs[1])
    link(bsdf.outputs[0], mix.inputs[2])
    link(mix.outputs[0], out.inputs["Surface"])
    return mat


def cone(b, mat, p, q, r0, r1=.05, sides=6):
    """A hewn point from `p` (radius r0) to `q`: flat facets, not a turned cone."""
    from mathutils import Vector
    p, q = Vector(p), Vector(q)
    way = (q - p).normalized()
    side = way.cross(Vector((0, 0, 1) if abs(way.z) < .9 else (1, 0, 0))).normalized()
    up = way.cross(side)
    turn = b.rng.uniform(0, 1)
    ring = [[c + (side * math.cos(a) + up * math.sin(a)) * r
             for a in (turn + k * math.tau / sides for k in range(sides))]
            for c, r in ((p, r0), (q, r1))]
    faces = [(k, (k + 1) % sides, sides + (k + 1) % sides, sides + k) for k in range(sides)]
    b.solid(mat, [tuple(v) for v in ring[0] + ring[1]],
            faces + [tuple(range(sides - 1, -1, -1)), tuple(range(sides, 2 * sides))])


def ground_kind(b, wet=None, floor="mud"):
    """Turf outside, bare earth on the banks and slopes, `floor` below `wet`."""
    def kind(x, y, z, slope):
        patch = wave(x * 2.2, y * 2.2, 3.0) * .3 + b.rng.uniform(-.12, .12)
        d = math.hypot(x, y) / R
        if wet is not None and z < wet:
            return floor
        if slope > .42 or z > 1.5 + patch * 2 or d < .62 + patch * .4:
            return "dug" if b.rng.random() > .25 + patch else "earth"
        return "turf"
    return kind


def tufts(b, M, count, clear, mat="blade", tall=4.0):
    """Grass on the rim, outside `clear(x, y)`."""
    placed = 0
    while placed < count:
        a, d = b.rng.uniform(0, math.tau), R * math.sqrt(b.rng.uniform(.3, .9))
        x, y = math.cos(a) * d, math.sin(a) * d
        placed += 1
        if clear(x, y):
            continue
        for _ in range(7):
            lean = b.rng.uniform(-1.6, 1.6)
            b.log(M[mat if b.rng.random() > .3 else "blade_dry"], (x, y, 0),
                  (x + lean, y + b.rng.uniform(-1, 1), tall * b.rng.uniform(.6, 1.2)), .3, 4)
            x += b.rng.uniform(-.7, .7)


def rocks(b, M, spots, r=(1.2, 2.6)):
    for x, y in spots:
        s = b.rng.uniform(*r)
        for _ in range(3):
            b.box(M["rock"], (x + b.rng.uniform(-.3, .3) * s, y + b.rng.uniform(-.3, .3) * s, s * .4),
                  (s * 1.6, s * 1.3, s * 1.1),
                  (b.rng.uniform(-.5, .5), b.rng.uniform(-.5, .5), b.rng.uniform(0, 3)))


def stake(b, M, x, y, z=0.0, length=20.0, r=1.35, rise=.62, turn=0.0, mat="post"):
    """A sharpened stake leaning at the enemy (east), its cut point pale."""
    dx, dy = math.cos(turn) * math.cos(rise), math.sin(turn) * math.cos(rise)
    dz = math.sin(rise)

    def at(t):
        return (x + dx * t, y + dy * t, z + dz * t)
    b.log(M[mat], at(-3.0), at(length), r, 9)
    cone(b, M["cut_wood"], at(length - .1), at(length + r * 4.6), r * 1.04)


# ------------------------------------------------------------------------------- traps ---

def stakes(b, M):
    """Two crooked rows of sharpened trunks, set in a thrown-up bank and pointing east."""
    def line(y, k):
        return (-24.0 if k == 0 else 11.0) + 6.0 * math.sin(y * .05 + k * 2) - y * y * .0025

    def height(x, y):
        fall = max(0.0, 1 - (abs(y) / (50.0 - 4.0 * math.tanh(x / 8.0))) ** 4)
        z = 0.0
        for k in (0, 1):
            d = x - line(y, k)
            z += 4.6 * math.exp(-(d / 6.0) ** 2) * fall
            z -= 3.4 * math.exp(-((d - 15.0) / 5.5) ** 2) * fall
        return z + .5 * wave(x, y, 1.0)
    relief(b, M, height, ground_kind(b))
    for k, reach in ((0, 48), (1, 41)):
        y = -reach
        while y <= reach:
            x = line(y, k)
            stake(b, M, x - 1.0, y, 2.6, b.rng.uniform(15.0, 20.0), b.rng.uniform(1.4, 1.8),
                  b.rng.uniform(.6, .85), b.rng.uniform(-.22, .22))
            y += b.rng.uniform(6.6, 8.6)
        for part in range(5):  # the log they are lashed to
            y0 = -reach + part * reach * .4
            y1 = y0 + reach * .4 + 1.0
            b.log(M["post"], (line(y0, k) + 4.4, y0, 7.0), (line(y1, k) + 4.4, y1, 7.0), 1.35, 9)
    tufts(b, M, 70, lambda x, y: abs(x + 8) < 34 and abs(y) < 46)
    rocks(b, M, [(-46, 14), (44, -20), (38, 26), (-40, -26), (6, 50)])


def caltrops(b, M):
    """Iron stars strewn thickly over broken ground, with the keg they came in."""
    relief(b, M, lambda x, y: .9 * wave(x * 1.6, y * 1.6, 5.0) - .7 * math.exp(-(math.hypot(x, y) / 40) ** 4),
           ground_kind(b))
    spots = []
    tries = 0
    while len(spots) < 42 and tries < 4000:
        tries += 1
        a, d = b.rng.uniform(0, math.tau), 51.0 * math.sqrt(b.rng.random())
        x, y = math.cos(a) * d, math.sin(a) * d * .96
        if all(math.hypot(x - p, y - q) > 10.5 for p, q in spots) and math.hypot(x + 30, y - 32) > 14:
            spots.append((x, y))
    for x, y in spots:
        s = b.rng.uniform(5.0, 6.2)
        turn = b.rng.uniform(0, 2.1)
        for k in range(4):
            a = turn + k * math.tau / 3
            d = (0, 0, 1) if k == 3 else (math.cos(a) * .92, math.sin(a) * .92, -.38)
            cone(b, M["iron_star"], (x, y, 2.6), (x + d[0] * s, y + d[1] * s, 2.6 + d[2] * s), 1.0, .08, 5)
    _B().barrel(b, M, -31.0, 33.0, r=5.0, h=10.0)
    tufts(b, M, 90, lambda x, y: math.hypot(x, y) < 46)
    rocks(b, M, [(48, 12), (-48, -12), (30, -44)])


def _ditch(b, M, ice):
    """A water ditch dug across the enemy's way: raw banks, a palisade on the near one."""
    def middle(y):
        return 6.0 + 7.0 * math.sin(y * .045 + .6) + 2.5 * math.sin(y * .13)

    def half(y):
        return (25.0 + 3.0 * math.sin(y * .09 + 1.0)) * max(0.0, 1 - (abs(y) / 50.0) ** 5) ** .5

    def height(x, y):
        d, w = abs(x - middle(y)), half(y)
        if w < 3:
            return .5 * wave(x, y, 2.0)
        z = -11.0 * max(0.0, min(1.0, (w - d) / 8.0))
        bank = (4.2 if x < middle(y) else 2.2) * math.exp(-((d - w - 5.0) / 5.0) ** 2)
        return z + bank * min(1.0, w / 20) + .55 * wave(x * 1.5, y * 1.5, 2.0)
    def kind(x, y, z, slope):
        out = abs(x - middle(max(-46.0, min(46.0, y)))) - half(max(-46.0, min(46.0, y)))
        out = max(out, abs(y) - 47.0) + 4.0 * wave(x * 1.7, y * 1.7, 8.0) + b.rng.uniform(-2, 2)
        if z < -5.0:
            return "mud"
        return "turf" if out > 13.0 else "dug" if out < 6.0 else "earth"
    relief(b, M, height, kind)
    level = -4.2
    top = []
    for k in range(47):
        y = -50.0 + k * 100 / 46
        top.append((y, middle(y) - half(y) - 1.0, middle(y) + half(y) + 1.0))
    verts, faces = [], []
    for y, x0, x1 in top:
        verts += [(x0, y, level), (x1, y, level)]
    for k in range(len(top) - 1):
        faces.append((2 * k, 2 * k + 1, 2 * k + 3, 2 * k + 2))
    b.solid(M["ice" if ice else "ditch_water"], verts, faces, .5)
    y = -40.0
    while y <= 40:  # stakes in the near bank, over the water
        stake(b, M, middle(y) - half(y) - 3.5, y, 2.4, b.rng.uniform(10, 13), 1.35, .5,
              b.rng.uniform(-.2, .2))
        y += b.rng.uniform(7.5, 10.0)
    for x, y, n in ((26, 30, 9), (18, -44, 7), (34, -8, 6)):
        for _ in range(n):
            px, py = x + b.rng.uniform(-4, 4), y + b.rng.uniform(-4, 4)
            h = b.rng.uniform(9, 15)
            b.log(M["blade_dry" if ice else "blade"], (px, py, -4), (px + b.rng.uniform(-2, 2), py, h), .34, 5)
            b.log(M["cattail"], (px, py, h - 3.4), (px, py, h - .4), .75, 7)
    if ice:
        for _ in range(26):
            a = b.rng.uniform(0, math.tau)
            x, y = 6 + math.cos(a) * 9 * b.rng.random(), b.rng.uniform(-42, 42)
            b.beam(M["crack"], (x, y, level + .1),
                   (x + b.rng.uniform(-9, 9), y + b.rng.uniform(-9, 9), level + .1), .35, .1)
    else:
        for x, y, r in ((12, 12, 2.6), (8, 16, 2.0), (-2, -22, 2.4), (15, 20, 1.8)):
            b.log(M["blade"], (x, y, level), (x, y, level + .3), r, 14)
    rocks(b, M, [(40, 18), (43, 24), (37, -26), (-34, 30), (-37, -20), (-32, 36), (30, 41)], (1.6, 3.4))
    tufts(b, M, 110, lambda x, y: abs(x - middle(y)) < half(y) + 6)


def moat(b, M):
    _ditch(b, M, False)


def ice(b, M):
    _ditch(b, M, True)


def _pit(b, M, burnt):
    """A pitch pit: a hollow of black, glistening tar with straw fascines and the barrel that
    filled it; burnt out, a caked, cracked crust."""
    def edge(a):
        return 40.0 + 4.0 * math.sin(a * 3 + 1) + 2.5 * math.sin(a * 5 + 2) + 1.5 * math.sin(a * 9)

    def height(x, y):
        d, e = math.hypot(x, y), edge(math.atan2(y, x))
        z = -8.0 * max(0.0, min(1.0, (e - d) / 6.0))
        z += 3.4 * math.exp(-((d - e - 4.5) / 4.0) ** 2)
        return z + .5 * wave(x * 1.6, y * 1.6, 4.0)
    base = ground_kind(b, -4.6, "crust" if burnt else "mud")

    def kind(x, y, z, slope):
        name = base(x, y, z, slope)
        d = math.hypot(x, y)
        if name != "crust" and d < (52 if burnt else 45) + b.rng.uniform(-5, 5):
            return "scorched"
        return name
    relief(b, M, height, kind)
    if not burnt:
        n = 60
        verts = [(0, 0, -2.6)] + [(math.cos(k * math.tau / n) * (edge(k * math.tau / n) + .5),
                                   math.sin(k * math.tau / n) * (edge(k * math.tau / n) + .5), -2.6)
                                  for k in range(n)]
        # The angle atan2 gives runs past pi where k does; edge() has whole periods, so it fits.
        b.solid(M["pitch"], verts, [(0, k + 1, (k + 1) % n + 1) for k in range(n)], .5)
        for _ in range(9):
            a, d = b.rng.uniform(0, math.tau), 33 * math.sqrt(b.rng.random())
            _B().ball(b, M["pitch"], (math.cos(a) * d, math.sin(a) * d, -3.0), b.rng.uniform(.6, 1.5))
    else:
        for _ in range(34):
            a, d = b.rng.uniform(0, math.tau), 34 * math.sqrt(b.rng.random())
            x, y = math.cos(a) * d, math.sin(a) * d
            b.box(M["crust"], (x, y, -6.6), (b.rng.uniform(5, 10), b.rng.uniform(4, 8), 2.0),
                  (b.rng.uniform(-.2, .2), b.rng.uniform(-.2, .2), b.rng.uniform(0, 3)))
        for _ in range(16):
            a, d = b.rng.uniform(0, math.tau), 28 * math.sqrt(b.rng.random())
            b.box(M["ash"], (math.cos(a) * d, math.sin(a) * d, -5.5),
                  (b.rng.uniform(3, 7), b.rng.uniform(2, 5), .5), (0, 0, b.rng.uniform(0, 3)))
    wood = "charred" if burnt else "post"
    for k in range(9):  # logs laid round the lip
        a = .5 + k * .62
        e = edge(a) + 3.5
        a2 = a + .5
        e2 = edge(a2) + 3.5
        if k in (3, 7):
            continue
        b.log(M[wood], (math.cos(a) * e, math.sin(a) * e, 3.0),
              (math.cos(a2) * e2, math.sin(a2) * e2, 3.0), 1.7, 9)
    # the barrel on its side, and faggots of straw to catch the spark
    bx, by = -32.0, -33.0
    b.log(M[wood], (bx - 6, by, 4.0), (bx + 6, by + 3, 4.0), 4.4, 16)
    for t in (-4.2, 3.8):
        b.log(M["iron_star"], (bx + t, by + t * .25 + 1.5, 4.0), (bx + t + .9, by + t * .25 + 1.7, 4.0), 4.65, 16)
    if not burnt:
        b.log(M["pitch"], (bx + 6, by + 3, 4.0), (bx + 6.4, by + 3.1, 4.0), 3.6, 14)
        for x, y, turn in ((36, 30, .5), (42, 22, .9), (-44, 18, 2.2)):
            for k in range(9):
                ox, oy, oz = b.rng.uniform(-1.6, 1.6), b.rng.uniform(-1.6, 1.6), b.rng.uniform(1, 4)
                b.log(M["straw_rope"], (x - math.cos(turn) * 7 + ox, y - math.sin(turn) * 7 + oy, oz),
                      (x + math.cos(turn) * 7 + ox, y + math.sin(turn) * 7 + oy, oz), .7, 6)
    rocks(b, M, [(47, -14), (-48, -8), (14, 50), (-18, 49)])
    tufts(b, M, 80, lambda x, y: math.hypot(x, y) < 52, "blade_dry" if burnt else "blade")


def pitch(b, M):
    _pit(b, M, False)


def ash(b, M):
    _pit(b, M, True)


def mine(b, M):
    """Fresh digging that gives itself away only to its own side: a low mound, planks half
    covered, two powder kegs' tops and the fuse running west to the walls."""
    def height(x, y):
        d = math.hypot(x, y * 1.1)
        return 5.0 * math.exp(-(d / 27.0) ** 4) + .7 * wave(x * 1.8, y * 1.8, 6.0)
    relief(b, M, height, ground_kind(b))
    for k in range(5):
        y = -11.0 + k * 5.0
        b.box(M["boards"], (b.rng.uniform(-2, 2), y, 5.6 + b.rng.uniform(-.2, .3)), (25.0, 4.3, 1.2),
              (0, b.rng.uniform(-.03, .03), b.rng.uniform(-.08, .08)))
    for x in (-8.0, 8.0):
        b.box(M["post"], (x, -1.0, 6.7), (2.4, 25.0, 1.2), (0, 0, .04))
    for x, y in ((17.0, 13.0), (-3.0, 21.0)):
        _B().barrel(b, M, x, y, r=5.0, h=9.0)
    fuse = [(-12.0, -2.0), (-22.0, -7.0), (-30.0, 1.0), (-38.0, -3.0), (-49.0, 4.0)]
    for (x0, y0), (x1, y1) in zip(fuse, fuse[1:]):
        for q in range(5):
            t0, t1 = q / 5, (q + 1) / 5
            b.log(M["straw_rope"], (x0 + (x1 - x0) * t0, y0 + (y1 - y0) * t0 + math.sin(t0 * math.pi) * 2,
                                    height(x0, y0) * (1 - t0) + 1.4),
                  (x0 + (x1 - x0) * t1, y0 + (y1 - y0) * t1 + math.sin(t1 * math.pi) * 2,
                   height(x0, y0) * (1 - t1) + 1.4), .75, 7)
    for _ in range(26):
        a, d = b.rng.uniform(0, math.tau), b.rng.uniform(18, 34)
        _B().ball(b, M["dug"], (math.cos(a) * d, math.sin(a) * d, 1.2), b.rng.uniform(1.0, 2.6))
    b.log(M["yew"], (24.0, -16.0, 0), (31.0, -21.0, 20.0), .9, 8)  # the spade
    b.box(M["steel"], (23.4, -15.6, 1.6), (5.0, 1.0, 6.0), (0, .3, .6))
    tufts(b, M, 110, lambda x, y: math.hypot(x, y) < 36)
    rocks(b, M, [(40, 20), (-36, 30), (8, -46)])


def crater(b, M):
    """What the mine leaves: a torn funnel, a rim of clods, splintered planks."""
    def edge(a):
        return 34.0 + 5.0 * math.sin(a * 4 + 1) + 3.0 * math.sin(a * 7 + 2)

    def height(x, y):
        d, a = math.hypot(x, y), math.atan2(y, x)
        e = edge(a)
        rim = 6.5 * math.exp(-((d - e) / 6.0) ** 2) * (1 + .3 * math.sin(a * 11))
        rays = 1.2 * max(0.0, math.sin(a * 9 + 1)) * math.exp(-((d - e - 12) / 12) ** 2)
        return rim + rays - 15.0 * max(0.0, 1 - (d / e) ** 2) + .7 * wave(x * 1.7, y * 1.7, 7.0)

    def kind(x, y, z, slope):
        d = math.hypot(x, y) / edge(math.atan2(y, x))
        t = d + b.rng.uniform(-.14, .14)
        return "crust" if t < .55 else "scorched" if t < 1.0 else "dug" if t < 1.38 else "turf"
    relief(b, M, height, kind)
    for _ in range(60):
        a, q = b.rng.uniform(0, math.tau), b.rng.uniform(.9, 1.55)
        d = edge(a) * q
        s = b.rng.uniform(.9, 3.0)
        b.box(M["dug" if q > 1.1 else "scorched"], (math.cos(a) * d, math.sin(a) * d,
                                                    height(math.cos(a) * d, math.sin(a) * d) + s * .3),
              (s * 1.5, s * 1.3, s), (b.rng.uniform(-1, 1), b.rng.uniform(-1, 1), b.rng.uniform(0, 3)))
    for x, y, a, n in ((-22, 14, 2.4, 16), (25, 10, .5, 13), (6, -30, -1.2, 15), (-30, -12, 3.4, 11)):
        b.beam(M["charred"], (x, y, 2.0), (x + math.cos(a) * n, y + math.sin(a) * n, 11.0), 2.8, 1.2)
    tufts(b, M, 50, lambda x, y: math.hypot(x, y) < 51, "blade_dry")


NAMES = [stakes, caltrops, moat, ice, pitch, ash, mine, crater]


def bake():
    import bpy  # noqa: F401  (bmesh, which bd uses, comes with it)
    from bd import build, look, paint
    from bd.stage import Stage
    makes = {f.__name__: f for f in NAMES}
    stage = Stage(1, 1, int(R * 2), int(round(R * 2 * DEPTH)), R * DEPTH, density=DENSITY,
                  samples=BHS.SAMPLES)
    stage.scene.render.threads_mode = 'FIXED'
    stage.scene.render.threads = BHS.THREADS
    M = BHS.materials()
    mat = paint.material

    def soil(name, colour, **k):
        return mat(name, colour, **{**dict(vary=0, mottle=(.72, 1.18), mottle_scale=.16, cavity=.75,
                                          cavity_reach=4.0, wear=.25, bump=.9, soft=True), **k})
    M["turf"] = soil("turf", "6f7440", mottle=(.7, 1.2))
    M["earth"] = soil("bare earth", "7d6240")
    M["dug"] = soil("dug earth", "664c31")
    M["mud"] = soil("mud", "473826", rough=.45)
    M["scorched"] = soil("scorched", "392f27")
    M["crust"] = soil("crust", "201c1a", rough=.55)
    M["ash"] = soil("trap ash", "77716a")
    M["pitch"] = soil("pitch", "2a1710", mottle=(.35, 1.9), mottle_scale=.06, cavity=0, wear=0, bump=1.0,
                      rough=.12)
    M["ditch_water"] = soil("ditch water", "1f3232", mottle=(.55, 1.5), mottle_scale=.05, cavity=.9,
                            cavity_reach=9.0, wear=0, bump=.3, rough=.07)
    M["ice"] = soil("ditch ice", "6f858d", mottle=(.7, 1.25), mottle_scale=.07, cavity=.35,
                    cavity_reach=8.0, wear=0, bump=.2, rough=.35)
    M["crack"] = mat("crack", "e4edf0", vary=0, cavity=0, wear=0)
    M["blade"] = mat("blade", "7d8c45", vary=.3, cavity=.2, wear=0)
    M["blade_dry"] = mat("blade dry", "a9985c", vary=.25, cavity=.2, wear=0)
    M["cattail"] = mat("cattail", "5b3c24", vary=.2, cavity=.2, wear=0)
    M["rock"] = mat("rock", "8d8779", vary=.2, mottle=(.8, 1.1), cavity=.5, wear=.35)
    M["post"] = mat("stake wood", "6e5236", vary=.2, grain=(.4, .4, 2.4), cavity=.55, wear=.35)
    M["cut_wood"] = mat("stake point", "d3b27a", vary=.12, cavity=.3, wear=.2)
    M["boards"] = mat("mine boards", "8a6c47", vary=.25, grain=(2.4, .4, .4), cavity=.6, wear=.35)
    M["iron_star"] = mat("iron star", "4a4c50", vary=.1, cavity=.3, wear=.8, rough=.35, metal=.7)
    b = build.Builder(seed=700 + list(makes).index(BHS.ONLY), offset=stage.cell(0))
    makes[BHS.ONLY](b, M)
    b.finish(stage.inked, soft=stage.soft)
    stage.soft.objects.link(b.ground)
    for plane in stage.catchers:  # the relief takes the shadows itself
        plane.hide_render = True
    stage.sheet.camera_and_light(stage.scene, samples=BHS.SAMPLES, sky_energy=.7)
    stage.ink(thickness=1.3, alpha=.7, color=(.09, .055, .03))
    path = Path(BHS.RAW) / f"{BHS.ONLY}.png"
    path.parent.mkdir(parents=True, exist_ok=True)
    stage.sheet.render(stage.scene, str(path))
    look.finish(path, path, contrast=1.25, saturation=1.1)


def pack():
    import numpy as np
    from PIL import Image
    for make in NAMES:
        source = Path(BHS.PACK) / f"{make.__name__}.png"
        if not source.exists():
            continue
        a = np.asarray(Image.open(source).convert("RGBA"), np.float32).copy()
        h, w = a.shape[:2]
        rng = np.random.default_rng(len(make.__name__) * 31)
        noise = np.zeros((h, w), np.float32)
        for cells, amount in ((9, .5), (19, .3), (43, .2)):
            grid = Image.fromarray((rng.random((cells, int(cells * w / h))) * 255).astype(np.uint8))
            noise += np.asarray(grid.resize((w, h), Image.BICUBIC), np.float32) / 255 * amount
        y, x = np.mgrid[0:h, 0:w]
        d = np.hypot((x + .5) / w * 2 - 1, (y + .5) / h * 2 - 1)
        cover = np.clip((1.0 - d - noise * .34) / .13, 0, 1)
        a[..., 3] *= cover * cover * (3 - 2 * cover)
        Image.fromarray(a.astype(np.uint8), "RGBA").save(OUT / source.name, optimize=True)
        print(source.name, (w, h))


if __name__ == "__main__":
    pack() if BHS.PACK else bake()
