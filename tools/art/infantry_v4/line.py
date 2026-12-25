"""The seventeen other soldiers of the line. Each has one mark of his own that survives the smallest zoom."""

from math import cos, pi, sin

import arms
import headgear as hat
import wardrobe as w
from clay import ball, box, join, loft, mirrored, tube
from figure import turn


def militia(s, j):
    """A levied peasant: straw hat, padded vest over a shirt, a club with nails."""
    w.face(s, "short")
    hat.straw_hat(s)
    w.quilted(s, "cloth", 0.016, 14)
    hat.neckerchief(s, "cloth2")
    w.belt(s, 0.0, 0.030, 0.044)
    tails = w.skirt(s, j, "Vest tails", "cloth", 0.170, -0.085, 0.92, 12, 0.060)
    w.hem(s, j, tails, "trim", 13, 12 * 8, 0.010)
    w.sleeve(s, j, "cream", 0.098, 0.070, 0.075, to=0.72)
    w.hands(s, "skin")
    w.legs(s, j, "hose", "boot", 0.42, cuffed=False)
    s.add("chest", "Pouch", w.pouch((-0.225, -0.060, -0.045), (0.050, 0.038, 0.058), -65), "leather", voxel=0.008, soft=2, sharp=0)
    arms.club(s)


def spearman(s, j):
    """Light foot: a soft cap, a quilted coat, a spear with a tassel."""
    w.face(s, "short")
    hat.felt_cap(s, "cloth2", "cloth")
    w.quilted(s, "cloth", 0.022, 18)
    w.collar(s, "cloth2")
    w.belt(s, 0.0, 0.034, 0.050)
    tails = w.skirt(s, j, "Coat tails", "cloth", 0.175, -0.120, 1.0, 16, 0.070)
    w.hem(s, j, tails, "trim", 13, 16 * 8, 0.012)
    w.sleeve(s, j, "cloth2", 0.100, 0.068, 0.060, to=0.80)
    w.ring(s, j, 0.62, 0.078)
    w.cuff(s, j, "leather", 0.068, 0.052, 0.45, name="Bracer")
    w.hands(s, "skin")
    w.legs(s, j, "hose", "boot", 0.55)
    w.sidearm(s)
    arms.spear(s)


