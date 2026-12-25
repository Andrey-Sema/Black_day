"""How each weapon is carried: stance, guard, two strikes, reload, hurt, dying and slung for a climb."""

from math import cos, pi, sin, tau

from mathutils import Matrix

from figure import turn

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
        "stance": {"hand": (0.02, 0.40, -0.27), "axis": (0.10, 0.62, 0.78), "free": (0.03, 0.20, -0.42), "second": None},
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
        k["stance"] = {"hand": (0.12, 0.20, -0.33), "axis": (0.34, 0.10, 0.94), "free": (0.13, 0.05, -0.42), "second": None, "face": (0, 1, 0.1)}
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


# --- the rest of the line -----------------------------------------------------

LUNGE = {"footL": (0.05, 0.30, 0, 0), "footR": (0.06, -0.20, 0, 18)}
SQUARE = {"footL": (0.18, 0.12, 0, 0), "footR": (0.21, -0.05, 0, 0)}
ACROSS = (0, 1, 0.1)  # a blade shown flat to the front camera


def pole_kit(view, second=0.34, swing=False, lean=0.52, low=0.0, headdress=None):
    """Two hands on a shaft: upright at rest, levelled in guard, a thrust and a second blow."""
    side = view == "side"
    if side:
        k = {
            "stance": {"hand": (-0.02, 0.26, -0.33 - low), "axis": (0.05, lean, 0.86), "second": second},
            "ready": {"hand": (0.05, 0.08, -0.26), "axis": (0.02, 0.96, 0.24), "second": second + 0.04, "y": 0.02, "z": -0.05, "chest": (-34, 6, 0), "head": (30, -10, 0),
                      "footL": (0.05, 0.24, 0, 0), "footR": (0.06, -0.20, 0, 10)},
            "strikes": (
                {"hand": (-0.02, 0.34, -0.20), "axis": (0.02, 0.995, 0.04), "second": second - 0.04, "y": 0.11, "z": -0.07, "hips": (-10, 12, 0), "chest": (-34, 12, 0),
                 "head": (32, -10, 0), **LUNGE},
                {"hand": (-0.02, 0.30, -0.02), "axis": (0.02, 0.96, -0.30), "second": second - 0.02, "y": 0.10, "z": -0.05, "hips": (-10, 14, 0), "chest": (-34, 16, 0),
                 "head": (32, -16, 0), **LUNGE},
            ),
        }
        if swing:
            k["ready"] = {**k["ready"], "hand": (0.02, 0.18, -0.10), "axis": (0.05, 0.42, 0.90)}
            k["strikes"] = (
                {"hand": (-0.02, 0.34, -0.26), "axis": (0.02, 0.97, -0.10), "second": second, "y": 0.10, "z": -0.08, "hips": (-10, 14, 0), "chest": (-30, 18, 0),
                 "head": (28, -16, 0), **LUNGE},
                k["strikes"][0],
            )
    else:
        k = {
            "stance": {"hand": (0.10, 0.20, -0.26 - low), "axis": (0.16, 0.14, 0.97), "second": None, "free": (0.13, 0.05, -0.41), "face": ACROSS},
            "ready": {"hand": (0.05, 0.20, -0.30), "axis": (-0.42, 0.50, 0.76), "second": second, "face": ACROSS, "z": -0.09},
            "strikes": (
                {"hand": (0.02, 0.26, -0.20), "axis": (-0.24, 0.94, -0.10), "second": second - 0.02, "y": 0.08, "z": -0.10, "chest": (-22, 12, 0), "head": (18, -8, 0),
                 "face": ACROSS, **SQUARE},
                {"hand": (0.06, 0.28, -0.10), "axis": (-0.55, 0.76, -0.30), "second": second - 0.02, "y": 0.07, "z": -0.10, "chest": (-18, 16, 0), "head": (16, -12, 0),
                 "face": ACROSS, **SQUARE},
            ),
        }
        if swing:
            k["ready"] = {**k["ready"], "hand": (0.12, 0.16, -0.10), "axis": (0.30, -0.05, 0.95)}
            k["strikes"] = (
                {"hand": (0.00, 0.30, -0.26), "axis": (-0.62, 0.70, -0.30), "second": second, "y": 0.07, "z": -0.11, "chest": (-14, 18, 0), "head": (12, -12, 0),
                 "face": ACROSS, **SQUARE},
                k["strikes"][0],
            )
    k["hurt"] = {"hand": (0.10, 0.16, -0.24), "axis": (0.20, 0.30, 0.93), "second": second}
    if not side:
        # One hand lets go: the shaft swings clear of the head and off the ground.
        k["hurt"] = {"hand": (0.24, 0.10, -0.12), "axis": (0.42, 0.05, 0.90), "free": (0.26, 0.12, -0.14)}
    k["limp"] = {"hand": (0.14, 0.24, -0.30), "axis": (0.10, 0.26, -0.96), "second": None, "free": (0.24, 0.10, -0.24)}
    k["slung"] = Matrix.Translation((0.03, 0.250, 0.10)) @ Matrix.Rotation(0.16, 4, "Y")
    k.update(headdress or {})
    return k


