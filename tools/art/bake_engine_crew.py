"""The crew of the siege engines: rondashiers without sword and buckler, at work
(docs/art/SIEGE_ENGINES.md).

    python tools/art/bake_engine_crew.py --out=assets/art/fortress/engines

Three sheets (crew_side, crew_front, crew_back): six frames across; rows PUSH, CRANK, HAUL,
CARRY, MATCH, RAM, WALK and STAND, then the same rows holding only the cloth, white, which the game
dyes in the colour of the side (SiegeEngineArt.Crew). The figures are the army's own rig
(build_army.py, soldier_views_skirmish.py), so they match the soldiers beside them.
"""
import sys
from math import cos, pi, sin
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_army as army  # noqa: E402
import soldier_views_skirmish as views  # noqa: E402
from soldier_views_fieldarms import draw_leg, line, moved  # noqa: E402
from soldier_views_marksmen import ellipse  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
ACTS = ("push", "crank", "haul", "carry", "match", "ram", "walk", "stand")
FRAMES, WIDTH, HEIGHT = army.FRAMES, army.WIDTH, army.HEIGHT
DESIGN = next(d for d in army.DESIGNS if d.id == "rondashier")
UNIT = "rondashier"


def elbow_of(shoulder, hand, upper=14.0, fore=13.5):
    """Where the arm bends, elbow down and back; a target out of reach is pulled in."""
    dx, dy = hand[0] - shoulder[0], hand[1] - shoulder[1]
    d = max(.1, (dx * dx + dy * dy) ** .5)
    if d > upper + fore - .3:
        k = (upper + fore - .3) / d
        hand = (shoulder[0] + dx * k, shoulder[1] + dy * k)
        dx, dy, d = dx * k, dy * k, d * k
    along = (upper ** 2 - fore ** 2 + d * d) / (2 * d)
    off = max(0.0, upper ** 2 - along ** 2) ** .5
    return (shoulder[0] + dx / d * along - dy / d * off,
            shoulder[1] + dy / d * along + dx / d * off), hand


class Bent(army.Canvas):
    """The army's canvas slants its drawn shapes one way and its painted pieces the other;
    that hardly shows in a soldier's slight lean, but a man heaving at a beam bends deep.
    Here both go with the painted pieces: a positive lean is forward."""

    def point(self, point):
        x, y = point
        return super().point((x - 2 * y * self.lean, y))


def side(act, frame):
    """Facing right. Hands are given on the ground's axes, whatever the lean."""
    t = 2 * pi * frame / FRAMES
    lean, drop, legs = 0.0, 0.0, "ready"
    tool = None
    if act == "push":
        lean, legs, drop = .34, "walk", 2.0
        hands = ((39, -45), (40, -41))
    elif act == "crank":
        lean, drop = .20 + .10 * sin(t), 1.5 + 1.5 * sin(t)
        mid = (30, -36)
        hands = ((mid[0] + 9 * cos(t), mid[1] + 9 * sin(t)),
                 (mid[0] + 9 * cos(t) + 2, mid[1] + 9 * sin(t) + 3))
    elif act == "haul":
        k = .5 - .5 * cos(t)
        lean, drop = .20 - .42 * k, 2.5 * k
        hands = ((31 - 15 * k, -44), (35 - 15 * k, -42))
        tool = "rope"
    elif act == "carry":
        lean, legs = -.10, "walk"
        hands = ((21, -31), (25, -33))
        tool = "stone"
    elif act == "match":
        k = max(0.0, sin(pi * (frame - 1) / 5)) if frame else 0.0
        lean = .04 + .12 * k
        hands = ((17 + 7 * k, -43 + 5 * k), (12, -28))
        tool = "match"
    elif act == "walk":
        lean, legs = .05, "walk"
        hands = ((9 + 8 * sin(t), -29), (13 - 8 * sin(t), -29))
    elif act == "stand":
        hands = ((15 + sin(t) * .6, -32), (18, -31))
    else:
        k = .5 - .5 * cos(t)
        lean, drop = .0 + .28 * k, 2.0 * k
        hands = ((15 + 17 * k, -45), (3 + 17 * k, -42))
        tool = "ram"
    pose = army.pose_for(legs, frame)
    canvas = Bent(dy=drop + (pose.bob if legs == "walk" else 0.0), lean=lean)
    near, far = [(x + y * lean, y - canvas.dy) for x, y in hands]
    d, w = DESIGN, DESIGN.girth
    waist = -32 * d.stature + 2.0
    top = waist - 21 * min(d.stature, 1.3)
    army.painted_leg(canvas, d, pose, waist, True, None)
    shoulder = (9.0, top + 6)
    bend, far = elbow_of(shoulder, far)
    army.limb(canvas, d, shoulder, bend, far, 5.0 * w, near=False)
    if tool in ("ram", "rope", "match"):
        gear(canvas, tool, near, far, lean, frame)
    army.fist(canvas, d, far, bend, w, near=False)
    army.painted_leg(canvas, d, pose, waist, False, None)
    canvas.painted_torso(*army.painted_torso(d.id), top, waist)
    if tool == "stone":
        stone(canvas, (24 - 38 * lean, -38))
    shoulder = (-8.0 * w, top + 6)
    bend, near = elbow_of(shoulder, near)
    army.limb(canvas, d, shoulder, bend, near, 5.7 * w)
    army.fist(canvas, d, near, bend, w)
    return canvas.finish()


