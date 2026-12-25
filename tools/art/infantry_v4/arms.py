"""Weapons, shields and instruments of the line. Grip at the origin; the axis of a weapon is +Z, the face of a shield +Y."""

from math import cos, pi, sin, tau

import numpy as np
from mathutils import Matrix, Vector as V

from clay import ball, box, grid_faces, join, loft, mirrored, moved, slab, tube


def pole(s, up, down, r=0.019, paint="haft", shoe=True):
    s.add("weapon", "Pole", tube([(0, 0, -down), (0, 0, up)], [r * 1.05, r, r * 0.95], n=12), paint)
    if shoe:
        s.add("weapon", "Pole shoe", tube([(0, 0, -down - 0.03), (0, 0, -down + 0.10)], [0.010, r * 1.35], n=12), "dark")


def socket(s, z, long=0.13, r=0.027):
    s.add("weapon", "Socket", tube([(0, 0, z - long), (0, 0, z)], [r, r * 0.95], n=12), "dark")


def langets(s, z, long=0.26):
    s.add("weapon", "Langets", join(box((0.022, 0, z - long / 2), (0.010, 0.022, long)), box((-0.022, 0, z - long / 2), (0.010, 0.022, long))), "dark")


def spear(s, up=1.00, down=0.80):
    pole(s, up, down, paint="wood")
    socket(s, up + 0.03)
    s.add("weapon", "Spearhead", slab([(0, up), (-0.046, up + 0.085), (-0.036, up + 0.16), (0, up + 0.30), (0.036, up + 0.16), (0.046, up + 0.085)],
                                      0.030, 0.25), "blade", sharp=12)
    s.add("weapon", "Tassel", tube([(0, 0, up - 0.10), (0, 0, up - 0.15), (0, 0, up - 0.23)], [0.026, 0.046, 0.040],
                                   lambda t, a: 1 + 0.18 * cos(9 * a) * t), "cloth")


def pike(s, up=1.36, down=0.84):
    pole(s, up, down, 0.021, "wood")
    langets(s, up, 0.30)
    s.add("weapon", "Pike head", slab([(0, up - 0.02), (-0.034, up + 0.06), (-0.020, up + 0.13), (0, up + 0.28), (0.020, up + 0.13), (0.034, up + 0.06)],
                                      0.034, 0.25), "blade", sharp=12)


def halberd(s, up=1.02, down=0.80):
    pole(s, up, down)
    langets(s, up, 0.34)
    z = up
    s.add("weapon", "Axe", slab([(0.020, z - 0.10), (0.120, z - 0.16), (0.205, z - 0.17), (0.232, z - 0.02), (0.205, z + 0.13), (0.110, z + 0.08), (0.020, z + 0.06)],
                                0.026, 0.72), "blade", sharp=12)
    s.add("weapon", "Fluke", tube([(-0.015, 0, z), (-0.090, 0, z), (-0.150, 0, z - 0.025), (-0.190, 0, z - 0.080)], [0.030, 0.026, 0.016, 0.003]), "blade")
    s.add("weapon", "Top spike", slab([(0, z + 0.02), (-0.028, z + 0.09), (0, z + 0.36), (0.028, z + 0.09)], 0.030, 0.25), "blade", sharp=12)
    s.add("weapon", "Eye", box((0, 0, z - 0.02), (0.054, 0.050, 0.14)), "dark", bevel=0.006)


def bill(s, up=0.96, down=0.80):
    pole(s, up, down)
    socket(s, up + 0.03, 0.18, 0.030)
    z = up
    s.add("weapon", "Bill hook", slab([(-0.040, z), (-0.052, z + 0.18), (-0.030, z + 0.30), (0.040, z + 0.345), (0.150, z + 0.300), (0.185, z + 0.200),
                                       (0.150, z + 0.215), (0.085, z + 0.220), (0.055, z + 0.150), (0.050, z)], 0.028, 0.80), "blade", sharp=12)
    s.add("weapon", "Bill spike", slab([(-0.050, z + 0.26), (-0.026, z + 0.48), (0.010, z + 0.30)], 0.024, 0.40), "blade", sharp=12)
    s.add("weapon", "Back spur", tube([(-0.035, 0, z + 0.13), (-0.105, 0, z + 0.14), (-0.165, 0, z + 0.17)], [0.024, 0.017, 0.003]), "blade")


