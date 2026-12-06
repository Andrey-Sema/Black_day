"""The townsfolk: twelve people of the keep and its village, each in five colourways, baked in
Blender with the framework (tools/art/bd) into the sheet TownsfolkArt reads: one row per pose
(TownsfolkArt.Pose: stand, walk, run, talk, work, pray), eight frames each.

Every figure is built from a rig of joints (two-bone IK for arms and legs, a leaning torso)
and dressed in lathed clothes - rings of an ellipse stacked along the body - so a skirt, a
habit, a doublet or a straw hat is one closed surface with the painter's ink on its outline.
Each person has a trade the player can read at a glance: the hat, the apron, the beard, the
staff, the tool they work with (WORK row).

    blender -b -t 4 -P tools/art/bake_townsfolk.py -- --model=3 --colour=2 [--samples=24]
    blender -b -t 4 -P tools/art/bake_townsfolk.py -- --loads
    python3 tools/art/bake_townsfolk.py --contact=/tmp/townsfolk.png

The first writes assets/art/units/townsfolk/townsfolk_<model>_<colour>.png (two digits for the
model), the second townsfolk_loads.png (sack, bucket, basket), the third a contact sheet of
every person's colourways and the work row of each, for review.
"""
import math
import sys
from pathlib import Path

ART = Path(__file__).resolve().parent
ROOT = ART.parents[1]
OUT_DIR = ROOT / "assets/art/units/townsfolk"
sys.path.insert(0, str(ART))

# The sheet (game px; TownsfolkArt.CELL is these times DENSITY).
COLUMNS, ROWS = 8, 6
CELL_W, CELL_H, FOOT = 44, 54, 6
DENSITY = 3
POSES = ("stand", "walk", "run", "talk", "work", "pray")
# A lower camera than the battle's (depth .66): the painted soldiers are drawn nearly in
# elevation, and from above a person reads as a hat and two shoulders.
CAM_DEPTH = .42
CAM_COS = math.sqrt(1 - CAM_DEPTH ** 2)
# Facing: east, turned a third toward the camera so face and chest show (the game mirrors
# the sheet for a walk to the west).
YAW = math.radians(-32)

# ------------------------------------------------------------------------------ colours ---

DYE = {
    "linen": "d6c9a6", "undyed": "b5a584", "russet": "7a4a32", "madder": "973a2c",
    "rose": "a8675a", "woad": "3e5676", "sky": "6b86a2", "weld": "c4a243", "ochre": "a37c3b",
    "green": "4d6a3b", "moss": "6a7347", "grey": "6d6965", "charcoal": "3c3937",
    "plum": "674257", "brown": "5b4130", "tawny": "8a6844", "white": "e4ddcc",
    "black": "2b2624", "teal": "3d6966", "straw": "c8ab68", "leather": "6b4a2e",
    "sand": "b59a6e", "wine": "6e2c33",
}
HAIR = {"black": "2a221d", "brown": "4e3524", "chestnut": "6e4128", "blond": "b08f52",
        "red": "8a4426", "grey": "8f8a82", "white": "d6d0c4"}
SKIN = {"fair": "e8c29b", "warm": "d4a37a", "olive": "b98a62", "tan": "a2714b",
        "deep": "7f5638"}


def way(a, b, c, hair, skin):
    return {"a": a, "b": b, "c": c, "hair": hair, "skin": skin}


# Twelve people. `kind` picks the build; `work` the motion of the WORK row and its tool.
PEOPLE = [
    dict(name="craftsman", kind="craftsman", work="hammer", ways=[
        way("undyed", "brown", "leather", "brown", "warm"),
        way("woad", "grey", "leather", "black", "fair"),
        way("sky", "tawny", "leather", "chestnut", "olive"),
        way("weld", "charcoal", "leather", "red", "fair"),
        way("teal", "brown", "leather", "grey", "tan")]),
    dict(name="market woman", kind="market_woman", work="broom", ways=[
        way("madder", "brown", "white", "brown", "warm"),
        way("woad", "russet", "linen", "chestnut", "fair"),
        way("green", "plum", "white", "black", "olive"),
        way("weld", "woad", "linen", "blond", "fair"),
        way("plum", "charcoal", "sand", "red", "tan")]),
    dict(name="peasant", kind="peasant", work="hoe", ways=[
        way("undyed", "brown", "straw", "brown", "tan"),
        way("moss", "russet", "straw", "black", "warm"),
        way("sky", "tawny", "straw", "blond", "fair"),
        way("ochre", "grey", "straw", "chestnut", "olive"),
        way("linen", "green", "straw", "red", "deep")]),
    dict(name="monk", kind="monk", work="spade", ways=[
        way("brown", "brown", "linen", "brown", "warm"),
        way("grey", "grey", "linen", "grey", "fair"),
        way("black", "black", "white", "black", "olive"),
        way("white", "white", "black", "chestnut", "fair"),
        way("tawny", "tawny", "linen", "white", "tan")]),
    dict(name="stonemason", kind="stonemason", work="pick", ways=[
        way("grey", "brown", "leather", "black", "warm"),
        way("tawny", "charcoal", "leather", "brown", "fair"),
        way("sand", "russet", "leather", "red", "olive"),
        way("moss", "grey", "leather", "chestnut", "tan"),
        way("linen", "woad", "leather", "blond", "deep")]),
    dict(name="old man", kind="old_man", work="staff", ways=[
        way("brown", "grey", "sand", "white", "fair"),
        way("woad", "charcoal", "linen", "white", "warm"),
        way("moss", "tawny", "linen", "grey", "olive"),
        way("wine", "brown", "sand", "white", "fair"),
        way("charcoal", "russet", "linen", "grey", "tan")]),
    dict(name="burgher", kind="burgher", work="write", ways=[
        way("wine", "black", "weld", "brown", "fair"),
        way("teal", "charcoal", "white", "black", "warm"),
        way("woad", "madder", "white", "blond", "fair"),
        way("green", "black", "weld", "chestnut", "olive"),
        way("plum", "grey", "white", "grey", "tan")]),
    dict(name="maiden", kind="maiden", work="sickle", ways=[
        way("sky", "linen", "madder", "blond", "fair"),
        way("rose", "white", "green", "chestnut", "warm"),
        way("green", "linen", "weld", "red", "fair"),
        way("weld", "white", "woad", "brown", "olive"),
        way("teal", "linen", "rose", "black", "tan")]),
    dict(name="baker", kind="baker", work="peel", ways=[
        way("tawny", "white", "white", "brown", "warm"),
        way("russet", "linen", "white", "black", "fair"),
        way("sky", "white", "white", "chestnut", "olive"),
        way("moss", "linen", "white", "red", "fair"),
        way("grey", "white", "white", "grey", "tan")]),
    dict(name="old woman", kind="old_woman", work="beater", ways=[
        way("charcoal", "brown", "grey", "white", "fair"),
        way("plum", "charcoal", "sand", "grey", "warm"),
        way("brown", "black", "linen", "white", "olive"),
        way("woad", "grey", "undyed", "grey", "fair"),
        way("moss", "russet", "sand", "white", "tan")]),
    dict(name="boy", kind="boy", work="stick", ways=[
        way("madder", "brown", "tawny", "chestnut", "fair"),
        way("sky", "russet", "woad", "blond", "warm"),
        way("weld", "grey", "green", "brown", "olive"),
        way("green", "tawny", "madder", "red", "fair"),
        way("linen", "charcoal", "russet", "black", "tan")]),
    dict(name="woodsman", kind="woodsman", work="axe", ways=[
        way("green", "brown", "madder", "brown", "warm"),
        way("russet", "charcoal", "green", "black", "fair"),
        way("ochre", "brown", "woad", "red", "olive"),
        way("grey", "tawny", "madder", "chestnut", "tan"),
        way("teal", "russet", "weld", "blond", "fair")]),
]