def spear_kit(view):
    return pole_kit(view)


def pike_kit(view):
    return pole_kit(view, 0.36, lean=0.44)


def halberd_kit(view):
    return pole_kit(view, 0.36, swing=True)


def bill_kit(view):
    return pole_kit(view, 0.34, swing=True)


def banner_kit(view):
    k = pole_kit(view, 0.30, lean=0.24)
    flat = (1, 0, 0) if view == "side" else (0, 1, 0.1)
    for p in (k["stance"], k["ready"], k["hurt"], k["limp"], *k["strikes"]):
        p["face"] = flat
    if view != "side":
        k["stance"]["axis"] = (0.10, 0.08, 0.99)
        k["hurt"].update(hand=(0.30, 0.10, -0.14), axis=(0.14, 0.05, 0.98))
    raised = {"hand": (0.0, 0.26, -0.18), "axis": (0.04, 0.10, 0.99) if view == "side" else (0.10, 0.06, 0.99)}
    k["ready"].update(raised)
    if view == "side":
        k["strikes"][0].update(axis=(0.02, 0.72, 0.68), hand=(-0.02, 0.32, -0.14))
        k["strikes"][1].update(axis=(0.02, 0.92, 0.36), hand=(-0.02, 0.32, -0.10))
    else:
        k["strikes"][0].update(axis=(-0.55, 0.22, 0.80), hand=(0.04, 0.26, -0.16))
        k["strikes"][1].update(axis=(0.46, 0.40, 0.76), hand=(0.06, 0.26, -0.16))
    return k


def club_kit(view):
    k = sword_kit(view)
    k["slung"] = Matrix.Translation((0.04, 0.245, 0.02)) @ Matrix.Rotation(0.5, 4, "Y")
    return k


def master_kit(view):
    """A longsword in both hands, high guard."""
    k = greatsword_kit(view, -0.115)
    if view == "side":
        k["stance"] = {"hand": (0.0, 0.40, -0.28), "axis": (0.08, 0.50, 0.86), "second": -0.115}
    return k


