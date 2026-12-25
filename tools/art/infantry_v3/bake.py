"""Bake one stocky soldier: blender -b -t 1 -P bake.py -- --type archer --out DIR

--frames view:action:col,...  a few frames; without it, the whole 144-frame set.
--source  the infantry_v2 folder holding the original recipes.
"""

import argparse
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import bpy

import heroic
from soldiers import SOLDIERS


def arguments():
    p = argparse.ArgumentParser()
    p.add_argument("--type", required=True, choices=SOLDIERS)
    p.add_argument("--faction", default="erenwald")
    p.add_argument("--source", type=Path, default=HERE.parent / "infantry_v2")
    p.add_argument("--out", type=Path, required=True)
    p.add_argument("--frames")
    p.add_argument("--views", default="side,front,back")
    p.add_argument("--samples", type=int, default=24)
    p.add_argument("--super", type=int, default=3)
    return p.parse_args(sys.argv[sys.argv.index("--") + 1 :])


def main():
    args = arguments()
    spec = SOLDIERS[args.type]
    sys.path[:0] = [str(HERE / "rig")] + [str(args.source / p) for p in spec["paths"]]
    import infantry_rig as core

    heroic.install(core, spec["build"])
    rig = spec["make"](core, args)
    rig.settle()
    if "refit" in spec:
        spec["refit"](rig)
    heroic.retone(rig, **spec.get("tone", {}))
    scene = bpy.context.scene
    scene.cycles.samples = args.samples
    scene.cycles.use_adaptive_sampling = False
    scene.cycles.seed = 71
    scene.render.resolution_x = core.WIDTH * args.super
    scene.render.resolution_y = core.HEIGHT * args.super
    scene.render.threads_mode = "FIXED"
    scene.render.threads = 1
    scene.render.use_persistent_data = True
    if args.frames:
        todo = [(v, a, int(c)) for v, a, c in (f.split(":") for f in args.frames.split(","))]
    else:
        todo = []
        for v in args.views.split(","):
            rows = core.SIDE_ROWS if v == "side" else core.VIEW_ROWS
            todo += [(v, a, c) for a in rows + ("attack2",) for c in range(6)]
    folder = args.out / f"{args.faction}-{args.type}"
    folder.mkdir(parents=True, exist_ok=True)
    for view, action, col in todo:
        stem = folder / f"{view}-{action}-{col}"
        variant = int(action == "attack2")
        core.render_frame(rig, view, "attack" if variant else action, col, f"{stem}.png", variant)
        core.render_mask(rig, f"{stem}_mask.png")
        worst = max(rig.wrist_errors.values(), default=0.0)
        print(f"FRAME {stem.name} wrist {worst:.3f}", flush=True)


main()