# --------------------------------------------------------------------------------- rig ---


def _v(*a):
    from mathutils import Vector
    return Vector(a)


def ik(root, target, upper, lower, pole):
    """Two-bone IK: the middle joint for `root` reaching `target`, bent toward `pole`."""
    d = target - root
    dist = max(min(d.length, upper + lower - 1e-3), abs(upper - lower) + 1e-3)
    if d.length < 1e-6:
        return root + pole.normalized() * upper, target
    axis = d.normalized()
    target = root + axis * dist
    a = (upper * upper - lower * lower + dist * dist) / (2 * dist)
    h = math.sqrt(max(upper * upper - a * a, 0.0))
    side = pole - axis * pole.dot(axis)
    side = side.normalized() if side.length > 1e-6 else _v(1, 0, 0)
    return root + axis * a + side * h, target


class Rig:
    """Joints of one figure in its own frame: x forward, y to its left, z up (world px)."""

    def __init__(self, person, pose, frame):
        self.person, self.kind = person, person["kind"]
        self.pose, self.frame = pose, frame
        s = 0.72 if self.kind == "boy" else 1.0
        self.s = s
        self.thigh, self.shin = 9.6 * s, 9.2 * s
        self.upper, self.fore = 6.6 * s, 6.0 * s
        self.torso = 11.6 * s
        self.hip_w = 2.5 * s
        self.shoulder_w = 4.6 * s * (1.12 if self.kind in ("stonemason", "baker") else 1.0)
        self.head_r = 3.65 * s * (1.12 if self.kind == "boy" else 1.0)
        self.bent = {"old_man": .30, "old_woman": .34}.get(self.kind, 0.0)
        u = frame / 8.0
        self.u = u
        getattr(self, "_" + pose)(u)
        self._upper_body()
        getattr(self, "_arms_" + pose)(u)

    # Legs and pelvis --------------------------------------------------------------
    def _feet(self, stride, lift, stance, u):
        feet = []
        for side, phase in ((1, u), (-1, (u + .5) % 1.0)):
            if phase < stance:
                f = stride / 2 - stride * phase / stance
                z = 0.0
            else:
                v = (phase - stance) / (1 - stance)
                f = -stride / 2 + stride * (.5 - .5 * math.cos(math.pi * v))
                z = lift * math.sin(math.pi * v)
            feet.append(_v(f, side * self.hip_w * .9, z))
        return feet

    def _legs(self, feet, drop, lean):
        self.lean = lean + self.bent * .55
        reach = self.thigh + self.shin
        ankle = 1.2 * self.s
        # The pelvis sits just low enough that the planted foot touches the ground.
        self.pelvis = _v(0, 0, reach * (1 - drop) + ankle)
        hips = [self.pelvis + _v(0, side * self.hip_w, 0) for side in (1, -1)]
        self.hips, self.knees, self.ankles, self.feet = hips, [], [], feet
        for hip, foot in zip(hips, feet):
            target = foot + _v(0, 0, ankle)
            knee, end = ik(hip, target, self.thigh, self.shin, _v(1, 0, 0))
            self.knees.append(knee)
            self.ankles.append(end)

    def _stand(self, u):
        sway = .25 * math.sin(math.tau * u)
        feet = [_v(.6 + sway * .2, self.hip_w * 1.05, 0), _v(-.5 + sway * .2, -self.hip_w * 1.05, 0)]
        self._legs(feet, .035 + .006 * math.sin(math.tau * u), .02)
        self.breath = .25 * math.sin(math.tau * u)

    def _walk(self, u):
        stride = 8.6 * self.s * (.75 if self.bent else 1.0)
        feet = self._feet(stride, 2.2 * self.s, .58, u)
        self._legs(feet, .06 + .02 * math.cos(math.tau * 2 * u), .06)
        self.breath = 0.0

    def _run(self, u):
        stride = 13.0 * self.s * (.7 if self.bent else 1.0)
        feet = self._feet(stride, 4.6 * self.s, .42, u)
        self._legs(feet, .12 - .05 * max(0.0, math.sin(math.tau * 2 * u)), .22)
        self.breath = 0.0

    def _talk(self, u):
        self._stand(u)

    def _work(self, u):
        feet = [_v(2.6 * self.s, self.hip_w * 1.25, 0), _v(-2.4 * self.s, -self.hip_w * 1.25, 0)]
        swing = self._work_swing(u)
        bow = {"hammer": .18, "pick": .3, "hoe": .32, "axe": .26, "spade": .3, "broom": .2,
               "peel": .12, "sickle": .4, "beater": .38, "stick": .14, "staff": .08,
               "write": .1}[self.person["work"]]
        self._legs(feet, .08 + .05 * swing, bow * (.5 + .5 * swing))
        self.breath = 0.0

    def _pray(self, u):
        self._stand(u)
        self.lean += .1 + .03 * math.sin(math.tau * u)

    def _work_swing(self, u):
        """0 at the top of the swing, 1 at the strike: a slow lift and a fast blow."""
        if u < .625:
            return 1 - u / .625
        return min(1.0, (u - .625) / .25)

    # Torso and head ----------------------------------------------------------------
    def _upper_body(self):
        lean = self.lean
        self.up = _v(math.sin(lean), 0, math.cos(lean))
        chest_len = self.torso * (1 - .06 * self.bent)
        self.waist = self.pelvis + self.up * (chest_len * .38)
        self.chest = self.pelvis + self.up * (chest_len * .72)
        self.neck = self.pelvis + self.up * chest_len
        self.shoulders = [self.neck + _v(0, side * self.shoulder_w, -.6 * self.s) for side in (1, -1)]
        nod = 0.0
        if self.pose == "talk":
            nod = .12 * math.sin(math.tau * self.u * 2)
        if self.pose == "pray":
            nod = .45
        head_up = _v(math.sin(lean + nod + self.bent * .6), 0, math.cos(lean + nod + self.bent * .6))
        self.head = self.neck + head_up * (self.head_r * 1.05 + .9 * self.s) + _v(.3 * self.s, 0, 0)
        self.head_up = head_up

    # Arms --------------------------------------------------------------------------
    def _arm(self, index, hand, pole=None):
        shoulder = self.shoulders[index]
        pole = pole or _v(-1, (1 if index == 0 else -1) * .3, -.2)
        elbow, end = ik(shoulder, hand, self.upper, self.fore, pole)
        return (shoulder, elbow, end)

    def _hang(self, index, f=0.0, out=.6):
        side = 1 if index == 0 else -1
        sh = self.shoulders[index]
        reach = self.upper + self.fore
        return sh + _v(f, side * out, -reach * .96)

    def _arms_stand(self, u):
        if self.person["work"] == "staff":
            self.arms = [self._arm(0, self._hang(0, .4)),
                         self._arm(1, self.shoulders[1] + _v(4.2 * self.s, -1.2, -9.5 * self.s),
                                   _v(-1, -.4, -.4))]
            self.tool = ("staff", self.arms[1][2])
            return
        if self.kind == "monk":
            # Hands in the sleeves, before the belly.
            hand = self.waist + self.up * 2.4 * self.s + _v(3.0 * self.s, 0, 0)
            self.arms = [self._arm(0, hand + _v(0, .6, 0)), self._arm(1, hand + _v(0, -.6, 0))]
            self.tool = None
            return
        if self.kind == "burgher":
            # A hand on the hip, the other on the belt.
            self.arms = [self._arm(0, self.waist + _v(-.8, 4.6 * self.s, -.4), _v(-.2, 1, 0)),
                         self._arm(1, self.waist + _v(2.6 * self.s, -2.6 * self.s, -.6))]
            self.tool = None
            return
        b = self.breath * .3
        self.arms = [self._arm(0, self._hang(0, .5 + b)), self._arm(1, self._hang(1, .7 - b))]
        self.tool = None

    def _arms_walk(self, u, amp=3.6, bend=0.0):
        swing = math.sin(math.tau * u)
        if self.person["work"] == "staff":
            # The staff goes forward with the far leg and takes the weight.
            hand = self.shoulders[1] + _v((3.8 + 2.4 * swing) * self.s, -1.2, -9.2 * self.s)
            self.arms = [self._arm(0, self._hang(0, -swing * amp * .5)),
                         self._arm(1, hand, _v(-1, -.4, -.4))]
            self.tool = ("staff", hand)
            return
        if self.kind == "monk" and self.pose == "walk":
            self._arms_stand(u)
            return
        arms = []
        for index, side in ((0, 1), (1, -1)):
            f = -side * swing * amp * self.s
            hand = self._hang(index, f, .9)
            if bend:
                hand = self.shoulders[index] + _v(f * .9 + bend * self.s, side * .9,
                                                  -(self.upper + self.fore) * .62)
            arms.append(self._arm(index, hand, _v(-1, side * .2, 0)))
        self.arms = arms
        self.tool = None

    def _arms_run(self, u):
        self._arms_walk(u, amp=5.0, bend=2.6)

    def _arms_talk(self, u):
        lift = .5 + .5 * math.sin(math.tau * u)
        sh = self.shoulders[1]
        hand = sh + _v((5.2 + 1.8 * lift) * self.s, -2.4 * self.s, (-4.0 + 5.5 * lift) * self.s)
        open_hand = self.shoulders[0] + _v(3.4 * self.s, 1.4, (-6.5 + 1.5 * (1 - lift)) * self.s)
        self.arms = [self._arm(0, open_hand, _v(-1, .5, -.3)), self._arm(1, hand, _v(-.6, -.6, -1))]
        self.tool = None

    def _arms_pray(self, u):
        hand = self.chest + _v(3.6 * self.s, 0, -.6 * self.s) + self.up * .3
        self.arms = [self._arm(0, hand + _v(0, .45, 0), _v(-.4, 1, -1)),
                     self._arm(1, hand + _v(0, -.45, 0), _v(-.4, -1, -1))]
        self.tool = None

    def _arms_work(self, u):
        kind = self.person["work"]
        swing = self._work_swing(u)
        s = self.s
        sh = (self.shoulders[0] + self.shoulders[1]) / 2
        if kind in ("hammer", "pick", "axe", "hoe", "spade", "beater", "stick", "staff"):
            # Both hands on the haft (one for the hammer, the stick, the staff), from over the
            # shoulder down to the ground before the feet.
            angle = (-.35 + 2.15 * swing) if kind != "staff" else (.9 + .4 * swing)
            reach = (self.upper + self.fore) * .86
            grip = sh + _v(math.sin(angle) * reach, 0, math.cos(angle) * reach * .9)
            if kind in ("hoe", "spade"):
                grip = sh + _v((3.0 + 5.0 * swing) * s, 0, (4.0 - 15.0 * swing) * s)
            one = kind in ("hammer", "stick", "staff")
            near = grip + _v(0, -.8, 0)
            far = grip + (_v(-1.2 * s, .9, 1.6 * s) if not one else _v(0, 0, 0))
            free = self._hang(0, 1.2, 1.2) if one else far
            self.arms = [self._arm(0, free, _v(-1, .5, -.5)), self._arm(1, near, _v(-1, -.6, -.6))]
            radial = _v(math.sin(angle), 0, math.cos(angle))
            head_dir = _v(math.cos(angle), 0, -math.sin(angle))
            if kind in ("hoe", "spade"):
                radial = _v(.55 - .25 * swing, 0, -.83 - .2 * swing).normalized()
                head_dir = radial
            self.tool = (kind, near, head_dir, radial)
            return
        if kind in ("broom", "peel", "sickle"):
            # A low sweep before the feet, back and forth.
            phase = math.sin(math.tau * u)
            if kind == "peel":
                grip = sh + _v((7.5 + 3.0 * phase) * s, -.6, -5.0 * s)
                back = grip + _v(-4.5 * s, .8, -1.5 * s)
            elif kind == "broom":
                grip = sh + _v((3.0 + 2.0 * phase) * s, -.6, -6.5 * s)
                back = grip + _v(-1.0 * s, .8, 4.2 * s)
            else:
                grip = sh + _v((5.5 + 3.0 * phase) * s, -1.2 * phase, -11.5 * s)
                back = self._hang(0, 2.0, 1.4)
            self.arms = [self._arm(0, back, _v(-1, .5, -.4)), self._arm(1, grip, _v(-1, -.5, -.4))]
            d = _v(.4, -.1 * phase, -1).normalized()
            self.tool = (kind, grip, d, d)
            return
        # write: a ledger in the far hand, a quill in the near one.
        board = sh + _v(4.6 * s, .6, -5.2 * s)
        pen = board + _v(.4 * s + .8 * math.sin(math.tau * u * 2) * s, -1.6 * s, 1.0 * s)
        self.arms = [self._arm(0, board, _v(-1, .6, -.6)), self._arm(1, pen, _v(-1, -.6, -.6))]
        self.tool = ("write", board, pen)