def greatsword_kit(view, second=-0.21):
    side = view == "side"
    if side:
        k = {
            "stance": {"hand": (0.0, 0.34, -0.22), "axis": (0.10, 0.34, 0.93), "second": second},
            "ready": {"hand": (0.04, 0.20, 0.02), "axis": (0.05, -0.20, 0.98), "second": second, "y": -0.02, "chest": (-30, 0, 0), "head": (26, -8, 0)},
            "strikes": (
                {"hand": (-0.04, 0.46, -0.16), "axis": (0.05, 0.99, -0.02), "second": second, "y": 0.11, "z": -0.07, "hips": (4, 14, 0), "chest": (12, 16, 0),
                 "head": (-6, -12, 0), **LUNGE},
                {"hand": (-0.04, 0.42, -0.26), "axis": (0.05, 0.88, -0.46), "second": second, "y": 0.09, "z": -0.09, "hips": (0, 20, 0), "chest": (8, 24, 0),
                 "head": (-4, -20, 0), **LUNGE},
            ),
        }
    else:
        k = {
            "stance": {"hand": (0.02, 0.26, -0.26), "axis": (0.34, 0.06, 0.94), "second": second, "face": ACROSS},
            "ready": {"hand": (0.12, 0.14, 0.02), "axis": (0.34, -0.14, 0.93), "second": second, "face": ACROSS},
            "strikes": (
                {"hand": (-0.06, 0.36, -0.18), "axis": (-0.70, 0.60, -0.34), "second": second, "y": 0.07, "z": -0.09, "chest": (18, 16, 0), "head": (-4, -10, 0),
                 "face": ACROSS, **SQUARE},
                {"hand": (-0.04, 0.36, -0.28), "axis": (0.60, 0.62, -0.42), "second": second, "y": 0.06, "z": -0.11, "chest": (0, 24, 0), "head": (0, -16, 0),
                 "face": ACROSS, **SQUARE},
            ),
        }
    k["hurt"] = {"hand": (0.12, 0.18, -0.20), "axis": (0.35, 0.05, 0.93), "second": second}
    if not side:
        k["hurt"] = {"hand": (0.26, 0.08, -0.12), "axis": (0.70, 0.05, 0.70), "second": None, "free": (0.26, 0.12, -0.14)}
    k["limp"] = {"hand": (0.16, 0.24, -0.22), "axis": (0.10, 0.80, -0.60), "second": None, "free": (0.24, 0.10, -0.24)}
    k["slung"] = Matrix.Translation((0.10, 0.275, 0.42)) @ Matrix.Rotation(pi + 0.42, 4, "Y")
    return k


def shield_kit(view, board=None):
    """Sword and shield. From the side the shield arm is the near one, as the old drawings had it."""
    k = sword_kit(view)
    hold = board or {"free": (0.03, 0.28, -0.20), "face2": (0.72, 0.62, 0.05)}
    guard = {**hold, "free": (hold["free"][0], hold["free"][1] + 0.05, hold["free"][2] + 0.10)}
    if view == "side":
        k["main"] = "L"
        for p in (k["stance"], *k["strikes"]):
            p["hand"] = (p["hand"][0], p["hand"][1] + 0.03, p["hand"][2])
        turned = {"chest": (14, 4, 0), "head": (-16, -9, 0)}
        k["stance"].update(turned)
        k["strikes"] = tuple({**p, "chest": (-14, 12, 0), "head": (10, -10, 0), **guard, "free": (0.06, 0.16, guard["free"][2])} for p in k["strikes"])
        k["ready"] = {**k["ready"], **guard}
    else:
        hold = {"free": (0.10, 0.24, -0.24), "face2": (0.25, 0.96, 0.05)}
        if board:
            hold["free"] = (0.08, 0.25, -0.30)
        guard = {**hold, "free": (0.00, 0.30, hold["free"][2] + 0.08)}
        k["ready"] = {**k["ready"], **guard}
        k["strikes"] = tuple({**p, **hold} for p in k["strikes"])
    k["stance"].update(hold)
    k["hurt"] = {**k["hurt"], **hold, "free": (hold["free"][0] + (0.06 if view == "side" else -0.06), hold["free"][1], hold["free"][2] + (0.02 if view == "side" else -0.02))}
    if view != "side":
        k["hurt"].update(hand=(0.36, 0.06, 0.02), roll=12)
    k["limp"] = {**k["limp"], "free": (0.20, 0.24, -0.20), "face2": (0.3, 0.95, 0.0)}
    k["slung2"] = Matrix.Translation((0.0, 0.215, 0.140))
    return k


def pavise_kit(view):
    k = shield_kit(view, {"free": (0.03, 0.30, -0.27), "face2": (0.66, 0.70, 0.02)})
    k["slung2"] = Matrix.Translation((0.0, 0.215, 0.100))
    return k


