"""Trees grown leaf by leaf for the battle camera (bake_woods.py): a trunk and limbs, then
thousands of small leaves on the limbs' ends, shaded as one soft crown (each leaf's normal
turned out of its cluster) and darker inside. Field px, x east, y north, z up; root at (0, 0).

A tree is two meshes, "bark" and "leaves"; its leaves carry their own colour (attribute "tint").
"""
import math

import numpy as np

TAU = 2 * math.pi
FINER = 2.6  # more and smaller leaves than the counts and sizes below say


class Tree:
    def __init__(self, seed):
        self.rng = np.random.default_rng(seed)
        self.tubes = []      # (points, radii)
        self.leaf_verts = []
        self.leaf_normals = []
        self.leaf_colors = []

    # --- wood ---

    def limb(self, a, b, r0, r1, bend=.1, parts=5):
        """A slightly crooked branch from a to b; returns its points."""
        a, b = np.asarray(a, float), np.asarray(b, float)
        length = np.linalg.norm(b - a)
        t = np.linspace(0, 1, parts + 1)[:, None]
        points = a + (b - a) * t
        wander = self.rng.normal(0, bend * length / parts, points.shape)
        wander[0] = wander[-1] = 0
        points = points + np.cumsum(wander, 0) * np.sin(t * math.pi)
        self.tubes.append((points, r0 + (r1 - r0) * t[:, 0]))
        return points

    def roots(self, r, count=5):
        for k in range(count):
            a = k * TAU / count + self.rng.uniform(-.4, .4)
            self.limb((math.cos(a) * r * .5, math.sin(a) * r * .5, r * 1.3),
                      (math.cos(a) * r * 2.3, math.sin(a) * r * 2.3, -.4), r * .55, r * .15, .04, 3)

    # --- leaves ---

    def spray(self, centre, radii, count, size, tones, heart, droop=0.0, long=1.35, skin=.45,
              shade=.5):
        """`count` leaves round `centre` in an ellipsoid of `radii`, denser at its skin. Their
        normals lean out of the cluster and out of the tree's `heart`."""
        rng = self.rng
        count, size = int(count * FINER), size * FINER ** -.45
        way = rng.normal(size=(count, 3))
        way /= np.linalg.norm(way, axis=1)[:, None]
        reach = rng.random(count) ** skin
        centre, radii = np.asarray(centre, float), np.asarray(radii, float)
        at = centre + way * radii * reach[:, None]
        at[:, 2] -= droop * reach * radii[2] * rng.random(count)
        out = at - np.asarray(heart, float)
        out /= np.linalg.norm(out, axis=1)[:, None] + 1e-6
        normal = way * .8 + out * .7 + rng.normal(0, .28, (count, 3))
        normal[:, 2] += .15
        normal /= np.linalg.norm(normal, axis=1)[:, None]
        tone = np.asarray(tones)[rng.integers(0, len(tones), count)]
        deep = (1 - shade) + shade * np.clip(reach * .6 + (way[:, 2] * reach + 1) * .3, 0, 1)
        self.leaves(at, normal, size, long, tone * (deep * rng.uniform(.82, 1.18, count))[:, None])

    def leaves(self, at, normal, size, long, color, along=None):
        """Little diamonds at `at`, facing roughly `normal` (or lying along `along`)."""
        rng, count = self.rng, len(at)
        face = normal + rng.normal(0, .55, (count, 3))
        face /= np.linalg.norm(face, axis=1)[:, None]
        if along is None:
            along = rng.normal(size=(count, 3))
        u = along - face * np.sum(along * face, 1)[:, None]
        u /= np.linalg.norm(u, axis=1)[:, None] + 1e-6
        v = np.cross(face, u)
        s = (size * rng.uniform(.7, 1.25, count))[:, None]
        corners = np.stack([at - u * s * long, at - v * s * .6 - u * s * .1, at + u * s * long,
                            at + v * s * .6 - u * s * .1], 1)
        self.leaf_verts.append(corners.reshape(-1, 3))
        self.leaf_normals.append(np.repeat(normal, 4, 0))
        self.leaf_colors.append(np.repeat(np.clip(color, 0, 1), 4, 0))

    # --- meshes ---

    def meshes(self, name, bark, leaf, lift):
        """The Blender meshes [bark, leaves]; heights scaled by `lift`."""
        import bpy
        made = []
        verts, faces = [], []
        sides = 8
        for points, radii in self.tubes:
            base = len(verts)
            whole = points[-1] - points[0]
            across = (0.0, 1.0, .01) if abs(whole[2]) > .75 * np.linalg.norm(whole) else (0.0, 0.0, 1.0)
            for i, (p, r) in enumerate(zip(points, radii)):
                d = points[min(i + 1, len(points) - 1)] - points[max(i - 1, 0)]
                d = d / (np.linalg.norm(d) + 1e-6)
                side = np.cross(d, across)
                side /= np.linalg.norm(side) + 1e-6
                other = np.cross(d, side)
                for k in range(sides):
                    a = k * TAU / sides
                    q = p + (side * math.cos(a) + other * math.sin(a)) * r
                    verts.append((q[0], q[1], q[2] * lift))
                if i:
                    for k in range(sides):
                        n = (k + 1) % sides
                        faces.append((base + (i - 1) * sides + k, base + (i - 1) * sides + n,
                                      base + i * sides + n, base + i * sides + k))
        mesh = bpy.data.meshes.new(name + " bark")
        mesh.from_pydata(verts, [], faces)
        mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))
        mesh.materials.append(bark)
        made.append(mesh)
        if self.leaf_verts:
            v = np.concatenate(self.leaf_verts)
            v[:, 2] *= lift
            n = np.concatenate(self.leaf_normals)
            c = np.concatenate(self.leaf_colors)
            count = len(v) // 4
            mesh = bpy.data.meshes.new(name + " leaves")
            mesh.from_pydata(v.tolist(), [], np.arange(count * 4).reshape(-1, 4).tolist())
            layer = mesh.attributes.new("tint", 'FLOAT_COLOR', 'POINT')
            layer.data.foreach_set("color", np.dstack([*c.T, np.ones(len(c))]).astype("f4").ravel())
            mesh.polygons.foreach_set("use_smooth", [True] * count)
            mesh.normals_split_custom_set_from_vertices(n.tolist())
            mesh.materials.append(leaf)
            made.append(mesh)
        return made