# ------------------------------------------------------------------------------- dress ---

class Dresser:
    """Lays a rigged figure into a Builder, turned to YAW, with the person's colours."""

    def __init__(self, b, M, rig, colours):
        self.b, self.M, self.r, self.c = b, M, rig, colours
        self.cos, self.sin = math.cos(YAW), math.sin(YAW)

    def w(self, p):
        """Figure frame to world (Builder space before its offset)."""
        x, y, z = p
        return (x * self.cos - y * self.sin, x * self.sin + y * self.cos, z)

    def mat(self, slot):
        return self.M[slot]

    # primitives --------------------------------------------------------------------
    def rings(self, slot, rings, sides=12, cap=True):
        """A closed lathed surface: rings of (centre, rx, ry) from bottom to top, the ellipse
        axes along the figure's forward and side directions."""
        verts, faces = [], []
        for centre, rx, ry in rings:
            for k in range(sides):
                a = math.tau * k / sides
                verts.append(self.w(centre + _v(rx * math.cos(a), ry * math.sin(a), 0)))
        for i in range(len(rings) - 1):
            for k in range(sides):
                a, b = i * sides + k, i * sides + (k + 1) % sides
                faces.append((a, b, b + sides, a + sides))
        if cap:
            faces.append(tuple(reversed(range(sides))))
            top = (len(rings) - 1) * sides
            faces.append(tuple(range(top, top + sides)))
        self.b.solid(self.mat(slot), verts, faces, variation=.5)

    def limb(self, slot, a, b, r0, r1=None):
        import bmesh
        from mathutils import Matrix
        r1 = r0 if r1 is None else r1
        a, b = _v(*self.w(a)), _v(*self.w(b))
        axis = b - a
        if axis.length < 1e-4:
            return
        bm, layer, _ = self.b._bm(self.mat(slot))
        m = Matrix.Translation((a + b) / 2) @ axis.to_track_quat('Z', 'Y').to_matrix().to_4x4()
        verts = bmesh.ops.create_cone(bm, cap_ends=True, segments=8, radius1=r0, radius2=r1,
                                      depth=axis.length, matrix=m)["verts"]
        self.b._tag(verts, layer, .5)

    def blob(self, slot, centre, radii, tilt=0.0, subdiv=2):
        import bmesh
        from mathutils import Matrix
        bm, layer, _ = self.b._bm(self.mat(slot))
        m = (Matrix.Translation(_v(*self.w(centre))) @ Matrix.Rotation(YAW, 4, 'Z')
             @ Matrix.Rotation(tilt, 4, 'Y') @ Matrix.Diagonal((*radii, 1.0)))
        verts = bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=1.0, matrix=m)["verts"]
        self.b._tag(verts, layer, .5)

    def block(self, slot, centre, size, tilt=0.0):
        from mathutils import Euler
        self.b.box(self.mat(slot), self.w(centre), size, rot=Euler((0, tilt, YAW)), variation=.5)

    def stick(self, slot, a, b, r):
        self.limb(slot, a, b, r, r)

    # body ----------------------------------------------------------------------------
    def legs(self, hose="b", shoe="shoe", bare=False, boots=False):
        r = self.r
        s = r.s
        for hip, knee, ankle, foot in zip(r.hips, r.knees, r.ankles, r.feet):
            self.limb(hose, hip, knee, 1.75 * s, 1.35 * s)
            self.blob(hose, knee, (1.35 * s,) * 3, subdiv=1)
            self.limb("skin" if bare else hose, knee, ankle, 1.3 * s, 1.0 * s)
            toe = _v(foot.x + 2.0 * s, foot.y, foot.z + .8 * s)
            self.blob(shoe, (ankle + toe) / 2 + _v(0, 0, -.3 * s),
                      (2.0 * s, 1.15 * s, 1.0 * s), subdiv=1)
            if boots:
                self.limb(shoe, ankle + _v(0, 0, -.4), ankle + (knee - ankle) * .55,
                          1.35 * s, 1.45 * s)

    def arm(self, index, sleeve="a", bare_fore=False, cuff=None, wide=False):
        r = self.r
        s = r.s
        shoulder, elbow, hand = r.arms[index]
        self.limb(sleeve, shoulder, elbow, 1.55 * s * (1.25 if wide else 1), 1.25 * s * (1.3 if wide else 1))
        self.blob(sleeve, elbow, (1.25 * s * (1.25 if wide else 1),) * 3, subdiv=1)
        wrist = elbow + (hand - elbow) * .86
        self.limb("skin" if bare_fore else sleeve, elbow, wrist, 1.15 * s,
                  1.0 * s * (1.5 if wide else 1))
        if cuff:
            self.limb(cuff, wrist - (wrist - elbow).normalized() * .5, wrist, 1.15 * s, 1.15 * s)
        self.blob("skin", hand, (1.05 * s, .85 * s, 1.0 * s), subdiv=1)

    def arms(self, **kw):
        # The far arm first: its sleeve is behind the body anyway.
        self.arm(0, **kw)
        self.arm(1, **kw)

    def torso(self, slot="a", hem=None, flare=1.0, belly=0.0, chest=1.0, top_slot=None):
        """Body from the hem (below the pelvis) to the neck; `hem` drop below the pelvis."""
        r = self.r
        s = r.s
        up = r.up
        hem = 3.0 * s if hem is None else hem
        self.belly = belly
        lift = r.breath * .1 if hasattr(r, "breath") else 0.0
        base = r.pelvis - up * hem
        rings = [
            (base, 3.7 * s * flare, 3.6 * s * flare),
            (r.pelvis, 3.5 * s, 3.25 * s),
            (r.waist, (3.1 + belly) * s, 3.0 * s + belly * .5),
            (r.chest + _v(0, 0, lift), 3.5 * s * chest, 4.0 * s),
            (r.neck - up * 1.6 * s, 2.9 * s, 4.4 * s),
            (r.neck - up * .3 * s, 1.7 * s, 2.4 * s),
        ]
        self.rings(slot, rings[:4] if top_slot else rings)
        if top_slot:
            self.rings(top_slot, rings[3:])
        self.limb("skin", r.neck - up * .6, r.neck + r.head_up * 1.4 * s, 1.15 * s, 1.05 * s)

    def skirt(self, slot, top, length_to=0.6, flare=1.9, waist=3.3):
        """A long skirt or habit from `top` (a joint) to `length_to` above the ground,
        swaying with the stride."""
        r = self.r
        s = r.s
        feet_f = sum(f.x for f in r.feet) / 2
        spread = abs(r.feet[0].x - r.feet[1].x)
        hem_c = _v(feet_f * .6 + r.pelvis.x * .4, 0, length_to * s)
        hem_rx = max(waist * s * flare, spread / 2 + 1.8 * s)
        mid = top * .45 + hem_c * .55
        rings = [
            (hem_c, hem_rx, waist * s * flare * .92),
            (hem_c + _v(0, 0, .8 * s), hem_rx * .98, waist * s * flare * .9),
            (_v(mid.x, 0, mid.z), (waist + 1.3) * s, (waist + .9) * s),
            (top, waist * s, waist * s * .95),
        ]
        self.rings(slot, rings)
        self.skirt_rings = rings

    def shell(self, slot, rings, half, out=.28, thick=.3):
        """A curved panel over the front of a lathed body (an apron, a bib): the arc of each
        ring from -`half` to `half` radians about the forward axis, `out` proud of it."""
        steps = 7
        verts, faces = [], []
        for centre, rx, ry in rings:
            for depth in (out + thick, out):
                for k in range(steps + 1):
                    a = -half + 2 * half * k / steps
                    verts.append(self.w(centre + _v((rx + depth) * math.cos(a),
                                                    (ry + depth) * math.sin(a), 0)))
        row = steps + 1
        for i in range(len(rings) - 1):
            for layer in (0, 1):
                base, nxt = (2 * i + layer) * row, (2 * (i + 1) + layer) * row
                for k in range(steps):
                    quad = (base + k, base + k + 1, nxt + k + 1, nxt + k)
                    faces.append(quad if layer == 0 else tuple(reversed(quad)))
            for k in (0, steps):
                o0, i0 = 2 * i * row + k, (2 * i + 1) * row + k
                o1, i1 = 2 * (i + 1) * row + k, (2 * (i + 1) + 1) * row + k
                faces.append((o0, o1, i1, i0))
        for i in (0, len(rings) - 1):
            for k in range(steps):
                o, n = 2 * i * row + k, (2 * i + 1) * row + k
                faces.append((o, n, n + 1, o + 1))
        self.b.solid(self.mat(slot), verts, faces, variation=.5)

    def head(self, hair="hair", style="short", beard=None):
        r = self.r
        s = r.s
        h, R = r.head, r.head_r
        up = r.head_up
        fwd = _v(up.z, 0, -up.x)
        self.blob("skin", h, (R * .96, R * .9, R * 1.02), tilt=math.atan2(up.x, up.z))
        self.blob("skin", h + fwd * (R * .9) + up * (-.3 * s), (.75 * s, .6 * s, .8 * s), subdiv=1)
        for side in (1, -1):
            self.blob("eye", h + fwd * (R * .86) + up * (.45 * s) + _v(0, side * 1.25 * s, 0),
                      (.32 * s, .3 * s, .38 * s), subdiv=1)
        if style == "short":
            self._cap_hair(hair, h, R, up, fwd, back=.55, low=-.15)
        elif style == "long":
            self._cap_hair(hair, h, R, up, fwd, back=.45, low=-.1)
            self.rings(hair, [
                (h - fwd * (R * .55) - up * (R * 1.9), R * .45, R * .9),
                (h - fwd * (R * .6) - up * (R * .6), R * .62, R * 1.0),
                (h - fwd * (R * .35) + up * (R * .3), R * .75, R * 1.02),
            ], sides=10)
        elif style == "braid":
            self._cap_hair(hair, h, R, up, fwd, back=.5, low=-.1)
            for k in range(4):
                p = h - fwd * (R * 1.0 + k * .25) - up * (R * .4 + k * 1.6 * s) + _v(0, 1.6 * s, 0)
                self.blob(hair, p, (1.0 * s, .95 * s, 1.1 * s), subdiv=1)
        elif style == "tonsure":
            self.rings(hair, [
                (h - up * (R * .3) - fwd * (R * .15), R * 1.02, R * .97),
                (h + up * (R * .25) - fwd * (R * .2), R * 1.0, R * .95),
                (h + up * (R * .45) - fwd * (R * .2), R * .86, R * .82),
            ], sides=12, cap=False)
        if beard:
            self.blob(beard, h + fwd * (R * .55) - up * (R * .88), (R * .52, R * .62, R * .5),
                      tilt=.2)
            self.blob(beard, h + fwd * (R * .86) - up * (R * .3), (.45 * s, R * .45, .28 * s),
                      subdiv=1)

    def _cap_hair(self, hair, h, R, up, fwd, back=.5, low=0.0):
        c = h - fwd * (R * (back - .45))
        self.rings(hair, [
            (c + up * (R * low) - fwd * (R * .25), R * .98, R * .99),
            (c + up * (R * .4) - fwd * (R * .12), R * 1.03, R * 1.01),
            (c + up * (R * .8) - fwd * (R * .1), R * .78, R * .76),
            (c + up * (R * 1.06) - fwd * (R * .1), R * .3, R * .3),
        ], sides=12)

    def hat(self, slot, kind):
        r = self.r
        s = r.s
        h, R, up = r.head, r.head_r, r.head_up
        top = h + up * (R * .55)
        if kind == "straw":
            self.rings(slot, [(top - up * .2, R * 2.05, R * 2.05), (top + up * .35, R * 2.1, R * 2.1)],
                       sides=16)
            self.rings(slot, [(top, R * .95, R * .95), (top + up * (R * .95), R * .8, R * .8),
                              (top + up * (R * 1.15), R * .5, R * .5)], sides=12)
            self.limb("c2", top + up * .4, top + up * 1.1, R * .97, R * .97)
        elif kind == "cap":
            self.rings(slot, [(top - up * .4, R * 1.05, R * 1.03), (top + up * (R * .45), R * 1.0, R * .95),
                              (top + up * (R * .75) - _v(R * .35, 0, 0), R * .6, R * .55)], sides=12)
        elif kind == "felt":
            self.rings(slot, [(top - up * .5, R * 1.1, R * 1.08), (top + up * (R * .3), R * 1.15, R * 1.12),
                              (top + up * (R * .75), R * .85, R * .85)], sides=12)
            self.rings("c", [(top - up * .6, R * 1.16, R * 1.14), (top, R * 1.17, R * 1.15)], sides=12)
        elif kind == "beret":
            self.rings(slot, [(top - up * .2, R * 1.08, R * 1.06), (top + up * (R * .35), R * 1.45, R * 1.4),
                              (top + up * (R * .6), R * 1.1, R * 1.05)], sides=14)
            # A feather sweeping back.
            base = top + up * (R * .45) - _v(R * .4, -R * .6, 0)
            self.limb("feather", base, base + _v(-3.4 * s, .4, 4.2 * s), .55 * s, .2 * s)
        elif kind == "toque":
            self.rings(slot, [(top - up * .5, R * 1.08, R * 1.06), (top + up * (R * .9), R * 1.3, R * 1.25),
                              (top + up * (R * 1.3) - _v(.5, 0, 0), R * 1.05, R * 1.0),
                              (top + up * (R * 1.45) - _v(.6, 0, 0), R * .4, R * .4)], sides=14)
        elif kind == "kerchief":
            self.rings(slot, [(h - up * (R * .25) - _v(R * .25, 0, 0), R * 1.0, R * 1.07),
                              (h + up * (R * .35) - _v(R * .2, 0, 0), R * 1.07, R * 1.1),
                              (h + up * (R * .85) - _v(R * .15, 0, 0), R * .8, R * .82),
                              (h + up * (R * 1.12) - _v(R * .1, 0, 0), R * .3, R * .3)], sides=12)
            # The knot and tails at the nape.
            nape = h - _v(R * 1.0, 0, R * .35)
            self.blob(slot, nape, (.9 * s, 1.1 * s, .9 * s), subdiv=1)
            self.limb(slot, nape, nape + _v(-1.0 * s, .3, -2.6 * s), .8 * s, .35 * s)
        elif kind == "shawl":
            self.rings(slot, [(r.neck - up * (1.8 * s), 4.2 * s, 5.0 * s),
                              (r.neck + up * (.3 * s), 3.4 * s, 4.0 * s),
                              (h - up * (R * .2) - _v(R * .3, 0, 0), R * 1.1, R * 1.15),
                              (h + up * (R * .5) - _v(R * .3, 0, 0), R * 1.12, R * 1.14),
                              (h + up * (R * 1.0) - _v(R * .25, 0, 0), R * .8, R * .8),
                              (h + up * (R * 1.2) - _v(R * .2, 0, 0), R * .2, R * .2)], sides=12)
        elif kind == "hood":
            self.rings(slot, [(r.neck - up * (2.4 * s), 3.8 * s, 5.4 * s),
                              (r.neck - up * (.4 * s), 3.3 * s, 4.4 * s),
                              (h - up * (R * .4) - _v(R * .35, 0, 0), R * 1.12, R * 1.15),
                              (h + up * (R * .45) - _v(R * .4, 0, 0), R * 1.18, R * 1.16),
                              (h + up * (R * 1.05) - _v(R * .5, 0, 0), R * .85, R * .8),
                              (h + up * (R * 1.25) - _v(R * 1.0, 0, 0), R * .25, R * .25)],
                       sides=12)
        elif kind == "chaperon":
            # A short shoulder cape with a hood thrown back, and its tail.
            self.rings(slot, [(r.neck - up * (3.6 * s), 4.6 * s, 6.0 * s),
                              (r.neck - up * (1.2 * s), 3.6 * s, 4.9 * s),
                              (r.neck + up * (.3 * s), 2.4 * s, 3.0 * s)], sides=12)
            back = r.neck - _v(3.6 * s, 0, -.8 * s)
            self.blob(slot, back, (1.8 * s, 2.6 * s, 1.7 * s), subdiv=1)
            self.limb(slot, back, back + _v(-1.0 * s, .2, -6.0 * s), 1.1 * s, .5 * s)

    # props ---------------------------------------------------------------------------
    def apron(self, slot, top, bottom_z, width=3.0, bib=False):
        """An apron curved over the front of the skirt or the legs, from `top` above the
        pelvis down to `bottom_z`, and its bib up the chest."""
        r = self.r
        s = r.s
        half = min(1.25, width / 3.0)
        waist_ring = (r.pelvis + r.up * top, 3.55 * s, 3.3 * s)
        skirt = getattr(self, "skirt_rings", None)
        if skirt:
            rings = [(c + _v(0, 0, 1.0 * s), rx, ry) for c, rx, ry in skirt[1:3]]
            rings = [(c, rx * .98, ry) for c, rx, ry in rings if c.z < waist_ring[0].z - 1.0]
            rings[0] = (_v(rings[0][0].x, 0, max(rings[0][0].z, bottom_z * s)), rings[0][1],
                        rings[0][2])
            rings.append((waist_ring[0], 3.4 * s, 3.2 * s))
        else:
            knee_f = max(r.knees[0].x, r.knees[1].x)
            low = _v(max(knee_f - 1.0 * s, r.pelvis.x), 0, bottom_z * s)
            mid = (low + waist_ring[0]) / 2
            rings = [(low, 3.3 * s, 3.4 * s), (mid, 3.55 * s, 3.45 * s), waist_ring]
        self.shell(slot, rings, half)
        if bib:
            self.shell(slot, [(r.pelvis + r.up * top, 3.45 * s, 3.25 * s),
                              (r.waist, (3.1 + getattr(self, "belly", 0.0)) * s, 3.0 * s),
                              (r.chest, 3.5 * s, 4.0 * s)], half * .55, out=.2)
        self.rings(slot, [(r.waist - r.up * 1.6 + _v(0, 0, -.4), 3.55 * s, 3.4 * s),
                          (r.waist - r.up * .8 + _v(0, 0, -.4), 3.5 * s, 3.35 * s)], sides=12,
                   cap=False)

    def belt(self, slot, height=0.0, width=.7, buckle=None):
        r = self.r
        s = r.s
        c = r.pelvis + r.up * (2.2 * s + height)
        self.rings(slot, [(c - r.up * width * .5, 3.65 * s, 3.45 * s),
                          (c + r.up * width * .5, 3.55 * s, 3.4 * s)], sides=12)
        if buckle:
            self.blob(buckle, c + _v(3.6 * s, 0, 0), (.4 * s, .75 * s, .55 * s), subdiv=1)

    def pouch(self, slot):
        r = self.r
        s = r.s
        self.blob(slot, r.pelvis + r.up * (1.0 * s) + _v(.6, -3.6 * s, -.4),
                  (1.3 * s, .8 * s, 1.6 * s), subdiv=1)

    def tool(self):
        r = self.r
        s = r.s
        if r.tool is None:
            return
        kind = r.tool[0]
        if kind == "write":
            _, board, pen = r.tool
            self.block("wood", board + _v(.3, 0, 0), (3.2 * s, 2.6 * s, .5 * s), tilt=.9)
            self.block("paper", board + _v(.5, 0, .3), (2.8 * s, 2.2 * s, .2 * s), tilt=.9)
            self.stick("feather", pen, pen + _v(-.6, .2, 3.2 * s), .3 * s)
            return
        if kind == "staff":
            hand = r.tool[1]
            top = hand + _v(.3, 0, 4.2 * s)
            foot = _v(hand.x + 1.6 * s, hand.y, 0.2)
            self.stick("wood", foot, top, .55 * s)
            return
        _, grip, d, axis = r.tool
        if kind == "stick":
            self.stick("wood", grip - axis * 1.5, grip + axis * 9.0 * s, .45 * s)
            return
        haft = {"hammer": 7.5, "pick": 12.0, "axe": 12.0, "hoe": 15.0, "spade": 14.0,
                "beater": 8.0, "broom": 14.0, "peel": 15.0, "sickle": 3.4}[kind] * s
        # The haft runs from just behind the grip out along `axis`; the head at its end.
        behind = .25 if kind in ("hoe", "spade", "broom", "peel") else .12
        start, end = grip - axis * haft * behind, grip + axis * haft * (1 - behind)
        self.stick("wood", start, end, .42 * s)
        if kind == "hammer":
            self.block("iron", end, (1.4 * s, 1.2 * s, 2.8 * s), tilt=math.atan2(d.x, d.z))
        elif kind == "pick":
            self.limb("iron", end - d * 4.2 * s, end + d * 4.2 * s, .7 * s, .2 * s)
            self.limb("iron", end, end - d * 4.0 * s - _v(0, 0, 1.2 * s), .7 * s, .2 * s)
        elif kind == "axe":
            self.block("iron", end + d * 1.3 * s, (1.0 * s, .5 * s, 3.4 * s), tilt=math.atan2(d.x, d.z))
        elif kind == "beater":
            self.block("wood", end + axis * 1.0 * s, (2.2 * s, .6 * s, 3.6 * s),
                       tilt=math.atan2(axis.x, axis.z))
        elif kind == "hoe":
            self.block("iron", end + _v(1.3 * s, 0, -.3 * s), (2.8 * s, 2.6 * s, .5 * s), tilt=-.3)
        elif kind == "spade":
            self.block("iron", end + d * 1.6 * s, (2.6 * s, .5 * s, 3.4 * s),
                       tilt=math.atan2(d.x, d.z))
        elif kind == "broom":
            self.rings("straw", [(end + _v(.4, 0, -.2), 2.0 * s, 1.4 * s),
                                 (end + _v(-.2, 0, 3.0 * s), .6 * s, .6 * s)], sides=10)
        elif kind == "peel":
            self.block("wood", end + _v(1.2 * s, 0, -.2), (4.6 * s, 3.4 * s, .35 * s), tilt=-.1)
            self.blob("bread", end + _v(1.4 * s, 0, .6 * s), (1.6 * s, 1.4 * s, .8 * s), subdiv=1)
        elif kind == "sickle":
            c = end + _v(1.0 * s, 0, -.6 * s)
            pts = [c + _v(2.6 * s * math.cos(a), 0, 2.6 * s * math.sin(a)) for a in
                   (math.pi * .9, math.pi * .55, math.pi * .2, -math.pi * .1)]
            for p0, p1 in zip(pts, pts[1:]):
                self.limb("iron", p0, p1, .35 * s, .3 * s)


