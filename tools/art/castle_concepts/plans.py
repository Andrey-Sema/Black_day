import math
CY = 200  # the castle's middle, south of the main gate


def shift(pts, dx=0, dy=CY):
    return [(x + dx, y + dy) for x, y in pts]


def area(p):
    return abs(sum(p[i][0] * p[(i + 1) % len(p)][1] - p[(i + 1) % len(p)][0] * p[i][1] for i in range(len(p)))) / 2


# ---- A: concentric. An outer curtain with cut corners, a higher inner ward.
A_OUT = shift([(0, -700), (-200, -700), (-200, -940), (-1280, -940), (-1280, -700), (-1480, -700),
               (-1480, 700), (-1280, 700), (-1280, 940), (-200, 940), (-200, 700), (0, 700)])
A_IN = shift([(-430, -400), (-1050, -400), (-1050, 230), (-430, 230)])
A_BARB = [(0, -120), (240, -120), (240, 120), (0, 120)]

# ---- B: a star fort. Six arrow bastions on a hexagon, a wet moat, a ravelin.
R = 905.0
BC = (-R * math.cos(math.pi / 6), 0.0 + 60)
B_HEX = [(BC[0] + R * math.cos(math.radians(a)), BC[1] + R * math.sin(math.radians(a))) for a in (-30, 30, 90, 150, 210, 270)]


def bastion(i, s=165.0, f=95.0, tip=225.0):
    v = B_HEX[i]; a = B_HEX[i - 1]; c = B_HEX[(i + 1) % 6]
    u = lambda p, q: ((q[0] - p[0]) / math.dist(p, q), (q[1] - p[1]) / math.dist(p, q))
    ea, ec = u(v, a), u(v, c)
    out = ((v[0] - BC[0]) / R, (v[1] - BC[1]) / R)
    na, nc = ((ea[1], -ea[0]), (-ec[1], ec[0]))
    na = na if na[0] * out[0] + na[1] * out[1] > 0 else (-na[0], -na[1])
    nc = nc if nc[0] * out[0] + nc[1] * out[1] > 0 else (-nc[0], -nc[1])
    g1 = (v[0] + ea[0] * s, v[1] + ea[1] * s); g2 = (v[0] + ec[0] * s, v[1] + ec[1] * s)
    f1 = (g1[0] + na[0] * f, g1[1] + na[1] * f); f2 = (g2[0] + nc[0] * f, g2[1] + nc[1] * f)
    t = (v[0] + out[0] * tip, v[1] + out[1] * tip)
    back = (v[0] - out[0] * 40, v[1] - out[1] * 40)
    return [g1, f1, t, f2, g2]


def star():
    pts = []
    for i in range(6):
        g1, f1, t, f2, g2 = bastion(i)
        pts += [g1, f1, t, f2, g2]
    return pts


B_RAV = [(110, BC[1] - 190), (370, BC[1]), (110, BC[1] + 190)]

# ---- C: three wards stepping up to the north-west, the great tower on the rock.
C_LOW = [(0, -420), (-800, -420), (-800, 300), (-620, 300), (-620, 1130), (-180, 1130), (-180, 900), (0, 900)]
C_MID = [(-800, -420), (-800, 300), (-620, 300), (-620, 840), (-1470, 840), (-1470, 620), (-1690, 620), (-1690, -420)]
C_UP = [(-700, -780), (-700, -420), (-1560, -420), (-1560, -900), (-960, -900), (-960, -780)]
C_UNION = [(0, -420), (-700, -420), (-700, -780), (-960, -780), (-960, -900), (-1560, -900), (-1560, -420), (-1690, -420),
           (-1690, 620), (-1470, 620), (-1470, 840), (-620, 840), (-620, 1130), (-180, 1130), (-180, 900), (0, 900)]
C_BARB = [(0, -130), (250, -130), (250, 150), (0, 150)]

OLD = 1088 * 1600 + 128 * 256
PLANS = {
    "a": dict(area=area(A_OUT) + area(A_BARB)),
    "b": dict(area=area(star()), design=dict(stone="a89c84", roof="tile")),
    "c": dict(area=area(C_UNION) + area(C_BARB), design=dict(stone="aaa189")),
}


def ccw(p):
    s = sum(p[i][0] * -p[(i + 1) % len(p)][1] - p[(i + 1) % len(p)][0] * -p[i][1] for i in range(len(p)))
    return p if s > 0 else p[::-1]