def tones(*colours):
    """sRGB hex colours as linear triples."""
    out = []
    for text in colours:
        rgb = [int(text[i:i + 2], 16) / 255 for i in (0, 2, 4)]
        out.append([((x + .055) / 1.055) ** 2.4 if x > .04045 else x / 12.92 for x in rgb])
    return out


OAK = tones("6d7734", "5f6b2d", "7c843a", "55602c", "667a38")
BEECH = tones("748639", "647833", "869145", "5c6d30")
BIRCH = tones("8c9f4c", "7b9145", "9cac58", "6d843d")
ASPEN = tones("6c8245", "5d7540", "7d9150")
SPRUCE = tones("3b4f2c", "324526", "4a5f33", "415630")
SCOTS = tones("566837", "4a5c31", "657a40")
WILLOW = tones("8a9a55", "798b4b", "99a864")
GOLD = tones("b8862f", "a8742a", "c99a3c", "8f7a33", "96602a")
COPPER = tones("93592f", "7d4a2a", "a66e3c", "74592f")
YELLOW = tones("cfa63c", "bd9234", "dab854", "a3913e")
SNOW = tones("dfe5ea", "cfd8df", "eef2f4")


def _crown(tree, base, clusters, count, size, palette, heart, thick, skin=.45, shade=.5):
    """Limbs from the trunk top `base` to every cluster (x, y, z, r) and leaves on them."""
    for x, y, z, r in clusters:
        start = np.asarray(base) * (.72 + .28 * tree.rng.random())
        tree.limb(start, (x, y, z), thick, thick * .3, .12, 4)
        n = int(count * (r / 12.0) ** 2)
        tree.spray((x, y, z), (r, r * .95, r * .72), n, size, palette, heart, skin=skin, shade=shade)
        for _ in range(3):  # ragged sprigs, so the crown is no stack of balls
            way = tree.rng.normal(size=3)
            way[2] = abs(way[2]) * .6
            way /= np.linalg.norm(way)
            tree.spray(np.asarray((x, y, z)) + way * r * .85, (r * .4, r * .4, r * .32), n // 7, size,
                       palette, heart, skin=.6, shade=shade * .6)