# ------------------------------------------------------------------------------ people ---

def dress(d, kind):
    """Each person's build, from the feet up."""
    r = d.r
    s = r.s
    if kind == "craftsman":
        d.legs(boots=True)
        d.torso("a", hem=4.6 * s)
        d.belt("c", buckle="iron")
        d.apron("c", 2.0 * s, 11.0, width=3.2, bib=True)
        d.pouch("c")
        d.arms(sleeve="a", bare_fore=True)
        d.head(style="short", beard="hair")
    elif kind == "market_woman":
        d.legs()
        d.skirt("b", r.pelvis + r.up * 3.0 * s, flare=2.0)
        d.torso("a", hem=-2.6 * s, chest=1.12)
        d.apron("c", 2.2 * s, 3.0, width=3.4)
        d.arms(sleeve="a", cuff="c")
        d.head(style="short")
        d.hat("c", "kerchief")
    elif kind == "peasant":
        d.legs(bare=True)
        d.torso("a", hem=5.2 * s, flare=1.18)
        d.belt("rope")
        d.pouch("leather")
        d.arms(sleeve="a")
        d.head(style="short", beard="hair")
        d.hat("c", "straw")
    elif kind == "monk":
        d.legs(hose="a")
        d.skirt("a", r.pelvis + r.up * 2.0 * s, length_to=.3, flare=2.0, waist=3.5)
        d.torso("a", hem=-1.0 * s, flare=1.0, chest=1.05)
        d.belt("c", width=.5)
        cord = r.pelvis + r.up * 2.2 * s + _v(3.3 * s, -1.0 * s, 0)
        d.limb("c", cord, cord + _v(.8, -.4, -8.0 * s), .32 * s, .28 * s)
        d.arms(sleeve="a", wide=True)
        d.head(style="tonsure")
        # The hood lies on the shoulders.
        back = r.neck - _v(3.0 * s, 0, .8 * s)
        d.rings("b", [(r.neck - r.up * 3.0 * s, 4.2 * s, 5.4 * s), (r.neck - r.up * .6 * s, 3.4 * s, 4.6 * s),
                      (back + _v(0, 0, 1.0 * s), 1.8 * s, 3.4 * s)], sides=12)
        d.blob("wood", r.pelvis + r.up * 1.2 * s + _v(1.4, 3.2 * s, -2.0), (.6 * s, .6 * s, .6 * s), subdiv=1)
    elif kind == "stonemason":
        d.legs(boots=True)
        d.torso("a", hem=4.2 * s, chest=1.12, belly=.3)
        d.rings("c", [(r.pelvis - r.up * 2.0 * s, 3.95 * s, 3.8 * s), (r.waist, 3.6 * s, 3.4 * s),
                      (r.chest, 3.95 * s, 4.35 * s), (r.neck - r.up * 1.4 * s, 3.2 * s, 4.7 * s)])
        d.belt("leather", buckle="iron")
        d.arms(sleeve="a", bare_fore=True)
        d.head(style="short", beard="hair")
        d.hat("b", "felt")
    elif kind == "old_man":
        d.legs(boots=True)
        d.skirt("a", r.pelvis + r.up * 4.0 * s, length_to=2.4, flare=1.6, waist=3.3)
        d.torso("a", hem=-1.0 * s)
        d.belt("c", width=.9)
        d.arms(sleeve="a", cuff="c")
        d.head(style="short", beard="hair")
        d.hat("b", "cap")
    elif kind == "burgher":
        d.legs(hose="b")
        d.torso("a", hem=3.6 * s, flare=1.3, chest=1.15, belly=.5)
        d.belt("leather", buckle="gold")
        # Puffed shoulders and a short cape.
        for sh in r.shoulders:
            d.blob("a", sh + _v(0, 0, -.6 * s), (1.9 * s, 1.9 * s, 1.8 * s), subdiv=1)
        d.rings("c", [(r.neck - r.up * .8 * s, 2.4 * s, 3.2 * s), (r.neck - r.up * .1 * s, 2.0 * s, 2.6 * s)],
                sides=12)
        d.arms(sleeve="a", cuff="c")
        d.pouch("gold")
        d.head(style="short")
        d.hat("b", "beret")
    elif kind == "maiden":
        d.legs()
        d.skirt("a", r.pelvis + r.up * 3.4 * s, flare=2.1, waist=3.0)
        d.torso("b", hem=-2.8 * s, chest=1.1)
        d.rings("a", [(r.pelvis + r.up * 2.4 * s, 3.25 * s, 3.15 * s), (r.waist, 3.1 * s, 3.0 * s),
                      (r.chest - r.up * .4 * s, 3.45 * s, 3.8 * s)], sides=12, cap=False)
        d.belt("c", height=1.2 * s, width=.6)
        d.arms(sleeve="b")
        d.head(style="braid")
        # A wreath of flowers.
        h, R, up = r.head, r.head_r, r.head_up
        for k in range(9):
            a = math.tau * k / 9
            p = h + up * (R * .55) + _v(R * .98 * math.cos(a), R * .98 * math.sin(a), 0)
            d.blob("c" if k % 2 else "leaf", p, (.55 * s,) * 3, subdiv=1)
    elif kind == "baker":
        d.legs(hose="a")
        d.torso("a", hem=4.0 * s, flare=1.25, belly=1.4, chest=1.12)
        d.apron("b", 1.0 * s, 9.0, width=3.6, bib=True)
        d.arms(sleeve="b", bare_fore=True)
        d.head(style="short", beard="hair")
        d.hat("c", "toque")
    elif kind == "old_woman":
        d.legs()
        d.skirt("b", r.pelvis + r.up * 3.2 * s, length_to=.4, flare=1.9, waist=3.4)
        d.torso("a", hem=-2.4 * s, chest=1.05)
        d.apron("c", 2.0 * s, 4.0, width=3.0)
        d.arms(sleeve="a")
        d.head(style="short")
        d.hat("a", "shawl")
    elif kind == "boy":
        d.legs(bare=True)
        d.torso("a", hem=4.0 * s, flare=1.1)
        d.belt("b")
        d.arms(sleeve="a")
        d.head(style="short")
        d.hat("c", "cap")
    elif kind == "woodsman":
        d.legs(boots=True)
        d.torso("a", hem=5.0 * s, flare=1.12)
        d.belt("leather", buckle="iron")
        d.pouch("leather")
        d.arms(sleeve="a")
        d.head(style="short", beard="hair")
        d.hat("c", "chaperon")
    d.tool()


