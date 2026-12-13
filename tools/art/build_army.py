"""Paint and bake Black Day's ground units into rows of six poses."""

from dataclasses import dataclass, replace
from functools import lru_cache
from math import atan2, cos, sin, pi, tau
from pathlib import Path
import argparse

from PIL import Image, ImageColor, ImageDraw, ImageFilter

from army_designs import DESIGNS, Design

OUTPUT = Path(__file__).resolve().parents[2] / "assets/art/units/army"
PAINTED = OUTPUT.parent / "painted"
GEAR = OUTPUT.parent / "gear"
WIDTH, HEIGHT = 192, 144
FOOT = (64, 121)
FRAMES = 6
ACTIONS = ("idle", "walk", "ready", "attack", "reload", "hit", "death")
# Foot X relative to the root, lift above the sole plane, toe-up roll. Four
# grounded poses run from forward contact to toe-off; the other two recover.
INFANTRY_STEPS = ((12, 0, .30), (4, 0, 0), (-4, 0, 0),
                  (-12, 0, -.34), (-6, 6.5, -.19), (5, 7.5, .19))
# Relative to each hip: (forward reach, hoof lift). Alternate the walking
# contacts; gallop has staggered landings followed by an airborne frame.
WALK_HOOVES = ((10, 0), (4, 0), (-2, 0), (-9, 0), (-8, 5), (1, 9))
HORSE_HIPS = (-28, 15, -21, 23)
WALK_PHASES = (0, 4, 3, 1)
GALLOP_HOOVES = (
    ((-11, 0), (-22, 0), (-39, 8), (-45, 17), (-32, 16), (-13, 10)),
    ((11, 15), (28, 13), (47, 8), (35, 0), (22, 0), (10, 14)),
    ((-15, 8), (-19, 0), (-34, 0), (-39, 11), (-24, 18), (-11, 14)),
    ((16, 17), (24, 15), (39, 8), (49, 2), (33, 0), (15, 15)),
)
GALLOP_BOB = (-.5, 1.9, 0.5, -1.3, -.2, -4.2)
# Reach, lift from the shoulder, and weapon angle. Frame zero is the combat event.
SPECIALIST_READY = {
    "cast": (14, 12, -1.12), "throw": (13, 9, 0), "sling": (12, 8, -.95),
    "hew": (11, 7, -1.47), "thrust": (16, 14, -.25),
    "shamble": (18, 15, 0), "carry": (13, 19, 0),
}
SPECIALIST_ATTACK = {
    "cast": ((28, 5, -.45), (30, 7, -.56), (27, 9, -.66),
             (23, 11, -.83), (18, 15, -.96), (15, 19, -1.16)),
    "throw": ((29, 3, 0), (31, 9, 0), (28, 16, 0),
              (24, 21, 0), (19, 22, 0), (15, 19, 0)),
    "sling": ((26, 6, -.22), (29, 11, .25), (26, 17, 1.06),
              (22, 22, 0.86), (17, 22, .17), (14, 20, -.61)),
    "hew": ((21, 5, -.79), (30, 15, -.17), (28, 25, .69),
            (23, 28, .55), (19, 23, -.20), (15, 18, -1.19)),
    "thrust": ((36, 13, -.15), (38, 14, -.08), (31, 15, -.23),
               (23, 17, -.41), (16, 18, -.64), (15, 17, -.80)),
    "shamble": ((29, 9, 0), (32, 13, 0), (29, 19, 0),
                (23, 22, 0), (18, 22, 0), (16, 18, 0)),
    "carry": ((17, 14, 0), (20, 14, 0), (18, 17, 0),
              (15, 20, 0), (14, 19, 0), (13, 19, 0)),
}
KIT_STRIKES = {
    "polearm": ((31, 11, -.12), (35, 13, -.10), (31, 16, -.20),
                (26, 17, -.38), (20, 18, -.64), (16, 18, -.90)),
    "close": ((25, 8, -.35), (30, 15, .13), (26, 24, .61),
              (22, 24, .43), (18, 20, -.16), (15, 18, -.76)),
    "shield": ((23, 12, -.34), (26, 16, .07), (25, 21, .45),
               (22, 23, .23), (18, 21, -.25), (16, 18, -.71)),
    "flag": ((23, 9, -.73), (26, 13, -.44), (24, 22, -.19),
             (21, 25, -.43), (17, 21, -.86), (15, 18, -1.17)),
}
SHIELD_KITS = {
    "rondashier": ("steel_buckler", 24.0, 27.0),
    "pavise": ("oak_pavise", 23.0, 41.0),
    "orc_raider": ("hide_shield", 27.0, 31.0),
    "bone_guard": ("grave_shield", 24.5, 29.0),
    "shield_captain": ("oak_pavise", 24.0, 42.0),
    "shield_captain_empire": ("steel_buckler", 26.0, 30.0),
    "shield_captain_horde": ("hide_shield", 28.0, 33.0),
    "shield_captain_undead": ("grave_shield", 25.5, 31.0),
    "shield_captain_beasts": ("hide_shield", 30.0, 35.0),
}
INK = "#272124"
CLOTH = "#96918a"
CLOTH_DARK = "#5f5b57"
TRIM = "#c2bbb0"
LEATHER = ("#42332e", "#684a39", "#a47b54")
METAL = ("#3c4548", "#6c7c80", "#bac6bd")
PALETTES = {
    "ochre": ("#60422d", "#ab8250", "#d5ad73"),
    "steel": ("#3e484a", "#6c7d80", "#afbbb6"),
    "leather": ("#453330", "#825b42", "#ba9467"),
    "ivory": ("#625f52", "#999685", "#d4cbbb"),
    "oxblood": ("#522a2b", "#904941", "#c88469"),
    "glacier": ("#3b4e5a", "#668a9c", "#b5d4d4"),
    "moss": ("#455037", "#748653", "#a8ae70"),
    "plum": ("#3c2b42", "#655277", "#aa8aab"),
    "ink": ("#302d38", "#504751", "#8e7780"),
    "gold": ("#5c482b", "#a88547", "#d2b977"),
    "orc": ("#41492f", "#66744a", "#a6a06a"),
    "clay": ("#4f3e3e", "#866358", "#bc967c"),
    "bone": ("#5b584e", "#a39e85", "#e2d5ae"),
    "troll": ("#404c48", "#75837b", "#9eaf98"),
    "stone": ("#4c4744", "#81736c", "#b4a498"),
    "sepulcher": ("#353e42", "#647979", "#aac0ae"),
    "smoke": ("#3f3736", "#685750", "#a48a76"),
    "silver": ("#40505b", "#758e9d", "#c9d6db"),
    "blackened": ("#272931", "#484851", "#8b9090"),
    "forest": ("#343e34", "#53684d", "#a6b281"),
    "ashen": ("#514b45", "#827b69", "#b7b59d"),
    "homespun": ("#57483a", "#886d50", "#c3ac87"),
}
HORSES = {
    "bay": ("#3d2b27", "#764c38", "#a87656"),
    "black": ("#2d2327", "#50392f", "#82644e"),
    "grey": ("#595755", "#888681", "#c5baab"),
    "chestnut": ("#4d3027", "#93583e", "#c58a59"),
    "dun": ("#594c39", "#a4895e", "#d7be8e"),
}


@dataclass(frozen=True)
class Pose:
    action: str
    swing: float
    recoil: float
    thrust: float
    fall: float
    reload: float
    stride: float
    bob: float
    step: int


def pose_for(action, frame):
    phase = frame / (FRAMES - 1)
    cycle = frame / FRAMES * tau
    swing = sin(cycle)
    thrust = (0, -.19, -.34, .99, .65, .10)[frame] if action == "attack" else 0
    recoil = sin(phase * pi) if action == "hit" else 0
    fall = phase ** 1.25 if action == "death" else 0
    reload = sin(phase * pi * 1.38) if action == "reload" else 0
    stride = swing if action in ("walk", "gallop") else 0.0
    bob = 1.3 * cos(cycle) if action == "idle" else -abs(stride) * 2.2
    if action == "gallop":
        bob = GALLOP_BOB[frame]
    return Pose(action, swing, recoil, thrust, fall, reload, stride, bob, frame)


class Canvas:
    """One vector layer with the same coverage in the color art and team mask."""

    def __init__(self, dx=0.0, dy=0.0, angle=0.0, lean=0.0):
        self.color = Image.new("RGBA", (WIDTH * 2, HEIGHT * 2))
        self.mask = Image.new("RGBA", self.color.size)
        self.draw = ImageDraw.Draw(self.color)
        self.teams = ImageDraw.Draw(self.mask)
        self.dx, self.dy = dx, dy
        self.sin, self.cos = sin(angle), cos(angle)
        self.lean = lean

    def point(self, point):
        x, y = point
        x += y * self.lean
        return (
            round(2 * (FOOT[0] + self.dx + x * self.cos - y * self.sin)),
            round(2 * (FOOT[1] + self.dy + x * self.sin + y * self.cos)),
        )

    def poly(self, points, color, channel=0, edge=INK, width=1):
        pixels = [self.point(p) for p in points]
        self.draw.polygon(pixels, fill=color, outline=edge, width=2 * width)
        rgb = ("#000000", "#ff0000", "#00ff00")[channel]
        self.teams.polygon(pixels, fill=rgb, outline="#000000" if edge else None, width=2 * width)

    def line(self, points, color, width=1, channel=0):
        pixels = [self.point(p) for p in points]
        self.draw.line(pixels, fill=color, width=max(1, round(2 * width)), joint="curve")
        self.teams.line(pixels, fill=("#000000", "#ff0000", "#00ff00")[channel],
                        width=max(1, round(2 * width)), joint="curve")

    def oval(self, x, y, rx, ry, color, channel=0, edge=INK):
        points = [(x + cos(k * pi / 8) * rx, y + sin(k * pi / 8) * ry) for k in range(16)]
        self.poly(points, color, channel, edge)

    def piece(self, start, end, upper, lower, color, channel=0):
        """Taper a segment round a shoulder, elbow, knee, or tool shaft."""
        dx, dy = end[0] - start[0], end[1] - start[1]
        length = max(0.1, (dx * dx + dy * dy) ** .5)
        px, py = -dy / length, dx / length
        x, y = start
        a, b = end
        self.poly([(x + px * upper, y + py * upper), (a + px * lower, b + py * lower),
                   (a - px * lower, b - py * lower), (x - px * upper, y - py * upper)],
                  color, channel)
        self.line([(x - px * upper * .62, y - py * upper * .62),
                   (a - px * lower * .62, b - py * lower * .62)], "#af9c84", .55, channel)

    def rounded_piece(self, start, end, upper, lower, color, channel=0):
        """Shade a tapered volume across its width with a narrow dark seam."""
        x, y = start
        a, b = end
        length = max(0.1, ((a - x) ** 2 + (b - y) ** 2) ** .5)
        nx, ny = (b - y) / length, (x - a) / length
        rgb = ImageColor.getrgb(color)
        for band in range(10):
            left, right = band * .2 - 1.0, (band + 1) * .2 - 1.0
            light = .67 + .48 * sin(pi * (band + .5) / 10) - .012 * band
            pigment = tuple(round(min(255, component * light)) for component in rgb)
            self.poly([(x + nx * upper * left, y + ny * upper * left),
                       (a + nx * lower * left, b + ny * lower * left),
                       (a + nx * lower * right, b + ny * lower * right),
                       (x + nx * upper * right, y + ny * upper * right)],
                      pigment, channel, edge=None)

    def painted_torso(self, art, mask, top, waist):
        upper = top - 24.0
        height = waist + 8.0 - upper
        width = art.width / art.height * height
        self.paint_image(art, mask, -width * .54, upper, width, height)

    def paint_image(self, art, mask, left, upper, width, height):
        """Attach a painted layer using the same transform as limbs and weapons."""
        origin_x = 2 * (FOOT[0] + self.dx)
        origin_y = 2 * (FOOT[1] + self.dy)
        ix = (self.cos - self.lean * self.sin) * .5
        iy = (self.sin + self.lean * self.cos) * .5
        jx = -self.sin * .5
        jy = self.cos * .5
        scale_x, scale_y = art.width / width, art.height / height
        transform = (
            ix * scale_x, iy * scale_x, (-ix * origin_x - iy * origin_y - left) * scale_x,
            jx * scale_y, jy * scale_y, (-jx * origin_x - jy * origin_y - upper) * scale_y,
        )
        for sprite, target in ((art, self.color), (mask, self.mask)):
            layer = sprite.transform(target.size, Image.Transform.AFFINE, transform,
                                     Image.Resampling.BICUBIC)
            target.alpha_composite(layer)


    def paint_along(self, art, mask, start, end, length, margin, half, scale, flip):
        """Lay a limb picture along the bone start-end: its x runs from -margin to
        length + margin sprite px (length spanning the bone), its height 2 * half across it,
        widened by scale; flip turns it over so its lit side stays to the light."""
        sx, sy = start
        dx, dy = end[0] - sx, end[1] - sy
        bone = max(.5, (dx * dx + dy * dy) ** .5)
        ux, uy = dx / bone, dy / bone
        nx, ny = -uy, ux
        density_x = art.width / (length + 2 * margin)
        density_y = art.height / (2 * half)
        origin_x = 2 * (FOOT[0] + self.dx)
        origin_y = 2 * (FOOT[1] + self.dy)
        ix = (self.cos - self.lean * self.sin) * .5
        iy = (self.sin + self.lean * self.cos) * .5
        jx = -self.sin * .5
        jy = self.cos * .5
        side = -1.0 if flip else 1.0

        def picture(X, Y):
            lx = ix * (X - origin_x) + iy * (Y - origin_y) - sx
            ly = jx * (X - origin_x) + jy * (Y - origin_y) - sy
            along = (lx * ux + ly * uy) * length / bone
            across = side * (lx * nx + ly * ny) / scale
            return (along + margin) * density_x, (across + half) * density_y

        x0, y0 = picture(0, 0)
        x1, y1 = picture(1, 0)
        x2, y2 = picture(0, 1)
        transform = (x1 - x0, x2 - x0, x0, y1 - y0, y2 - y0, y0)
        for sprite, target in ((art, self.color), (mask, self.mask)):
            layer = sprite.transform(target.size, Image.Transform.AFFINE, transform,
                                     Image.Resampling.BICUBIC)
            target.alpha_composite(layer)

    def finish(self):
        # Downsample alpha once for both files. RGB at the very edge is inherited from the art.
        color = self.color.resize((WIDTH, HEIGHT), Image.Resampling.LANCZOS)
        mask = self.mask.resize((WIDTH, HEIGHT), Image.Resampling.LANCZOS)
        # A long modelled weapon's tip may brush the two-pixel gutter in a fall: keep it clear.
        inside = Image.new("L", (WIDTH, HEIGHT), 0)
        inside.paste(255, (2, 2, WIDTH - 2, HEIGHT - 2))
        alpha = color.getchannel("A")
        color.putalpha(Image.composite(alpha, inside, inside))
        mask.putalpha(color.getchannel("A"))
        return color, mask


