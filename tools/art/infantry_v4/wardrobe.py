"""Bodies, clothes and gear. Forms are oversized on purpose: a face is 14 px wide in the atlas."""

from math import cos, pi, radians, sin, tau

import numpy as np
from mathutils import Matrix, Vector as V

from clay import ball, box, grid_faces, join, loft, material, mirrored, moved, reshape, slab, spline, thing, tube
from figure import SIDES

FRONT = -pi / 2


def paints():
    m = material
    return {
        "skin": m("Skin", (0.40, 0.150, 0.062), 0.65, 0.20, crease=0.38, grain=0.05, tint=(1.0, 0.62, 0.5)),
        "shade": m("Eye shadow", (0.085, 0.040, 0.025), 0.9, 0.0),
        "hair": m("Dark hair", (0.085, 0.040, 0.020), 0.8, 0.15, crease=0.3, grain=0.35, scale=70),
        "steel": m("Browned steel", (0.168, 0.124, 0.100), 0.36, 0.85, crease=0.14, grain=0.10, sheen=(1.0, 0.86, 0.74)),
        "plate": m("Polished steel", (0.300, 0.262, 0.235), 0.22, 1.0, crease=0.12, grain=0.05, sheen=(1.0, 0.92, 0.82)),
        "dark": m("Blued steel", (0.062, 0.072, 0.088), 0.30, 0.9, crease=0.15),
        "blade": m("Blade", (0.130, 0.150, 0.180), 0.30, 0.9, crease=0.5, grain=0.04),
        "brass": m("Brass", (0.52, 0.29, 0.085), 0.35, 0.7, crease=0.2),
        "cloth": m("Dyed cloth", (0.37, 0.37, 0.37), 0.95, 0.05, "r", crease=0.08, grain=0.05, nap=True),
        "cloth2": m("Second cloth", (0.37, 0.37, 0.37), 0.95, 0.05, "b", crease=0.08, grain=0.05, nap=True),
        "trim": m("Trim", (0.20, 0.20, 0.20), 0.34, 0.8, "g", crease=0.16, grain=0.10),
        "cream": m("Linen", (0.56, 0.41, 0.24), 0.95, 0.05, crease=0.18, grain=0.05),
        "leather": m("Leather", (0.215, 0.078, 0.027), 0.55, 0.4, crease=0.10, grain=0.10),
        "belt": m("Dark leather", (0.085, 0.036, 0.018), 0.55, 0.4, crease=0.2, grain=0.15),
        "boot": m("Boots", (0.165, 0.072, 0.030), 0.65, 0.3, crease=0.12, grain=0.18),
        "hose": m("Hose", (0.115, 0.098, 0.078), 0.95, 0.05, crease=0.15, grain=0.08),
        "wood": m("Wood", (0.60, 0.30, 0.10), 0.6, 0.3, crease=0.3, grain=0.12),
        "haft": m("Dark wood", (0.17, 0.075, 0.032), 0.65, 0.25, crease=0.3, grain=0.15),
        "string": m("Bowstring", (0.62, 0.55, 0.42), 0.9, 0.0, crease=0.8, grain=0),
        "feather": m("Feathers", (0.70, 0.68, 0.62), 0.9, 0.0, crease=0.3, grain=0.05),
    }


class Soldier:
    """Parts either ride a frame or are rebuilt from the joints on every pose."""

    def __init__(self, view):
        self.view, self.p = view, paints()
        self.rigid, self.live = [], []

    @property
    def objects(self):
        return [o for o, _ in self.rigid] + [o for o, _ in self.live]

    def add(self, frame, name, part, paint, **kw):
        self.rigid.append((thing(name, part, self.p[paint], **kw), frame))

    def flow(self, name, build, paint, rest, **kw):
        self.live.append((thing(name, build(rest), self.p[paint], **kw), build))

    def parti(self, name, paint, stripe):
        """Second paint on the faces of a skirt for which stripe(angle step) is true."""
        for obj, _ in self.live:
            if obj.name.startswith(name):
                obj.data.materials.append(self.p[paint])
                for f in obj.data.polygons:
                    f.material_index = int(stripe(f.index))

    def pose(self, j):
        for obj, frame in self.rigid:
            obj.matrix_world = frame(j) if callable(frame) else j[frame]
        for obj, build in self.live:
            reshape(obj, build(j))


# --- head -----------------------------------------------------------------