# ------------------------------------------------------------------------------- bake ---

def materials(colours):
    from bd import paint
    import env_kit as K

    def cloth(name, hex_):
        return paint.material(name, hex_, vary=.04, mottle=(.9, 1.06), mottle_scale=.35,
                              cavity=.45, cavity_reach=1.0, wear=.12, bump=.12, rough=.92)

    M = {
        "a": cloth("cloth a", DYE[colours["a"]]),
        "b": cloth("cloth b", DYE[colours["b"]]),
        "c": cloth("cloth c", DYE[colours["c"]]),
        "c2": cloth("hat band", DYE["brown"]),
        "skin": paint.material("skin", SKIN[colours["skin"]], vary=0, mottle=(.97, 1.03),
                               cavity=.25, wear=.15, bump=0, rough=.55),
        "hair": paint.material("hair", HAIR[colours["hair"]], vary=0, mottle=(.9, 1.08),
                               mottle_scale=.6, cavity=.4, wear=.25, bump=.1, rough=.6),
        "eye": paint.material("eye", "1e1814", vary=0, cavity=0, wear=0, rough=.3),
        "shoe": paint.material("shoe", "3d2c20", vary=0, cavity=.4, wear=.35, rough=.6),
        "leather": paint.material("leather", DYE["leather"], vary=0, cavity=.4, wear=.35,
                                  rough=.6),
        "rope": cloth("rope", "a58a5c"),
        "wood": paint.material("wood", "7c5a38", vary=0, grain=(.3, .3, 3.0), cavity=.4,
                               wear=.3, rough=.7),
        "iron": paint.material("iron", "6a6967", vary=0, cavity=.3, wear=.5, rough=.45,
                               metal=.6),
        "gold": paint.material("gold", "c49a3a", vary=0, cavity=.3, wear=.5, rough=.4,
                               metal=.7),
        "straw": paint.material("straw", "c8a864", vary=0, grain=(.5, .5, 3.0), cavity=.4,
                                wear=.1, rough=.9),
        "feather": cloth("feather", "e6e0d0"),
        "paper": cloth("paper", "ece3c8"),
        "bread": paint.material("bread", "b07a3c", vary=0, cavity=.3, wear=.3, rough=.8),
        "leaf": cloth("leaf", "5d7a3a"),
    }
    if colours.get("beard"):
        M["beard"] = M["hair"]
    return M