def foot_pose(canvas, design, pose, waist, far):
    """Keep the sole anchored independently of the hips during stance and contact."""
    width = design.girth
    if design.mount:
        hip = (-3.4 if far else 2.8, waist + (1.0 if far else 0))
        shift = .9 * pose.stride
        knee = ((10.5 if far else 9.0) + shift, waist + 13.0)
        sole = ((5.3 if far else 2.9) + shift, -23.0 if far else -21.5)
        return hip, knee, sole, 0.0

    side = -1 if far else 1
    hip = (side * 3.4 * width, waist - (1.65 if far else 0))
    spread = (7.9 if far else 7.2) * width ** .5
    reach, lift, roll = side * spread, 0.0, 0.0
    if pose.action == "walk":
        reach, lift, roll = INFANTRY_STEPS[(pose.step + (3 if far else 0)) % FRAMES]
        if design.motion in ("hew", "shamble", "carry"):
            reach *= .76
            lift *= .7
        reach += side * 1.7
    elif pose.action == "ready":
        reach += side * 3.8
    elif pose.action == "attack":
        reach += side * 2.4
        if not far:
            reach += 3.2 * max(pose.thrust, 0.0)
    y = -lift - (1.85 if far else 0)
    if pose.fall == 0:
        y -= canvas.dy
        reach -= canvas.dx + y * canvas.lean
    sole = (reach, y)
    bend = (1.15 if far else 1.8) * width + lift * .6
    knee = ((hip[0] + reach) * .5 + bend, (hip[1] + y - 3.3) * .5)
    return hip, knee, sole, roll


def painted_leg(canvas, design, pose, waist, far, skin):
    hip, knee, sole, roll = foot_pose(canvas, design, pose, waist, far)
    width = design.girth
    pale = design.armor == "bones"
    natural = pale or skin is not None
    thigh = skin or (("#807663" if far else "#bcb19b") if pale else (
        CLOTH_DARK if far else CLOTH
    ))
    plate = design.armor == "plate"
    shin = ("#65716d" if far else "#85928a") if plate else ("#625545" if far else "#857055")
    if natural:
        shin = thigh
    boots = "#403329" if far else "#715440"
    x, y = sole
    heel_lift = max(0.0, -roll * 7.1)
    toe_lift = max(0.0, roll * 7.1)
    ankle = (x - .55 * width, y - 3.9 - heel_lift * .64)
    canvas.rounded_piece(hip, knee, (3.6 if pale else 5.4) * width, 3.2 * width, thigh, 0 if natural else 1)
    canvas.rounded_piece(knee, ankle, (3.25 if far else 3.8) * width, 2.3 * width, shin)
    if plate:
        canvas.oval(*knee, 3.28 * width, 3.0, "#626c67" if far else METAL[1], edge=None)
        canvas.line([(knee[0] + .4, knee[1] - 1.8), (ankle[0] + .55, ankle[1] - .7)],
                    "#9da798" if far else "#c7cabb", 1.18)
    elif not skin and not pale:
        canvas.line([(ankle[0] - 2.0 * width, ankle[1] - 3.0),
                     (ankle[0] + 2.0 * width, ankle[1] - 2.3)], LEATHER[1 if far else 2], 1.1)
    foot = [(x - 3.45 * width, y - 5 - heel_lift), (x + 1.05 * width, y - 5.4 - heel_lift),
            (x + 3.85 * width, y - 2.7 - toe_lift), (x + 6.9 * width, y - 1.8 - toe_lift),
            (x + 7.25 * width, y - toe_lift), (x - 3.45 * width, y - heel_lift)]
    canvas.poly(foot, thigh if natural else boots, width=0)
    canvas.line([foot[5], foot[4]], LEATHER[0] if skin else INK, 1.0)
    if not far:
        canvas.line([foot[1], foot[2], foot[3]], "#ae9576" if not skin else thigh, .82)
    if design.mount and not far:
        canvas.line([(x - 2.9, y - 7.7), (x - 3.45, y + 1.25), (x + 5.5, y + 1.25)],
                    METAL[1], 1.35)


@lru_cache(maxsize=None)
def painted_horse(coat):
    name = "warhorse" if coat == "black" else f"horse_{coat}"
    art = Image.open(PAINTED / f"{name}.png").convert("RGBA")
    mask = Image.new("RGBA", art.size)
    mask.putalpha(art.getchannel("A"))
    return art, mask


def horse_leg(canvas, pose, index, palette):
    dark, body, light = palette
    hip = HORSE_HIPS[index]
    fore = index % 2 == 1
    far = index < 2
    x, lift = hip + (-2.2, -1.7, .8, 1.6)[index], 0
    if pose.action == "walk":
        reach, lift = WALK_HOOVES[(pose.step + WALK_PHASES[index]) % FRAMES]
        x = hip + reach
    elif pose.action == "gallop":
        x, lift = GALLOP_HOOVES[index][pose.step]
    if pose.fall == 0:
        x -= canvas.dx
    ground = -2 if far else 0
    hoof = (x, ground - lift - pose.bob)
    # Front knees fold inwards, while the hind hocks project backwards.
    joint = (hip + (x - hip) * .52 + (3 - lift * .37 if fore else -5 - lift * .24),
             (-17 + hoof[1] * .53))
    fetlock = (x - 1.4, hoof[1] - 3)
    color = dark if far else body
    canvas.rounded_piece((hip, -31), joint, 4.0 if fore else 6.0, 2.7, color)
    canvas.rounded_piece(joint, fetlock, 2.7, 1.75, color)
    canvas.oval(*joint, 2.4, 2.1, color, edge=None)
    if not far:
        canvas.line([(joint[0] + .6, joint[1] + 1), (fetlock[0] + .8, fetlock[1] - 1)],
                    light, .7)
    y = hoof[1]
    canvas.poly([(x - 2.6, y - 3.4), (x + 1, y - 3.4),
                 (x + 3.4, y), (x - 2.3, y)], "#4b3933" if not far else INK)


def horse(canvas, design, pose):
    coat = design.mount
    palette = HORSES[coat]
    for index in range(len(HORSE_HIPS)):
        horse_leg(canvas, pose, index, palette)
    # The saddle and rider share the rise and fall of the horse.
    canvas.paint_image(*painted_horse(coat), -46.0, -69 + abs(pose.stride) * 1.2,
                       102.0, 53.0)


# The Blender badges' frames around the pole's tip (sprite px: left, right, bottom, top, z up),
# as tools/art/bake_captain_badges.FRAMES renders them, and the sway each of the three
# renders shows.
BADGE_ART = {
    "pennant": (-29.0, 4.0, -16.0, 5.0),
    "trophy": (-11.0, 9.0, -19.0, 14.0),
    "banner": (-20.0, 4.0, -21.0, 3.0),
}


def painted_badge(kind, sway):
    """The painted badge nearest [sway] (-1 left .. 1 right), or None before it is baked."""
    index = 0 if sway < -.45 else 2 if sway > .45 else 1
    path = GEAR / f"badge_{kind}_{index}.png"
    return cloth_layer_cached(str(path)) if path.exists() else None


@lru_cache(maxsize=None)
def cloth_layer_cached(path):
    return cloth_layer(Path(path))


def badge(canvas, design, pose, top, dark, local, light):
    """A captain's command badge on a pole behind the shoulders, in the team colours."""
    sway = 1.4 * pose.swing if pose.action == "walk" else 0.6 * pose.bob
    foot = (-7.0, top + 9.0)
    # Tall monsters carry a shorter pole: the badge must stay inside the sprite cell.
    tip = (-12.0 + sway * .3, max(top - 34.0, -FOOT[1] + 17.0))
    # A falling captain drops his badge: the pole leans in with him instead of sweeping up.
    drop = .55 * pose.fall
    tip = (tip[0] + (foot[0] - tip[0]) * drop, tip[1] + (foot[1] - tip[1]) * drop)
    canvas.line([foot, tip], LEATHER[0], 2.4)
    canvas.line([foot, tip], LEATHER[2], 1.0)
    x, y = tip
    art = painted_badge(design.badge, sway)
    if art is not None:
        # Modelled in Blender (bake_captain_badges.py): the frame is around the pole's tip.
        left, right, bottom, upper = BADGE_ART[design.badge]
        canvas.paint_image(*art, x + left, y - upper, right - left, upper - bottom)
        return
    if design.badge == "pennant":
        # A long swallow-tailed pennant: the drilled officer's mark.
        canvas.poly([(x, y + 1), (x - 20 + sway, y + 3), (x - 15 + sway, y + 7),
                     (x - 22 + sway, y + 11), (x, y + 10)], CLOTH, 1)
        canvas.line([(x - 1, y + 5), (x - 15 + sway, y + 6)], TRIM, 1.2, 2)
        canvas.oval(x, y - 1, 1.8, 1.8, "#d4b36d")
    elif design.badge == "trophy":
        # A war-trophy totem: a crossbar with hanging tails and a horned skull on top.
        canvas.line([(x - 7, y + 4), (x + 5, y + 2)], LEATHER[1], 2.0)
        for k, drop in enumerate((10, 14, 9)):
            hang = x - 5 + k * 4.5
            canvas.poly([(hang - 1.2, y + 4), (hang + 1.4, y + 4),
                         (hang + sway * .4 + .4, y + 4 + drop), (hang + sway * .4 - 1.6, y + 3 + drop)],
                        CLOTH if k != 1 else CLOTH_DARK, 1 if k != 1 else 2)
        canvas.oval(x, y - 2, 3.4, 3.0, "#d8ccab")
        canvas.poly([(x - 3, y - 4), (x - 8, y - 10), (x - 2, y - 6)], "#d8ccab")
        canvas.poly([(x + 3, y - 4), (x + 7, y - 11), (x + 2, y - 6)], "#d8ccab")
        canvas.oval(x + 1, y - 2, 0.9, 0.9, INK, edge=None)
    else:
        # A square standard with a bar: the shield captain's rallying point.
        canvas.line([(x - 15 + sway * .3, y + 1), (x + 1, y)], LEATHER[1], 1.6)
        canvas.poly([(x - 1, y + 1), (x - 15 + sway * .3, y + 1),
                     (x - 15 + sway, y + 15), (x - 1, y + 14)], CLOTH, 1)
        canvas.poly([(x - 4, y + 4), (x - 12 + sway * .6, y + 4),
                     (x - 12 + sway * .8, y + 11), (x - 4, y + 11)], CLOTH_DARK, 2)
        canvas.line([(x - 8 + sway * .7, y + 5), (x - 8 + sway * .7, y + 10)], TRIM, 1.2, 2)


