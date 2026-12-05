"""Rebake just the farmstead cells without touching unrelated kit art.

blender -b -t 4 -P tools/art/bake_farm_detail.py -- --out=/tmp/black-day-farm
Pass --install to replace only the four approved candidate cells in the kit.
"""
import argparse
from pathlib import Path
import random
import sys

import numpy as np

ART = Path(__file__).resolve().parent
sys.path.insert(0, str(ART))
import bake_environment as old  # noqa: E402
import env_kit as K  # noqa: E402
from bd import build, look, paint  # noqa: E402
from bd.stage import Stage  # noqa: E402


def thatch(b, m, x, y, width, depth, wall, rise, overhang):
    build.gable_roof(
        b, m["underlay"], m["straw"], x - width / 2, x + width / 2,
        y - depth / 2, y + depth / 2, wall, wall + rise,
        overhang=overhang, kind="thatch", ridge=m["straw"],
    )


def cottage(stage, rng, b, m):
    wall = K.up(27)
    build.stone_block(b, m["stone"], m["mortar"], -30, 30, -18, 18, 0, 4.5, course=2.25)
    b.box(m["plaster"], (0, 0, (wall + 4) / 2), (58, 34, wall - 4))
    build.timber_frame(b, m["dark"], m["beam"], -29, 29, -17, 4, wall,
                       [-28, -19, -5, 13, 28], rails=(.33,))
    build.door(b, m, -12, -17, z0=0, w=8, h=K.up(16))
    for x in (6, 21):
        build.window(b, m, x, -17, K.up(14), w=5, h=5, shutters=x == 21)
    thatch(b, m, 0, 0, 58, 32, wall, K.up(19), 3.7)
    build.stone_block(b, m["stone"], m["mortar"], 15, 21, 3, 9, wall - 4, K.up(55),
                      course=2)
    b.box(m["stone"], (18, 6, K.up(55)), (7, 7, 1.2))
    b.box(m["oak"], (8, -21, K.up(2.5)), (12, 3, 1.2))
    for x in (4, 12):
        b.box(m["dark"], (x, -21, K.up(1)), (1, 2.4, K.up(2)))
    build.log_stack(b, m["log"], -33, -6, r=2.5, length=14)


def barn(stage, rng, b, m):
    wall = K.up(33)
    build.stone_block(b, m["stone"], m["mortar"], -43, 43, -23, 23, 0, 5, course=2.5)
    b.box(m["planks"], (0, 0, (wall + 5) / 2), (83, 43, wall - 5))
    build.boards(b, m["planks"], -42, 42, -22, 5, wall)
    for x in (-41, -26, 28, 41):
        b.box(m["dark"], (x, -22.7, (wall + 5) / 2), (2.3, 1.7, wall - 5))
    b.box(m["beam"], (0, -22.6, wall - 1), (84, 1.9, 2))
    build.door(b, m, 6, -23.1, z0=0, w=24, h=K.up(25), leaves=2)
    b.box(m["underlay"], (-24, -23.1, K.up(22)), (5.4, .4, 4.7))
    b.box(m["beam"], (-24, -24, K.up(19.2)), (7.6, 2.3, 1.2))
    thatch(b, m, 0, 0, 84, 42, wall, K.up(22), 3.8)
    stage.sheet.place(K.blob("loose hay", (-34, -30, K.up(6)), (11, 9, K.up(7)),
                             m["hay"], rng, lumps=.19))


def shelter(original, x, y, width, depth, wall, rise):
    def make(stage, rng, b, m):
        # Keep the existing animals, pen, and yard at their original positions.
        original(stage.sheet, rng, roofed=False)
        thatch(b, m, x, y, width, depth, K.up(wall), K.up(rise), 1.7)
    return make


CELLS = {
    "buildings": {
        "cottage": cottage,
        "barn": barn,
    },
    "props": {
        "chicken_coop": shelter(old.chicken_coop, -8, 4, 22, 14, 16, 7),
        "pigsty": shelter(old.pigsty, 14, 6, 18, 10, 14, 5),
    },
}


def rebake(sheet_name, recipes, directory, install, denoise):
    props, columns, width, height, foot = old.SHEETS[sheet_name]
    names = [name for name, _ in props]
    stage = Stage(len(recipes), 1, width, height, foot, density=2, samples=56 if denoise else 128)
    paint.reset_cache()
    m = paint.library(scans=True)
    for cell, (name, recipe) in enumerate(recipes.items()):
        offset = stage.cell(cell)
        seed = 1000 + names.index(name) * 37 + len(sheet_name)
        b = build.Builder(seed, offset)
        recipe(stage, random.Random(seed), b, m)
        b.finish(stage.inked)
    raw = directory / f"{sheet_name}_farm.png"
    stage.bake(raw, denoise=denoise)
    strip = look.load(raw)
    w, h = width * 2, height * 2
    old_atlas = old.OUT / f"{sheet_name}.png"
    atlas = look.load(old_atlas)
    for cell, name in enumerate(recipes):
        candidate = look.grade(strip[:, cell * w:(cell + 1) * w], contrast=1.29, saturation=1.06)
        alpha = candidate[..., 3]
        rim = np.concatenate([alpha[0], alpha[-1], alpha[:, 0], alpha[:, -1]])
        if alpha.max() < .95 or rim.max() > .08:
            raise ValueError(f"{name}: empty or clipped sprite")
        i = names.index(name)
        x, y = i % columns * w, i // columns * h
        atlas[y:y+h, x:x+w] = candidate
    look.save(atlas, old_atlas if install else directory / old_atlas.name)


def main():
    cli = argparse.ArgumentParser()
    cli.add_argument("--out", required=True, type=Path)
    cli.add_argument("--install", action="store_true")
    cli.add_argument("--no-denoise", action="store_true")
    args = cli.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    args.out.mkdir(parents=True, exist_ok=True)
    for name, recipes in CELLS.items():
        rebake(name, recipes, args.out, args.install, not args.no_denoise)


main()