def args():
    out = {"samples": 24}
    for arg in sys.argv:
        for key in ("model", "colour", "samples"):
            if arg.startswith(f"--{key}="):
                out[key] = int(arg.split("=", 1)[1])
        if arg.startswith("--out="):
            out["out"] = Path(arg.split("=", 1)[1])
        if arg == "--loads":
            out["loads"] = True
    return out


def sheet_path(model, colour):
    return OUT_DIR / f"townsfolk_{model:02d}_{colour}.png"


def _stage(columns, rows, samples):
    from bd import build
    from bd.stage import Stage
    import env_kit as K
    K.DEPTH, K.COS = CAM_DEPTH, CAM_COS
    build.ROUND = 1.0
    return Stage(columns, rows, CELL_W, CELL_H, FOOT, density=DENSITY, samples=samples)


def _render(stage, path):
    from bd import look
    import env_kit as K
    stage.sheet.camera_and_light(stage.scene, samples=stage.samples, sky_energy=.7)
    stage.scene.objects["Sun"].data.energy = 2.7
    stage.scene.objects["Fill"].data.energy = .6
    stage.ink(thickness=2.1, alpha=.92, color=(.09, .06, .04))
    for obj in stage.catchers:
        obj.hide_render = True
    path.parent.mkdir(parents=True, exist_ok=True)
    stage.sheet.render(stage.scene, str(path))
    look.finish(path, path, cell=(CELL_W * K.SCALE, CELL_H * K.SCALE), contrast=1.2,
                saturation=1.08)


