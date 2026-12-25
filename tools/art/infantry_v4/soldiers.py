"""The first three soldiers and the roll of all twenty: outfit and drill of each type."""

from math import cos, pi, sin

from mathutils import Matrix

import drill
import line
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


SOLDIERS = {
    "swordsman": (swordsman, drill.sword_kit),
    "archer": (archer, drill.bow_kit),
    "sapper": (sapper, drill.pick_kit),
    "militia": (line.militia, drill.club_kit),
    "spearman": (line.spearman, drill.spear_kit),
    "pikeman": (line.pikeman, drill.pike_kit),
    "halberdier": (line.halberdier, drill.halberd_kit),
    "billman": (line.billman, drill.bill_kit),
    "rondashier": (line.rondashier, drill.shield_kit),
    "pavise": (line.pavise, drill.pavise_kit),
    "greatsword": (line.greatsword, drill.greatsword_kit),
    "swordmaster": (line.swordmaster, drill.master_kit),
    "crossbowman": (line.crossbowman, drill.crossbow_kit),
    "arquebusier": (line.arquebusier, drill.arquebus_kit),
    "slinger": (line.slinger, drill.sling_kit),
    "standard": (line.standard, drill.banner_kit),
    "drummer": (line.drummer, drill.drum_kit),
    "medic": (line.medic, drill.medic_kit),
    "drill_captain": (line.drill_captain, drill.captain_kit),
    "war_captain": (line.war_captain, drill.axe_kit),
}