def club(s):
    s.add("weapon", "Club", tube([(0, 0, -0.10), (0, 0, 0.08), (0.006, 0, 0.34), (0, 0, 0.55), (0, 0, 0.62)], [0.024, 0.024, 0.042, 0.070, 0.040],
                                 lambda t, a: 1 + 0.10 * sin(3 * a + 11 * t)), "wood")
    s.add("weapon", "Club bands", join(*(tube([(0, 0, z), (0, 0, z + 0.035)], [r, r], n=16, rows=3) for z, r in ((0.36, 0.056), (0.52, 0.076)))), "dark")
    nails = [tube([(0.05 * cos(a), 0.05 * sin(a), z), (0.118 * cos(a), 0.118 * sin(a), z + 0.02)], [0.011, 0.003], n=6, rows=3)
             for i, z in enumerate((0.42, 0.47, 0.58)) for a in np.linspace(i, i + tau, 5)[:-1]]
    s.add("weapon", "Nails", join(*nails), "blade")


def falchion(s):
    s.add("weapon", "Blade", slab([(-0.028, 0.04), (-0.030, 0.42), (-0.010, 0.62), (0.052, 0.70), (0.088, 0.55), (0.062, 0.32), (0.034, 0.04)], 0.022, 0.45),
          "blade", sharp=12)
    hilt(s, 0.10)


def sabre(s):
    s.add("weapon", "Blade", slab([(-0.026, 0.04), (-0.018, 0.34), (-0.050, 0.62), (-0.125, 0.90), (-0.045, 0.80), (0.020, 0.58), (0.044, 0.34), (0.030, 0.04)],
                                  0.022, 0.50), "blade", sharp=12)
    hilt(s, 0.12, "brass")
    s.add("weapon", "Knuckle bow", tube([(0.10, 0, 0.052), (0.085, 0, -0.03), (0.02, 0, -0.095)], [0.011, 0.011], n=10), "brass")


def longsword(s, long=0.98, w=0.040, grip=0.20, paint="dark"):
    s.add("weapon", "Blade", slab([(-w, 0.06), (-w * 0.86, long * 0.62), (-w * 0.55, long * 0.9), (0, long), (w * 0.55, long * 0.9), (w * 0.86, long * 0.62), (w, 0.06)],
                                  0.024, 0.30), "blade", sharp=12)
    hilt(s, 0.15, paint, grip)


def hilt(s, guard, paint="dark", grip=0.075):
    s.add("weapon", "Guard", tube([(-guard, 0, 0.064), (-guard * 0.5, 0, 0.050), (guard * 0.5, 0, 0.050), (guard, 0, 0.064)], [0.018, 0.013, 0.013, 0.018]), paint)
    s.add("weapon", "Grip", tube([(0, 0, -grip), (0, 0, 0.05)], [0.017, 0.020]), "belt")
    s.add("weapon", "Pommel", ball((0, 0, -grip - 0.02), 0.032), paint)


def greatsword(s):
    longsword(s, 1.20, 0.050, 0.30, "brass")
    s.add("weapon", "Ricasso", box((0, 0, 0.13), (0.050, 0.030, 0.16)), "belt", bevel=0.005)
    s.add("weapon", "Lugs", slab([(-0.085, 0.27), (-0.040, 0.20), (0.040, 0.20), (0.085, 0.27), (0.040, 0.245), (-0.040, 0.245)], 0.024), "blade")