def bake_person(model, colour, samples, out=None):
    from bd import build
    person = PEOPLE[model]
    colours = person["ways"][colour]
    stage = _stage(COLUMNS, ROWS, samples)
    M = materials(colours)
    for row, pose in enumerate(POSES):
        for frame in range(COLUMNS):
            b = build.Builder(seed=row * 8 + frame, offset=stage.cell(row * COLUMNS + frame),
                              bevel=0.0, scale_z=False)
            rig = Rig(person, pose, frame)
            dress(Dresser(b, M, rig, colours), person["kind"])
            b.finish(stage.inked)
    _render(stage, out or sheet_path(model, colour))


def bake_loads(samples, out=None):
    """The things a walker carries (TownsfolkLayer.Walker.load 1..3): sack, bucket, basket."""
    from bd import build
    stage = _stage(3, 1, samples)
    M = materials(PEOPLE[2]["ways"][0])
    M["sack"] = materials({"a": "undyed", "b": "undyed", "c": "undyed", "hair": "brown",
                           "skin": "warm"})["a"]
    from bd import paint
    M["water"] = paint.material("water", "7fa2b0", vary=0, cavity=0, wear=0, rough=.2)
    M["apple"] = paint.material("apple", "a8402c", vary=0, cavity=.2, wear=.3, rough=.5)
    M["greens"] = paint.material("greens", "7d9a44", vary=0, cavity=.2, wear=.2, rough=.6)
    M["basket"] = paint.material("basket", "a7834c", vary=0, grain=(3, 3, .5), cavity=.6,
                                 wear=.2, rough=.85)
    fake = type("R", (), {"s": 1.0})()
    for index in range(3):
        b = build.Builder(seed=index, offset=stage.cell(index), bevel=0.0, scale_z=False)
        d = Dresser(b, M, fake, None)
        if index == 0:
            d.blob("sack", _v(0, 0, 4.2), (4.6, 3.4, 4.0))
            d.blob("sack", _v(-.4, 0, 8.0), (2.0, 1.6, 1.4), subdiv=1)
            d.limb("rope", _v(-.4, 0, 7.3), _v(-.4, 0, 8.2), 1.5)
        elif index == 1:
            d.rings("wood", [(_v(0, 0, 0), 2.3, 2.3), (_v(0, 0, 4.6), 2.8, 2.8)], sides=14)
            d.rings("water", [(_v(0, 0, 4.0), 2.6, 2.6), (_v(0, 0, 4.3), 2.62, 2.62)], sides=14)
            for z in (.9, 3.6):
                d.rings("iron", [(_v(0, 0, z - .3), 2.4 + z * .1, 2.4 + z * .1),
                                 (_v(0, 0, z + .3), 2.45 + z * .1, 2.45 + z * .1)], sides=14)
            d.limb("iron", _v(-2.5, 0, 4.6), _v(0, 0, 8.0), .25)
            d.limb("iron", _v(0, 0, 8.0), _v(2.5, 0, 4.6), .25)
        else:
            d.rings("basket", [(_v(0, 0, 0), 3.6, 3.0), (_v(0, 0, 2.6), 4.6, 3.9)], sides=16)
            for k, (x, y) in enumerate(((-1.8, -.8), (.6, -1.2), (2.2, .2), (-.6, .9), (.9, 1.4))):
                d.blob("apple" if k % 2 == 0 else "greens", _v(x, y, 3.0), (1.3, 1.3, 1.2),
                       subdiv=1)
        b.finish(stage.inked)
    _render(stage, out or OUT_DIR / "townsfolk_loads.png")