def stone(canvas, at):
    x, y = at
    rough = (7.6, 8.4, 7.9, 8.8, 7.7, 8.3, 8.6, 7.5, 8.2, 8.7, 7.8, 8.1)

    def ring(k, dx=0.0, dy=0.0):
        return [(x + dx + cos(i * pi / 6) * r * k, y + dy + sin(i * pi / 6) * r * k)
                for i, r in enumerate(rough)]

    canvas.poly(ring(1.0), "#5f594d")
    canvas.poly(ring(.82, -.7, -1.0), "#7d766a", edge=None)
    canvas.poly(ring(.52, -1.7, -2.4), "#9b9486", edge=None)
    canvas.poly(ring(.24, 2.6, 2.6), "#514b41", edge=None)


def gear(canvas, tool, near, far, lean, frame):
    dx, dy = near[0] - far[0], near[1] - far[1]
    if tool == "ram":  # a sponge staff through both hands, level with the bore
        a = (near[0] - 30, near[1] + 5)
        b = (near[0] + 42, near[1] - 5)
        canvas.line([a, b], "#2c2118", 2.6)
        canvas.line([a, b], "#a5835a", 1.5)
        canvas.piece((b[0] - 1, b[1]), (b[0] + 8, b[1] - 1), 3.6, 3.6, "#4a4138")
    elif tool == "rope":
        end = (62 - 38 * lean, -38)
        canvas.line([near, end], "#3a2f20", 2.2)
        canvas.line([near, end], "#b49a6c", 1.2)
        tail = [(near[0] - 1, near[1]), (near[0] - 6, near[1] + 14), (near[0] - 2, near[1] + 27)]
        canvas.line(tail, "#3a2f20", 2.0)
        canvas.line(tail, "#a38a5e", 1.1)
    else:  # a linstock with a glowing end
        end = (near[0] + 24, near[1] - 10 + 9 * max(0.0, dx - 5) / 12)
        butt = (near[0] - 12, near[1] + 8)
        canvas.line([butt, end], "#2c2118", 2.4)
        canvas.line([butt, end], "#9b7a52", 1.3)
        canvas.oval(end[0], end[1], 1.7, 1.7, "#ffb347", edge="#7a2d12")
    del dy, frame