def war_axe(s):
    s.add("weapon", "Haft", tube([(0, 0, -0.30), (0, 0, 0.66)], [0.022, 0.022], n=12), "haft")
    s.add("weapon", "Haft rings", join(*(tube([(0, 0, z), (0, 0, z + 0.03)], [0.030, 0.030], n=12, rows=3) for z in (-0.30, 0.12, 0.36))), "brass")
    s.add("weapon", "Axe", slab([(0.015, 0.44), (0.100, 0.36), (0.205, 0.30), (0.262, 0.42), (0.268, 0.56), (0.225, 0.70), (0.110, 0.62), (0.015, 0.58)],
                                0.030, 0.74), "blade", sharp=12)
    s.add("weapon", "Back spike", tube([(-0.01, 0, 0.51), (-0.09, 0, 0.51), (-0.18, 0, 0.49)], [0.034, 0.024, 0.003]), "dark")
    s.add("weapon", "Eye", box((0, 0, 0.51), (0.060, 0.058, 0.16)), "dark", bevel=0.007)
    s.add("weapon", "Top spike", tube([(0, 0, 0.62), (0, 0, 0.78)], [0.024, 0.003]), "dark")


# --- shields: the hand is at the origin, the board stands before it --------


def round_shield(s, r=0.285):
    def bowl(rr, lift):
        return [(rr * cos(a), lift, rr * sin(a)) for a in np.linspace(0, tau, 48, endpoint=False)]
    rows = [bowl(0.002, 0.150), bowl(r * 0.35, 0.140), bowl(r * 0.70, 0.112), bowl(r, 0.066)]
    pts = [q for row in rows for q in row]
    obj = s.add("offhand", "Shield face", (pts, grid_faces(4, 48, True, False)), "cloth", solid=0.018)
    s.quarter(obj, "cloth2", lambda i: ((i % 48) // 12) % 2)
    s.add("offhand", "Shield rim", tube(bowl(r, 0.066) + bowl(r, 0.066)[:1], [0.021], n=10, rows=96), "steel")
    s.add("offhand", "Shield ring", tube(bowl(r * 0.52, 0.132) + bowl(r * 0.52, 0.132)[:1], [0.010], n=8, rows=96), "trim")
    s.add("offhand", "Boss", ball((0, 0.150, 0), (0.078, 0.062, 0.078)), "plate")
    s.add("offhand", "Boss spike", tube([(0, 0.19, 0), (0, 0.265, 0)], [0.024, 0.003]), "steel")
    s.add("offhand", "Shield nails", join(*(ball((r * 0.86 * cos(a), 0.100, r * 0.86 * sin(a)), 0.013, 8) for a in np.linspace(0, tau, 13)[:-1])), "trim")
    s.add("offhand", "Shield back", (bowl(r * 0.96, 0.050) + bowl(0.004, 0.090), [(i, i + 48, (i + 1) % 48 + 48, (i + 1) % 48) for i in range(48)]), "wood")
    s.add("offhand", "Arm strap", join(box((0, 0.03, 0), (0.030, 0.10, 0.080)), box((0, 0.045, 0.13), (0.24, 0.022, 0.030))), "belt")


def pavise(s, w=0.225, low=-0.52, high=0.46):
    """A standing shield: a tall curved board with a raised spine, painted in both cloths."""
    n, rows, pts = 25, 20, []
    for j in range(rows):
        t = j / (rows - 1)
        z = low + (high - low) * t
        for i in range(n):
            u = -1 + 2 * i / (n - 1)
            spine = 0.055 * max(0.0, 1 - (abs(u) / 0.26) ** 3) if abs(u) < 0.26 else 0.0
            top = 0.070 * (1 - u * u) if j == rows - 1 else 0.0
            pts.append((u * w * (0.90 + 0.10 * t), 0.118 - 0.070 * u * u + spine, z + top))
    board = (pts, grid_faces(rows, n, False, False))
    obj = s.add("offhand", "Pavise", board, "cloth", solid=0.026)
    s.quarter(obj, "cloth2", lambda i: int(8 <= i % (n - 1) <= 15))
    rim = [pts[i] for i in range(n)] + [pts[j * n + n - 1] for j in range(rows)] + [pts[(rows - 1) * n + i] for i in reversed(range(n))]
    rim += [pts[j * n] for j in reversed(range(rows))]
    s.add("offhand", "Pavise rim", tube(rim, [0.017], n=8, rows=150), "steel")
    s.add("offhand", "Pavise bands", join(*(tube([(x, y + 0.026, z) for x, y, z in pts[j * n : j * n + n]], [0.012], n=8, rows=40) for j in (4, 14))), "trim")
    s.add("offhand", "Pavise back", ([(x * 0.96, y - 0.014, z) for x, y, z in pts], board[1]), "wood")
    s.add("offhand", "Pavise strap", join(box((0, 0.035, 0), (0.030, 0.10, 0.09)), box((0, 0.05, 0.14), (0.30, 0.022, 0.034)), box((0, 0.05, -0.2), (0.30, 0.022, 0.034))), "belt")


# --- shooting ---------------------------------------------------------------


def crossbow(s, rest):
    """Trigger hand at the origin, +Z towards the target, +Y up."""
    front, brace, wide = 0.40, 0.250, 0.36
    s.add("weapon", "Tiller", join(box((0, 0.020, 0.12), (0.050, 0.060, 0.62)), box((0, 0.004, -0.24), (0.046, 0.090, 0.16))), "wood", bevel=0.010)
    s.add("weapon", "Bolt groove", box((0, 0.054, 0.22), (0.020, 0.010, 0.40)), "belt")
    s.add("weapon", "Trigger", tube([(0, -0.02, 0.03), (0, -0.055, -0.05), (0, -0.050, -0.14)], [0.009, 0.008], n=8), "dark")
    s.add("weapon", "Nut", ball((0, 0.052, 0.045), (0.024, 0.022, 0.028)), "brass")
    s.add("weapon", "Stirrup", tube([(-0.050, 0.02, 0.43), (-0.060, 0.02, 0.52), (0, 0.02, 0.56), (0.060, 0.02, 0.52), (0.050, 0.02, 0.43)], [0.012], n=8), "dark")
    s.add("weapon", "Bridle", box((0, 0.030, front), (0.080, 0.075, 0.075)), "belt", bevel=0.012)

    def tips(j):
        k = min(1.0, j["draw"])
        return wide - 0.050 * k, front - 0.105 - 0.075 * k

    def prod(j):
        x, z = tips(j)
        path = [(-x, 0.040, z), (-x * 0.62, 0.040, front - 0.030), (0, 0.040, front), (x * 0.62, 0.040, front - 0.030), (x, 0.040, z)]
        return moved(tube(path, [0.012, 0.022, 0.030, 0.022, 0.012], n=10, rows=36), j["weapon"])

    def string(j):
        x, z = tips(j)
        back = z + (0.050 - z) * min(1.0, j["draw"])
        return moved(join(tube([(-x, 0.045, z), (0, 0.052, back)], [0.007], n=6), tube([(0, 0.052, back), (x, 0.045, z)], [0.007], n=6)), j["weapon"])

    def bolt(j):
        size = 1.0 if j["arrow"] == "nocked" else 0.02
        a, b = V((0, 0.066, 0.06)), V((0, 0.066, 0.06 + 0.42 * size))
        d = b - a
        return moved(join(tube([a, b], [0.009 * size], n=8), tube([b - d * 0.14, b - d * 0.11, b], [0.004, 0.020 * size, 0.001], n=8),
                          tube([a, a + d * 0.12, a + d * 0.25], [0.022 * size, 0.022 * size, 0.004], n=6)), j["weapon"])
    s.flow("Prod", prod, "dark", rest)
    s.flow("String", string, "string", rest)
    s.flow("Bolt", bolt, "feather", rest)


def arquebus(s, rest):
    """Trigger hand at the origin, +Z to the muzzle, +Y up."""
    s.add("weapon", "Stock", join(tube([(0, 0.010, -0.02), (0, 0.022, 0.20), (0, 0.022, 0.62)], [0.036, 0.034, 0.024]),
                                  tube([(0, 0.010, 0.02), (0, -0.018, -0.10), (0, -0.040, -0.26), (0, -0.046, -0.32)], [0.034, 0.040, 0.062, 0.060], flat=1.0)),
          "wood", voxel=0.009, soft=2, sharp=0)
    s.add("weapon", "Barrel", tube([(0, 0.058, 0.02), (0, 0.058, 0.30), (0, 0.058, 0.84)], [0.031, 0.026, 0.023], n=8), "dark", sharp=20)
    s.add("weapon", "Muzzle", tube([(0, 0.058, 0.79), (0, 0.058, 0.85)], [0.031, 0.034], n=16, rows=4), "dark")
    s.add("weapon", "Barrel bands", join(*(tube([(0, 0.040, z), (0, 0.040, z + 0.025)], [0.050, 0.050], n=14, rows=3, flat=1.0) for z in (0.30, 0.56))), "brass")
    s.add("weapon", "Lock", box((-0.040, 0.040, 0.05), (0.016, 0.040, 0.15)), "brass", bevel=0.005)
    s.add("weapon", "Serpentine", tube([(-0.048, 0.05, 0.10), (-0.050, 0.115, 0.10), (-0.046, 0.120, 0.050)], [0.010, 0.008], n=8), "dark")
    s.add("weapon", "Match", join(tube([(-0.046, 0.120, 0.055), (-0.060, 0.050, -0.05), (-0.055, -0.060, 0.02), (-0.02, -0.07, 0.16)], [0.009], n=8),
                                  ball((-0.046, 0.128, 0.058), 0.013, 8)), "string")

    def rod(j):
        """The ramrod is under the barrel, or in the other hand while loading."""
        if j["arrow"] == "loose":
            q, d = j["gripL"], (j["weapon"].to_3x3() @ V((0, 0, 1)))
            return tube([q - d * 0.42, q + d * 0.10], [0.010], n=8, rows=6)
        return moved(tube([(0, -0.012, 0.26), (0, -0.004, 0.80)], [0.009], n=8, rows=6), j["weapon"])
    s.flow("Ramrod", rod, "haft", rest)


def sling(s, rest):
    """Two cords from the fist to a leather cup with a stone in it."""

    def cords(j):
        a, b = j["gripR"], j["pouch"]
        d = b - a
        n = d.cross(V((0.3, 1, 0.2))).normalized() * 0.030
        sag = V((0, 0, -0.030))
        return join(*(tube([a, a + d * 0.5 + k * n + sag, b + k * n], [0.0085], n=6, rows=12) for k in (-1, 1)))

    def cup(j):
        b = j["pouch"]
        return ball(tuple(b), (0.055, 0.055, 0.042), 14)

    def stone(j):
        size = 0.004 if j["arrow"] is False else 0.040
        b = j["pouch"]
        return ball((b.x, b.y, b.z + 0.026), size, 12)
    s.flow("Cords", cords, "string", rest)
    s.flow("Cup", cup, "leather", rest)
    s.flow("Stone", stone, "steel", rest)


# --- signals ----------------------------------------------------------------


def cloth_flag(j, frame, x0, z0, wide, high, tail, amp=0.050, n=26, rows=12):
    """Swallow-tailed cloth in the XZ plane of a matrix; the wave runs with the walk."""
    pts = []
    for r in range(rows):
        t = r / (rows - 1)
        for i in range(n):
            u = i / (n - 1)
            reach = wide * (1 - tail * (1 - abs(2 * t - 1)))
            lift = amp * u**0.7 * sin(5.2 * u - j["phase"] + 0.8 * t)
            pts.append((x0 + reach * u, lift, z0 + high * (t - 0.5) * (1 - 0.10 * u) - 0.10 * high * u * u + 0.02 * sin(4 * u - j["phase"])))
    return moved((pts, grid_faces(rows, n, False, False)), frame)


def banner(s, rest, up=1.42, down=0.76):
    pole(s, up, down, 0.020, "wood")
    s.add("weapon", "Finial", slab([(0, up), (-0.042, up + 0.07), (0, up + 0.20), (0.042, up + 0.07)], 0.034, 0.3), "brass", sharp=12)
    s.add("weapon", "Finial ball", ball((0, 0, up), 0.034), "brass")
    size = (0.60, 0.50)

    def field(j):
        return cloth_flag(j, j["weapon"], 0.016, up - 0.30, *size, 0.20)

    def edge(j):
        pts, _ = field(j)
        n, rows = 26, 12
        rim = pts[:n] + [pts[r * n + n - 1] for r in range(rows)] + pts[(rows - 1) * n :][::-1]
        return tube(rim, [0.013], n=6, rows=70)

    def cross(j):
        pts, _ = field(j)
        n = 26
        y = j["weapon"].to_3x3() @ V((0, 1, 0))
        bars = []
        for side in (-0.014, 0.014):
            for line in ([pts[5 * n + i] for i in range(4, 17, 2)], [pts[r * n + 10] for r in range(2, 10)]):
                bars.append(tube([tuple(V(q) + y * side) for q in line], [0.024], n=8, rows=16, flat=0.5))
        return join(*bars)
    s.flow("Flag", field, "cloth", rest, solid=0.012, sharp=0)
    s.flow("Flag edge", edge, "trim", rest)
    s.flow("Flag cross", cross, "cloth2", rest)


def back_banner(s, rest, top=1.18, x=0.13, skull=False):
    """An officer's mark on a pole at his back, visible over any crowd."""
    base, tip = V((x, 0.215, -0.10)), V((x + 0.04, 0.270, top))
    s.add("chest", "Mark pole", tube([base, tip], [0.017, 0.014], n=10), "haft")
    s.add("chest", "Mark holster", tube([base - V((0, 0, 0.02)), base + (tip - base) * 0.22], [0.034, 0.032], n=12), "belt")

    def at(j):
        # The cloth is turned to the viewer: along the march from the side, across it from the front.
        turn_ = Matrix.Rotation(2.27 if j["side"] else 0.0, 4, "Z")
        return j["chest"] @ Matrix.Translation(tip) @ turn_
    if skull:
        s.add("chest", "Skull", join(ball((tip.x, tip.y, top + 0.065), (0.060, 0.068, 0.062)), ball((tip.x, tip.y - 0.030, top + 0.012), (0.036, 0.040, 0.030))),
              "feather", voxel=0.008, soft=1, sharp=0)
        s.add("chest", "Skull eyes", join(ball((tip.x - 0.024, tip.y - 0.066, top + 0.060), 0.016, 8), ball((tip.x + 0.024, tip.y - 0.066, top + 0.060), 0.016, 8)), "shade")
        s.flow("Mark bar", lambda j: moved(tube([(-0.150, 0, -0.04), (0.150, 0, -0.04)], [0.015], n=8, rows=4), at(j)), "haft", rest)
        for i, paint in enumerate(("cloth", "cloth2", "cloth")):
            def strip(j, i=i):
                x0, pts = -0.140 + 0.098 * i, []
                for r in range(12):
                    t = r / 11
                    for u in (0.0, 0.5, 1.0):
                        pts.append((x0 + 0.084 * u + 0.020 * t * sin(3 * t - j["phase"] + i), 0.030 * t * sin(4 * t + i - j["phase"]),
                                    -0.045 - (0.30 + 0.05 * (i % 2)) * t + (0.035 * abs(2 * u - 1) * -1 if r == 11 else 0)))
                return moved((pts, grid_faces(12, 3, False, False)), at(j))
            s.flow(f"Mark strip {i}", strip, paint, rest, solid=0.010, sharp=0)
        return
    s.add("chest", "Mark finial", ball(tuple(tip + V((0, 0, 0.02))), 0.028), "brass")
    s.flow("Pennant", lambda j: cloth_flag(j, at(j), 0.010, -0.115, 0.44, 0.20, 0.45, 0.040), "cloth", rest, solid=0.012, sharp=0)

    def edge(j):
        pts, _ = cloth_flag(j, at(j), 0.010, -0.115, 0.44, 0.20, 0.45, 0.040)
        return join(tube(pts[:26], [0.011], n=6, rows=30), tube(pts[-26:], [0.011], n=6, rows=30))
    s.flow("Pennant edge", edge, "trim", rest)


def drum(s, frame="pelvis"):
    """A side drum hung low before the belly."""
    m = Matrix.Translation((0.02, -0.345, 0.055)) @ Matrix.Rotation(-0.30, 4, "X")

    def hoop(z, r):
        return tube([(r * cos(a), r * sin(a), z) for a in np.linspace(0, tau, 40)], [0.019], n=8, rows=80)
    shell = moved(loft([(0, 0, -0.145, 0.198, 0.198), (0, 0, 0.145, 0.198, 0.198)], n=48, rows=8), m)
    obj = s.add(frame, "Drum shell", shell, "cloth")
    s.quarter(obj, "cloth2", lambda i: ((i % 48) // 6) % 2)
    s.add(frame, "Drum hoops", moved(join(hoop(0.140, 0.206), hoop(-0.140, 0.206)), m), "trim")
    s.add(frame, "Drum skin", moved(loft([(0, 0, 0.140, 0.196, 0.196), (0, 0, 0.150, 0.194, 0.194)], n=40, rows=3), m), "cream")
    ropes = []
    for i in range(12):
        a, b = tau * i / 12, tau * (i + 0.5) / 12
        for lo, hi in ((a, b), (tau * (i + 1) / 12, b)):
            ropes.append(tube([(0.212 * cos(lo), 0.212 * sin(lo), -0.135), (0.212 * cos(hi), 0.212 * sin(hi), 0.135)], [0.0075], n=6, rows=6))
    s.add(frame, "Drum ropes", moved(join(*ropes), m), "string")


def drumsticks(s):
    for frame in ("weapon", "offhand"):
        s.add(frame, "Stick " + frame, join(tube([(0, 0, -0.06), (0, 0, 0.27)], [0.014, 0.011], n=10), ball((0, 0, 0.285), (0.024, 0.024, 0.030), 12)), "wood")


def flask(s, frame="offhand"):
    s.add(frame, "Flask", join(ball((0, 0, 0.040), (0.062, 0.062, 0.068)), tube([(0, 0, 0.08), (0, 0, 0.155)], [0.026, 0.024])), "glass", voxel=0.008, soft=1, sharp=0)
    s.add(frame, "Cork", tube([(0, 0, 0.150), (0, 0, 0.185)], [0.024, 0.020], n=12, rows=4), "wood")


def cudgel(s):
    """The surgeon's stout stick with an iron ferrule."""
    s.add("weapon", "Cudgel", tube([(0, 0, -0.16), (0.004, 0, 0.2), (0, 0, 0.52)], [0.021, 0.024, 0.034], lambda t, a: 1 + 0.06 * sin(2 * a + 13 * t)), "haft")
    s.add("weapon", "Ferrule", join(ball((0, 0, 0.535), (0.044, 0.044, 0.050)), tube([(0, 0, 0.44), (0, 0, 0.475)], [0.038, 0.038], n=14, rows=3)), "brass")