def captain_kit(view):
    k = sword_kit(view)
    k["ready"] = {**k["ready"], "axis": (0.05, 0.25, 0.96)}
    k["limp"]["slide"] = 0.90  # the plume and the pennant lie behind his head
    return k


def axe_kit(view):
    """The great axe rides in one fist and falls from both."""
    k = pick_kit(view)
    if view == "side":
        k["stance"] = {"hand": (0.02, 0.38, -0.25), "axis": (0.10, 0.48, 0.87), "free": (0.03, 0.20, -0.42), "second": None}
    k["limp"]["slide"] = 0.95
    return k


def aimed(view, hand, second, cant):
    """A stock at the shoulder: the chest turns away, the head stays on the target."""
    if view == "side":
        return {"hand": (0.02, 0.24, -0.05), "axis": (0.0, 1.0, 0.03), "face": cant, "second": second, "elbow": (0.9, -0.1, -0.5), "free_elbow": (0.2, -0.2, -1.0),
                "chest": (-44, 4, 0), "head": (42, -4, 0), "y": 0.02}
    return {"hand": (-0.05, 0.22, -0.05), "axis": (-0.12, 0.98, -0.12), "face": (0.25, 0, 1), "second": second, "elbow": (0.9, -0.1, -0.5), "free_elbow": (0.3, -0.2, -1.0),
            "chest": (-26, 4, 0), "head": (24, -6, 0), "y": 0.02}


def crossbow_kit(view):
    side = view == "side"
    cant = (0.62, 0, 0.78)
    aim = {**aimed(view, None, 0.30, cant), "draw": 1.0, "arrow": "nocked"}
    loosed = {**aim, "draw": 0.0, "arrow": False}
    kick = {**loosed, "chest": (aim["chest"][0], -5, 0), "axis": (aim["axis"][0], 0.98, 0.14 if side else 0.05), "y": -0.02}
    low = {"hand": (0.02, 0.18, -0.28) if side else (0.04, 0.18, -0.28), "axis": (-0.05, 0.93, 0.36) if side else (-0.62, 0.62, 0.42), "face": cant if side else (0.35, 0.45, 0.9),
           "second": 0.30, "draw": 0.0, "arrow": False}
    # The stirrup goes to the ground, the string comes up, then a bolt from the case.
    bent = {"hand": (0.00, 0.34, -0.30), "axis": (-0.04, 0.16, -0.98) if side else (-0.10, 0.16, -0.98), "face": (0.4, 1, 0) if side else (0.1, 1, 0.1), "second": None, "arrow": False,
            "hips": (-12 if side else 0, 26, 0), "chest": (-14 if side else 0, 16, 0), "head": (16 if side else 0, -4, 0), "z": -0.08, "y": -0.04}
    load = {**low, "hand": (0.02, 0.22, -0.20), "axis": (-0.04, 0.97, 0.20) if side else (-0.45, 0.80, 0.30), "draw": 1.0}
    return {
        "stance": low,
        "ready": aim,
        "strikes": (loosed, kick),
        "reload": (
            {**bent, "second": 0.27, "draw": 0.0},
            {**bent, "second": 0.18, "draw": 0.55, "chest": (bent["chest"][0], 10, 0)},
            {**bent, "second": 0.09, "draw": 1.0, "chest": (bent["chest"][0], 2, 0), "hips": (bent["hips"][0], 16, 0)},
            {**load, "second": None, "free": (0.06, 0.02, -0.40), "arrow": False},
            {**load, "second": None, "free": (-0.12, 0.26, -0.14), "arrow": "nocked"},
            {**load, "arrow": "nocked"},
        ),
        "hurt": {"hand": (0.10, 0.18, -0.24), "axis": (0.10, 0.80, 0.50), "second": 0.28},
        "limp": {"hand": (0.16, 0.24, -0.22), "axis": (0.10, 0.80, -0.55), "second": None, "free": (0.24, 0.10, -0.24)},
        "slung": Matrix.Translation((0.02, 0.265, 0.12)) @ Matrix.Rotation(0.5, 4, "Y") @ Matrix.Rotation(pi, 4, "Z"),
    }