def cloak(canvas, design, pose, top, waist, dark, local, light):
    if design.badge:
        badge(canvas, design, pose, top, dark, local, light)
    if design.detail == "wings":
        trail = -4.5 + 1.5 * pose.swing if pose.action == "gallop" else 0.0
        for offset, color in ((-3, dark), (3, light)):
            canvas.line([(-8 + offset, waist), (-19 + offset + trail * .55, top - 3),
                         (-22 + offset + trail, top - 16)], METAL[0], 2)
            for k in range(7):
                drag = trail * (k + 1) / 7
                x = -15 - k * 1.08 + offset + drag
                y = top + 7 - k * 3.1
                tip = (-9.1 + offset - k * 1.51 + drag, y - 13 - k * .45)
                canvas.poly([(x - 1, y + 2), (x - 4, y - 4), tip, (x + 4, y - 3)],
                            color, edge=METAL[0])
        return
    if design.detail in ("mantle", "half_cape", "rags"):
        hem = waist + (22 if design.detail == "mantle" else 15)
        tail = -22 + pose.swing * 3
        cloth = [(0, top + 3), (-11, top), (-19, top + 9),
                 (tail + 1, hem - 4), (tail + 4, hem), (-13, hem - 4), (-6, hem)]
        if design.detail == "rags":
            cloth[4:7] = [(tail + 6, hem - 7), (tail + 9, hem + 1),
                          (-8, hem - 6), (-4, hem - 1)]
        canvas.poly(cloth, dark)
        canvas.line([(-14, top + 6), (-17, waist - 4), (tail + 4, hem - 5)], light, 1.35)
    if design.detail == "pack":
        canvas.poly([(-8, top + 5), (-24, top + 3), (-28, top + 12),
                     (-25, waist + 4), (-13, waist + 6)], "#a89c77")
        canvas.line([(-24, top + 7), (-13, top + 11), (-11, waist + 1)], LEATHER[1], 2)
    if design.detail == "cape" or design.armor in ("robe", "longcoat"):
        trail = (3 * pose.swing if pose.action == "walk" else pose.bob) - 4 * pose.thrust
        canvas.poly([(-9, top + 3), (-17, top + 10), (-19, waist + 5),
                     (-18 + trail, waist + 19), (-9, waist + 21),
                     (1, waist + 17), (1, top + 4)], dark)
        canvas.poly([(-15, top + 11), (-16, waist + 9), (-16 + trail, waist + 16),
                     (-10, waist + 19), (-8, waist + 3), (-10, top + 7)], local, edge=None)
        canvas.line([(-18 + trail, waist + 17), (-9, waist + 20), (0, waist + 17)], light, 1.2)
    if design.detail == "quiver":
        canvas.poly([(-19, top - 3), (-11, top - 5), (-4, waist + 1), (-12, waist + 5)],
                    LEATHER[1])
        for j in range(3):
            x = -18 + j * 2.5
            canvas.line([(x, top + 2), (x - 3, top - 12 - j * 1.6)], LEATHER[2], 1.1)
            canvas.poly([(x - 4, top - 13 - j), (x - 1, top - 11 - j),
                         (x + 1, top - 7 - j), (x - 3, top - 8 - j)], TRIM, 2)


def body(canvas, design, top, waist, palette):
    dark, local, light = palette
    w = 11.8 * design.girth
    canvas.poly([(-w + 2, top + 1), (-w, top + 5), (-w + 1, waist - 5),
                 (-w + 3, waist + 3), (w - 1, waist + 2), (w, waist - 8),
                 (w + 1, top + 6), (w - 5, top)], CLOTH, 1)
    canvas.poly([(-w + 2, top + 3), (-w + 1, top + 7), (-w + 4, waist), (-w + 8, waist),
                 (-w + 7, top + 4)], CLOTH_DARK, 1, edge=None)
    canvas.line([(-w + 4, top + 3), (0, top + 2), (w - 6, top + 2)], TRIM, 1, 2)
    if design.armor in ("plate", "brigandine", "scrap"):
        canvas.poly([(-w + 4, top + 5), (w - 5, top + 3), (w, top + 8),
                     (w - 3, waist - 6), (2, waist - 1), (-w + 5, waist - 7)],
                    local)
        canvas.poly([(-w + 4, top + 6), (w - 5, top + 5), (w - 6, top + 10),
                     (0, top + 15), (-w + 5, top + 13)], light, edge=None)
        if design.armor == "brigandine":
            for y in (top + 11, top + 15, top + 19):
                for x in (-4.5, .5, 5.5):
                    canvas.oval(x, y, .82, .76, dark, edge=None)
        else:
            canvas.line([(w - 7, top + 7), (w - 3, waist - 7), (1, waist - 3)], dark, 1.7)
            canvas.line([(-w + 4, top + 18), (-1, waist - 4)], light, 1.2)
    if design.armor in ("bones", "hide", "wrap"):
        canvas.poly([(-w + 4, top + 5), (w - 6, top + 3), (w + 1, top + 9),
                     (w - 7, waist - 2), (-w + 3, waist - 4)], local)
        for i in range(3):
            y = top + 9 + i * 4
            canvas.line([(-w + 6, y), (2, y + 2), (w - 6, y - 1)], light, 1.4)
    if design.armor == "apron":
        canvas.poly([(-5, top + 5), (6, top + 6), (6, waist - 4), (11, waist + 13),
                     (-7, waist + 13), (-8, waist - 4)], LEATHER[1])
        canvas.line([(-5, top + 7), (-5, waist + 10), (7, waist + 11)], LEATHER[2], 1.2)
    if design.detail in ("sash", "bandolier", "satchel", "tools"):
        belt_color = TRIM if design.detail == "sash" else LEATHER[1]
        canvas.line([(-w + 3, top + 3), (w - 2, waist)], belt_color,
                    3.6, 2 if design.detail == "sash" else 0)
    canvas.line([(-w + 2, waist), (w - 1, waist)], LEATHER[0], 3.4)
    canvas.oval(5, waist, 2.0, 1.7, "#b8a87f")
    if design.detail in ("pouch", "tools", "satchel"):
        canvas.poly([(-11, waist + 2), (-2, waist + 2), (-1, waist + 10),
                     (-9, waist + 11), (-12, waist + 8)], LEATHER[1])
        canvas.line([(-10, waist + 4), (-3, waist + 4)], LEATHER[2], 1.2)
    if design.detail == "bandolier":
        for i in range(4):
            x, y = -7 + 4 * i, top + 4 + 4 * i
            canvas.piece((x, y), (x - 2, y + 5), 1.6, 1.45, "#b68550")
    if design.detail == "scabbard":
        canvas.piece((-9, waist - 2), (-22, waist + 17), 2.25, 1.3, LEATHER[1])
    if design.detail in ("mantle", "gorget"):
        canvas.poly([(-w - 2, top + 4), (-w + 1, top + 1), (w - 1, top + 2),
                     (w + 4, top + 8), (3, top + 14), (-w, top + 11)], local)
        canvas.line([(-w - 1, top + 6), (3, top + 12), (w + 2, top + 7)], light, 2)
        canvas.oval(3, top + 12, 2.4, 2.0, "#e4c479")
    if design.detail in ("charges", "stones", "holsters"):
        for x in (-10, -4):
            color = "#746b54" if design.detail == "stones" else LEATHER[1]
            canvas.poly([(x, waist), (x + 5, waist + 1), (x + 5, waist + 9),
                         (x, waist + 8)], color)
            canvas.line([(x + 1, waist + 2), (x + 4, waist + 2)], light, 1)
    if design.detail == "rocks":
        for x, y, r in ((-12, top + 5, 5), (-7, top + 1, 4), (5, top + 3, 5)):
            canvas.poly([(x - r, y), (x - r / 2, y - r), (x + r / 2, y - r),
                         (x + r, y + 2), (x + 1, y + r)], dark)
            canvas.line([(x - r / 2, y - r + 1), (x + r / 2, y - r + 1)], light, 1.3)