def pikeman(s, j):
    """Heavy foot: a crested morion, a bright breastplate, full slashed sleeves and a very long pike."""
    w.face(s, "short")
    hat.morion(s, "plate")
    w.cuirass(s)
    w.gorget(s)
    w.sash(s, j, "cloth")
    hose = w.skirt(s, j, "Trunk hose", "cloth", 0.170, -0.150, 1.06, 12, 0.075)
    s.parti("Trunk hose", "cloth2", lambda i: ((i % 96) // 4) % 2)
    w.hem(s, j, hose, "trim", 13, 12 * 8, 0.012)
    w.striped_sleeve(s, j, 0.120, 0.076, 0.66)
    w.ring(s, j, 0.60, 0.086)
    w.cuff(s, j, "leather", 0.076, 0.056, 0.55, name="Glove cuff")
    w.hands(s, "leather")
    w.legs(s, j, "hose", "boot", 0.45)
    arms.pike(s)


def halberdier(s, j):
    """Guard: a close sallet, a half-armour over a coat in two halves, a broad axe on a pole."""
    w.face(s, "full", brows=False)
    hat.sallet(s, "steel")
    w.cuirass(s, "steel")
    coat = w.grown(w.PLATE, 0.012)[:5]
    s.add("chest", "Tabard", loft(coat, lambda t, a: 1 + 0.010 * sin(12 * a), n=60, rows=28, arc=(-128, -52)), "cloth", solid=0.012)
    s.add("chest", "Tabard back", loft(coat, lambda t, a: 1 + 0.010 * sin(12 * a), n=60, rows=28, arc=(48, 132)), "cloth", solid=0.012)
    s.add("chest", "Tabard edge", join(*(w.edge(w.grown(coat, 0.012), a, -0.03, 0.42, 0.012) for a in (-128, -52, 48, 132))), "trim")
    w.gorget(s)
    w.belt(s, 0.0, 0.040, 0.056)
    tails = w.skirt(s, j, "Tabard tails", "cloth", 0.180, -0.160, 1.04, 14, 0.070)
    s.parti("Tabard tails", "cloth2", lambda i: int((i % 112) // 28 in (0, 3)))
    w.hem(s, j, tails, "trim", 13, 14 * 8, 0.014)
    w.sleeve(s, j, "cloth2", 0.102, 0.072, 0.05, to=0.5, bands=4)
    w.pauldrons(s, j, "steel", 0.100, 1)
    w.cuff(s, j, "dark", 0.074, 0.054, name="Vambrace", elbow=0.066)
    w.hands(s, "dark")
    w.legs(s, j, "hose", "boot", 0.40)
    w.greaves(s, j, "steel")
    arms.halberd(s)


def billman(s, j):
    """Village veteran: an iron cap with mail to the shoulders, a studded jack, a hooked bill."""
    w.face(s, "full", brows=False)
    hat.skullcap(s)
    hat.aventail(s, "mail", 0.285, 0.282)
    hat.mail_drape(s)
    w.brigandine(s, "cloth2", 0.020)
    w.belt(s, 0.0, 0.034, 0.056, "leather")
    tails = w.skirt(s, j, "Jack tails", "cloth", 0.175, -0.155, 1.04, 10, 0.055)
    w.hem(s, j, tails, "trim", 13, 10 * 8, 0.013)
    w.sleeve(s, j, "cloth", 0.106, 0.074, 0.075, to=0.75)
    w.cuff(s, j, "belt", 0.076, 0.056, 0.42, name="Glove cuff")
    w.ring(s, j, 0.46, 0.082)
    w.hands(s, "belt")
    w.legs(s, j, "hose", "boot", 0.60)
    w.sidearm(s)
    arms.bill(s)


def rondashier(s, j):
    """Shield breaker: a combed helmet, plated shoulders, a round shield in quarters."""
    w.face(s, "full", brows=False)
    w.burgonet(s)
    w.brigandine(s, "cloth", 0.022)
    w.gorget(s)
    w.belt(s, 0.0, 0.036, 0.060, "leather")
    tails = w.skirt(s, j, "Brigandine tails", "cloth", 0.175, -0.120, 1.02, 9, 0.040)
    w.hem(s, j, tails, "trim", 13, 9 * 8, 0.015)
    w.sleeve(s, j, "mail", 0.094, 0.070, 0.02, to=0.5)
    w.pauldrons(s, j, "steel", 0.106, 2)
    w.cuff(s, j, "steel", 0.074, 0.056, name="Vambrace", elbow=0.066)
    w.hands(s, "belt")
    w.legs(s, j, "hose", "boot", 0.62)
    w.scabbard(s)
    arms.longsword(s, 0.84, 0.046, 0.075)
    arms.round_shield(s)


def pavise(s, j):
    """The walking wall: an iron hat, a thick coat, a shield as tall as his chest and thighs."""
    w.face(s, "full", brows=False)
    w.kettle(s)
    w.quilted(s, "cloth2", 0.026, 14)
    w.collar(s, "cloth", 0.030)
    w.belt(s, 0.0, 0.040, 0.060)
    tails = w.skirt(s, j, "Coat tails", "cloth", 0.180, -0.130, 1.04, 12, 0.060)
    w.hem(s, j, tails, "trim", 13, 12 * 8, 0.013)
    w.sleeve(s, j, "cloth", 0.106, 0.074, 0.060, to=0.70)
    w.ring(s, j, 0.58, 0.084)
    w.cuff(s, j, "leather", 0.076, 0.056, 0.50, name="Glove cuff")
    w.hands(s, "leather")
    w.legs(s, j, "hose", "boot", 0.62)
    w.scabbard(s)
    arms.falchion(s)
    arms.pavise(s)


def greatsword(s, j):
    """Double-pay mercenary: a wide feathered bonnet, slashed sleeves, a sword as long as he is."""
    w.face(s, "full", brows=False)
    hat.bonnet(s, "cloth", "cloth2")
    w.cuirass(s)
    w.gorget(s, "plate")
    w.belt(s, 0.0, 0.036, 0.060, "leather")
    hose = w.skirt(s, j, "Trunk hose", "cloth", 0.180, -0.185, 1.10, 14, 0.090)
    s.parti("Trunk hose", "cloth2", lambda i: ((i % 112) // 4) % 2)
    w.hem(s, j, hose, "trim", 13, 14 * 8, 0.013)
    w.striped_sleeve(s, j, 0.128, 0.080, 0.72, bands=3)
    w.ring(s, j, 0.66, 0.088)
    w.cuff(s, j, "dark", 0.076, 0.056, 0.58, name="Gauntlet cuff")
    w.hands(s, "dark")
    w.legs(s, j, "hose", "boot", 0.40)
    w.greaves(s, j)
    arms.greatsword(s)


def swordmaster(s, j):
    """Veteran of the guard: bright harness, a plumed sallet, a short cloak on the shoulders."""
    w.face(s, "short", brows=False)
    hat.sallet(s, "plate")
    hat.plume(s, (0.020, 0.120, 0.350), "feather", 1.05, lean=0.13)
    w.cuirass(s)
    w.gorget(s, "plate")
    w.cloak(s, "cloth", -0.22, 0.345)
    s.add("chest", "Order", ball((0, -0.232, 0.270), (0.034, 0.014, 0.034), 14), "brass")
    s.add("chest", "Order chain", mirrored(tube([(0.010, -0.228, 0.300), (0.090, -0.196, 0.375), (0.150, -0.110, 0.440)], [0.011], n=8)), "trim")
    w.sash(s, j, "cloth2")
    tails = w.skirt(s, j, "Surcoat tails", "cloth", 0.180, -0.140, 1.02, 16, 0.080)
    w.hem(s, j, tails, "trim", 13, 16 * 8, 0.014)
    w.sleeve(s, j, "cloth2", 0.100, 0.072, 0.05, to=0.62)
    w.pauldrons(s, j, "plate", 0.110, 1)
    w.cuff(s, j, "plate", 0.076, 0.056, name="Vambrace", elbow=0.070)
    w.hands(s, "dark")
    w.legs(s, j, "hose", "boot", 0.40)
    w.greaves(s, j)
    w.scabbard(s)
    arms.longsword(s, 1.00, 0.040, 0.17, "brass")


def crossbowman(s, j):
    """Town marksman: a leather cap over a mail hood, a belted coat, a case of bolts on the hip."""
    w.face(s, "short")
    hat.coif(s, "mail", "leather")
    w.brigandine(s, "cloth", 0.016)
    w.belt(s, 0.0, 0.032, 0.056, "leather")
    tails = w.skirt(s, j, "Coat tails", "cloth", 0.175, -0.130, 1.0, 14, 0.070)
    s.parti("Coat tails", "cloth2", lambda i: ((i % 112 + 4) // 8) % 2)
    w.hem(s, j, tails, "trim", 13, 14 * 8, 0.012)
    w.sleeve(s, j, "cloth2", 0.100, 0.070, 0.060, to=0.62)
    w.ring(s, j, 0.56, 0.082)
    w.cuff(s, j, "leather", 0.072, 0.054, 0.48, name="Bracer")
    w.hands(s, "skin")
    w.legs(s, j, "hose", "boot", 0.60)
    s.add("chest", "Bolt case", join(tube([(-0.250, 0.045, 0.060), (-0.280, 0.075, -0.180)], [0.058, 0.066], flat=0.75)), "leather")
    s.add("chest", "Bolts", join(*(tube([(-0.250 + x, 0.045 + y, 0.04), (-0.244 + x, 0.040 + y, 0.125)], [0.016, 0.018], n=8, rows=4)
                                   for x, y in ((-0.025, 0.0), (0.020, 0.018), (0.012, -0.026), (-0.010, 0.030)))), "feather")
    s.add("chest", "Case strap", w.strap(w.TRUNK, [(-190, 0.04), (-150, 0.14), (-110, 0.28), (-70, 0.40)], (0.017,), 0.024), "belt")
    s.add("chest", "Claw", tube([(0.0, -0.215, -0.030), (0.02, -0.245, -0.090), (-0.02, -0.255, -0.120)], [0.012, 0.010]), "dark")
    arms.crossbow(s, j)


def arquebusier(s, j):
    """Powder and match: a broad felt hat with a feather, wooden charges across the chest."""
    w.face(s, "full")
    hat.slouch(s)
    w.trunk(s, "cloth", 0.014, lambda t, a: 1 + 0.018 * sin(12 * a), name="Doublet")
    s.add("chest", "Buttons", join(*(ball((0, -0.182 - 0.052 * sin(pi * z / 0.42), z), 0.013, 8) for z in (0.06, 0.13, 0.20, 0.27, 0.34))), "trim")
    w.collar(s, "cream", 0.024)
    w.belt(s, 0.0, 0.030, 0.050)
    hose = w.skirt(s, j, "Breeches", "cloth2", 0.165, -0.170, 1.02, 12, 0.070)
    w.hem(s, j, hose, "trim", 13, 12 * 8, 0.012)
    w.skirt(s, j, "Doublet tails", "cloth", 0.180, -0.050, 0.94, 8, 0.050, off=0.018)
    w.striped_sleeve(s, j, 0.112, 0.070, 0.80)
    w.ring(s, j, 0.76, 0.074)
    w.hands(s, "belt")
    w.legs(s, j, "hose", "boot", 0.62)
    w.powder(s)
    arms.arquebus(s, j)


def slinger(s, j):
    """Skirmisher of the hills: a wound scarf, bare arms, a bag of stones."""
    w.face(s, "short")
    hat.head_wrap(s, "cloth")
    w.trunk(s, "cloth2", 0.010, lambda t, a: 1 + 0.028 * sin(11 * a + 3 * t) + 0.012 * sin(12 * t), name="Tunic")
    s.add("chest", "Hide vest", loft(w.grown(w.TRUNK, 0.026)[:5], lambda t, a: 1 + 0.020 * sin(19 * a + 7 * t), n=80, rows=24, arc=(-52, 232)), "fur", solid=0.014, sharp=0)
    w.belt(s, 0.0, 0.032, 0.046)
    tails = w.skirt(s, j, "Tunic tails", "cloth", 0.165, -0.130, 0.98, 12, 0.075, ragged=0.030)
    w.hem(s, j, tails, "trim", 13, 12 * 8, 0.010)
    w.sleeve(s, j, "cloth2", 0.098, 0.082, 0.07, to=0.10)
    w.cuff(s, j, "skin", 0.066, 0.050, 0.0, name="Forearm")
    w.cuff(s, j, "leather", 0.064, 0.056, 0.62, name="Wrist wrap")
    w.hands(s, "skin")
    w.legs(s, j, "hose", "boot", 0.50, cuffed=False)
    s.add("chest", "Stone bag", join(w.pouch((-0.255, 0.010, -0.070), (0.066, 0.052, 0.082), -85), w.pouch((-0.200, -0.140, -0.050), (0.046, 0.036, 0.050), -40)),
          "leather", voxel=0.008, soft=2, sharp=0)
    s.add("chest", "Stones", join(*(ball((-0.262 + x, 0.010 + y, 0.010), 0.030, 10) for x, y in ((-0.02, -0.03), (0.02, 0.0), (-0.015, 0.032)))), "steel")
    s.add("chest", "Bag strap", w.strap(w.TRUNK, [(-180, 0.02), (-140, 0.16), (-105, 0.28), (-65, 0.41)], (0.020,), 0.036), "leather")
    arms.sling(s, j)


def standard(s, j):
    """The colours: a plumed helmet, a parade cloak, a flag seen from any distance."""
    w.face(s, "short", brows=False)
    w.burgonet(s)
    hat.plume(s, (0.020, 0.110, 0.380), "feather", 0.92, lean=0.12)
    w.cuirass(s)
    w.gorget(s, "plate")
    w.cloak(s, "cloth2", -0.16, 0.335)
    s.add("chest", "Flag sash", w.strap(w.grown(w.PLATE, 0.006), [(-20, 0.02), (-60, 0.12), (-105, 0.26), (-150, 0.39)], (0.036,), 0.010), "cloth")
    w.belt(s, 0.0, 0.036, 0.060, "leather")
    tails = w.skirt(s, j, "Coat tails", "cloth", 0.180, -0.140, 1.04, 16, 0.085)
    s.parti("Coat tails", "cloth2", lambda i: ((i % 128 + 4) // 8) % 2)
    w.hem(s, j, tails, "trim", 13, 16 * 8, 0.014)
    w.striped_sleeve(s, j, 0.112, 0.072, 0.60)
    w.ring(s, j, 0.56, 0.082)
    w.cuff(s, j, "leather", 0.076, 0.056, 0.50, name="Glove cuff")
    w.hands(s, "leather")
    w.legs(s, j, "hose", "boot", 0.58)
    w.scabbard(s)
    arms.banner(s, j)


def drummer(s, j):
    """The beat of the march: a feathered cap, a white ruff, a painted drum."""
    w.face(s, "none")
    hat.felt_cap(s, "cloth", "cloth2")
    hat.plume(s, (0.100, 0.060, 0.320), "feather", 0.95, lean=0.02)
    w.trunk(s, "cloth", 0.012, lambda t, a: 1 + 0.016 * sin(12 * a), name="Doublet")
    s.add("chest", "Doublet lace", join(*(box((0, -0.196 - 0.052 * sin(pi * z / 0.42), z), (0.150 + 0.16 * z, 0.014, 0.014)) for z in (0.20, 0.265, 0.33))), "trim")
    w.ruff(s)
    s.add("chest", "Drum strap", w.strap(w.TRUNK, [(-30, 0.02), (-20, 0.20), (-35, 0.41)], (0.022,), 0.022), "leather")
    s.add("chest", "Drum strap back", w.strap(w.TRUNK, [(-35, 0.41), (60, 0.42), (150, 0.24), (210, 0.03)], (0.022,), 0.022), "leather")
    w.belt(s, 0.0, 0.030, 0.050)
    hose = w.skirt(s, j, "Trunk hose", "cloth", 0.165, -0.150, 1.02, 12, 0.075)
    s.parti("Trunk hose", "cloth2", lambda i: ((i % 96) // 4) % 2)
    w.hem(s, j, hose, "trim", 13, 12 * 8, 0.012)
    w.striped_sleeve(s, j, 0.112, 0.070, 0.78)
    w.ring(s, j, 0.76, 0.074)
    w.hands(s, "skin")
    w.legs(s, j, "hose", "boot", 0.55)
    arms.drum(s)
    arms.drumsticks(s)


def medic(s, j):
    """Field surgeon: white coif and apron, a cross on the chest, a satchel and a green flask."""
    w.face(s, "short")
    hat.kerchief(s)
    w.trunk(s, "cloth", 0.014, lambda t, a: 1 + 0.022 * sin(12 * a + 2 * t), name="Robe")
    w.shoulder_cape(s, "cloth", 0.250, 0.318)
    bib = w.grown(w.TRUNK, 0.030)[:4]
    s.add("chest", "Apron bib", loft(bib, arc=(-128, -52), rows=20), "cream", solid=0.012)
    s.add("chest", "Cross", join(box((0, -0.226, 0.185), (0.036, 0.020, 0.130)), box((0, -0.226, 0.200), (0.110, 0.020, 0.036))), "cloth2")
    s.add("chest", "Cape clasp", ball((0, -0.190, 0.440), 0.024, 12), "trim")
    w.belt(s, 0.0, 0.036, 0.050)
    robe = w.skirt(s, j, "Robe tails", "cloth", 0.170, -0.230, 1.02, 12, 0.060)
    w.hem(s, j, robe, "trim", 13, 12 * 8, 0.012)
    w.skirt(s, j, "Apron", "cream", 0.185, -0.190, 1.06, 7, 0.030, arc=(-134, -46), off=0.040)
    w.sleeve(s, j, "cloth2", 0.098, 0.076, 0.07, to=0.45)
    w.cuff(s, j, "cream", 0.080, 0.060, 0.36, name="Linen cuff")
    w.hands(s, "skin")
    w.legs(s, j, "hose", "boot", 0.50, cuffed=False)
    s.add("chest", "Satchel", join(w.pouch((-0.262, 0.070, -0.070), (0.110, 0.058, 0.090), -85), box((-0.312, 0.070, -0.040), (0.022, 0.190, 0.090))), "leather", voxel=0.008, soft=2, sharp=0)
    s.add("chest", "Satchel strap", w.strap(w.TRUNK, [(-195, 0.0), (-150, 0.14), (-110, 0.27), (-65, 0.41)], (0.019,), 0.040), "leather")
    s.add("chest", "Bandage rolls", join(*(tube([(0.225, y, -0.030), (0.275, y, -0.030)], [0.034, 0.034], n=14, rows=3) for y in (-0.05, 0.02, 0.09))), "cream")
    arms.cudgel(s)
    arms.flask(s)


def drill_captain(s, j):
    """Master of drill: a plumed parade morion, a long cloak, a pennant over his shoulder."""
    w.face(s, "full", brows=False)
    hat.morion(s, "plate", 0.050)
    hat.plume(s, (-0.020, 0.130, 0.370), "feather", 1.10, lean=-0.14)
    w.cuirass(s)
    w.gorget(s, "plate")
    w.cloak(s, "cloth", -0.46, 0.36)
    w.sash(s, j, "cloth2")
    tails = w.skirt(s, j, "Coat tails", "cloth", 0.180, -0.165, 1.06, 16, 0.085)
    s.parti("Coat tails", "cloth2", lambda i: ((i % 128 + 4) // 8) % 2)
    w.hem(s, j, tails, "trim", 13, 16 * 8, 0.016)
    w.striped_sleeve(s, j, 0.116, 0.074, 0.60)
    w.pauldrons(s, j, "plate", 0.104, 1)
    w.ring(s, j, 0.56, 0.086)
    w.cuff(s, j, "leather", 0.078, 0.056, 0.50, name="Glove cuff")
    w.hands(s, "leather")
    w.legs(s, j, "hose", "boot", 0.40)
    w.greaves(s, j)
    w.scabbard(s)
    arms.sabre(s)
    arms.back_banner(s, j, 1.12)


def war_captain(s, j):
    """Terror of the field: a horned helm, a fur mantle, a great axe and a skull on a pole."""
    w.face(s, "full", brows=False)
    hat.sallet(s, "dark")
    hat.horns(s)
    w.cuirass(s, "dark")
    w.cloak(s, "cloth", -0.46, 0.38)
    w.fur_mantle(s)
    s.add("chest", "Mantle chain", tube([(-0.150, -0.235, 0.350), (0, -0.265, 0.300), (0.150, -0.235, 0.350)], [0.014], lambda t, a: 1 + 0.25 * sin(60 * t), n=10, rows=60), "trim")
    s.add("chest", "Mantle discs", mirrored(ball((0.155, -0.240, 0.350), (0.034, 0.020, 0.034), 14)), "brass")
    w.belt(s, 0.0, 0.040, 0.080, "leather")
    tails = w.skirt(s, j, "War skirt", "cloth", 0.180, -0.180, 1.10, 12, 0.070)
    s.parti("War skirt", "cloth2", lambda i: int((i % 96) // 24 in (0, 3)))
    w.hem(s, j, tails, "trim", 13, 12 * 8, 0.016)
    w.sleeve(s, j, "mail", 0.100, 0.072, 0.02, to=0.5)
    w.pauldrons(s, j, "dark", 0.112, 2)
    w.cuff(s, j, "dark", 0.080, 0.058, name="Vambrace", elbow=0.074)
    w.hands(s, "belt")
    w.legs(s, j, "hose", "boot", 0.40, r=(0.114, 0.094, 0.076))
    w.greaves(s, j, "dark")
    arms.war_axe(s)
    arms.back_banner(s, j, 1.10, skull=True)