def loop(g, pts, h, th, z=0, skip=None, cuts=()):
    pts = ccw(pts)
    for i in range(len(pts)):
        p, q = pts[i], pts[(i + 1) % len(pts)]
        if skip and skip(p, q):
            continue
        for a, b in split(p, q, cuts):
            g["wall"](a, b, h, th, z)


def split(p, q, cuts):
    """Cuts openings (x, y, half) out of a run."""
    L = math.dist(p, q); t = ((q[0] - p[0]) / L, (q[1] - p[1]) / L)
    spans = [(0, L)]
    for x, y, half in cuts:
        s = (x - p[0]) * t[0] + (y - p[1]) * t[1]
        off = abs((x - p[0]) * t[1] - (y - p[1]) * t[0])
        if off < 12 and -half < s < L + half:
            spans = [r for lo, hi in spans for r in ((lo, min(hi, s - half)), (max(lo, s + half), hi)) if r[1] - r[0] > 8]
    return [((p[0] + t[0] * a, p[1] + t[1] * a), (p[0] + t[0] * b, p[1] + t[1] * b)) for a, b in spans]


def build(name, g):
    {"a": build_a, "b": build_b, "c": build_c}[name](g)


def build_a(g):
    drum, gate, block = g["drum"], g["gatehouse"], g["block"]
    west = (-1480, CY); posts = [(0, 0, 42), (*west, 42), (-740, CY + 940, 40), (-740, CY - 940, 40)]
    loop(g, A_OUT, 80, 64, cuts=posts)
    convex = {(0, -700), (-200, -940), (-1280, -940), (-1480, -700), (-1480, 700), (-1280, 940), (-200, 940), (0, 700)}
    for x, y in A_OUT:
        big = (x, y - CY) in convex
        drum(x, y, 50 if big else 40, 142 if big else 104, "cone" if big else "crenel")
    for x, y in ((-740 - 270, CY - 940), (-740 + 270, CY - 940), (-740 - 270, CY + 940), (-740 + 270, CY + 940),
                 (0, 450), (0, -290), (-1480, CY - 330), (-1480, CY + 330)):
        drum(x, y, 38, 112, "hoarding" if abs(y - CY) > 900 else "crenel", roof="shingle")
    gate(*west, "east", 100, 34, 56)
    block(-740, CY + 940, 92, 84, 118, arch="south")
    block(-740, CY - 940, 92, 84, 118, arch="south")
    # the barbican before the main gate
    loop(g, A_BARB, 62, 40, skip=lambda p, q: p[0] == 0 and q[0] == 0, cuts=[(240, 0, 50)])
    gate(0, 0, "east", 126, 42, 60)
    gate(240, 0, "east", 88, 34, 52, top="crenel")
    # the inner ward stands over everything
    loop(g, A_IN, 120, 56, cuts=[(-430, CY + 40, 44), (-740, CY + 230, 40)])
    for x, y in A_IN:
        drum(x, y, 58, 205, "cone")
    gate(-430, CY + 40, "east", 160, 40, 58)
    block(-740, CY + 230, 96, 84, 160, arch="south")
    drum(-1050, CY - 90, 40, 158, "crenel")
    drum(-740, CY - 400, 42, 168, "crenel")


def build_b(g):
    n = 6
    for i in range(n):
        bi, bj = bastion(i), bastion((i + 1) % n)
        a, b = bi[4], bj[0]
        cuts = []
        mid = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
        if i in (0, 3):
            cuts = [(mid[0], mid[1], 44)]
        for p, q in split(b, a, cuts):
            g["wall"](p, q, 80, 76)
        k = lambda p, q: tuple(sorted(((round(p[0]), round(p[1])), (round(q[0]), round(q[1])))))
        o = bi
        guns = []
        for p, q in ((o[1], o[2]), (o[2], o[3])):
            for t in (.3, .62):
                gx, gy = p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t
                nx, ny = q[1] - p[1], p[0] - q[0]
                L = math.hypot(nx, ny); nx /= L; ny /= L
                if nx * (gx - BC[0]) + ny * (gy - BC[1]) < 0:
                    nx, ny = -nx, -ny
                guns.append((gx - nx * 24, gy - ny * 24, math.atan2(ny, nx)))
        g["slab"](o, 80, guns=guns, open_edges={k(o[4], o[0])})
        # a sentry turret on the salient
        g["drum"](o[2][0] - (o[2][0] - BC[0]) / R * 16, o[2][1] - (o[2][1] - BC[1]) / R * 16, 15, 118, "cone")
        # the cavalier: a gun tower on the gorge
        v = B_HEX[i]
        ux, uy = (v[0] - BC[0]) / R, (v[1] - BC[1]) / R
        g["drum"](v[0] + ux * 20, v[1] + uy * 20, 42, 142, "cone" if i % 2 else "machicolate")
    g["gatehouse"](0, BC[1], "east", 122, 40, 60)
    g["gatehouse"](B_HEX[3][0], BC[1], "east", 110, 36, 56)
    g["slab"](B_RAV, 52, guns=[(250, BC[1] - 58, -.6), (250, BC[1] + 58, .6)])


