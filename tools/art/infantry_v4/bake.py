"""blender -b -t 1 -P bake.py -- --type archer --out DIR [--frames view:action:col,...] [--views side,front]

Every frame gets a colour render and a mask render: red is the main cloth,
blue the second cloth, green the metal trim.
"""

import argparse
import sys
from math import radians
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import bpy
from mathutils import Vector as V

import figure
from sheet import SIDE_ROWS, SIZE, VIEW_ROWS
from soldiers import SOLDIERS
from wardrobe import Soldier

PIVOT, METRE, TILT = (64, 121), 46.5, 25.0
VIEWS = {"front": (0.0, -1.0), "back": (0.0, 1.0), "side": (-1.0, -0.32)}
SOLE = {"front": 3, "side": 1, "back": 1}


def arguments():
    p = argparse.ArgumentParser()
    p.add_argument("--type", required=True, choices=SOLDIERS)
    p.add_argument("--out", type=Path, required=True)
    p.add_argument("--frames")
    p.add_argument("--views", default="side,front,back")
    p.add_argument("--samples", type=int, default=24)
    p.add_argument("--super", type=int, default=3)
    return p.parse_args(sys.argv[sys.argv.index("--") + 1 :])


def studio(k):
    for o in tuple(bpy.data.objects):
        bpy.data.objects.remove(o)
    sc = bpy.context.scene
    r = sc.render
    r.engine, r.film_transparent, r.threads_mode, r.threads = "CYCLES", True, "FIXED", 1
    r.resolution_x, r.resolution_y, r.resolution_percentage = SIZE[0] * k, SIZE[1] * k, 100
    r.image_settings.file_format, r.image_settings.color_mode = "PNG", "RGBA"
    r.dither_intensity = 0
    c = sc.cycles
    c.device, c.seed, c.use_denoising, c.use_adaptive_sampling = "CPU", 71, False, False
    c.max_bounces, c.diffuse_bounces, c.glossy_bounces = 2, 1, 1
    sc.view_settings.view_transform, sc.view_settings.look = "Standard", "None"
    sc.world = sc.world or bpy.data.worlds.new("Sky")
    sc.world.use_nodes = True
    sky = sc.world.node_tree.nodes["Background"]
    sky.inputs[0].default_value, sky.inputs[1].default_value = (0.62, 0.70, 0.85, 1), 0.55
    cam = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
    bpy.context.collection.objects.link(cam)
    sc.camera, cam.data.type, cam.data.ortho_scale = cam, "ORTHO", SIZE[0] / METRE
    return sc


def aim(sc, view):
    """Origin of the ground falls on the pivot; the key light stays at the upper left of the picture."""
    cam, out = sc.camera, V((*VIEWS[view], 0)).normalized()
    cam.location = out * 7 + V((0, 0, 7 * 0.466307658))
    cam.rotation_euler = (-cam.location).to_track_quat("-Z", "Y").to_euler()
    cam.data.shift_x = (SIZE[0] / 2 - PIVOT[0]) / SIZE[0]
    cam.data.shift_y = (PIVOT[1] - SOLE[view] - SIZE[1] / 2) / SIZE[0]
    right = V((0, 0, 1)).cross(out)
    for name, way, power, size, colour in (
        ("Key", right * -0.75 + out * 0.80 + V((0, 0, 1.25)), 3.7, 12, (1.0, 0.93, 0.82)),
        ("Fill", right * 1.0 + out * 0.55 + V((0, 0, 0.35)), 0.75, 40, (0.72, 0.83, 1.0)),
        ("Rim", right * 0.45 - out * 1.0 + V((0, 0, 0.9)), 1.6, 15, (0.85, 0.92, 1.0)),
    ):
        lamp = bpy.data.objects.get(name)
        if lamp is None:
            lamp = bpy.data.objects.new(name, bpy.data.lights.new(name, "SUN"))
            bpy.context.collection.objects.link(lamp)
        lamp.data.energy, lamp.data.angle, lamp.data.color = power, radians(size), colour
        lamp.rotation_euler = (-way).to_track_quat("-Z", "Y").to_euler()


def flat(r, g, b):
    name = f"Mask {r:.0f}{g:.0f}{b:.0f}"
    m = bpy.data.materials.get(name)
    if m is None:
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        n = m.node_tree.nodes
        n.clear()
        e, o = n.new("ShaderNodeEmission"), n.new("ShaderNodeOutputMaterial")
        e.inputs[0].default_value = (r, g, b, 1)
        m.node_tree.links.new(e.outputs[0], o.inputs[0])
    return m


def shoot(sc, path, samples):
    sc.cycles.samples, sc.render.filepath = samples, str(path.resolve())
    bpy.ops.render.render(write_still=True)


def main():
    args = arguments()
    sc = studio(args.super)
    if args.frames:
        todo = [(v, a, int(c)) for v, a, c in (f.split(":") for f in args.frames.split(","))]
    else:
        todo = [(v, a, c) for v in args.views.split(",")
                for a in (SIDE_ROWS if v == "side" else VIEW_ROWS) + ("attack2",) for c in range(6)]
    folder = args.out / args.type
    folder.mkdir(parents=True, exist_ok=True)
    dress, kit = SOLDIERS[args.type]
    main_hand = kit("side").get("main", "R")
    joints = {t: figure.solve(figure.act(kit, t[0], "attack" if t[1] == "attack2" else t[1], t[2], int(t[1] == "attack2")), main_hand)
              for t in todo}
    man = Soldier("any")
    dress(man, joints[todo[0]])
    paint = [(o, i, m) for o in man.objects for i, m in enumerate(o.data.materials)]
    for t in todo:
        aim(sc, t[0])
        man.pose(joints[t])
        stem = "-".join(map(str, t))
        shoot(sc, folder / f"{stem}.png", args.samples)
        for o, i, m in paint:
            o.data.materials[i] = flat(m["r"], m["g"], m["b"])
        shoot(sc, folder / f"{stem}_mask.png", 4)
        for o, i, m in paint:
            o.data.materials[i] = m
        print("FRAME", stem, flush=True)


main()
