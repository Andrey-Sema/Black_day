"""The reference recipe of the Blender framework (tools/art/bd): a two-storey cottage and a
thatched barn, built from components, baked with the battle camera and light, inked and
graded. Read it before building a new structure; copy its shape, not its numbers.

    blender -b -t 4 -P tools/art/bd_pilot.py -- --out=/tmp/pilot.png [--compare]
    python3 tools/art/bd/qa.py /tmp/pilot.png --cell=600x520 --foot=136 --out=/tmp/pilot.jpg \
        --ref=assets/art/fortress/citadel/smithy.png

--compare bakes the four ways the pilot weighed, one column each (docs/art/BLENDER_FRAMEWORK.md):
A the countryside kit's recipe (bake_environment.py: boxes, a prism roof, mottled noise),
C constructed and procedural materials, D constructed with CC0 scans, E = D inked. Without it
only the recommended way (E) is baked. The graded sheet is written beside --out as *_graded.png.
"""
import random
import sys
from pathlib import Path

ART = Path(__file__).resolve().parent
sys.path.insert(0, str(ART))
from bd import build as B  # noqa: E402  (tools/art, run outside a package by Blender)
from bd import look  # noqa: E402
from bd import paint  # noqa: E402
from bd.stage import Stage  # noqa: E402

CELL_W, CELL_H, FOOT = 150, 130, 34
OUT = Path("/tmp/bd_pilot.png")
COMPARE = "--compare" in sys.argv
for arg in sys.argv:
    if arg.startswith("--out="):
        OUT = Path(arg[len("--out="):])


def cottage(b, M):
    """Two storeys: a stone ground floor, a jettied timber-framed upper floor, a steep roof
    over a narrow plan. At the battle camera a roof shows its plan depth x 0.66 plus its rise
    x 0.75, so a deep single-storey plan is all roof; the facade has to be as tall as that."""
    rng = b.rng
    w, d, ground, wall, rise, jetty = 56.0, 28.0, 14.0, 34.0, 20.0, 1.4
    x0, x1, y0, y1 = -w / 2, w / 2, -d / 2, d / 2
    B.stone_block(b, M["stone"], M["mortar"], x0, x1, y0, y1, 0, ground, course=2.4)
    b.box(M["dark"], (0, y0 - jetty / 2 - .3, ground + .9), (w + 1.0, jetty + 1.6, 1.8))
    b.box(M["plaster"], (0, (y0 - jetty + y1) / 2, (ground + wall) / 2),
          (w, d + jetty, wall - ground))
    B.timber_frame(b, M["dark"], M["beam"], x0, x1, y0 - jetty, ground + 1.8, wall,
                   [x0 + .9, -21, -9, 9, 21, x1 - .9], rails=(.3,))
    for x in (-15, 0, 15):
        B.window(b, M, x, y0 - jetty, 23.0, w=5.0, h=6.0)
    B.door(b, M, -12, y0, z0=0.0, h=12.5, w=7.0)
    B.window(b, M, 9, y0, 7.5, w=4.4, h=5.0, shutters=False)
    B.gable_roof(b, M["underlay"], M["slate"], x0, x1, y0 - jetty, y1, wall, wall + rise,
                 overhang=3.0, kind="slate", ridge=M["slate"], verge=M["dark"])
    B.stone_block(b, M["stone"], M["mortar"], 15, 21, 1, 7, wall - 4, wall + rise + 8,
                  course=2.1)
    b.box(M["stone"], (18, 4, wall + rise + 8.6), (7.4, 7.4, 1.2))
    for i in range(2):
        b.box(M["oak"], (1 + i * 9, y0 - 3.4, 1.3), (1.0, 1.0, 2.6))
    b.box(M["oak"], (5.5, y0 - 3.4, 3.0), (12, 2.6, .9))
    B.log_stack(b, M["log"], x0 - 4.5, -2)
    for _ in range(3):
        b.box(M["stone"], (rng.uniform(-15, -8), y0 - rng.uniform(2, 6), .4),
              (rng.uniform(1.5, 3), rng.uniform(1, 2), .8))