def _dome(tree, count, width, depth, low, high, r):
    """Cluster places over a dome: ring by ring, jittered."""
    rng = tree.rng
    places = []
    while len(places) < count:
        u, h = rng.uniform(0, TAU), rng.random()
        span = math.sin(math.acos(min(1, abs(h * 1.5 - .5)))) if h > .33 else .82 + h * .5
        reach = span * rng.uniform(.45, 1.0)
        spot = (math.cos(u) * width * reach, math.sin(u) * depth * reach, low + (high - low) * h)
        size = rng.uniform(*r)
        if all(math.dist(spot, p[:3]) > (size + p[3]) * .52 for p in places) or rng.random() < .01:
            places.append((*spot, size))
    return places


def oak(seed, palette=OAK, leaf=1.75, wide=1.0):
    t = Tree(seed)
    lean = t.rng.uniform(-4, 4)
    top = t.limb((0, 0, 0), (lean, 0, 32), 4.6, 3.2, .05)[-1]
    t.roots(4.0)
    places = _dome(t, 17, 34 * wide, 30 * wide, 34, 82, (10.5, 16.0))
    places += [(lean + t.rng.uniform(-9, 9), t.rng.uniform(-9, 9), z, 12.0) for z in (44, 56, 66)]
    _crown(t, top, places, 400, leaf, palette, (lean, 0, 48), 1.9)
    return t


def beech(seed, palette=BEECH):
    t = Tree(seed)
    top = t.limb((0, 0, 0), (0, 0, 36), 3.8, 2.8, .03)[-1]
    t.roots(3.2, 4)
    places = _dome(t, 20, 27, 25, 30, 92, (9.0, 13.5))
    places += [(t.rng.uniform(-7, 7), t.rng.uniform(-7, 7), z, 11.0) for z in (42, 56, 70)]
    _crown(t, top, places, 420, 1.5, palette, (0, 0, 56), 1.5)
    return t


def poplar(seed, palette=ASPEN):
    t = Tree(seed)
    t.limb((0, 0, 0), (0, 0, 104), 3.0, .6, .02, 8)
    for k in range(17):
        h = 16 + k * 5.4
        span = 10.5 * math.sin(math.pi * min(1, (k + 2.2) / 19.5)) ** .7
        a = k * 2.4 + t.rng.uniform(-.4, .4)
        spot = (math.cos(a) * span * .45, math.sin(a) * span * .45, h + 6)
        t.limb((0, 0, h - 7), spot, .8, .3, .1, 3)
        t.spray(spot, (span * .85, span * .8, 9.0), 300, 1.45, palette, (0, 0, h), long=1.5)
    return t


def birch(seed, palette=BIRCH):
    t = Tree(seed)
    for lean, scale in ((0.0, 1.0), (t.rng.uniform(5, 9) * t.rng.choice([-1, 1]), .78)):
        top = t.limb((lean * .3, 0, 0), (lean * 1.6, 0, 82 * scale), 2.2 * scale, .5, .04, 8)
        for k in range(15):
            p = top[2 + min(6, int(k * 7 / 15))]
            a = k * 2.399 + t.rng.uniform(-.3, .3)
            reach = (17 - 9 * k / 15) * scale * t.rng.uniform(.7, 1.1)
            end = (p[0] + math.cos(a) * reach, p[1] + math.sin(a) * reach * .9,
                   p[2] + 12 * scale + t.rng.uniform(-3, 5))
            t.limb(p, end, .7, .2, .12, 3)
            t.spray(end, (7.0 * scale, 6.5 * scale, 7.5 * scale), 150, 1.2, palette,
                    (p[0], 0, 60), droop=1.4, skin=.7, shade=.35)
    return t