def arquebus_kit(view):
    side = view == "side"
    aim = aimed(view, None, 0.36, (0.10, 0, 1))
    kick = {**aim, "chest": (aim["chest"][0], -6, 0), "axis": (aim["axis"][0], 0.96, 0.20 if side else 0.05), "y": -0.03}
    high = {**kick, "axis": (aim["axis"][0], 0.92, 0.36 if side else 0.16), "chest": (aim["chest"][0], -9, 0)}
    low = {"hand": (0.02, 0.16, -0.30), "axis": (-0.04, 0.88, 0.48) if side else (-0.55, 0.50, 0.66), "face": (0.2, 0, 1) if side else (0.2, 0.6, 0.8), "second": 0.34}
    # The butt stands on the ground; powder, ball and rod go in from the muzzle.
    up = {"hand": (-0.06, 0.32, -0.46) if side else (-0.12, 0.30, -0.46), "axis": (0.0, 0.10, 0.99), "face": (0, -1, 0.1), "second": None, "chest": (-10 if side else 0, 10, 0),
          "head": (8 if side else 0, 2, 0), "free_elbow": (0.9, -0.2, 0.1)}
    return {
        "stance": low,
        "ready": aim,
        "strikes": (kick, high),
        "reload": (
            {**up, "second": 0.45},
            {**up, "second": 0.76},
            {**up, "second": 0.90, "arrow": "loose"},
            {**up, "second": 0.66, "arrow": "loose"},
            {**up, "second": 0.84, "arrow": "loose"},
            {**low, "hand": (0.02, 0.20, -0.18), "axis": (-0.03, 0.94, 0.32) if side else (-0.40, 0.70, 0.55)},
        ),
        "hurt": {"hand": (0.10, 0.18, -0.24), "axis": (0.10, 0.75, 0.62), "second": 0.32},
        "limp": {"hand": (0.16, 0.24, -0.24), "axis": (0.10, 0.60, -0.78), "second": None, "free": (0.24, 0.10, -0.24)},
        "slung": Matrix.Translation((0.02, 0.265, 0.06)) @ Matrix.Rotation(0.42, 4, "Y") @ Matrix.Rotation(pi, 4, "Z"),
    }


def sling_kit(view):
    side = view == "side"
    low = {"hand": (0.06, 0.22, -0.34) if side else (0.16, 0.12, -0.36), "axis": (0.0, 0.4, 0.9), "free": (0.05, 0.20, -0.36), "cord": (0.02, 0.06, -0.34), "arrow": "nocked"}
    whirl = []
    for i in range(6):
        a = tau * i / 6
        whirl.append({"hand": (0.02 + 0.03 * cos(a), 0.10 + 0.05 * sin(a), 0.30), "elbow": (0.8, 0.0, 0.3), "axis": (0, 0.2, 1),
                      "cord": (0.36 * cos(a), 0.40 * sin(a), 0.10), "free": (0.06, 0.40, -0.02), "chest": (-34 if side else -10, -2, 0), "head": (30 if side else 8, -8, 0)})
    thrown = {"hand": (-0.08, 0.50, 0.06), "axis": (0, 0.9, 0.4), "cord": (-0.02, 0.40, -0.06), "arrow": False, "free": (0.14, -0.14, -0.26), "y": 0.09, "z": -0.05,
              "chest": (16, 14, 0), "head": (-10, -10, 0), **(LUNGE if side else SQUARE)}
    under = {**thrown, "hand": (-0.02, 0.46, -0.10), "cord": (-0.02, 0.30, 0.26), "chest": (10, 8, 0)}
    fetch = {**low, "arrow": False, "cord": (0.0, 0.03, -0.34)}
    return {
        "stance": low,
        "ready": tuple(whirl),
        "strikes": (thrown, under),
        "reload": (
            {**fetch, "free": (0.02, 0.10, -0.40)},
            {**fetch, "hand": (0.02, 0.32, -0.16), "cord": (-0.06, 0.02, -0.30), "free": (-0.05, 0.10, -0.40)},
            {**fetch, "hand": (0.02, 0.34, -0.06), "cord": (-0.10, 0.02, -0.26), "free": (-0.10, 0.30, -0.36)},
            {**low, "hand": (0.02, 0.34, -0.02), "cord": (-0.12, 0.02, -0.26), "free": (-0.12, 0.32, -0.30)},
            {**low, "hand": (0.06, 0.24, 0.04), "cord": (-0.04, 0.14, -0.32), "free": (0.0, 0.34, -0.20)},
            {**whirl[1], "cord": (0.10, 0.30, -0.22)},
        ),
        "hurt": {"hand": (0.20, 0.14, -0.14), "free": (0.24, 0.16, -0.16), "cord": (0.12, -0.05, -0.30)},
        "limp": {"hand": (0.18, 0.22, -0.20), "free": (0.24, 0.10, -0.24), "cord": (0.05, 0.30, -0.10)},
        "slung": Matrix.Translation((0.0, 0.2, 0.0)),
    }