def barn(b, M):
    """A tall boarded barn on a stone plinth: a narrow plan and a loft, so at the battle camera
    the wall is as tall as the thatch band; double doors, a loft door under a hoist beam."""
    rng = b.rng
    w, d, wall, rise = 80.0, 28.0, 38.0, 20.0
    x0, x1, y0, y1 = -w / 2, w / 2, -d / 2, d / 2
    B.stone_block(b, M["stone"], M["mortar"], x0 - 1, x1 + 1, y0 - 1, y1 + 1, 0, 5.0, course=2.5)
    b.box(M["planks"], (0, 0, (5 + wall) / 2), (w - 1, d - 1, wall - 5))
    B.boards(b, M["planks"], x0, x1, y0, 5, wall)
    for px in (x0 + .9, -22, 22, x1 - .9):
        b.box(M["dark"], (px, y0 - .8, (5 + wall) / 2), (2.2, 1.6, wall - 5))
    b.box(M["beam"], (0, y0 - .9, wall - .9), (w + 2, 1.8, 1.8))
    b.box(M["beam"], (0, y0 - .9, 5.9), (w, 1.4, 1.6))
    b.box(M["beam"], (0, y0 - .9, 25.5), (w, 1.4, 1.6))
    B.door(b, M, 2.0, y0 - 1.3, w=22.0, h=19.0, z0=5.0, leaves=2)
    B.door(b, M, 2.0, y0 - 1.3, w=8.0, h=8.0, z0=27.0)
    b.beam(M["beam"], (2.0, y0 - 1.0, wall - 1.5), (2.0, y0 - 9.0, wall - 1.5), 1.8, 1.8)
    b.box(M["iron"], (2.0, y0 - 8.4, wall - 4.5), (.3, .3, 5.0))
    B.gable_roof(b, M["underlay"], M["straw"], x0, x1, y0, y1, wall, wall + rise, overhang=4.0,
                 kind="thatch", ridge=M["straw"])
    for i in range(3):
        b.box(M["hay"], (rng.uniform(-30, -20), y0 - rng.uniform(4, 9), .5),
              (rng.uniform(2, 4), rng.uniform(1, 3), .6), (0, 0, rng.uniform(0, 3)))
    B.log_stack(b, M["log"], x1 + 5.0, -2, rows=(2, 1), r=2.4)


def kit_recipe(stage, kind, rng):
    """Column A: the countryside kit's own cottage or barn (bake_environment.py)."""
    import env_kit as K
    source = (ART / "bake_environment.py").read_text().rsplit("\nmain()", 1)[0]
    env = {"__file__": str(ART / "bake_environment.py"), "__name__": "bake_environment"}
    exec(compile(source, "bake_environment.py", "exec"), env)
    if kind == "cottage":
        env["cottage"](stage.sheet, rng, env["mat"](env["SLATE"][0], .2, spread=(.7, 1.2)), True)
    else:
        env["barn"](stage.sheet, rng)
    assert K.SCALE == stage.sheet_density()


def main():
    variants = ["A", "C", "D", "E"] if COMPARE else ["E"]
    builds = [("cottage", cottage), ("barn", barn)]
    stage = Stage(len(variants), len(builds), CELL_W, CELL_H, FOOT)
    for row, (kind, make) in enumerate(builds):
        for col, variant in enumerate(variants):
            offset = stage.cell(row * len(variants) + col)
            if variant == "A":
                kit_recipe(stage, kind, random.Random(1000 + row))
                continue
            b = B.Builder(seed=100 + row, offset=offset)
            make(b, paint.library(scans=variant in "DE"))
            b.finish(stage.inked if variant == "E" else None,
                     soft=stage.soft if variant == "E" else None)
    stage.bake(OUT, ink="E" in variants)
    density = stage.sheet_density()
    look.finish(OUT, OUT.with_name(OUT.stem + "_graded.png"),
                cell=(CELL_W * density, CELL_H * density))


main()
