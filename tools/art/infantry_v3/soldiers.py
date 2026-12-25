"""Who is baked, from which original recipe, and with which physique."""

from math import cos, sin, tau

import gear
from heroic import Build, Hold

FADE = (1.0, 0.88, 0.68, 0.46, 0.21, 0.0)


def carry(stance, ready, strikes):
    """Stance while standing, walking and being hit; ready; strikes that settle back into it."""

    def pose(action, col, variant):
        if action == "attack":
            return strikes[variant].mix(stance, FADE[col])
        if action == "ready":
            lift = 0.012 * sin(col * tau / 6)
            x, y, z = ready.hand
            return Hold((x, y, z + lift), ready.axis, ready.roll, ready.second, ready.free)
        if action in ("idle", "reload"):
            x, y, z = stance.hand
            return Hold((x, y, z + 0.006 * sin(col * tau / 6)), stance.axis, stance.roll, None, stance.free)
        if action == "walk":
            swing = cos(col * tau / 6)
            (x, y, z), (fx, fy, fz) = stance.hand, stance.free
            hand = (x, y + 0.045 * swing, z + 0.014 * cos(col * tau / 3))
            ax, ay, az = stance.axis
            return Hold(hand, (ax, ay + 0.08 * swing, az), stance.roll, None, (fx, fy - 0.10 * swing, fz))
        if action == "hit":
            k = (1.0, 0.77, 0.50, 0.26, 0.10, 0.0)[col]
            flung = Hold((0.20, 0.02, -0.12), (0.75, -0.25, 0.60), stance.roll, None, (0.22, 0.10, -0.22))
            return flung.mix(stance, k)
        if action == "death":
            # The weapon falls along the body, so the long blade stays inside the cell.
            dropped = Hold((0.12, 0.22, -0.02), (0.25, 0.95, 0.10), stance.roll, None, (0.16, 0.10, -0.04))
            return dropped.mix(stance, min(1.0, 0.2 + col / 4))
        return None

    return pose


SWORD = carry(
    Hold((0.05, 0.25, -0.23), (0.22, 0.56, 0.80), 0.75, None, (0.10, 0.13, -0.40)),
    Hold((0.10, 0.10, 0.06), (0.22, -0.38, 0.90), 0.75, None, (0.06, 0.30, -0.24)),
    (
        Hold((0.05, 0.43, -0.10), (0.50, 0.86, 0.06), 0.75, None, (0.14, -0.02, -0.36)),
        Hold((-0.06, 0.40, -0.22), (0.30, 0.80, -0.50), 0.3, None, (0.14, -0.04, -0.34)),
    ),
)
TOOL = carry(
    Hold((0.08, 0.22, -0.28), (0.34, 0.40, 0.85), 0.0, None, (0.10, 0.12, -0.40)),
    Hold((0.02, 0.12, 0.02), (0.30, -0.30, 0.90), 0.0, -0.17, None),
    (
        Hold((0.00, 0.40, -0.16), (0.42, 0.88, 0.02), 0.4, -0.17, (0.10, 0.12, -0.40)),
        Hold((-0.02, 0.36, -0.24), (0.30, 0.80, -0.45), -0.4, -0.17, (0.10, 0.12, -0.40)),
    ),
)
_low = Hold((0.10, 0.20, -0.34), (-0.16, 0.42, 0.90), 0.0, None, (0.12, 0.08, -0.38))


def bow(action, col, variant):
    """The bow hangs low at rest; drawing and loosing keep the authored string work."""
    return carry(_low, _low, (_low, _low))(action, col, variant) if action in ("idle", "walk", "hit") else None


def melee(role):
    def make(core, args):
        from render_erenwald import build

        return build(role, args.samples, args.super)

    return make


def ranged(kind):
    def make(core, args):
        from ranged_kit import build

        core.new_scene(args.samples, args.super)
        return build(core.Rig(kind), args.faction, kind, 0)

    return make


def support(role):
    def make(core, args):
        from elite_wardrobe import build_elite
        from preview_elites import shared_body

        core.new_scene(args.samples, args.super)
        rig = core.Rig(role)
        shared_body(rig, args.faction, role)
        build_elite(rig, args.faction, role)
        return rig

    return make


SOLDIERS = {
    "swordsman": {
        "paths": ["source/erenwald/rig", "source/erenwald/erenwald"],
        "make": melee("swordsman"),
        "refit": gear.sword,
        "tone": {"cloth": 1.8, "steel": 0.55, "leather": 0.85},
        "build": Build(carry=SWORD, prop={"R": (1.5, 1.5, 1.08), "L": (1, 1, 1)}),
    },
    "archer": {
        "paths": ["source/ranged/sources/production-r46"],
        "make": ranged("archer"),
        "refit": gear.hood,
        "tone": {"cloth": 2.6, "leather": 1.7, "steel": 0.5},
        "build": Build(carry=bow, foot=(1.10, 1.02, 1.08), shin=1.24, prop={"R": (1.2, 1.2, 1.0), "L": (1.45, 1.0, 0.86)}),
    },
    "sapper": {
        "paths": ["wave2/sapper/rig", "wave2/sapper/recipes/wave2-sapper-r11"],
        "make": support("sapper"),
        "refit": gear.pick_hammer,
        "tone": {"cloth": 1.0, "leather": 1.35, "steel": 0.85},
        "build": Build(carry=TOOL, prop={"R": (1.35, 1.35, 1.0), "L": (1, 1, 1)}),
    },
}