def face(s, beard="full", brows=True):
    """Heavy brow, wedge nose and a dark beard: three marks that survive the reduction."""
    s.add("head", "Skull", join(
        ball((0, 0.012, 0.195), (0.120, 0.132, 0.145)),
        ball((0, -0.040, 0.105), (0.100, 0.100, 0.085)),
        mirrored(ball((0.058, -0.098, 0.135), (0.044, 0.036, 0.036))),
        ball((0, -0.090, 0.050), (0.055, 0.048, 0.040)),
        ball((0, -0.105, 0.205), (0.092, 0.040, 0.030)),
        mirrored(ball((0.124, 0.010, 0.160), (0.020, 0.030, 0.040))),
        tube([(0, 0.015, -0.06), (0, 0.0, 0.10)], [0.080, 0.075]),
        ball((0, -0.142, 0.172), (0.022, 0.026, 0.045)),
        ball((0, -0.168, 0.138), (0.031, 0.034, 0.025)),
    ), "skin", voxel=0.008, soft=3, sharp=0)
    s.add("head", "Eye sockets", mirrored(ball((0.043, -0.128, 0.172), (0.016, 0.015, 0.009))), "shade")
    if brows:
        s.add("head", "Brows", mirrored(tube(
            [(0.014, -0.146, 0.200), (0.048, -0.146, 0.214), (0.086, -0.115, 0.204)], [0.005, 0.008, 0.005]
        )), "hair", voxel=0.004)
    if beard == "full":
        s.add("head", "Beard", join(
            ball((0, -0.112, 0.036), (0.066, 0.056, 0.050)),
            ball((0, -0.128, 0.005), (0.040, 0.036, 0.036)),
            mirrored(ball((0.070, -0.066, 0.066), (0.040, 0.056, 0.046))),
            mirrored(ball((0.108, -0.016, 0.110), (0.018, 0.034, 0.055))),
            mirrored(tube([(0.004, -0.166, 0.108), (0.040, -0.146, 0.098), (0.068, -0.112, 0.068)],
                          [0.018, 0.017, 0.012])),
        ), "hair", voxel=0.008, soft=1, sharp=0)
    elif beard == "short":
        s.add("head", "Beard", join(
            ball((0, -0.116, 0.036), (0.040, 0.036, 0.034)),
            mirrored(tube([(0.004, -0.160, 0.108), (0.036, -0.142, 0.100), (0.052, -0.120, 0.074)],
                          [0.012, 0.012, 0.008])),
        ), "hair", voxel=0.006, soft=1, sharp=0)


def burgonet(s):
    """Swordsman's helmet: a round skull with a comb, a peak, cheek plates and a flared nape."""
    def skull(t, a):
        return 1 + 0.02 * max(0.0, 1 - abs(((a - FRONT + pi) % tau) - pi) / 0.12)
    s.add("helm", "Skull plate", loft(
        [(0, 0.012, 0.205, 0.156, 0.172), (0, 0.012, 0.265, 0.157, 0.172), (0, 0.012, 0.330, 0.130, 0.145),
         (0, 0.014, 0.380, 0.070, 0.085), (0, 0.016, 0.398, 0.012, 0.016)], skull), "steel")
    comb = [(0, -0.150, 0.275), (0, -0.110, 0.362), (0, 0.01, 0.412), (0, 0.115, 0.370), (0, 0.176, 0.270)]
    s.add("helm", "Comb", tube(comb, [0.014, 0.020, 0.022, 0.020, 0.013]), "trim")
    band = [(0.163 * cos(a), 0.012 + 0.178 * sin(a), 0.246) for a in np.linspace(0, tau, 40)]
    s.add("helm", "Brow band", tube(band, [0.013], n=8, rows=80), "trim")
    s.add("helm", "Peak", loft([(0, -0.012, 0.232, 0.158, 0.165), (0, -0.040, 0.214, 0.180, 0.200)],
                               arc=(-165, -15), rows=5), "steel", solid=0.012)
    s.add("helm", "Nape", loft([(0, 0.012, 0.225, 0.158, 0.174), (0, 0.020, 0.130, 0.158, 0.172),
                                (0, 0.045, 0.060, 0.186, 0.205)], arc=(-8, 188), rows=12), "steel", solid=0.012)
    s.add("helm", "Cheeks", mirrored(loft([(0, 0.0, 0.215, 0.155, 0.166), (0, -0.004, 0.130, 0.174, 0.150),
                                           (0, -0.010, 0.060, 0.120, 0.125)], arc=(-42, 2), rows=10, n=12)),
          "steel", solid=0.011)
    s.add("helm", "Rivets", mirrored(join(*(ball((0.166 * cos(a), 0.012 + 0.182 * sin(a), 0.236), 0.010, 8)
                                            for a in (-0.9, -0.3, 0.4, 1.0)))), "brass")