def drum_kit(view):
    """The right stick is the weapon, the left the other hand; both rest over the drum."""
    side = view == "side"

    def beat(right, left):
        return {"hand": (-0.10, 0.36, -0.30 + 0.20 * right), "axis": (-0.45, 0.70, -0.45 + 0.9 * right), "elbow": (0.8, -0.3, -0.5),
                "free": (-0.10, 0.36, -0.30 + 0.20 * left), "axis2": (-0.45, 0.70, -0.45 + 0.9 * left), "free_elbow": (0.8, -0.3, -0.5)}
    rest = beat(0.12, 0.12)
    drums = tuple(beat(*h) for h in ((0.0, 0.8), (0.35, 0.5), (0.8, 0.0), (0.5, 0.35), (0.1, 0.9), (0.9, 0.1)))
    strikes = ({**beat(1.5, 0.0), "chest": (-14 if side else 4, -6, 0), "head": (14 if side else 0, -14, 0)},
               {**beat(0.0, 1.5), "chest": (-26 if side else -4, -6, 0), "head": (22 if side else 0, -14, 0)})
    return {"stance": rest, "ready": drums, "strikes": strikes,
            "hurt": {"hand": (0.10, 0.24, -0.12), "axis": (0.3, 0.5, 0.8), "free": (0.12, 0.24, -0.12)},
            "limp": {"hand": (0.20, 0.20, -0.20), "axis": (0.2, 0.7, -0.6), "free": (0.24, 0.10, -0.24), "axis2": (0.2, 0.7, -0.6)},
            "slung": Matrix.Translation((0.235, 0.02, -0.02)) @ Matrix.Rotation(pi, 4, "X"),
            "slung2": Matrix.Translation((0.245, 0.07, -0.02)) @ Matrix.Rotation(pi, 4, "X")}


def medic_kit(view):
    """The flask goes up when he works; the cudgel is for whoever comes too close."""
    k = sword_kit(view)
    side = view == "side"
    hold = {"free": (0.00, 0.34, -0.24) if side else (0.04, 0.26, -0.24), "axis2": (0, 0.1, 1)}
    k["stance"].update(hold)
    if side:
        k["stance"].update(hand=(0.06, 0.22, -0.38), axis=(0.10, 0.75, 0.62))
    k["ready"] = {"hand": k["stance"]["hand"], "axis": k["stance"]["axis"], "free": (-0.02, 0.44, 0.06) if side else (0.02, 0.30, 0.10), "axis2": (0, 0.35, 0.93)}
    k["strikes"] = tuple({**p, "free": (0.10, 0.12, -0.30), "axis2": (0, 0.1, 1)} for p in k["strikes"])
    k["slung"] = Matrix.Translation((0.05, 0.250, 0.02)) @ Matrix.Rotation(0.6, 4, "Y")
    k["slung2"] = Matrix.Translation((0.235, 0.020, -0.090))
    return k