def head(canvas, design, x, y, palette):
    dark, local, light = palette
    hat = design.head
    facial = hat in ("orc", "goblin", "troll", "giant", "tunneler")
    bone = hat in ("skull", "skull_crown", "wight", "risen")
    skin = light if facial or bone else "#c79b7c"
    depth = local if facial or bone else "#9e705d"
    width = (8.7 if facial else 6.5) * min(1.17, design.girth)
    canvas.poly([(x - width, y - 5), (x - 4, y - 10), (x + width - 2, y - 9),
                 (x + width, y - 5), (x + width + 3, y), (x + width, y + 3),
                 (x + width - 2, y + 7), (x - 1, y + 8), (x - width, y + 5)], skin)
    canvas.poly([(x - width + 1, y + 1), (x - 2, y + 6), (x + width - 1, y + 5),
                 (x + width - 3, y + 7), (x - 3, y + 8), (x - width, y + 5)], depth,
                edge=None)
    canvas.line([(x + 2, y - 2), (x + width - 1, y - 2)], INK, 1.4)
    if bone:
        canvas.oval(x + 4, y - 2, 2.1, 2.4, "#342b36")
        for i in range(3):
            canvas.line([(x + 1 + i * 2, y + 4), (x + 1 + i * 2, y + 6)], dark, .9)
    if hat in ("orc", "goblin"):
        reach = 10 if hat == "goblin" else 6
        canvas.poly([(x - width + 1, y), (x - width - reach, y - 6),
                     (x - width + 2, y - 6)], local)
        canvas.poly([(x + width - 3, y + 4), (x + width - 2, y + .4),
                     (x + width + .5, y + 4)], "#e4d7a5")
    if hat in ("giant", "troll", "tunneler"):
        canvas.poly([(x - width, y - 4), (x - width - 1, y - 7), (x - 3, y - 12),
                     (x + 5, y - 11), (x + width, y - 5), (x + 4, y - 4)], dark)
        canvas.line([(x - 2, y - 7), (x + 5, y - 7)], local, 1.3)
    if hat in ("hood", "pointed_hood", "veil", "fur"):
        peak = -18 if hat == "pointed_hood" else -12
        hood = TRIM if hat == "fur" else local
        canvas.poly([(x - 9, y + 6), (x - 10, y - 5), (x - 4, y + peak),
                     (x + 4, y - 11), (x + 8, y - 5), (x + 1, y - 4),
                     (x - 1, y + 2), (x + 2, y + 8), (x - 6, y + 10)], hood)
        canvas.line([(x - 7, y + 2), (x - 7, y - 5), (x - 4, y + peak + 2),
                     (x + 3, y - 9)], light, 1.25)
        if hat == "veil":
            canvas.poly([(x, y - 1), (x + 7, y - 1), (x + 7, y + 5), (x + 3, y + 8)],
                        dark)
    if hat in ("morion", "kettle", "sallet", "visor", "lobster"):
        peak = -16 if hat == "morion" else -12
        canvas.poly([(x - 9, y - 3), (x - 7, y - 9), (x - 2, y + peak),
                     (x + 4, y - 12), (x + 8, y - 7), (x + 10, y - 3),
                     (x + 4, y - 2), (x - 6, y - 2)], local)
        canvas.line([(x - 7, y - 5), (x - 4, y - 10), (x - 1, y + peak + 2),
                     (x + 2, y - 10)], light, 1.3)
        if hat in ("visor", "lobster"):
            canvas.poly([(x - 6, y - 4), (x + 8, y - 4), (x + 10, y + 1),
                         (x + 6, y + 6), (x - 4, y + 6)], local)
            canvas.line([(x + 2, y - 1), (x + 9, y - 1)], INK, 1.5)
        if hat == "kettle":
            canvas.line([(x - 11, y - 4), (x + 11, y - 3)], light, 1.55)
    if hat in ("feather_hat", "wide_hat", "cap"):
        brim = 14 if hat == "wide_hat" else 10
        canvas.poly([(x - brim, y - 4), (x - 6, y - 8), (x - 5, y - 13),
                     (x + 4, y - 15), (x + 7, y - 7), (x + brim, y - 5),
                     (x + 5, y - 2), (x - brim, y - 2)], dark)
        canvas.line([(x - 6, y - 7), (x + 6, y - 7)], light, 1.3)
        if hat == "feather_hat":
            canvas.poly([(x - 4, y - 9), (x - 12, y - 16), (x - 16, y - 20),
                         (x - 8, y - 19), (x - 1, y - 11)], CLOTH, 1)
    if hat in ("plumed", "baron", "imperial", "wight", "coif"):
        crown = [(x - 10, y - 4), (x - 8, y - 10), (x - 3, y - 15),
                 (x + 5, y - 12), (x + 9, y - 6), (x + 9, y - 3)]
        canvas.poly(crown, local)
        canvas.line([(x - 7, y - 8), (x - 2, y - 12), (x + 6, y - 7)], light, 1.45)
        if hat == "plumed":
            canvas.poly([(x - 4, y - 12), (x - 13, y - 18), (x - 18, y - 16),
                         (x - 13, y - 24), (x - 5, y - 19), (x + 1, y - 14)],
                        CLOTH, 1)
            canvas.line([(x - 13, y - 18), (x - 7, y - 17), (x - 2, y - 14)], TRIM, 1.2, 2)
        elif hat in ("baron", "imperial"):
            height = 20 if hat == "imperial" else 15
            for offset in (-7, 0, 7):
                canvas.poly([(x + offset - 2, y - 9), (x + offset, y - height),
                             (x + offset + 2, y - 9)], "#d4b36d")
        elif hat == "wight":
            canvas.poly([(x - 8, y - 6), (x - 14, y - 12), (x - 13, y - 20),
                         (x - 8, y - 15), (x - 4, y - 9)], "#afae8b")
            canvas.oval(x + 5, y - 2, 1.4, 1, "#c4d9a1", edge=None)
        else:
            canvas.poly([(x - 8, y - 9), (x - 10, y + 4), (x - 6, y + 8),
                         (x - 3, y + 5), (x - 3, y - 7)], light)
    if hat == "risen":
        canvas.line([(x - 7, y - 4), (x - 1, y - 10), (x + 4, y - 8)], dark, 2.6)
    if hat == "skull_crown":
        canvas.poly([(x - 9, y - 6), (x - 9, y - 15), (x - 5, y - 12),
                     (x - 2, y - 18), (x + 1, y - 12), (x + 5, y - 17),
                     (x + 8, y - 8), (x + 6, y - 6)], "#ac8954")


def shield(canvas, style, point):
    x, y = point
    if style == "round":
        canvas.oval(x, y, 12, 14, CLOTH, 1)
        canvas.oval(x, y, 10, 12, CLOTH_DARK, 1)
        canvas.line([(x - 7, y - 7), (x - 8, y), (x - 5, y + 7)], TRIM, 1.65, 2)
        canvas.oval(x + 1, y, 3.4, 3.6, METAL[1])
        return
    plate = [(x - 8, y - 22), (x + 5, y - 24), (x + 12, y - 19),
             (x + 12, y + 14), (x + 6, y + 20), (x - 9, y + 16)]
    canvas.poly(plate, CLOTH, 1)
    canvas.poly([(x - 7, y - 17), (x + 5, y - 21), (x + 9, y - 15),
                 (x + 8, y + 12), (x + 2, y + 16), (x - 7, y + 12)], CLOTH_DARK, 1)
    canvas.line([(x - 7, y - 17), (x + 4, y - 20), (x + 6, y - 18)], TRIM, 2, 2)
    canvas.poly([(x - 2, y - 8), (x + 4, y - 11), (x + 7, y - 5),
                 (x + 4, y + 9), (x, y + 13)], TRIM, 2)


def carried_gear(canvas, kind, pose, grip):
    x, y = grip
    if kind == "unarmed":
        return
    if kind == "bundle":
        canvas.poly([(x - 13, y - 5), (x - 8, y - 13), (x + 5, y - 12),
                     (x + 12, y - 6), (x + 13, y + 6), (x + 3, y + 10),
                     (x - 10, y + 6)], "#b49b72")
        canvas.line([(x - 5, y - 10), (x + 5, y + 7)], "#746147", 2.2)
        canvas.line([(x - 9, y - 5), (x + 9, y - 4)], "#ddc69e", 1.2)
        canvas.oval(x + 2, y - 2, 1.9, 1.4, "#624c3b")
        return
    angle = -.42 + pose.thrust * pi if pose.action == "attack" else -.72 + pose.stride * .19
    tail = (x + cos(angle) * 22, y + sin(angle) * 22)
    canvas.line([(x, y), tail, (tail[0] + 4, tail[1] + 2)], "#c2a27c", 1.4)
    canvas.oval(tail[0], tail[1], 3, 2.4, "#626665")


def new_melee_weapon(canvas, kind, at):
    if kind in ("greatblade", "estoc", "wardenblade"):
        length = {"greatblade": 49, "estoc": 38, "wardenblade": 35}[kind]
        width = {"greatblade": 4.8, "estoc": 2.6, "wardenblade": 4.1}[kind]
        canvas.piece(at(-12), at(3), 2.1, 1.7, LEATHER[1])
        canvas.line([at(3, -9), at(4), at(3, 9)], "#c3a663", 2.6)
        canvas.poly([at(5, -width), at(length - 12, -width),
                     at(length, -2 if kind == "wardenblade" else 0),
                     at(length - 9, width), at(5, width)], METAL[1])
        canvas.line([at(7, -width + 1), at(length - 9, -width + 1)],
                    "#bed8c8" if kind == "wardenblade" else METAL[2], 1.5)
        if kind == "estoc":
            canvas.oval(*at(2), 4.2, 3.3, "#b49758")
        return
    if kind in ("spear", "bill"):
        length = 52 if kind == "spear" else 43
        canvas.piece(at(-26), at(length), 2.1, 1.55, LEATHER[2])
        if kind == "spear":
            canvas.poly([at(length - 6, -4), at(length + 9), at(length - 5, 4),
                         at(length - 10)], METAL[2])
            return
        canvas.poly([at(length - 9, 1), at(length - 8, -6), at(length + 4, -11),
                     at(length + 10, -7), at(length + 4, -2), at(length + 2, -5),
                     at(length - 2, 3)], METAL[1])
        canvas.line([at(length - 6, -6), at(length + 4, -9), at(length + 8, -7)],
                    METAL[2], 1.4)
        return
    length = {"mace": 28, "grave_mace": 39, "hatchet": 22, "waraxe": 35, "baton": 27}[kind]
    canvas.piece(at(-10), at(length), 2.9, 1.8, LEATHER[2])
    if kind in ("hatchet", "waraxe"):
        depth = 11 if kind == "waraxe" else 7
        canvas.poly([at(length - 7, 0), at(length - 12, -depth),
                     at(length - 3, -depth - 2), at(length + 7, -depth),
                     at(length + 5, -2), at(length, 2)], METAL[1])
        canvas.line([at(length - 9, -depth), at(length - 3, -depth - 1),
                     at(length + 5, -depth)], METAL[2], 1.6)
        return
    if kind == "baton":
        for end in (length, -8):
            canvas.line([at(end, -3), at(end, 3)], "#d9bd7c", 2.7)
        canvas.line([at(4, -.9), at(length - 2, -.9)], "#eace91", 1.25)
        return
    radius = 8 if kind == "grave_mace" else 5
    metal = "#779695" if kind == "grave_mace" else METAL[1]
    canvas.poly([at(length - 7, 0), at(length - 4, -radius),
                 at(length + 5, -radius), at(length + 8, 0),
                 at(length + 5, radius), at(length - 4, radius)], metal)
    canvas.line([at(length - 3, -radius + 1), at(length + 4, -radius + 1)], METAL[2], 1.4)



# Every weapon is modelled in Blender (tools/art/bake_army_weapons.py): a square picture with
# the grip at its centre, bake_army_weapons.DENSITY pixels to a sprite pixel.
WEAPON_DENSITY = 8
# The figure's ink, softened: a rim that keeps steel and wood apart from the grass.
WEAPON_RIM = 7
WEAPON_RIM_ALPHA = 150