def kettle(s):
    """Sapper's iron hat: a tall skull and a brim wide enough to read at any zoom."""
    s.add("helm", "Skull plate", loft(
        [(0, 0.008, 0.222, 0.155, 0.168), (0, 0.008, 0.290, 0.150, 0.163), (0, 0.010, 0.345, 0.112, 0.124),
         (0, 0.012, 0.388, 0.052, 0.058), (0, 0.012, 0.408, 0.008, 0.008)]), "steel")
    s.add("helm", "Brim", loft([(0, 0.006, 0.244, 0.152, 0.165), (0, 0.004, 0.226, 0.200, 0.214),
                                (0, 0.002, 0.196, 0.238, 0.252)], caps=False, rows=10), "steel", solid=0.013)
    rim = [(0.240 * cos(a), 0.002 + 0.254 * sin(a), 0.198) for a in np.linspace(0, tau, 40)]
    s.add("helm", "Rolled rim", tube(rim, [0.013], n=8, rows=80), "trim")
    comb = [(0, -0.160, 0.255), (0, -0.112, 0.352), (0, 0.012, 0.415), (0, 0.126, 0.352), (0, 0.176, 0.255)]
    s.add("helm", "Ridge", tube(comb, [0.009, 0.013, 0.015, 0.013, 0.009]), "trim")
    s.add("helm", "Chin strap", mirrored(tube([(0.128, -0.02, 0.22), (0.118, -0.052, 0.10), (0.05, -0.115, 0.018)],
                                              [0.010, 0.010])), "belt")


def hood(s):
    """Open cowl with a peak and a long tail, over a ragged, folded shoulder cape."""
    s.add("head", "Fringe", ball((0, -0.075, 0.262), (0.096, 0.064, 0.046)), "hair")
    # Each hoop runs from the edge over one temple, around the back, to the other temple.
    hoops = [
        # (front y, height at the front, half width, back y, height at the back)
        (-0.085, -0.045, 0.172, 0.190, -0.050),
        (-0.070, 0.040, 0.170, 0.196, 0.040),
        (-0.072, 0.130, 0.174, 0.202, 0.130),
        (-0.092, 0.210, 0.166, 0.208, 0.205),
        (-0.128, 0.272, 0.128, 0.206, 0.262),
        (-0.160, 0.318, 0.070, 0.190, 0.300),
        (-0.170, 0.340, 0.004, 0.170, 0.318),
    ]
    rows, n = 26, 56
    k, pts = spline(hoops, rows), []
    for j, (fy, fz, w, by, bz) in enumerate(k):
        t = j / (rows - 1)
        for i in range(n):
            u = i / (n - 1)
            c = -cos(pi * u)
            back = sin(pi * u)
            fold = 1 + (0.040 * sin(20 * t + 3 * c) + 0.022 * sin(5 * pi * u + 4 * t)) * back
            x = w * (abs(c) ** 0.55) * (1 if c > 0 else -1) * fold * (0.86 + 0.14 * back)
            pts.append((x, fy + (by - fy) * back**0.9 * fold, fz + (bz - fz) * back))
    s.add("helm", "Cowl", (pts, grid_faces(rows, n, False, False)), "cloth", solid=0.018, sharp=0)
    edge_line = [pts[j * n + n - 1] for j in range(rows)] + [pts[j * n] for j in reversed(range(rows))]
    s.add("helm", "Cowl hem", tube(edge_line, [0.022], n=10, rows=80), "trim")
    s.add("helm", "Tail", tube([(0, 0.080, 0.262), (0, 0.185, 0.262), (0.01, 0.268, 0.190), (0.02, 0.292, 0.080), (0.02, 0.280, -0.010)],
                               [0.080, 0.078, 0.054, 0.032, 0.010], lambda t, a: 1 + 0.10 * sin(4 * a + 9 * t)), "cloth")
    s.add("helm", "Cowl dark", ball((0, 0.075, 0.130), (0.118, 0.085, 0.120)), "shade")

    def cape(t, a):
        # Narrower than the shoulders: the sleeves come out whole, never in patches.
        return 1 + 0.030 * (1 - t) * sin(9 * a) + 0.085 * abs(sin(3.4 * pi * t + 0.7 * sin(2 * a))) * (0.3 + 0.7 * t)
    s.add("chest", "Cape", loft([(0, 0.000, 0.262, 0.285, 0.250), (0, 0.002, 0.340, 0.290, 0.240),
                                 (0, 0.004, 0.420, 0.285, 0.215), (0, 0.006, 0.470, 0.225, 0.188),
                                 (0, 0.004, 0.530, 0.180, 0.172)], cape, n=90, rows=40, caps=False), "cloth", solid=0.016)
    ring = [(0.196 * cos(a), 0.000 + 0.196 * sin(a) - 0.012, 0.490 - 0.030 * -sin(a)) for a in np.linspace(0, tau, 30)]
    s.add("chest", "Rolled collar", tube(ring, [0.036], lambda t, a: 1 + 0.16 * sin(3 * a + 34 * t), rows=90), "cloth")


