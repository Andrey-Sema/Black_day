"""Three pilot soldiers: how each is dressed and how each carries and swings the weapon."""

from math import cos, pi, sin

from mathutils import Matrix

import wardrobe as w
from clay import ball, box, join, loft, moved, tube
from figure import turn


def swordsman(s, j):
    w.face(s, "full", brows=False)
    w.burgonet(s)
    plate = [(0, 0.000, -0.030, 0.222, 0.172), (0, -0.010, 0.080, 0.232, 0.190), (0, -0.018, 0.190, 0.262, 0.212),
             (0, -0.004, 0.320, 0.272, 0.192), (0, 0.004, 0.420, 0.214, 0.156), (0, 0.004, 0.470, 0.100, 0.105)]
    s.add("chest", "Breastplate", loft(plate, n=72, rows=34), "plate")
    s.add("chest", "Breast ridge", w.edge(plate, -90, 0.03, 0.40, 0.011), "plate")
    coat = w.grown(plate, 0.010)[:5]

    def folds(t, a):
        return 1 + 0.030 * sin(13 * a + 2 * sin(5 * t)) * (1 - 0.4 * t) + 0.012 * sin(9 * t + 2 * a)
    s.add("chest", "Coat", loft(coat, folds, n=90, rows=30, arc=(-58, 238)), "cloth", solid=0.014)
    for a in (-58, 238):
        s.add("chest", "Coat edge", w.edge(w.grown(coat, 0.012), a, -0.03, 0.42, 0.017), "trim")
    s.add("chest", "Gorget", loft([(0, 0.0, 0.410, 0.225, 0.172), (0, 0.0, 0.468, 0.128, 0.128), (0, 0.0, 0.520, 0.122, 0.128)],
                                  caps=False, rows=10), "steel", solid=0.010)
    w.belt(s, 0.0, 0.034, 0.070, "leather")
    s.add("chest", "Sword baldric", w.strap(coat, [(238, 0.36), (190, 0.41), (140, 0.36), (80, 0.22), (20, 0.05)], (0.034,), 0.014), "leather")
    tails = w.skirt(s, j, "Coat tails", "cloth", 0.180, -0.110, 1.04, 18, 0.085)
    s.parti("Coat tails", "cloth2", lambda i: ((i % 144 + 4) // 8) % 2)
    w.hem(s, j, tails, "trim", 13, 18 * 8)
    w.skirt(s, j, "Fauld", "steel", 0.170, -0.090, 0.98, 6, 0.01, arc=(-116, -64), off=0.030)
    w.sleeve(s, j, "cloth2", 0.100, 0.070, 0.055, to=0.45)
    w.ring(s, j, 0.44, 0.083)
    w.cuff(s, j, "dark", 0.074, 0.054, name="Vambrace", elbow=0.070)
    w.hands(s, "dark")
    w.legs(s, j, "hose", "boot", 0.55)
    w.scabbard(s)
    w.sword(s)


def archer(s, j):
    w.face(s, "short")
    w.hood(s)
    w.trunk(s, "leather", 0.010, lambda t, a: 1 + 0.010 * sin(14 * a), name="Jerkin")
    s.add("chest", "Placket", w.edge(w.TRUNK, -90, -0.02, 0.36, 0.010, 0.010), "belt")
    s.add("chest", "Buttons", join(*(ball((0, -0.185 - 0.055 * sin(pi * z / 0.42), z), 0.013, 8) for z in (0.07, 0.15, 0.23))), "brass")
    s.add("chest", "Baldric", w.strap(w.TRUNK, [(-10, 0.02), (-60, 0.12), (-110, 0.26), (-150, 0.38)], (0.020,), 0.012), "belt")
    w.belt(s, 0.0, 0.026, 0.052)
    shirt = w.skirt(s, j, "Shirt tails", "cloth2", 0.150, -0.115, 0.96, 14, 0.085)
    w.skirt(s, j, "Jerkin tails", "leather", 0.180, -0.040, 0.92, 9, 0.060, off=0.020, ragged=0.030)
    w.hem(s, j, shirt, "trim", 13, 14 * 8, 0.011)
    w.sleeve(s, j, "cloth2", 0.096, 0.066, to=0.55, bands=5)
    w.ring(s, j, 0.52, 0.080)
    w.cuff(s, j, "leather", 0.068, 0.052, name="Bracer")
    w.hands(s, "skin")
    w.legs(s, j, "hose", "boot", 0.60)
    s.add("chest", "Pouch", w.pouch((-0.215, -0.085, -0.045), (0.045, 0.034, 0.050), -60), "leather", voxel=0.008, soft=2, sharp=0)
    w.quiver(s)
    w.bow(s, j)


def sapper(s, j):
    w.face(s, "full", brows=False)
    w.kettle(s)

    def shirt(t, a):
        return 1 + 0.030 * sin(13 * a + 3 * t) + 0.015 * sin(12 * t + 2 * a)
    w.trunk(s, "cloth", 0.012, shirt, name="Shirt")
    s.add("chest", "Collar", loft([(0, 0, 0.440, 0.150, 0.140), (0, -0.004, 0.505, 0.138, 0.140)], lambda t, a: 1 + 0.03 * sin(12 * a),
                                  arc=(-78, 258), rows=8), "cloth", solid=0.014)
    bib = w.grown(w.TRUNK, 0.030)[:4]
    s.add("chest", "Apron bib", loft(bib, lambda t, a: 1 + 0.008 * sin(9 * a + 14 * t), arc=(-132, -48), rows=20), "leather", solid=0.014)
    s.add("chest", "Bib seams", join(*(w.edge(w.grown(bib, 0.014), a, -0.03, 0.33, 0.009) for a in (-132, -48))), "trim")
    s.add("chest", "Straps", join(
        w.strap(w.TRUNK, [(-128, 0.32), (-128, 0.42), (-180, 0.455), (-232, 0.40), (-275, 0.20), (-310, 0.03)], (0.020,), 0.022),
        w.strap(w.TRUNK, [(-52, 0.32), (-52, 0.42), (0, 0.455), (52, 0.40), (95, 0.20), (130, 0.03)], (0.020,), 0.022)), "leather")
    w.belt(s, 0.0, 0.040, 0.056)
    shirt = w.skirt(s, j, "Shirt tails", "cloth", 0.160, -0.080, 0.80, 14, 0.055)
    w.skirt(s, j, "Apron", "leather", 0.180, -0.140, 1.04, 7, 0.030, arc=(-134, -46), off=0.056)
    w.hem(s, j, shirt, "trim", 13, 14 * 8, 0.011)
    w.sleeve(s, j, "cloth2", 0.106, 0.070, 0.085, to=0.80)
    w.ring(s, j, 0.50, 0.090)
    w.cuff(s, j, "belt", 0.080, 0.058, 0.52, name="Glove cuff")
    w.hands(s, "belt")
    w.legs(s, j, "hose", "boot", 0.72, top=0.094)
    s.add("chest", "Pouches", join(w.pouch((-0.245, -0.045, -0.055), (0.050, 0.040, 0.060), -75),
                                   w.pouch((-0.205, 0.130, -0.050), (0.050, 0.038, 0.055), -140),
                                   w.pouch((0.235, 0.080, -0.050), (0.050, 0.038, 0.055), 110)), "leather", voxel=0.008, soft=2, sharp=0)
    s.add("chest", "Satchel", join(w.pouch((0.0, 0.225, 0.075), (0.120, 0.062, 0.095), 180), box((0, 0.285, 0.110), (0.20, 0.022, 0.090))),
          "leather", voxel=0.008, soft=2, sharp=0)
    s.add("chest", "Satchel clasp", ball((0, 0.300, 0.070), 0.016, 10), "brass")
    s.add("chest", "Mallet haft", tube([(0.10, -0.250, 0.05), (0.125, -0.310, -0.14)], [0.014, 0.014]), "wood")
    s.add("chest", "Mallet head", box((0.098, -0.252, 0.050), (0.105, 0.050, 0.052), (0, 8, 0)), "dark", bevel=0.007)
    s.add("chest", "Rule", moved(join(box((0, 0, 0), (0.016, 0.010, 0.11)), box((0.030, 0, -0.004), (0.016, 0.010, 0.11), (0, 28, 0))),
                                 Matrix.Translation((-0.060, -0.312, -0.095)) @ turn(0, -4, 0)), "brass")
    w.pick(s)


# Hands are (outward, forward, up) from their own shoulder; axis is the direction of the weapon.


def sword_kit(view):
    side = view == "side"
    k = {
        "stance": {"hand": (0.02, 0.43, -0.25), "axis": (0.10, 0.58, 0.81), "free": (0.03, 0.20, -0.42)},
        "ready": {"hand": (0.04, 0.33, -0.06), "axis": (0.05, 0.02, 0.99), "free": (-0.02, 0.38, -0.12), "y": -0.02},
        "strikes": (
            {"hand": (-0.05, 0.50, -0.08), "axis": (0.10, 0.99, 0.02), "free": (0.16, -0.10, -0.34), "y": 0.11, "z": -0.05,
             "hips": (4, 12, 0), "chest": (22, 12, 0), "head": (-14, -8, 0), "footL": (0.05, 0.30, 0, 0), "footR": (0.06, -0.20, 0, 18)},
            {"hand": (-0.06, 0.42, -0.26), "axis": (0.05, 0.86, -0.50), "free": (0.14, -0.14, -0.30), "y": 0.09, "z": -0.08,
             "hips": (0, 18, 0), "chest": (14, 20, 0), "head": (-8, -18, 0), "footL": (0.05, 0.28, 0, 0), "footR": (0.06, -0.20, 0, 18)},
        ),
        "hurt": {"hand": (0.18, 0.10, -0.10), "axis": (0.35, -0.10, 0.93), "free": (0.24, 0.20, -0.16)},
        "limp": {"hand": (0.16, 0.24, -0.20), "axis": (0.10, 0.90, -0.42), "free": (0.24, 0.10, -0.24)},
        "slung": Matrix.Translation((0.200, 0.00, 0.080)) @ turn(0, 0, 0) @ Matrix.Rotation(pi, 4, "X") @ Matrix.Rotation(-0.55, 4, "X"),
    }
    if not side:
        k["stance"] = {"hand": (0.12, 0.20, -0.30), "axis": (0.30, 0.10, 0.95), "free": (0.13, 0.05, -0.41), "face": (0, 1, 0.1)}
        k["ready"] = {"hand": (0.14, 0.14, 0.00), "axis": (0.10, -0.05, 0.99), "free": (0.05, 0.28, -0.22)}
        k["strikes"] = (
            {"hand": (-0.12, 0.42, -0.12), "axis": (-0.78, 0.45, -0.42), "free": (0.18, -0.08, -0.36), "y": 0.08, "z": -0.05,
             "chest": (24, 12, 0), "footL": (0.18, 0.12, 0, 0), "footR": (0.21, -0.05, 0, 0)},
            {"hand": (0.02, 0.40, -0.24), "axis": (0.42, 0.50, -0.75), "free": (0.18, -0.06, -0.34), "y": 0.07, "z": -0.08,
             "chest": (-8, 20, 0), "head": (0, -14, 0), "footL": (0.18, 0.10, 0, 0), "footR": (0.21, -0.05, 0, 0)},
        )
        k["hurt"] = {"hand": (0.26, 0.06, -0.06), "axis": (0.60, 0.0, 0.80), "free": (0.26, 0.10, -0.12)}
    return k


def pick_kit(view):
    side = view == "side"
    k = {
        "stance": {"hand": (0.02, 0.40, -0.27), "axis": (0.10, 0.62, 0.78), "free": (0.03, 0.20, -0.42)},
        "ready": {"hand": (0.00, 0.32, -0.04), "axis": (0.0, 0.10, 0.99), "second": -0.13, "y": -0.02},
        "strikes": (
            {"hand": (-0.08, 0.46, -0.14), "axis": (0.05, 0.98, 0.08), "second": -0.14, "y": 0.10, "z": -0.06, "hips": (4, 14, 0),
             "chest": (12, 16, 0), "head": (-6, -12, 0), "footL": (0.05, 0.28, 0, 0), "footR": (0.06, -0.20, 0, 18)},
            {"hand": (-0.08, 0.40, -0.32), "axis": (0.05, 0.84, -0.54), "second": -0.14, "y": 0.08, "z": -0.10, "hips": (0, 20, 0),
             "chest": (8, 24, 0), "head": (-4, -20, 0), "footL": (0.05, 0.28, 0, 0), "footR": (0.06, -0.20, 0, 18)},
        ),
        "hurt": {"hand": (0.18, 0.12, -0.12), "axis": (0.35, 0.0, 0.93), "free": (0.24, 0.20, -0.16)},
        "limp": {"hand": (0.16, 0.24, -0.22), "axis": (0.10, 0.92, -0.36), "free": (0.24, 0.10, -0.24)},
        "slung": Matrix.Translation((0.02, 0.255, 0.10)) @ Matrix.Rotation(0.6, 4, "Y"),
    }
    if not side:
        k["stance"] = {"hand": (0.12, 0.20, -0.33), "axis": (0.34, 0.10, 0.94), "free": (0.13, 0.05, -0.42), "face": (0, 1, 0.1)}
        k["ready"] = {"hand": (0.10, 0.18, 0.02), "axis": (0.16, -0.10, 0.98), "second": -0.13, "face": (0, 1, 0.1)}
        k["strikes"] = (
            {"hand": (-0.10, 0.42, -0.18), "axis": (-0.55, 0.62, -0.42), "second": -0.14, "y": 0.07, "z": -0.06, "chest": (14, 16, 0),
             "head": (0, -10, 0), "footL": (0.18, 0.12, 0, 0), "footR": (0.21, -0.05, 0, 0)},
            {"hand": (-0.10, 0.38, -0.30), "axis": (0.35, 0.55, -0.76), "second": -0.14, "y": 0.06, "z": -0.10, "chest": (4, 24, 0),
             "head": (0, -16, 0), "footL": (0.18, 0.10, 0, 0), "footR": (0.21, -0.05, 0, 0)},
        )
        k["hurt"] = {"hand": (0.26, 0.06, -0.10), "axis": (0.55, 0.0, 0.84), "free": (0.26, 0.10, -0.12)}
    return k


def bow_kit(view):
    """The bow is in the left hand; its string side (+X of the frame) looks back at the archer."""
    side = view == "side"
    aim = {"hand": (-0.12 if side else 0.02, 0.54, -0.02), "axis": (0.0, 0.10, 0.99), "face": (-1, 0, 0), "elbow": (0.8, 0.0, -0.6),
           "free": (-0.12, 0.10, 0.03), "free_elbow": (0.9, -0.5, 0.15), "draw": 0.44, "arrow": "nocked",
           "chest": (-46, 2, 0) if side else (-38, 2, 0), "head": (46, -6, 0) if side else (38, -10, 0)}
    loosed = {**aim, "draw": 0.0, "arrow": False, "free": (0.10, -0.06, 0.05)}
    second = {**loosed, "hand": (aim["hand"][0], 0.50, 0.12), "axis": (0.0, -0.14, 0.99), "chest": (aim["chest"][0], -8, 0)}
    low = {"hand": (0.02, 0.42, -0.30) if side else (0.17, 0.12, -0.31), "axis": (0.0, 0.34, 0.94) if side else (0.12, 0.10, 0.98),
           "face": (-1, 0, 0) if side else (0.35, 1, 0), "free": (0.02, 0.20, -0.33) if side else (0.10, 0.10, -0.35),
           "free_elbow": (0.55, -0.45, -0.75) if side else (0.8, -0.5, -0.6), "draw": 0.0, "arrow": False}
    half = {**aim, "hand": (0.0, 0.42, -0.14), "draw": 0.0}
    reach = {"free": (0.02, -0.06, 0.20), "free_elbow": (0.8, 0.5, 0.5)}
    return {
        "main": "L",
        "stance": low,
        "back": 0.033,  # the hood stands higher than a helmet from behind
        "ready": aim,
        "strikes": (loosed, second),
        "reload": (
            {**half, "arrow": False, "free": (0.08, 0.10, -0.10), "free_elbow": (0.8, -0.3, -0.5)},
            {**half, "arrow": False, **reach},
            {**half, "arrow": "loose", **reach, "free": (0.03, -0.02, 0.26)},
            {**half, "arrow": "loose", "free": (0.02, 0.20, 0.02), "free_elbow": (0.8, -0.3, -0.4)},
            {**half, "arrow": "nocked", "draw": 0.10, "free": (-0.14, 0.26, -0.06), "free_elbow": (0.8, -0.3, -0.4)},
            {**aim, "draw": 0.28, "free": (-0.13, 0.18, -0.01)},
        ),
        "hurt": {"hand": (0.16, 0.24, -0.16), "axis": (0.25, 0.10, 0.96), "free": (0.24, 0.14, -0.14)},
        "limp": {"hand": (0.16, 0.22, -0.18), "axis": (0.10, 0.80, 0.55), "free": (0.24, 0.10, -0.24)},
        "slung": Matrix.Translation((0.04, 0.300, 0.15)) @ Matrix.Rotation(-0.6, 4, "Y") @ Matrix.Rotation(-pi / 2, 4, "Z"),
    }


SOLDIERS = {
    "swordsman": (swordsman, sword_kit),
    "archer": (archer, bow_kit),
    "sapper": (sapper, pick_kit),
}