def across(act, view, frame):
    """From the front or the back, on the directional rig of the same soldier."""
    s = views.SUITS[UNIT]
    front = view == "front"
    g = 1 if front else -1
    t = 2 * pi * frame / FRAMES
    walks = act in ("push", "carry", "walk")
    st = views.pose(UNIT, view, 1 if walks else 2, frame)
    left, right = st["sl"], st["sr"]
    # `near` is how high the hands stand: away from the camera is higher on the screen.
    if act == "push":
        rise, gap = (15.0 if front else 4.0), 10.0
        ends = [(gap, rise), (gap, rise)]
    elif act == "crank":
        ends = [(6.0, 13 + 9 * sin(t)), (6.0, 13 + 9 * sin(t) + 2)]
    elif act == "haul":
        k = .5 - .5 * cos(t)
        ends = [(4.0, 9 + 9 * k), (2.0, 13 + 9 * k)]
    elif act == "carry":
        ends = [(7.0, 21.0), (7.0, 21.0)]
    elif act == "match":
        ends = [(9.0, 21.0), (1.0, 11.0)]
    elif act in ("walk", "stand"):
        k = 3.0 if act == "walk" else .4
        ends = [(16.0, 26 + k * sin(t)), (16.0, 26 - k * sin(t))]
    else:
        k = .5 - .5 * cos(t)
        ends = [(3.0, 21 - 8 * k), (3.0, 11 - 6 * k)]
    for z, sh, (gap, low) in (("l", left, ends[0]), ("r", right, ends[1])):
        out = 1 if sh[0] > 64 else -1
        hand = (64 + out * gap + st["shift"][0], sh[1] + low)
        st["h" + z] = hand
        st["e" + z] = ((sh[0] + hand[0]) / 2 + out * 4.6, (sh[1] + hand[1]) / 2 + 3.4)
    scale = views.j.S
    dst = Image.new("RGBA", (192 * scale, 144 * scale))
    for i in (0, 1):
        draw_leg(dst, s, st, front, frame, i)
    views.wool(dst, UNIT, st, frame)

    def arm(z):
        views.sleeve(dst, ROOT, UNIT, view, s, st, z)
        views.vambrace(dst, UNIT, st["e" + z], st["h" + z], z)

    def fists():
        for z in "lr":
            v = views.j.sub(st["h" + z], st["e" + z])
            views.gauntlet(dst, st["h" + z], v, right=z == "r", front=front, light="#948776")

    def body():
        im = views.painted_torso(ROOT / "assets/art/units/painted/views" / f"{UNIT}_{view}.png")
        views.j.rect(dst, im, (64 - s.width * .5, s.crown, s.width, s.waist - s.crown),
                     st["centre"], st["shift"], st["roll"])

    def held():
        dr = ImageDraw.Draw(dst)
        mid = views.j.mix(st["hl"], st["hr"], .5)
        if act == "carry":
            for r, c, off in ((8.6, "#514b41", 0), (7.0, "#7d766a", -.8), (4.2, "#9b9486", -2.0)):
                ellipse(dr, moved(mid, off, -4 + off), r, r * .94, c)
        elif act == "ram":
            a, b = moved(mid, 0, 24 * g), moved(mid, 0, -26 * g)
            line(dr, [a, b], "#33271b", 2.8)
            line(dr, [a, b], "#a5835a", 1.5)
        elif act == "haul":
            for h in (st["hl"], st["hr"]):
                line(dr, [h, moved(mid, 0, 30 if front else -18)], "#8d7750", 1.6)
        elif act == "match":
            a, b = moved(st["hr"], 0, 17), moved(st["hr"], -4 * g, -21)
            line(dr, [a, b], "#33271b", 2.6)
            line(dr, [a, b], "#9b7a52", 1.4)
            ellipse(dr, b, 1.8, 1.8, "#ffb347")

    if front:
        body()
        for z in "lr":
            arm(z)
        held()
        fists()
    else:
        held()
        for z in "lr":
            arm(z)
        fists()
        body()
    return views.finish(dst.resize(views.j.SIZE, Image.Resampling.LANCZOS), UNIT, view, ROOT)


def cloth_of(color, mask, view):
    """The dyed parts of a frame: their light, white, cut out by the red of the team mask.
    From the side the coat is painted blue and left out of the mask: here it is dyed too."""
    art = np.asarray(color, dtype=np.float32) / 255
    dye = np.asarray(mask.convert("RGBA"), dtype=np.float32) / 255
    light = art[..., :3] @ np.array([.3, .55, .15], dtype=np.float32)
    share = dye[..., 0] * dye[..., 3] * (art[..., 3] > 0)
    tone = np.clip(light * 1.9 + .08, 0, 1)
    if view == "side":
        blue = np.clip((art[..., 2] - art[..., 0]) * 255 / 8, 0, 1) * (light < .33)
        coat = blue * (1 - share) * (art[..., 3] > .5)
        tone = np.where(coat > share, np.clip(light * 2.9 + .06, 0, 1), tone)
        share = np.maximum(share, coat)
    out = np.dstack([tone, tone, tone, np.clip(share * art[..., 3], 0, 1)])
    return Image.fromarray((out * 255 + .5).astype(np.uint8), "RGBA")


def main():
    args = dict(a[2:].split("=", 1) for a in sys.argv[1:] if a.startswith("--"))
    out = Path(args.get("out", ROOT / "assets/art/fortress/engines"))
    out.mkdir(parents=True, exist_ok=True)
    for view in ("side", "front", "back"):
        sheet = Image.new("RGBA", (WIDTH * FRAMES, HEIGHT * len(ACTS) * 2))
        for row, act in enumerate(ACTS):
            for frame in range(FRAMES):
                color, mask = side(act, frame) if view == "side" else across(act, view, frame)
                sheet.paste(color, (frame * WIDTH, row * HEIGHT))
                sheet.paste(cloth_of(color, mask, view), (frame * WIDTH, (row + len(ACTS)) * HEIGHT))
        sheet.save(out / f"crew_{view}.png", optimize=True)


if __name__ == "__main__":
    main()