# --- trunk ----------------------------------------------------------------

TRUNK = [(0, 0.000, -0.030, 0.205, 0.155), (0, 0.000, 0.080, 0.212, 0.162), (0, 0.000, 0.210, 0.250, 0.186),
         (0, 0.004, 0.330, 0.262, 0.184), (0, 0.006, 0.420, 0.205, 0.150), (0, 0.004, 0.470, 0.100, 0.105)]


def grown(rings, d, dy=0.0):
    return [(x, y + dy, z, a + d, b + d) for x, y, z, a, b in rings]


def trunk(s, paint, d=0.0, mod=None, arc=None, name="Trunk", **kw):
    s.add("chest", name, loft(grown(TRUNK, d), mod, arc=arc, n=72, rows=34), paint, **kw)


def edge(rings, angle, z0, z1, r, lift=0.004):
    """A cord along the edge of an open coat."""
    k = spline(rings, 40)
    a = radians(angle)
    pts = [(x + (rx + lift) * cos(a), y + (ry + lift) * sin(a), z) for x, y, z, rx, ry in k if z0 <= z <= z1]
    return tube(pts[:: max(1, len(pts) // 9)], [r], n=8)


def belt(s, z=0.0, d=0.030, high=0.050, paint="belt"):
    x, y, _, rx, ry = TRUNK[0]
    band = [(0, 0, z - high / 2, rx + d, ry + d), (0, 0, z - high / 2 + 0.004, rx + d + 0.010, ry + d + 0.010),
            (0, 0, z + high / 2 - 0.004, rx + d + 0.010, ry + d + 0.010), (0, 0, z + high / 2, rx + d, ry + d)]
    s.add("chest", "Belt", loft(band, rows=6, caps=False), paint, solid=0.008)
    f = -(ry + d + 0.022)
    s.add("chest", "Buckle", join(box((-0.026, f, z), (0.013, 0.016, 0.066)), box((0.026, f, z), (0.013, 0.016, 0.066)),
                                  box((0, f, z + 0.027), (0.06, 0.016, 0.013)), box((0, f, z - 0.027), (0.06, 0.016, 0.013))),
          "brass", bevel=0.003)


def skirt(s, rest, name, paint, top, hem, flare=1.0, pleats=16, depth=0.075, arc=None, off=0.0, ragged=0.0, **kw):
    """Pleated tails that hang from the waist and give way to the knees."""

    def build(j):
        back = j["pelvis"].inverted()
        knees = [back @ j["knee" + s_] for s_ in SIDES]
        ahead = max(0.0, max(-k.y for k in knees) - 0.06)
        behind = max(0.0, max(k.y for k in knees) + 0.04)
        wide = max(0.0, max(abs(k.x) for k in knees) - 0.15)
        shift = (behind - ahead) * 0.42
        rx, ry = 0.310 * flare + wide * 0.7 + off, 0.232 * flare + (ahead + behind) * 0.42 + off
        drop = top - hem
        rings = [(0, 0, top, 0.214 + off, 0.166 + off), (0, shift * 0.25, top - drop * 0.30, 0.255 + off, 0.200 + off),
                 (0, shift * 0.65, top - drop * 0.65, 0.255 + (rx - 0.255) * 0.62, 0.200 + (ry - 0.200) * 0.62),
                 (0, shift, hem, rx, ry)]

        def pleat(t, a):
            wave = cos(pleats * a)
            return 1 + depth * t * (abs(wave) ** 0.6 * (1 if wave > 0 else -1)) + 0.012 * sin(3 * a + 1) * t

        pts, faces = loft(rings, pleat, n=pleats * 8 if arc is None else 60, rows=14, arc=arc, caps=False)
        if ragged:
            n = pleats * 8
            pts = [(x, y, z + ragged * (i // n) / 13 * (0.5 + 0.5 * cos(pleats * tau * (i % n) / n + pi)))
                   for i, (x, y, z) in enumerate(pts)]
        return moved((pts, faces), j["pelvis"])

    s.flow(name, build, paint, rest, solid=0.012, **kw)
    return build


def hem(s, rest, build, paint, row, count, r=0.014):
    """A cord along the lowest row of a skirt."""

    def cord(j):
        pts, _ = build(j)
        line = pts[row * count : (row + 1) * count]
        line.append(line[0])
        return tube(line, [r], n=6, rows=count)

    s.flow("Hem", cord, paint, rest)


# --- limbs ----------------------------------------------------------------


def sleeve(s, rest, paint, puff=0.096, wrist=0.070, folds=0.055, to=1.0, bands=0):
    for side, d in SIDES.items():
        def build(j, side=side, d=d):
            a, b, c = j["shoulder" + side], j["elbow" + side], j["wrist" + side]
            chest = j["chest"].to_3x3()
            inside = a + chest @ V((-d * 0.055, 0, 0.012))
            c = b + (c - b) * to
            path = [inside, a + (b - a) * 0.10 + chest @ V((d * 0.012, 0, 0.012)), a + (b - a) * 0.60, b, b + (c - b) * 0.5, c]

            def crumple(t, a_):
                if bands:
                    return 1 + 0.085 * cos(9 * a_) * sin(pi * min(1, t * 1.02)) + 0.05 * abs(sin(bands * pi * t))
                return 1 + folds * (sin(19 * t + 1.6 * sin(a_ + d)) * 0.8 + 0.5 * sin(4 * a_ + 11 * t))

            return tube(path, [puff * 0.72, puff, puff * 1.02, puff * 0.86, (puff * 0.86 + wrist) / 2, wrist],
                        crumple, n=54 if bands else 28, rows=34)
        s.flow("Sleeve " + side, build, paint, rest)


def cuff(s, rest, paint, r0, r1, start=0.12, name="Cuff", elbow=0.0, flutes=0):
    for side in SIDES:
        def build(j, side=side):
            a, b = j["elbow" + side], j["wrist" + side]
            d = b - a
            path = [a + d * start, a + d * (start + 0.35), a + d * 0.98]
            return tube(path, [r0, (r0 + r1) * 0.53, r1], (lambda t, q: 1 + 0.05 * cos(flutes * q)) if flutes else None)
        s.flow(f"{name} {side}", build, paint, rest)
        if elbow:
            def cop(j, side=side):
                a, b, c = j["shoulder" + side], j["elbow" + side], j["wrist" + side]
                out = (b - (a + c) / 2).normalized()
                return ball(tuple(b + out * 0.018), (elbow, elbow, elbow * 0.92))
            s.flow(f"Elbow {side}", cop, paint, rest)


def ring(s, rest, at, r, name="Cuff band"):
    """A metal band around the forearm, at a share of its length."""
    for side in SIDES:
        def build(j, side=side):
            a, b = j["elbow" + side], j["wrist" + side]
            return tube([a + (b - a) * (at - 0.055), a + (b - a) * (at + 0.055)], [r, r], n=20, rows=4)
        s.flow(f"{name} {side}", build, "trim", rest)


def hands(s, paint):
    for side, d in SIDES.items():
        fist = join(ball((0, -0.004, 0), (0.044, 0.050, 0.050)), box((0, 0.012, 0), (0.070, 0.062, 0.084)),
                    tube([(-d * 0.036, -0.03, 0.020), (-d * 0.044, 0.02, 0.036), (-d * 0.018, 0.048, 0.038)], [0.017, 0.015]),
                    tube([(0, -0.075, 0), (0, -0.02, 0)], [0.042, 0.044]))
        s.add("hand" + side, "Hand " + side, fist, paint, voxel=0.007, soft=2, sharp=0)


def legs(s, rest, hose="hose", boot="boot", shaft=0.62, r=(0.108, 0.088, 0.072), top=0.090, cuffed=True):
    for side in SIDES:
        def hosen(j, side=side):
            a, b, c = j["hip" + side], j["knee" + side], j["ankle" + side]
            return tube([a, a + (b - a) * 0.5, b, b + (c - b) * 0.45, c], [r[0], r[0], r[1], r[1] * 0.98, r[2]],
                        lambda t, q: 1 + 0.035 * sin(26 * t + 1.5 * sin(q)), n=24, rows=26)

        def shank(j, side=side):
            b, c = j["knee" + side], j["ankle" + side]
            return tube([b + (c - b) * (1 - shaft), b + (c - b) * 0.75, c - (c - b) * 0.02], [top, top * 0.90, 0.070],
                        lambda t, q: 1 + 0.030 * sin(17 * t + 1.2 * sin(q)), n=24)
        s.flow("Hose " + side, hosen, hose, rest)
        s.flow("Boot shaft " + side, shank, boot, rest)
        if cuffed:
            def roll(j, side=side):
                b, c = j["knee" + side], j["ankle" + side]
                d = c - b
                return tube([b + d * (1 - shaft - 0.05), b + d * (1 - shaft + 0.10)], [top + 0.014, top + 0.010])
            s.flow("Boot cuff " + side, roll, boot, rest)
        foot = join(ball((0, 0.012, -0.012), (0.066, 0.076, 0.062)), ball((0, -0.060, -0.030), (0.062, 0.080, 0.044)),
                    ball((0, -0.122, -0.040), (0.056, 0.058, 0.034)), box((0, -0.045, -0.062), (0.104, 0.200, 0.034)))
        s.add("foot" + side, "Shoe " + side, foot, boot, voxel=0.008, soft=3, sharp=0)
        s.add("foot" + side, "Sole " + side, loft([(0, -0.046, -0.084, 0.060, 0.136), (0, -0.046, -0.068, 0.062, 0.138)],
                                                rows=3), "belt")


# --- weapons (grip at the origin, the axis is +Z) ----------------------------


def sword(s, frame="weapon"):
    w = 0.046
    blade = [(-w, 0.05), (-w * 0.94, 0.50), (-w * 0.66, 0.76), (0, 0.89), (w * 0.66, 0.76), (w * 0.94, 0.50), (w, 0.05)]
    s.add(frame, "Blade", slab(blade, 0.024, 0.30), "blade", sharp=12)
    s.add(frame, "Guard", tube([(-0.125, 0, 0.062), (-0.07, 0, 0.050), (0.07, 0, 0.050), (0.125, 0, 0.062)],
                               [0.017, 0.013, 0.013, 0.017]), "dark")
    s.add(frame, "Grip", tube([(0, 0, -0.075), (0, 0, 0.05)], [0.017, 0.019]), "belt")
    s.add(frame, "Pommel", ball((0, 0, -0.094), 0.030), "dark")


def scabbard(s):
    a = V((0.215, 0.02, 0.02)), V((0.330, 0.250, -0.300))
    s.add("chest", "Scabbard", tube([a[0], (a[0] + a[1]) / 2, a[1]], [0.030, 0.027, 0.018], flat=0.6), "haft")
    s.add("chest", "Chape", tube([a[1] + (a[0] - a[1]) * 0.12, a[1]], [0.024, 0.016]), "brass")


def pick(s):
    """Hammer poll on one side, a curved spike on the other."""
    s.add("weapon", "Haft", tube([(0, 0, -0.17), (0, 0, 0.2), (0, 0, 0.47)], [0.021, 0.019, 0.022]), "haft")
    s.add("weapon", "Poll", join(box((0.062, 0, 0.43), (0.10, 0.074, 0.074)), box((0.118, 0, 0.43), (0.030, 0.092, 0.092))),
          "dark", bevel=0.008)
    s.add("weapon", "Eye", box((0, 0, 0.43), (0.062, 0.066, 0.100)), "dark", bevel=0.008)
    s.add("weapon", "Spike", tube([(-0.02, 0, 0.435), (-0.10, 0, 0.435), (-0.17, 0, 0.400), (-0.215, 0, 0.335)],
                                  [0.033, 0.029, 0.019, 0.004]), "dark")
    s.add("weapon", "Tip", ball((0, 0, 0.485), (0.026, 0.026, 0.020)), "dark")


NOCK = 0.250


def bow(s, rest, half=0.60):
    """Drawn along +X of the weapon frame, towards the archer."""

    def bend(j):
        return 0.075 * min(1.0, j["draw"] / 0.35)

    def stave(j):
        k = bend(j)
        pts = [(NOCK * 0.92 + k * 1.6, 0, half - k * 0.8), (0.150 + k, 0, half * 0.74), (0.040 + k * 0.3, 0, half * 0.36), (0, 0, 0)]
        path = pts + [(x, y, -z) for x, y, z in reversed(pts[:-1])]
        return moved(tube(path, [0.013, 0.027, 0.033, 0.034, 0.033, 0.027, 0.013], n=12, rows=40), j["weapon"])

    def string(j):
        k = bend(j)
        x, z = NOCK * 0.92 + k * 1.6, half - k * 0.8
        q = j["weapon"].inverted() @ j["gripR"] if j["draw"] else V((x, 0, 0))
        return moved(join(tube([(x, 0, z), tuple(q)], [0.0055], n=6), tube([tuple(q), (x, 0, -z)], [0.0055], n=6)), j["weapon"])

    def shaft(j):
        # Hidden arrows shrink into the palm: the topology has to stay the same.
        q = j["gripR"]
        if not j["arrow"]:
            tip, size = q + V((0, 0, 0.001)), 0.02
        elif j["arrow"] == "loose":
            tip, size = q + V((0.02, -0.30, 0.46)).normalized() * 0.62, 1.0
        else:
            at = j["weapon"].translation
            tip, size = q + (at - q).normalized() * 0.68, 1.0
        d = tip - q
        head = join(tube([tip - d * 0.10, tip - d * 0.08, tip], [0.004, 0.022 * size, 0.001], n=8))
        return join(tube([q, tip], [0.0075 * size], n=8), head)

    s.flow("Stave", stave, "wood", rest)
    s.flow("String", string, "string", rest)
    s.flow("Arrow", shaft, "haft", rest)
    s.add("weapon", "Bow grip", tube([(0.002, 0, -0.06), (0.0, 0, 0.06)], [0.031, 0.031]), "belt")


def quiver(s):
    low, high = V((0.115, 0.230, 0.020)), V((-0.175, 0.250, 0.430))
    d = (high - low).normalized()
    s.add("chest", "Quiver", tube([low, (low + high) / 2, high], [0.050, 0.062, 0.070]), "leather")
    s.add("chest", "Quiver bands", join(*(tube([low + (high - low) * t, low + (high - low) * (t + 0.05)], [0.07, 0.07])
                                          for t in (0.12, 0.90))), "trim")
    side = d.cross(V((0, 1, 0)))
    shafts, vanes = [], []
    for x, y, up in ((-0.030, 0.018, 0.10), (0.028, 0.020, 0.13), (0.0, -0.026, 0.15), (0.034, -0.02, 0.09), (-0.034, -0.022, 0.12)):
        at = high + side * x + V((0, y, 0))
        shafts.append(tube([at, at + d * up], [0.007, 0.007], n=6))
        vanes.append(tube([at + d * (up - 0.06), at + d * (up - 0.03), at + d * (up + 0.03)], [0.006, 0.021, 0.015], n=6))
    s.add("chest", "Shafts", join(*shafts), "wood")
    s.add("chest", "Fletching", join(*vanes), "feather")


def strap(rings, points, r=(0.020,), lift=0.010, n=30):
    """A strap over the trunk; points are (angle in degrees, height)."""
    k = spline(rings, 60)
    out = []
    for a, z in spline(points, n):
        row = [np.interp(z, k[:, 2], k[:, i]) for i in (1, 3, 4)]
        out.append((( row[1] + lift) * cos(radians(a)), row[0] + (row[2] + lift) * sin(radians(a)), z))
    return tube(out, list(r), n=10, rows=n * 2)


def pouch(at, size, yaw=0):
    x, y, z = size
    return moved(join(ball((0, 0, 0), (x, y, z)), box((0, -y * 0.25, z * 0.45), (x * 1.9, y * 1.7, z * 0.8))),
                 Matrix.Translation(at) @ Matrix.Rotation(radians(yaw), 4, "Z"))