def spruce(seed, palette=SPRUCE, snow=None, tall=1.0):
    t = Tree(seed)
    high = 104 * tall
    t.limb((0, 0, 0), (0, 0, high), 3.0, .4, .01, 6)
    rng = t.rng
    tiers = 19
    for k in range(tiers):
        f = k / (tiers - 1)
        h = 9 + (high - 13) * f
        reach = (25 * (1 - f) ** .82 + 1.6) * tall ** .5
        arms = 13 if f < .6 else 9
        turn = rng.uniform(0, TAU)
        for i in range(arms):
            a = turn + i * TAU / arms + rng.uniform(-.17, .17)
            length = reach * rng.uniform(.74, 1.12)
            n = max(16, int(9.5 * length))
            along = np.sort(rng.random(n) ** .8)
            side = rng.normal(0, 1, n) * (.9 + length * .11 * (1 - along))
            drop = .30 + .20 * (1 - f)
            d = np.array([math.cos(a), math.sin(a), 0.0])
            s = np.array([-math.sin(a), math.cos(a), 0.0])
            z = h - drop * length * along ** 1.2 + 1.6 * along ** 3 * length * .14
            at = d * (along * length)[:, None] + s * side[:, None]
            at[:, 2] = z - np.abs(side) * .5 + rng.normal(0, .35, n)
            normal = d * .75 + np.array([0, 0, .75]) + rng.normal(0, .2, (n, 3))
            normal /= np.linalg.norm(normal, axis=1)[:, None]
            tone = np.asarray(palette)[rng.integers(0, len(palette), n)]
            light = (.42 + .72 * along) * rng.uniform(.8, 1.2, n)
            color = tone * light[:, None]
            if snow is not None:
                white = rng.random(n) < .30 + .5 * along
                fresh = np.asarray(snow)[rng.integers(0, len(snow), n)]
                color = np.where(white[:, None], fresh * rng.uniform(.8, 1, n)[:, None], color)
            lying = d * 1.0 + s * (np.sign(side) * .8)[:, None] + np.array([0, 0, -.45])
            t.leaves(at, normal, .95, 1.9, color, lying)
    return t


def scots(seed, palette=SCOTS):
    """A Scots pine: a tall bare red stem, a flat-topped crown in a few clouds."""
    t = Tree(seed)
    lean = t.rng.uniform(-6, 6)
    stem = t.limb((0, 0, 0), (lean, 0, 90), 3.0, 1.2, .035, 8)
    t.roots(2.4, 4)
    for k in range(15):
        p = stem[4 + k % 5]
        a = k * 2.4 + t.rng.uniform(-.4, .4)
        reach = t.rng.uniform(9, 22) * (1.1 - .1 * (k % 5))
        end = (p[0] + math.cos(a) * reach, p[1] + math.sin(a) * reach * .85,
               p[2] + 8 + t.rng.uniform(-3, 7))
        t.limb(p, end, 1.0, .35, .14, 4)
        for _ in range(3):
            r = t.rng.uniform(5.5, 9)
            at = np.asarray(end) + t.rng.normal(0, 1, 3) * (4.5, 4.0, 2.0)
            t.spray(at, (r, r * .9, r * .5), 170, 1.2, palette, (lean, 0, 60), long=1.9, shade=.6)
    for _ in range(4):
        at = stem[-1] + t.rng.normal(0, 1, 3) * (4, 4, 1.5) + (0, 0, 3)
        t.spray(at, (8, 7.5, 4.5), 200, 1.2, palette, (lean, 0, 60), long=1.9)
    return t