@lru_cache(maxsize=None)
def weapon_picture(kind):
    path = GEAR / f"weapon_{kind}.png"
    if not path.exists():
        return None
    picture = Image.open(path).convert("RGBA")
    rim = picture.getchannel("A").filter(ImageFilter.MaxFilter(WEAPON_RIM))
    framed = Image.new("RGBA", picture.size, (*ImageColor.getrgb(INK), 0))
    framed.putalpha(rim.point(lambda alpha: alpha * WEAPON_RIM_ALPHA // 255))
    framed.alpha_composite(picture)
    return framed


def paste_weapon(canvas, kind, grip, angle):
    """Paint the modelled [kind] turned by [angle] (radians, y down) about [grip]; False when
    it has not been baked (the drawn weapon stays as the fallback)."""
    picture = weapon_picture(kind)
    if picture is None:
        return False
    turned = picture.rotate(-angle * 180 / pi, resample=Image.Resampling.BICUBIC)
    # No team colour on steel, wood or brass: the mask under the weapon is cleared.
    mask = Image.new("RGBA", turned.size, (0, 0, 0, 0))
    mask.putalpha(turned.getchannel("A"))
    reach = picture.width / (2 * WEAPON_DENSITY)
    x, y = grip
    canvas.paint_image(turned, mask, x - reach, y - reach, reach * 2, reach * 2)
    return True


def idle_sway(pose):
    """A man standing in line is never still: the weapon drifts with his breathing (idle) and
    shifts a little as he braces (ready), out of step with the body's own bob."""
    if pose.action == "idle":
        return .045 * pose.swing
    if pose.action == "ready":
        return .025 * pose.swing
    return 0.0


def weapon(canvas, design, pose, grip, angle_override=None):
    x, y = grip
    kind = design.weapon
    if kind in ("musket", "crossbow", "carbine", "pistol"):
        ranged(canvas, kind, grip, pose)
        return
    if kind in ("bomb", "salve", "drum", "boulder"):
        held(canvas, kind, grip, pose)
        return
    if kind in ("unarmed", "bundle", "sling"):
        carried_gear(canvas, kind, pose, grip)
        return
    new_melee = ("greatblade", "estoc", "wardenblade", "spear", "bill",
                 "mace", "grave_mace", "hatchet", "waraxe", "baton")
    angle = -.85 + pose.stride * .16
    if kind in ("banner", "pike", "halberd", "lance", "spear", "bill", "baton") or kind.endswith("_staff"):
        angle = -1.28 + pose.stride * .1
    if design.mount and kind == "lance":
        angle = (-.16 if pose.action == "gallop" else -.42) + pose.stride * .1
    if pose.action == "ready":
        angle = -.20 if kind in ("pike", "lance", "halberd", "spear", "bill") else angle
    elif pose.action == "attack":
        angle += pose.thrust * (.55 if kind == "banner" or kind.endswith("_staff") else 1.1)
    elif pose.action == "hit":
        angle -= pose.recoil * .24
    angle += idle_sway(pose)
    if angle_override is not None:
        angle = angle_override

    def at(u, v=0):
        return (x + u * cos(angle) - v * sin(angle), y + u * sin(angle) + v * cos(angle))

    # The modelled weapon; a banner's and a lance's cloth (team colour) and a staff's flash are
    # still drawn over it.
    painted = paste_weapon(canvas, kind, grip, angle)
    if painted and kind not in ("banner", "lance") and not kind.endswith("_staff"):
        return
    if kind in new_melee:
        new_melee_weapon(canvas, kind, at)
        return
    if kind in ("sword", "sabre", "cleaver"):
        length = 31 if kind != "cleaver" else 27
        tip = -5 if kind == "sabre" else 0
        depth = 7 if kind == "cleaver" else 3.6
        canvas.piece(at(-7), at(4), 1.8, 1.6, LEATHER[1])
        canvas.line([at(4, -6), at(4, 6)], "#c3aa6e", 2.5)
        canvas.poly([at(5, -depth), at(length - 6, -depth), at(length, tip),
                     at(length - 5, depth), at(5, depth)], METAL[1])
        canvas.line([at(7, -depth + 1), at(length - 6, -depth + 1), at(length - 1, tip)],
                    METAL[2], 1.35)
        return
    length = {"pike": 65, "lance": 67, "halberd": 44, "banner": 48, "club": 23,
              "hammer": 26, "pick": 27}.get(kind, 34)
    back = -21 if kind in ("pike", "lance", "halberd", "banner") else -13
    if not painted:
        canvas.piece(at(back), at(length), 2.2, 1.15, LEATHER[2])
    if kind in ("pike", "lance", "halberd"):
        if not painted:
            canvas.poly([at(length - 5, -3.2), at(length + 4), at(length - 5, 3),
                         at(length - 8, 1)], METAL[2])
        if kind == "halberd":
            canvas.poly([at(length - 10, 0), at(length - 13, -13), at(length - 2, -14),
                         at(length + 3, -9), at(length - 2, -1)], METAL[1])
            canvas.line([at(length - 12, -12), at(length - 4, -12), at(length + 1, -9)],
                        METAL[2], 1.4)
        if kind == "lance":
            canvas.poly([at(length - 18, 0), at(length - 21, -8), at(length - 10, -6),
                         at(length - 6, -10), at(length - 5, 0)], CLOTH, 1)
        return
    if kind == "banner":
        wave = (2 + (pose.swing * 3 if pose.action in ("idle", "walk", "attack") else 0))
        canvas.poly([at(length - 1), at(length + wave, -15), at(length - 4, -27),
                     at(length - 13, -21), at(length - 23, -27), at(length - 24, 0)],
                    CLOTH, 1)
        canvas.line([at(length - 3, -2), at(length + wave - 2, -15),
                     at(length - 6, -25)], TRIM, 1.55, 2)
        canvas.line([at(length - 12, -5), at(length - 12, -17)], TRIM, 1.6, 2)
        canvas.line([at(length - 9, -11), at(length - 15, -11)], TRIM, 1.6, 2)
        return
    if kind in ("club", "hammer", "pick"):
        if kind == "club":
            canvas.poly([at(length - 8, -4), at(length - 2, -7), at(length + 9, -5),
                         at(length + 9, 4), at(length - 1, 6), at(length - 8, 3)], LEATHER[1])
            canvas.line([at(length - 4, -4), at(length + 7, -4)], LEATHER[2], 2)
        else:
            tip = -14 if kind == "pick" else -9
            canvas.poly([at(length - 6, 8), at(length - 4, -7), at(length + 5, tip),
                         at(length + 2, -1), at(length + 2, 8)], METAL[1])
            canvas.line([at(length - 4, -7), at(length + 4, tip + 1)], METAL[2], 1.3)
        return
    glow, shade = {
        "flame_staff": ("#f1b45b", "#a44837"),
        "frost_staff": ("#b7e2df", "#507994"),
        "life_staff": ("#d5da80", "#62794d"),
        "curse_staff": ("#cc9cbd", "#6e4b76"),
    }[kind]
    if painted:
        pass
    elif kind == "flame_staff":
        tip = [(length - 4, -5), (length + 3, -7), (length + 11, -3),
               (length + 6, -1), (length + 12, 3), (length + 3, 5), (length - 5, 4)]
        canvas.poly([at(u, v) for u, v in tip], shade)
        canvas.poly([at(length - 2, -3), at(length + 6, -4), at(length + 3, 0),
                     at(length + 7, 2), at(length - 1, 3)], glow, edge=None)
    elif kind == "frost_staff":
        for angle_offset in (-pi / 3, 0, pi / 3):
            u, v = 9 * cos(angle_offset), 9 * sin(angle_offset)
            canvas.poly([at(length - 4, 0), at(length + u - 2, v - 2),
                         at(length + u, v), at(length + u - 2, v + 2)], shade)
            canvas.line([at(length, 0), at(length + u - 1, v)], glow, 1.6)
    elif kind == "life_staff":
        canvas.line([at(length - 4), at(length + 7, -7)], shade, 2.8)
        canvas.poly([at(length - 3, -1), at(length + 3, -7),
                     at(length + 10, -6), at(length + 7, 1), at(length + 1, 3)], glow)
        canvas.poly([at(length - 6, 1), at(length - 1, 3), at(length + 3, 8),
                     at(length - 4, 7)], shade)
    else:
        canvas.poly([at(length - 5, -4), at(length + 4, -7), at(length + 9, -4),
                     at(length + 9, 4), at(length + 4, 7), at(length - 5, 4)], shade)
        canvas.poly([at(length - 1, -3), at(length + 4, -4), at(length + 7, -2),
                     at(length + 7, 2), at(length + 3, 4), at(length - 1, 2)], glow)
        canvas.line([at(length + 3, -1.5), at(length + 3, 1.5)], INK, 1.2)
    flash = pose.step < 2 if design.motion == "cast" or design.kit == "ritual" else pose.thrust > .6
    if pose.action == "attack" and flash:
        canvas.line([at(length + 6, -8), at(length + 10, -13)], glow, 1.2)
        canvas.line([at(length + 10, 3), at(length + 15, 5)], glow, 1.0)


def ranged(canvas, kind, grip, pose):
    x, y = grip
    # Gun and crossbow rotate down for reload. Recoil moves with the caller's hand.
    angle = (-.21 * pose.reload if kind == "crossbow"
             else -.38 * pose.reload + .14 * pose.thrust)

    def at(u, v=0):
        return (x + u * cos(angle) - v * sin(angle), y + u * sin(angle) + v * cos(angle))

    front = {"musket": 33, "carbine": 26, "pistol": 13, "crossbow": 21}[kind]
    canvas.poly([at(-11, -2), at(front, -3), at(front, 1),
                 at(-5, 3), at(-14, 6), at(-15, 2)], LEATHER[1])
    canvas.line([at(-3, -3), at(front, -4)], METAL[0], 2.8)
    canvas.line([at(0, -4), at(front, -5)], METAL[2], .9)
    if kind == "crossbow":
        canvas.line([at(front - 4, -11), at(front + 1, -5), at(front + 2, 2),
                     at(front - 4, 9)], LEATHER[2], 2.7)
        canvas.line([at(front - 4, -11), at(9), at(front - 4, 9)], "#bfb498", .9)
    elif pose.action == "reload":
        canvas.line([at(front - 8 - pose.reload * 13, -7), at(front + 8, -7)], "#d0b284", 1.1)
    else:
        canvas.oval(x + 2, y - 2, 1.5, 1.1, "#db9d53", edge=None)


def archer_pose(canvas, design, pose, top, width):
    """Keep the string at the draw hand through nocking, aiming and release."""
    if pose.action == "reload":
        raise_bow = (.22, .13, .27, .55, .79, .94)[pose.step]
        draw = (0.0, .17, .29, .50, .74, .93)[pose.step]
        nocked = pose.step >= 2
    elif pose.action == "attack":
        raise_bow = (1.0, 1.0, .95, .87, .66, .40)[pose.step]
        draw = (.16, .03, .01, .02, .05, .06)[pose.step]
        nocked = False
    else:
        raise_bow = .82 if pose.action == "ready" else .10 + .08 * pose.stride
        draw = .48 if pose.action == "ready" else .04
        nocked = pose.action == "ready"
    bx = 20 + 14 * raise_bow
    by = top + 25 - 22 * raise_bow
    tilt = .43 - .49 * raise_bow + .13 * pose.recoil
    anchor = (bx - 7.4 - 21 * draw, by + 1.0)
    draw_hand = anchor
    if pose.action == "attack":
        draw_hand = (4 - 4 * raise_bow, top + 9 + 9 * (1 - raise_bow))
    elbow = (draw_hand[0] - 11 - 9 * draw, top + 15 - 9 * raise_bow)
    support = (bx - 9, by + 8 - 6 * raise_bow)
    limb(canvas, design, (9, top + 9), support, (bx, by), 4.5 * width, near=False)
    limb(canvas, design, (-8.0, top + 7), elbow, draw_hand, 5.3 * width)
    arc = [(bx + 2.2 * cos(k * pi / 8) - 8.5 * (k / 4) ** 2 + k * tilt * 5.2,
            by + k * 5.2) for k in range(-4, 5)]
    canvas.line([arc[0], anchor, arc[-1]], "#d7c6a3", 1.05)
    canvas.line(arc, "#483426", 4.8)
    canvas.line(arc, "#aa7548", 2.9)
    canvas.line([(x - .45, y - .44) for x, y in arc], "#d4a66a", .88)
    if nocked:
        tip = (bx + 15, by - 1.4)
        canvas.line([anchor, tip], "#ceaf7d", 1.0)
        canvas.poly([tip, (tip[0] - 4.8, tip[1] - 2), (tip[0] - 4.8, tip[1] + 1.6)],
                    METAL[2], edge=None)
    fist(canvas, design, draw_hand, elbow, .95 * width)
    fist(canvas, design, (bx, by), support, width, near=False)


def swordsman_pose(canvas, design, pose, top, width):
    """Move the blade and the arm as one from the high guard through the cut."""
    if pose.action == "attack":
        reach = (25, 30, 26, 22, 18, 15)[pose.step]
        lift = (2, 11, 23, 25, 21, 12)[pose.step]
        angle = (-.69, -.12, .62, .48, .01, -.78)[pose.step]
    elif pose.action == "ready":
        reach, lift, angle = 12.0, 6.0, -1.70
    else:
        reach = 19 + pose.stride * 7 - pose.recoil * 5
        lift = 16 + pose.stride * 4 + pose.recoil * 3
        angle = -1.06 + pose.stride * .27
    grip = (reach, top + lift)
    shoulder = (-8 * width, top + 6)
    elbow = (reach * .34 - 2, top + 17 + .44 * min(0, lift - 15))
    limb(canvas, design, shoulder, elbow, grip, 5.5 * width)

    def edge(along, across=0):
        return (reach + along * cos(angle) - across * sin(angle),
                top + lift + along * sin(angle) + across * cos(angle))

    if paste_weapon(canvas, "arming", grip, angle):
        fist(canvas, design, grip, elbow, width)
        return
    canvas.piece(edge(-7), edge(4), 1.75, 1.55, "#745139")
    canvas.oval(*edge(-7), 2.3, 2.3, "#a58d61")
    canvas.line([edge(3, -6), edge(4), edge(3, 6)], "#c5a467", 2.3)
    canvas.poly([edge(5, -3.8), edge(30, -2.7), edge(37), edge(30, 2.6), edge(5, 3.7)],
                "#718082")
    canvas.poly([edge(5, 0), edge(33, -.5), edge(37), edge(29, 2.0), edge(5, 3.4)],
                "#bcc7be", edge=None)
    canvas.line([edge(8, -.8), edge(30, -.55)], "#4f626a", .8)
    fist(canvas, design, grip, elbow, width)


def held(canvas, kind, grip, pose):
    x, y = grip
    if kind == "boulder":
        canvas.poly([(x - 14, y + 4), (x - 13, y - 7), (x - 5, y - 14),
                     (x + 9, y - 12), (x + 15, y - 7), (x + 16, y + 2),
                     (x + 4, y + 11), (x - 9, y + 11)], "#817970")
        canvas.poly([(x - 11, y - 6), (x - 5, y - 12), (x + 9, y - 10),
                     (x + 12, y - 7), (x + 1, y - 5), (x - 8, y)], "#baa896",
                    edge=None)
        canvas.poly([(x - 13, y - 3), (x - 8, y), (x - 4, y + 7), (x + 3, y + 9),
                     (x - 9, y + 9), (x - 13, y + 3)], "#655e54", edge=None)
        canvas.line([(x - 1, y - 5), (x + 1, y + 1), (x + 6, y + 2), (x + 9, y + 6)],
                    "#50484a", 1.2)
        canvas.line([(x - 10, y - 5), (x - 4, y - 7), (x + 3, y - 8)], "#dbcaad", .86)
    elif kind == "bomb":
        canvas.oval(x + 5, y, 5.5, 5.3, "#454449")
        canvas.line([(x + 5, y - 5), (x + 7, y - 9), (x + 10, y - 9)], "#d6aa61", 1.2)
        canvas.oval(x + 11, y - 9, 1.6, 1.5, "#f2b051", edge=None)
    elif kind == "salve":
        canvas.poly([(x - 4, y - 5), (x + 5, y - 6), (x + 7, y + 5),
                     (x + 2, y + 8), (x - 5, y + 5)], "#b1ab87")
        canvas.line([(x - 3, y - 5), (x + 5, y - 5)], "#5a754a", 2)
    else:
        canvas.poly([(x - 9, y - 2), (x + 13, y - 1), (x + 11, y + 12),
                     (x + 1, y + 16), (x - 9, y + 13)], CLOTH, 1)
        canvas.oval(x + 2, y - 1, 11, 4.3, "#cabe9d")
        for dx in (-7, 0, 7):
            canvas.line([(x + dx, y + 3), (x + dx + 3, y + 13)], TRIM, 1, 2)
        canvas.line([(x - 3, y - 6), (x + 8, y - 3 + min(0, -pose.thrust * 7))],
                    LEATHER[2], 1.4)


@lru_cache(maxsize=None)
def painted_torso(kind):
    path = PAINTED / f"{kind}.png"
    if not path.exists():
        return None
    return cloth_layer(path)


@lru_cache(maxsize=None)
def order_trim(kind):
    """Use exactly the bust pigment; the second Blender pass supplies only the matte."""
    if kind not in ("faith_sword", "badh_rodakh", "patriarch") or painted_torso(kind) is None:
        return None
    art = Image.open(PAINTED / f"{kind}.png").convert("RGBA")
    art.putalpha(Image.open(Path(__file__).parent / "order_layers" / f"{kind}.png"))
    return cloth_split(art)


def overlap_arm(canvas, design, pose, top, waist):
    trim = order_trim(design.id)
    if trim is not None:
        canvas.painted_torso(*trim, top + pose.reload * .75, waist)


def cloth_layer(path):
    return cloth_split(Image.open(path).convert("RGBA"))


def cloth_split(art):
    rgba, mask = [], []
    for r, g, b, alpha in art.getdata():
        # The wardrobe swatch becomes a neutral texture plus a soft team mask.
        weight = min(1., max(0., (b - r * 1.17 - 9.) / 29.))
        value = min(228, round(60 + b * .88 + g * .20))
        rgba.append((*[round(c + (value - c) * weight) for c in (r, g, b)], alpha))
        mask.append((round(255 * weight), 0, 0, alpha))
    coverage = Image.new("RGBA", art.size)
    coverage.putdata(mask)
    art.putdata(rgba)
    return art, coverage


@lru_cache(maxsize=None)
def painted_prop(name):
    return cloth_layer(GEAR / f"{name}.png")


# Modelled arms and fists (tools/art/bake_army_arms.py): a segment's picture runs from
# -ARM_MARGIN to ARM_LENGTH + ARM_MARGIN along the bone and 2 * ARM_HALF across it; a fist's
# picture is 2 * FIST_HALF square round the grip.
ARM_LENGTH = 14.0
ARM_MARGIN = 5.0
ARM_HALF = 8.0
FIST_HALF = 7.0
# Rendered radius at the shoulder: a limb is widened by its caller's width over this.
ARM_RADIUS = 5.0
# The sun of the busts, high in the north-west: a limb's lit side is turned toward it.
ARM_LIGHT = (-.6, -.8)
# A dyed white surface this bright takes the sampled colour as it is.
DYE_WHITE = 205.0
# The arm's shoulder end fades into the painted sleeve over these sprite px (from, to).
SHOULDER_FADE = (-2.5, 2.5)
FAR_SHADE = .68

# What each soldier wears on his arms (upper arm, forearm, fist), as his painted bust shows:
# Landsknecht puffs, plain or quilted sleeves, mail, plate, a coat, a robe, bare or bony arms.
ARMS = {
    "pikeman": ("puff", "sleeve", "bare"), "arquebusier": ("puff", "sleeve", "bare"),
    "militia": ("sleeve", "sleeve", "bare"), "swordsman": ("sleeve", "vambrace", "gauntlet"),
    "halberdier": ("puff", "sleeve", "glove"), "archer": ("sleeve", "bracer", "bare"),
    "crossbowman": ("quilt", "sleeve", "glove"), "scout_rider": ("sleeve", "sleeve", "glove"),
    "gendarme": ("plate", "vambrace", "gauntlet"), "rondashier": ("plate", "vambrace", "gauntlet"),
    "sapper": ("sleeve", "sleeve", "glove"), "pavise": ("quilt", "sleeve", "glove"),
    "medic": ("sleeve", "sleeve", "bare"), "standard": ("puff", "sleeve", "glove"),
    "drummer": ("puff", "sleeve", "bare"), "captain": ("sleeve", "sleeve", "glove"),
    "fire_mage": ("robe", "robe", "bare"), "frost_mage": ("robe", "robe", "bare"),
    "life_mage": ("robe", "robe", "bare"), "curse_mage": ("robe", "robe", "bare"),
    "musketeer": ("sleeve", "sleeve", "glove"), "winged_hussar": ("plate", "vambrace", "gauntlet"),
    "grenadier": ("leather", "sleeve", "glove"), "witch_hunter": ("leather", "sleeve", "glove"),
    "imperial_guard": ("plate", "vambrace", "gauntlet"), "orc_raider": ("skin", "skin_bracer", "bare"),
    "goblin_sapper": ("skin", "skin_bracer", "bare"), "tunneler": ("sleeve", "skin", "bare"),
    "bone_guard": ("bone", "bone", "bone"), "necromancer": ("robe", "robe", "bare"),
    "troll": ("skin", "skin", "bare"), "hill_giant": ("skin", "skin_bracer", "bare"),
    "wight": ("robe", "robe", "bone"), "saboteur": ("leather", "sleeve", "glove"),
    "greatsword": ("puff", "vambrace", "gauntlet"), "swordmaster": ("plate", "vambrace", "gauntlet"),
    "spearman": ("sleeve", "sleeve", "bare"), "billman": ("mail", "sleeve", "glove"),
    "guard_pike": ("plate", "vambrace", "gauntlet"), "slinger": ("sleeve", "sleeve", "bare"),
    "dragoon": ("sleeve", "sleeve", "glove"), "reiter": ("puff", "vambrace", "gauntlet"),
    "marshal": ("plate", "vambrace", "gauntlet"), "warden": ("sleeve", "bracer", "glove"),
    "baron_general": ("plate", "vambrace", "gauntlet"),
    "imperial_marshal": ("plate", "vambrace", "gauntlet"),
    "grave_pike": ("bone", "bone", "bone"), "grave_lord": ("plate", "vambrace", "gauntlet"),
    "risen": ("skin", "skin", "bare"), "refugees": ("sleeve", "sleeve", "bare"),
    "drill_captain": ("puff", "sleeve", "glove"),
    "drill_captain_empire": ("plate", "vambrace", "gauntlet"),
    "drill_captain_horde": ("skin", "skin_bracer", "bare"),
    "drill_captain_undead": ("bone", "bone", "bone"),
    "drill_captain_beasts": ("skin", "skin", "bare"),
    "war_captain": ("plate", "vambrace", "gauntlet"),
    "war_captain_empire": ("plate", "vambrace", "gauntlet"),
    "war_captain_horde": ("skin", "skin_bracer", "bare"),
    "war_captain_undead": ("robe", "robe", "bone"),
    "war_captain_beasts": ("skin", "skin_bracer", "bare"),
    "shield_captain": ("plate", "vambrace", "gauntlet"),
    "shield_captain_empire": ("plate", "vambrace", "gauntlet"),
    "shield_captain_horde": ("skin", "skin_bracer", "bare"),
    "shield_captain_undead": ("plate", "vambrace", "gauntlet"),
    "shield_captain_beasts": ("sleeve", "skin", "bare"),
    "faith_sword": ("plate", "vambrace", "gauntlet"),
    "badh_rodakh": ("plate", "vambrace", "gauntlet"),
    "patriarch": ("robe", "vambrace", "bare"),
}
# Skin by head; the rest are people.
SKIN = {"orc": "#7b8048", "goblin": "#8d9459", "troll": "#7c8676", "giant": "#9c8574",
        "tunneler": "#b08a70", "risen": "#9c9a85", "skull_crown": "#c7b9a5",
        "veil": "#c09070"}
HUMAN_SKIN = "#bf8d6c"


# Where the shoulder sample lands on a vest or a strap rather than the sleeve, the sleeve's
# own colour from the bust (team blue is any strong blue: cloth_split makes it the team's).
SLEEVES = {
    "swordsman": "#2c3a88", "scout_rider": "#2e3c82", "drummer": "#2c3a88",
    "captain": "#26327c", "archer": "#d5c6a2", "medic": "#cfc2a2", "spearman": "#c8b592",
    "badh_rodakh": "#2b3f9c", "patriarch": "#2b3f9c", "faith_sword": "#2b3f9c",
}


def arm_styles(design):
    return ARMS.get(design.id, ("sleeve", "sleeve", "bare"))


def skin_of(design):
    return SKIN.get(design.head, HUMAN_SKIN)


@lru_cache(maxsize=None)
def sleeve_colour(kind):
    """The colour of the painted sleeve where the arm leaves the bust: the median of the
    opaque pixels round the near shoulder, as paint() places the bust and kit_arm the arm."""
    path = PAINTED / f"{kind}.png"
    if kind in SLEEVES:
        return SLEEVES[kind]
    if not path.exists():
        return CLOTH
    art = Image.open(path).convert("RGBA")
    design = next(d for d in DESIGNS if d.id == kind)
    height = design.stature
    waist = -32 * height - (20 if design.mount else 0)
    top = waist - 21 * min(height, 1.3)
    upper = top - 24.0
    tall = waist + 8.0 - upper
    wide = art.width / art.height * tall
    left = -wide * .54
    x, y = -10.5 * design.girth, top + 3.0
    cx = (x - left) / wide * art.width
    cy = (y - upper) / tall * art.height
    reach = art.width * .05
    samples = []
    for py in range(int(cy - reach), int(cy + reach)):
        for px in range(int(cx - reach), int(cx + reach)):
            if 0 <= px < art.width and 0 <= py < art.height:
                r, g, b, alpha = art.getpixel((px, py))
                if alpha > 200:
                    samples.append((r, g, b))
    if not samples:
        return CLOTH
    return "#%02x%02x%02x" % tuple(sorted(c[k] for c in samples)[len(samples) // 2]
                                   for k in range(3))


@lru_cache(maxsize=None)
def arm_piece(name, tint, shoulder=False, shade=1.0):
    """A modelled limb or fist: dyed with [tint] where its mask says cloth or skin, faded at
    the shoulder end, darkened by [shade] for the far arm, and split into art and team mask
    as the busts are (blue cloth becomes the team colour)."""
    art = Image.open(GEAR / f"arm_{name}.png").convert("RGBA")
    dye = Image.open(GEAR / f"arm_{name}_dye.png").convert("L")
    colour = ImageColor.getrgb(tint)
    pixels, weights = art.load(), dye.load()
    fade_from = (SHOULDER_FADE[0] + ARM_MARGIN) / (ARM_LENGTH + 2 * ARM_MARGIN) * art.width
    fade_to = (SHOULDER_FADE[1] + ARM_MARGIN) / (ARM_LENGTH + 2 * ARM_MARGIN) * art.width
    for y in range(art.height):
        for x in range(art.width):
            r, g, b, alpha = pixels[x, y]
            if not alpha:
                continue
            weight = weights[x, y] / 255
            if weight > 0:
                light = (r + g + b) / 3 / DYE_WHITE
                dyed = [min(255, c * light) for c in colour]
                r, g, b = (round(o + (d - o) * weight) for o, d in zip((r, g, b), dyed))
            if shade != 1.0:
                r, g, b = (round(c * shade) for c in (r, g, b))
            if shoulder:
                t = min(1.0, max(0.0, (x - fade_from) / (fade_to - fade_from)))
                alpha = round(alpha * t * t * (3 - 2 * t))
            pixels[x, y] = (r, g, b, alpha)
    return cloth_split(art)


def lit_flip(start, end):
    """True when the picture's lit top would face away from the sun along this bone."""
    dx, dy = end[0] - start[0], end[1] - start[1]
    # The picture's top lies toward -normal = (dy, -dx) (unnormalised).
    return dy * ARM_LIGHT[0] - dx * ARM_LIGHT[1] < 0


def limb(canvas, design, shoulder, elbow, hand, width=5.0, near=True, forearm=True):
    """The modelled arm from [shoulder] by [elbow] to [hand], [width] the half width at the
    shoulder as the old drawing had it; [near] arms pass over the bust, far ones are shaded."""
    upper_style, fore_style, _ = arm_styles(design)
    shade = 1.0 if near else FAR_SHADE
    # Match the sleeves to the new narrow stole and layered shoulder plates.
    if design.id == "patriarch":
        width *= .81
    elif design.id == "badh_rodakh":
        width *= .895
    scale = width / ARM_RADIUS
    tint = sleeve_colour(design.id)
    upper_tint = skin_of(design) if upper_style == "skin" else tint
    fore_tint = skin_of(design) if fore_style.startswith("skin") else tint
    if near:
        # Start inside the painted sleeve: the fade then joins the two without a seam.
        shoulder = (shoulder[0] - 1.5 * scale, shoulder[1] - 3.0)
    parts = [(f"upper_{upper_style}", upper_tint, shoulder, elbow, near)]
    if forearm:
        parts.append((f"fore_{fore_style}", fore_tint, elbow, hand, False))
    for name, colour, start, end, fade in parts:
        art, mask = arm_piece(name, colour, fade, shade)
        canvas.paint_along(art, mask, start, end, ARM_LENGTH, ARM_MARGIN, ARM_HALF, scale,
                           lit_flip(start, end))


def fist(canvas, design, hand, elbow, width=1.0, near=True):
    """The modelled fist closed on the grip at [hand], turned along the forearm."""
    style = arm_styles(design)[2]
    dx, dy = hand[0] - elbow[0], hand[1] - elbow[1]
    reach = max(.5, (dx * dx + dy * dy) ** .5)
    ux, uy = dx / reach, dy / reach
    size = FIST_HALF * width
    start = (hand[0] - ux * size, hand[1] - uy * size)
    end = (hand[0] + ux * size, hand[1] + uy * size)
    art, mask = arm_piece(f"fist_{style}", skin_of(design), False, 1.0 if near else FAR_SHADE)
    canvas.paint_along(art, mask, start, end, 2 * FIST_HALF, 0.0, FIST_HALF, width,
                       lit_flip(start, end))


def specialist_grip(design, pose, top):
    motion = design.motion
    x, y, angle = SPECIALIST_READY[motion]
    if pose.action == "attack":
        x, y, angle = SPECIALIST_ATTACK[motion][pose.step]
    elif pose.action == "reload":
        reset = (0, .09, .27, .51, .78, 1)[pose.step]
        if motion == "throw":
            x, y = 16 - reset * 14, 23 - reset * 25
        elif motion == "sling":
            x, y, angle = 17 - reset * 11, 17 - reset * 15, -1.20 - reset * 1.20
        elif motion == "cast":
            x, y, angle = 16 - reset * 6, 22 - reset * 14, -1.12 - reset * .32
        else:
            y += pose.reload * 2.8
    elif pose.action in ("idle", "walk", "hit", "death"):
        x += 4 * pose.stride - 5 * pose.recoil
        y += 8 + 3 * pose.stride + 4 * pose.recoil
        if motion == "thrust":
            angle = -.88 if design.weapon in ("spear", "pike") else -1.22
        elif motion == "hew":
            angle = -.77
        angle += pose.stride * .19 - pose.recoil * .27
    reach_scale = min(1.0, design.stature + .12)
    return (x * reach_scale, top + y * reach_scale), angle


def procession_hem(canvas, pose, waist):
    """Continue the stole below the waist and let the robe follow the stride."""
    drag = -2.7 * pose.stride - 2.45 * max(0., pose.thrust)
    y = waist + 26.1
    x = 10.95
    canvas.poly([(-x - 1, waist - 3), (x + 1, waist - 3), (x + 3 + drag, y - 1),
                 (drag, y), (-x + drag - 4, y - 2)], "#251e19")
    folds = ((-11, -5, "#565658"), (-5, 0, "#82868b"), (0, 7, "#a9aaac"), (7, 12, "#56585b"))
    for a, b, ink in folds:
        canvas.poly([(a, waist), (b, waist), (b * 1.14 + drag, y - 1.5),
                     (a * 1.14 + drag, y - 1.6)], ink, 1, edge=None)
    canvas.line([(-14 + drag, y - 4), (drag, y - 2), (13 + drag, y - 3)], "#b18a51", 1.25)
    canvas.line([(1.5, waist + 5), (1.5 + drag, y - 3)], "#d4c9ae", 4.3, 0)
    canvas.line([(1.5 + drag * .65, waist + 13), (1.5 + drag * .91, waist + 18)], "#372a22", 1.1)
    canvas.line([(-.2 + drag * .7, waist + 14.65),
                 (3.25 + drag * .7, waist + 14.65)], "#372a22", 1.1)


def specialist_lower_cloth(canvas, design, pose, waist, palette):
    """Join the cutout's belt to a moving hem without obscuring the planted feet."""
    if design.id == "patriarch":
        procession_hem(canvas, pose, waist)
        return
    dark, local, light = palette
    width = design.girth
    hem = 19 if design.armor in ("robe", "longcoat") else 10
    if design.motion == "shamble":
        hem = 15
    drag = -pose.stride * 2.8 - max(0.0, pose.thrust) * 2.5
    x = 10 * width
    outline = [(-x, waist - 5), (x, waist - 4), (x + drag + 2, waist + hem - 3),
               (x / 2 + drag, waist + hem), (-x + drag - 1, waist + hem - 2)]
    canvas.poly(outline, dark)
    canvas.poly([(-x + 2, waist - 1), (x - 3, waist - 1), (x - 1 + drag, waist + hem - 4),
                 (-x + drag + 3, waist + hem - 4)], local, edge=None)
    canvas.line([(-x + 4, waist + 1), (-x + drag + 3, waist + hem - 6)], light, .9)
    canvas.line([(x - 4, waist + 1), (x - 7 + drag, waist + hem - 5)], dark, 1.4)


def specialist_gear(canvas, design, pose, hand, angle):
    motion = design.motion
    x, y = hand
    if motion == "sling":
        length = 24 if pose.action in ("attack", "reload") else 18
        end = (x + cos(angle) * length, y + sin(angle) * length)
        middle = (x + cos(angle + .16) * (length * .49), y + sin(angle + .16) * length * .49)
        canvas.line([hand, middle, end], "#483b30", 2.25)
        canvas.line([hand, middle, end], "#ccad7f", 1.0)
        if pose.action != "attack":
            canvas.oval(*end, 3.1, 2.3, "#827f72")
    elif motion != "throw" or pose.action != "attack":
        weapon(canvas, design, pose, hand, angle)


def painted_specialist(canvas, design, pose, top, waist, palette):
    dark, local, light = palette
    hand, angle = specialist_grip(design, pose, top)
    x, y = hand
    width = design.girth
    front_shoulder = (-8.5 * width, top + 5)
    elbow = (x * .45 - 4, top + 16 + (y - top - 15) * .53)
    # Secondary hand gestures explain a prepared cast and support long or heavy implements.
    support = None
    if design.motion == "cast":
        support = (x - 13, y + (3 if pose.action == "attack" else 12))
    elif design.weapon == "boulder":
        support = (x - 7.6, y + 8.6)
    elif design.weapon in ("spear", "pike", "bundle"):
        support = (x - 13 * cos(angle), y - 13 * sin(angle))
    if support is not None:
        far_shoulder = (8 * width, top + 8)
        far_elbow = ((far_shoulder[0] + support[0]) / 2 - 1.5,
                     max(far_shoulder[1], support[1]) + 3.5)
        limb(canvas, design, far_shoulder, far_elbow, support, 3.9 * width, near=False)
        fist(canvas, design, support, far_elbow, .9 * width, near=False)
    limb(canvas, design, front_shoulder, elbow, hand, 5.35 * width)
    overlap_arm(canvas, design, pose, top, waist)
    specialist_gear(canvas, design, pose, hand, angle)
    fist(canvas, design, hand, elbow, width)


def kit_grip(design, pose, top):
    """Grip follows the event, with the reload row handling weapon recovery separately."""
    step = pose.step
    if design.kit in ("gun", "crossbow"):
        if pose.action == "attack":
            x, height, angle = ((17, 7, -.08), (15, 7, -.21), (17, 8, -.12),
                                (18, 9, -.06), (19, 11, .04), (18, 14, .14))[step]
            if design.kit == "crossbow":
                x += 1.7
                angle *= .56
        elif pose.action == "reload":
            x, height, angle = ((16, 15, .23), (12, 22, .51), (13, 25, .45),
                                (14, 21, .31), (15, 15, .17), (18, 9, -.06))[step]
        elif pose.action == "ready":
            x, height, angle = 18.0, 9.0, -.075
        else:
            x, height, angle = 17 + 2 * pose.stride, 18 + pose.stride * 2, -.25 + pose.stride * .10
        angle += idle_sway(pose)
        if pose.action == "death":
            angle -= .74 * pose.fall
        if design.weapon == "pistol":
            x += 4.4
            if pose.action == "reload":
                angle += .10
        return (x - 3.5 * pose.recoil, top + height + 4 * pose.recoil), angle
    if design.kit == "ritual":
        if pose.action == "attack":
            x, height, angle = SPECIALIST_ATTACK["cast"][step]
        elif pose.action == "reload":
            x, height, angle = 16.0, 17 - pose.reload * 4.2, -1.16 - pose.reload * .16
        else:
            x, height, angle = 15.0, 16.0, -1.21
    elif pose.action == "attack":
        x, height, angle = KIT_STRIKES[design.kit][step]
    elif pose.action == "ready":
        x, height, angle = (18.0, 14.0, -.22) if design.kit == "polearm" else (15., 12., -1.02)
    else:
        x, height, angle = 17 + 2.2 * pose.stride, 18 + pose.stride * 2, -.89
        if design.kit == "flag":
            angle = -1.25
        elif design.kit == "polearm":
            angle = -1.12
        angle += idle_sway(pose)
    return (x - 3.6 * pose.recoil, top + height + 3 * pose.recoil), angle - .23 * pose.recoil


def kit_arm(canvas, design, shoulder, grip, near):
    """The modelled arm to a kit's grip, the elbow dropped below the line as it hangs;
    returns the elbow for the fist's turn."""
    elbow = (shoulder[0] * .49 + grip[0] * .51, max(shoulder[1], grip[1]) + (7 if near else 5))
    limb(canvas, design, shoulder, elbow, grip, 5.2 * design.girth if near else 4.6 * design.girth,
         near=near)
    return elbow


def kit_launcher(canvas, design, pose, at):
    """Silhouette and materials of the six individual firing profiles."""
    kind = design.weapon
    width = {"musket": 43 if design.id == "musketeer" else 35, "carbine": 27,
             "pistol": 15, "crossbow": 28 if design.id == "witch_hunter" else 25}[kind]
    stock = -3 if kind == "pistol" else -18
    timber = "#56423b" if design.id in ("witch_hunter", "reiter") else "#805236"
    model = kind
    if kind == "musket" and width > 35:
        model = "musket_long"
    elif kind == "crossbow" and design.id == "witch_hunter":
        model = "crossbow_dark"
    grip = at(0)
    ahead = at(1)
    if paste_weapon(canvas, model, grip, atan2(ahead[1] - grip[1], ahead[0] - grip[0])):
        # The modelled stock, barrel or prod; the string, the bolt and the rammer still move.
        if kind == "crossbow":
            bow = width - 9
            pull = 13.2 if pose.action == "ready" or (pose.action == "reload" and pose.step >= 4) else 5.5
            canvas.line([at(bow - 4, -14), at(bow - pull, -2), at(bow - 3, 11)], "#ccba96", 1.02)
            if pull > 10:
                canvas.line([at(bow - pull, -3.4), at(width + 4, -3.4)], "#e6d3ad", 1.05)
        elif kind != "pistol" and pose.action == "reload" and pose.step in (2, 3):
            canvas.line([at(width - 7, -8), at(width + 10, -8)], "#c1ae82", .9)
        return
    canvas.poly([at(stock, -1), at(-1, -3), at(width - 2, -3), at(width - 2, 1),
                 at(5, 2), at(stock, 5.6), at(stock - 1, 3)], timber)
    canvas.line([at(stock + 3, .1), at(-2, .6), at(width - 7, -.8)], "#be8d5a", 1.40)
    canvas.line([at(-1, -4.15), at(width, -4.15)], METAL[0], 3.45)
    canvas.line([at(2, -5.28), at(width, -5.35)], METAL[2], 1.18)
    for u in (5, width - 4):
        canvas.line([at(u, -5.25), at(u, -.45)], "#aa8d58", 1.6)
    if kind == "crossbow":
        bow = width - 9
        pull = 13.2 if pose.action == "ready" or (pose.action == "reload" and pose.step >= 4) else 5.5
        curve = [at(bow - 4, -14), at(bow + 2, -8), at(bow + 4, -1),
                 at(bow + 2, 6), at(bow - 3, 11)]
        canvas.line(curve, METAL[0], 4.25)
        canvas.line(curve, "#94a2a0" if design.id == "witch_hunter" else "#c29965", 1.72)
        canvas.line([curve[0], at(bow - pull, -2), curve[-1]], "#ccba96", 1.02)
        if pull > 10:
            canvas.line([at(bow - pull, -3.4), at(width + 4, -3.4)], "#e6d3ad", 1.05)
    elif kind == "pistol":
        canvas.piece(at(-1, 0), at(-5, 10), 2.7, 2.1, timber)
        canvas.oval(*at(0, 0), 2.3, 2.0, "#b69865")
    else:
        canvas.oval(*at(2, .1), 2.0, 1.7, "#b49361")
        if pose.action == "reload" and pose.step in (2, 3):
            canvas.line([at(width - 7, -8), at(width + 10, -8)], "#c1ae82", .9)


def kit_hands(canvas, design, pose, top, waist):
    hand, angle = kit_grip(design, pose, top)
    x, y = hand
    across = (cos(angle), sin(angle))
    right = (x + 12.4 * across[0], y + 12.4 * across[1])
    left = (x - 14.5 * across[0], y - 14.5 * across[1])
    if design.kit == "shield":
        push = 3.0 if pose.action == "ready" else max(0, pose.thrust) * 2.2
        right = (9.0 + push, waist - 8.0 + 2.1 * pose.recoil)
    elif design.kit == "ritual":
        right = (x + (6 if pose.action == "attack" else -6), y + 9)
    elif design.weapon == "pistol":
        right = (4.5, waist + 10)
    elif design.kit not in ("gun", "crossbow"):
        right = left if design.kit in ("polearm", "flag") or design.weapon == "greatblade" else (
            8.5 + 2.4 * pose.stride, waist + 1.8
        )
    if design.kit in ("gun", "crossbow") and pose.action == "reload" and pose.step in (2, 3):
        right = (x + 17, y - 5.2)
    far_elbow = kit_arm(canvas, design, (8 * design.girth, top + 7.0), right, False)
    near_elbow = kit_arm(canvas, design, (-8 * design.girth, top + 5.0), hand, True)
    overlap_arm(canvas, design, pose, top, waist)

    def at(u, v=0):
        return (x + u * across[0] - v * across[1], y + u * across[1] + v * across[0])

    if design.kit in ("gun", "crossbow"):
        kit_launcher(canvas, design, pose, at)
    else:
        weapon(canvas, design, pose, hand, angle)
    fist(canvas, design, right, far_elbow, .92 * design.girth, near=False)
    fist(canvas, design, hand, near_elbow, design.girth)
    if design.kit == "shield":
        name, width, height = SHIELD_KITS[design.id]
        sx, sy = right
        width += 1.2 if pose.action == "ready" else -1.6 * pose.recoil
        canvas.paint_image(*painted_prop(name), sx - width * .52, sy - height * .51, width, height)


def kit_support(canvas, design, pose, top, waist):
    if design.kit == "medic":
        canvas.paint_image(*painted_prop("field_satchel"), -20 + pose.stride * 1.2,
                           waist - 4.0, 21, 18)
        reach = 23 - 1.8 * pose.step if pose.action == "attack" else 14 + 1.6 * pose.stride
        hand = (reach, top + 16.2 + pose.recoil * 4.1)
        elbow = kit_arm(canvas, design, (-7.2, top + 6.4), hand, True)
        held(canvas, "salve", hand, pose)
        fist(canvas, design, hand, elbow)
        return
    center = (12.0, waist - 1.5)
    canvas.paint_image(*painted_prop("march_drum"), center[0] - 10.8, center[1] - 6.8, 22.8, 20)
    for index, side in enumerate((-1, 1)):
        lift = 3.0 + 3.2 * (1 + side * cos(pose.step * tau / FRAMES))
        if pose.action == "attack":
            lift *= .24 + .70 * ((pose.step + index) % 2)
        hand = (center[0] + side * 5.6, center[1] - lift)
        tip = (hand[0] + 8.3, center[1] - 3.0 - lift * .55)
        elbow = kit_arm(canvas, design, (side * 7.5, top + 6.6), hand, side > 0)
        canvas.line([hand, tip], "#b99764", 1.55)
        canvas.oval(*tip, 1.27, 1.12, "#d2b686", edge=None)
        fist(canvas, design, hand, elbow, .85, near=side > 0)


def paint(design: Design, pose: Pose):
    torso = painted_torso(design.id)
    palettes = PALETTES[design.palette]
    dark, local, light = palettes
    mounted = bool(design.mount)
    monster = design.head in ("orc", "goblin", "troll", "giant", "tunneler")
    # The horse and rider tip as one during the fall. Footprint stays anchored on the ground.
    # Weight goes into a blow: the body leans and steps into the strike and dips with it, and
    # rocks back and sags at the knees when struck.
    lean = .10 * pose.recoil - .10 * pose.thrust
    if pose.action == "gallop":
        lean -= .065
    if design.motion == "shamble":
        lean -= .21 + .07 * pose.swing
    if design.motion in ("hew", "thrust") and pose.action == "attack":
        lean -= .065 * (1 - pose.step / (FRAMES - 1))
    fall_angle = pose.fall * (1.21 if mounted else 1.43)
    dip = 1.6 * max(pose.thrust, 0.0) + 1.3 * pose.recoil
    canvas = Canvas(dx=pose.thrust * 5.0 - pose.recoil * 3.6,
                    dy=pose.bob + dip - pose.fall * 30.0, angle=fall_angle, lean=lean)
    if mounted:
        horse(canvas, design, pose)
    height = design.stature
    waist = -32 * height - (20 if mounted else 0)
    top = waist - 21 * min(height, 1.3)
    crouch = 2.0 if pose.action == "ready" else 0.0
    waist += crouch
    top += crouch
    if torso is not None and pose.action == "ready":
        top -= 1.0 + 0.9 * pose.swing
    width = design.girth
    far_skin, near_skin = (dark, local) if monster else (None, None)
    painted_leg(canvas, design, pose, waist, True, far_skin)
    cloak(canvas, design, pose, top, waist, dark, local, light)
    far_arm = (10.0, top + 6)
    limb(canvas, design, far_arm, (20, top + 14), (20, top + 14), 5.0 * width, near=False,
         forearm=False)
    painted_leg(canvas, design, pose, waist, False, near_skin)
    if design.motion and design.armor in ("robe", "longcoat", "wrap", "apron", "hide"):
        specialist_lower_cloth(canvas, design, pose, waist, palettes)
    if torso is None:
        body(canvas, design, top, waist, palettes)
        head(canvas, design, 3.0, top - 8.0 + pose.reload, palettes)
    else:
        canvas.painted_torso(*torso, top + pose.reload * .75, waist)
    if design.motion:
        painted_specialist(canvas, design, pose, top, waist, palettes)
        return canvas.finish()
    if design.kit:
        if design.kit in ("medic", "drum"):
            kit_support(canvas, design, pose, top, waist)
        else:
            kit_hands(canvas, design, pose, top, waist)
        return canvas.finish()
    if design.weapon == "bow":
        archer_pose(canvas, design, pose, top, width)
        return canvas.finish()
    if design.id == "swordsman":
        swordsman_pose(canvas, design, pose, top, width)
        return canvas.finish()
    hand = (19.0 + pose.thrust * (4.0 if design.weapon == "musket" else 9.0)
            - pose.recoil * 5.0 + pose.stride * 2.0, top + 17.0 + pose.reload * 6.0)
    if design.weapon in ("musket", "carbine", "pistol") and pose.action == "attack":
        hand = (hand[0] - 8.0 * max(pose.thrust, 0), top + 12.0)
    if design.weapon == "bundle":
        hand = (13.0 - 3 * pose.recoil, top + 20.0 + 3 * pose.reload)
    if design.weapon == "drum":
        hand = (18.0, waist + pose.thrust)
    if design.weapon == "boulder":
        hand = (21.0 + pose.thrust * 14, top + 12.0 - pose.thrust * 12)
    shoulder = (-8.0 * width, top + 6.0)
    elbow = (3.0 + pose.thrust * 5 - pose.stride * 2, top + 18.5 + pose.reload * 3)
    limb(canvas, design, shoulder, elbow, hand, 5.7 * width)
    weapon(canvas, design, pose, hand)
    fist(canvas, design, hand, elbow, width)
    if design.detail in ("round", "pavise"):
        offset = 3.0 if pose.action == "ready" else 0.0
        shield(canvas, design.detail, (7.0 + offset, waist - 3.0))
    return canvas.finish()


def bake(design, output_id=None):
    output_id = output_id or design.id
    actions = ACTIONS + ("gallop",) if design.mount else ACTIONS
    result = Image.new("RGBA", (WIDTH * FRAMES, HEIGHT * len(actions)))
    masks = Image.new("RGBA", result.size)
    for row, action in enumerate(actions):
        for frame in range(FRAMES):
            color, mask = paint(design, pose_for(action, frame))
            # A two-pixel transparent gutter keeps alpha and art inside every frame.
            bounds = color.getbbox()
            if not bounds or bounds[0] < 2 or bounds[1] < 2 or bounds[2] > WIDTH - 2 or bounds[3] > HEIGHT - 2:
                raise ValueError(f"{design.id} {action} {frame}: {bounds} crosses the sprite gutter")
            at = (frame * WIDTH, row * HEIGHT)
            result.paste(color, at)
            masks.paste(mask, at)
    result.save(OUTPUT / f"unit_{output_id}_atlas.png", optimize=True)
    masks.save(OUTPUT / f"unit_{output_id}_mask.png", optimize=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("units", nargs="*", help="Unit IDs to rebake; default is the whole ground roster.")
    args = parser.parse_args()
    requested = set(args.units)
    unknown = requested.difference({design.id for design in DESIGNS} | {"captain_mounted"})
    if unknown:
        parser.error(f"Unknown unit IDs: {', '.join(sorted(unknown))}")
    OUTPUT.mkdir(parents=True, exist_ok=True)
    for design in DESIGNS:
        if not requested or design.id in requested:
            bake(design)
            print(design.id, flush=True)
        # The General keeps the same painted torso and sabre, on the existing grey warhorse.
        if design.id == "captain" and (not requested or "captain_mounted" in requested):
            bake(replace(design, mount="grey"), "captain_mounted")
            print("captain_mounted", flush=True)


if __name__ == "__main__":
    main()