def contact(path):
    """A review sheet: per person, the stand frame of each colourway and the work row."""
    from PIL import Image, ImageDraw
    d = DENSITY
    cw, ch = CELL_W * d, CELL_H * d
    sheet = Image.new("RGBA", (cw * (5 + 9), ch * len(PEOPLE)), (122, 132, 88, 255))
    draw = ImageDraw.Draw(sheet)
    for model, person in enumerate(PEOPLE):
        for colour in range(5):
            p = sheet_path(model, colour)
            if not p.exists():
                continue
            img = Image.open(p).convert("RGBA")
            sheet.alpha_composite(img.crop((0, 0, cw, ch)), (colour * cw, model * ch))
            if colour == 0:
                for k, (row, frame) in enumerate(((1, 0), (1, 2), (2, 1), (3, 2), (4, 0),
                                                   (4, 3), (4, 5), (4, 6), (5, 0))):
                    sheet.alpha_composite(img.crop((frame * cw, row * ch, (frame + 1) * cw,
                                                    (row + 1) * ch)),
                                          ((5 + k) * cw, model * ch))
        draw.text((4, model * ch + 2), person["name"], fill=(20, 20, 20, 255))
    sheet.save(path)


if __name__ == "__main__":
    try:
        import bpy  # noqa: F401
        IN_BLENDER = True
    except ImportError:
        IN_BLENDER = False
    if IN_BLENDER:
        a = args()
        if a.get("loads"):
            bake_loads(a["samples"], a.get("out"))
        else:
            bake_person(a["model"], a["colour"], a["samples"], a.get("out"))
    else:
        for arg in sys.argv:
            if arg.startswith("--contact="):
                contact(Path(arg.split("=", 1)[1]))