def willow(seed, palette=WILLOW):
    t = Tree(seed)
    top = t.limb((0, 0, 0), (3, 0, 26), 5.0, 3.6, .06)[-1]
    t.roots(4.2)
    rng = t.rng
    heart = (3, 0, 48)
    for x, y, z, r in _dome(t, 11, 20, 18, 46, 66, (9, 13)):
        t.limb(top, (x, y, z), 1.7, .5, .12, 4)
        t.spray((x, y, z), (r, r, r * .6), 260, 1.3, palette, heart, long=1.9)
    for k in range(120):  # the hanging withies
        a = rng.uniform(0, TAU)
        reach = rng.uniform(15, 32)
        x, y = 3 + math.cos(a) * reach, math.sin(a) * reach * .9
        z0 = 66 - (reach / 32) ** 2 * 18 + rng.uniform(-3, 3)
        length = rng.uniform(22, 46) * (reach / 32) ** .5
        n = int(length * 1.5)
        f = np.sort(rng.random(n))
        at = np.stack([x + math.cos(a) * 3 * f + rng.normal(0, .8, n),
                       y + math.sin(a) * 3 * f + rng.normal(0, .8, n), z0 - f * length], 1)
        at[:, 2] = np.maximum(at[:, 2], 5 + np.maximum(0, -at[:, 1]) * 1.1)
        normal = np.tile((math.cos(a), math.sin(a), .35), (n, 1)) + rng.normal(0, .2, (n, 3))
        tone = np.asarray(palette)[rng.integers(0, len(palette), n)]
        t.leaves(at, normal, 1.15, 2.1, tone * rng.uniform(.62, 1.15, n)[:, None],
                 np.tile((0.0, 0.0, 1.0), (n, 1)) + rng.normal(0, .25, (n, 3)))
    return t


def bare(seed, tall=1.0):
    """A dead tree: limbs forking down to twigs."""
    t = Tree(seed)
    t.roots(3.2, 4)

    def grow(a, way, length, r, depth):
        way = np.asarray(way, float)
        way /= np.linalg.norm(way)
        end = t.limb(a, np.asarray(a) + way * length, r, r * .62, .1, 4)[-1]
        if depth == 0:
            return
        for _ in range(int(t.rng.integers(2, 4))):
            turn = way + t.rng.normal(0, .52, 3)
            turn[2] = max(turn[2], .12)
            grow(end, turn, length * t.rng.uniform(.6, .82), r * .6, depth - 1)
    grow((0, 0, 0), (t.rng.uniform(-.1, .1), 0, 1), 30 * tall, 3.7, 5)
    return t


def thicket(seed, palette=OAK, r=11.0, flowers=None):
    """A bush of the undergrowth."""
    t = Tree(seed)
    for _ in range(4):
        x, y = t.rng.uniform(-r * .6, r * .6), t.rng.uniform(-r * .4, r * .4)
        size = r * t.rng.uniform(.55, .8)
        t.limb((x * .3, y * .3, 0), (x, y, size * .8), .6, .2)
        t.spray((x, y, size * .75), (size, size * .9, size * .75), 230, 1.35, palette, (0, 0, 0),
                shade=.55)
        if flowers is not None:
            t.spray((x, y, size * .85), (size, size * .9, size * .75), 34, 1.0, flowers, (0, 0, 0),
                    long=1.0, skin=.12, shade=.1)
    return t


KINDS = {
    "oak": [lambda: oak(1), lambda: oak(12, wide=1.1), lambda: oak(23)],
    "oak_autumn": [lambda: oak(31, GOLD), lambda: oak(36, COPPER, wide=1.05)],
    "beech": [lambda: beech(4), lambda: beech(8)],
    "beech_autumn": [lambda: beech(5, COPPER), lambda: beech(9, GOLD)],
    "poplar": [lambda: poplar(2), lambda: poplar(3)],
    "pine": [lambda: spruce(2), lambda: spruce(6, tall=.82), lambda: spruce(9, tall=1.12)],
    "scots": [lambda: scots(3), lambda: scots(7)],
    "pine_snow": [lambda: spruce(4, snow=SNOW), lambda: spruce(5, snow=SNOW, tall=.85)],
    "birch": [lambda: birch(3), lambda: birch(6)],
    "birch_autumn": [lambda: birch(7, YELLOW), lambda: birch(10, YELLOW)],
    "willow": [lambda: willow(2)],
    "dead": [lambda: bare(5), lambda: bare(11, .85)],
    "charred": [lambda: bare(7, .9), lambda: bare(13, .8)],
}
BARKS = {"birch": "d5d0c0", "birch_autumn": "d5d0c0", "scots": "8a5f45", "charred": "26211e",
         "dead": "80766a", "beech": "817c70", "beech_autumn": "817c70", "willow": "6c5d48",
         "poplar": "776f5c"}
BARK = "5f4d3a"