def build_c(g):
    drum, gate, block, wall = g["drum"], g["gatehouse"], g["block"], g["wall"]
    ZM, ZU = 26, 84
    # upper ward on the rock: 84 above the field
    g["rocks"]([(-1600, -470), (-1600, -380), (-700, -380), (-650, -460), (-650, -760)], (26, 52), 58)
    loop(g, C_UP, 84, 60, ZU, cuts=[(-1130, -420, 42)])
    for x, y in C_UP:
        drum(x, y, 48, 150, "cone", ZU)
    gate(-1130, -420, "south", 116, 38, 60, z=ZU)
    # the great tower
    block(-1290, -690, 210, 160, 190, ZU, arch="south", windows=4, roof="slate", rise=.42)
    for sx, sy in ((-1, -1), (1, -1), (-1, 1), (1, 1)):
        drum(-1290 + sx * 105, -690 + sy * 80, 30, 236, "cone", ZU)
    # middle ward: 26 above the field; the wall to the lower ward is shared
    west = (-1690, 120)
    loop(g, C_MID, 88, 62, ZM, skip=lambda p, q: p[1] == -420 and q[1] == -420 or {p, q} == {(-620, 300), (-620, 840)} and False,
         cuts=[(-800, -20, 42), (*west, 42)])
    wall((-1690, -420), (-1560, -420), 88, 62, ZM)
    for x, y, r, h, top in ((-1690, -420, 46, 136, "cone"), (-1690, 620, 50, 146, "cone"), (-1470, 620, 38, 108, "crenel"),
                            (-1470, 840, 50, 146, "cone"), (-1040, 840, 38, 114, "crenel"), (-620, 840, 46, 150, "cone"),
                            (-620, 300, 40, 128, "crenel"), (-800, 300, 44, 146, "cone")):
        drum(x, y, r, h, top, ZM)
    gate(-800, -20, "east", 124, 38, 58, z=ZM)
    gate(*west, "east", 108, 34, 54, z=ZM)
    # lower ward
    loop(g, C_LOW, 80, 62, 0, skip=lambda p, q: {p, q} in ({(-800, -420), (-800, 300)}, {(-800, 300), (-620, 300)}) or
         (p[0] == -620 and q[0] == -620), cuts=[(0, 0, 42), (-400, 1130, 40)])
    wall((-620, 840), (-620, 1130), 80, 62, 0) if False else wall((-620, 1130), (-620, 840), 80, 62, 0)
    for x, y, r, h, top in ((0, -420, 52, 146, "cone"), (-350, -420, 38, 112, "crenel"), (-620, 1130, 50, 144, "cone"),
                            (-180, 1130, 50, 144, "cone"), (-180, 900, 38, 106, "crenel"), (0, 900, 52, 146, "cone"),
                            (0, 450, 40, 114, "crenel"), (0, 230, 34, 104, "crenel"), (0, -230, 34, 104, "crenel")):
        drum(x, y, r, h, top)
    block(-400, 1130, 92, 84, 118, arch="south")
    # a bent barbican: in from the south, then west through the main gate
    gate(0, 0, "east", 128, 42, 60)
    loop(g, C_BARB, 60, 38, skip=lambda p, q: p[0] == 0 and q[0] == 0, cuts=[(140, 150, 40)])
    gate(140, 150, "south", 84, 30, 50, top="crenel")
    drum(250, -130, 36, 92, "crenel"); drum(250, 150, 36, 92, "crenel")
