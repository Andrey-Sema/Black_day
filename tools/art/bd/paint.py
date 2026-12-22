"""Materials for constructed buildings: one palette colour, then the cues a painter puts in by
hand - each piece its own tone (`variation` from bd.build), shade in the joints and under the
laps (ambient occlusion), worn light arrises (convex edges), a broad mottle and, optionally,
the fine relief and tone of a CC0 scan (bd/textures) graded to the palette colour, so a scan
never brings its own hue in.
"""
import json
from pathlib import Path

import bpy

TEXTURES = Path(__file__).resolve().parent / "textures"
_cache = {}


def linear(hex_color):
    rgb = [int(hex_color[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return [((x + .055) / 1.055) ** 2.4 if x > .04045 else x / 12.92 for x in rgb]


def _image(path, colour):
    image = bpy.data.images.load(str(path), check_existing=True)
    if not colour:
        image.colorspace_settings.name = 'Non-Color'
    return image


def _scan_mean(image):
    import numpy as np
    px = np.array(image.pixels[:], dtype=np.float32).reshape(-1, 4)[:, :3]
    return float(np.mean(px @ np.array([.2126, .7152, .0722], dtype=np.float32)))


def material(name, color, vary=.16, mottle=(.86, 1.1), mottle_scale=.12, grain=None,
             cavity=.55, cavity_reach=1.6, wear=.22, bump=.25, rough=.86, scan=None,
             scan_size=24.0, scan_contrast=1.0, scan_relief=.5, metal=0.0, soft=False,
             tones=()):
    """A matte Principled material.

    vary: per-piece tone spread (0 for a continuous surface); mottle: broad noise tone range;
    grain: noise stretch (x, y, z) for fibres; cavity: how dark the joints get, cavity_reach
    their width in world px; wear: how much the convex arrises lighten; scan: a texture set in
    bd/textures (<scan>/albedo.jpg, height.jpg), scan_size its tile in world px; soft: a
    fibrous mass (straw, hay) shaded smooth and left without ink (bd.build); tones: further
    colours the pieces take in turn (masonry of mixed stone, brick from several kilns).
    """
    key = (name, color, vary, mottle, mottle_scale, grain, cavity, cavity_reach, wear, bump,
           rough, scan, scan_size, scan_contrast, scan_relief, metal, soft, tuple(tones))
    if key in _cache:
        return _cache[key]
    mat = bpy.data.materials.new(name)
    mat["soft"] = soft
    rgb = linear(color)
    mat.diffuse_color = (*rgb, 1)
    mat.use_nodes = True
    nt = mat.node_tree
    n, link = nt.nodes, nt.links.new
    bsdf = n.get("Principled BSDF")
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal

    def mix(blend, fac, a, b_):
        node = n.new("ShaderNodeMix")
        node.data_type = 'RGBA'
        node.blend_type = blend
        node.inputs["Factor"].default_value = fac
        for socket, value in ((6, a), (7, b_)):
            if isinstance(value, (tuple, list)):
                node.inputs[socket].default_value = (*value[:3], 1)
            else:
                link(value, node.inputs[socket])
        return node.outputs[2]

    pos = n.new("ShaderNodeNewGeometry").outputs["Position"]
    space = n.new("ShaderNodeVectorMath")
    space.operation = 'MULTIPLY'
    space.inputs[1].default_value = grain or (1.0, 1.0, 1.0)
    link(pos, space.inputs[0])
    coords = space.outputs["Vector"]

    # Per piece: a hue-true shift of value (lighter and darker stones, sun-bleached boards).
    attr = n.new("ShaderNodeAttribute")
    attr.attribute_name = "variation"
    piece = n.new("ShaderNodeMapRange")
    piece.inputs["To Min"].default_value = 1 - vary
    piece.inputs["To Max"].default_value = 1 + vary
    link(attr.outputs["Fac"], piece.inputs["Value"])

    broad = n.new("ShaderNodeTexNoise")
    broad.inputs["Scale"].default_value = mottle_scale
    broad.inputs["Detail"].default_value = 3.0
    link(coords, broad.inputs["Vector"])
    tone = n.new("ShaderNodeMapRange")
    tone.inputs["From Min"].default_value = .3
    tone.inputs["From Max"].default_value = .7
    tone.inputs["To Min"].default_value = mottle[0]
    tone.inputs["To Max"].default_value = mottle[1]
    link(broad.outputs["Fac"], tone.inputs["Value"])
    shade = n.new("ShaderNodeMath")
    shade.operation = 'MULTIPLY'
    link(piece.outputs["Result"], shade.inputs[0])
    link(tone.outputs["Result"], shade.inputs[1])
    value = shade.outputs[0]

    relief_height = None
    if scan:
        folder = TEXTURES / scan
        meta = json.loads((folder / "scan.json").read_text()) if (folder / "scan.json").exists() \
            else {}
        tex_coord = n.new("ShaderNodeVectorMath")
        tex_coord.operation = 'SCALE'
        tex_coord.inputs["Scale"].default_value = 1.0 / scan_size
        link(pos, tex_coord.inputs[0])
        albedo = n.new("ShaderNodeTexImage")
        albedo.image = _image(folder / "albedo.jpg", True)
        albedo.projection = 'BOX'
        albedo.projection_blend = .25
        link(tex_coord.outputs["Vector"], albedo.inputs["Vector"])
        mean = meta.get("mean") or _scan_mean(albedo.image)
        bw = n.new("ShaderNodeRGBToBW")
        link(albedo.outputs["Color"], bw.inputs["Color"])
        detail = n.new("ShaderNodeMath")
        detail.operation = 'DIVIDE'
        detail.inputs[1].default_value = mean
        link(bw.outputs["Val"], detail.inputs[0])
        powed = n.new("ShaderNodeMath")
        powed.operation = 'POWER'
        powed.inputs[1].default_value = scan_contrast
        link(detail.outputs[0], powed.inputs[0])
        both = n.new("ShaderNodeMath")
        both.operation = 'MULTIPLY'
        link(value, both.inputs[0])
        link(powed.outputs[0], both.inputs[1])
        value = both.outputs[0]
        if (folder / "height.jpg").exists() and scan_relief > 0:
            height = n.new("ShaderNodeTexImage")
            height.image = _image(folder / "height.jpg", False)
            height.projection = 'BOX'
            height.projection_blend = .25
            link(tex_coord.outputs["Vector"], height.inputs["Vector"])
            relief_height = height.outputs["Color"]

    base = n.new("ShaderNodeMix")
    base.data_type = 'RGBA'
    base.blend_type = 'MULTIPLY'
    base.inputs["Factor"].default_value = 1.0
    base.inputs[6].default_value = (*rgb, 1)
    if tones:
        # The variation attribute runs 0..1 per piece; its fraction of a finer grid picks the
        # colour, so the tone (light or dark) and the hue of a piece are independent.
        step = n.new("ShaderNodeMath")
        step.operation = 'MULTIPLY'
        step.inputs[1].default_value = 37.0
        link(attr.outputs["Fac"], step.inputs[0])
        part = n.new("ShaderNodeMath")
        part.operation = 'FRACT'
        link(step.outputs[0], part.inputs[0])
        ramp = n.new("ShaderNodeValToRGB")
        ramp.color_ramp.interpolation = 'CONSTANT'
        hues = (color, *tones)
        while len(ramp.color_ramp.elements) < len(hues):
            ramp.color_ramp.elements.new(.5)
        for i, hue in enumerate(hues):
            ramp.color_ramp.elements[i].position = i / len(hues)
        for i, hue in enumerate(hues):
            ramp.color_ramp.elements[i].color = (*linear(hue), 1)
        link(part.outputs[0], ramp.inputs["Fac"])
        link(ramp.outputs["Color"], base.inputs[6])
    link(value, base.inputs[7])  # float -> grey
    color = base.outputs[2]

    if cavity > 0:
        ao = n.new("ShaderNodeAmbientOcclusion")
        ao.samples = 12
        ao.inputs["Distance"].default_value = cavity_reach
        color = mix('MULTIPLY', cavity, color, ao.outputs["AO"])
    if wear > 0:
        edge = n.new("ShaderNodeAmbientOcclusion")
        edge.samples = 8
        edge.inside = True
        edge.only_local = True
        edge.inputs["Distance"].default_value = .5
        # Inside AO is low on convex arrises: 1 - AO is the edge mask.
        inv = n.new("ShaderNodeMath")
        inv.operation = 'SUBTRACT'
        inv.inputs[0].default_value = 1.0
        link(edge.outputs["AO"], inv.inputs[1])
        sharp = n.new("ShaderNodeMapRange")
        sharp.inputs["From Min"].default_value = .35
        sharp.inputs["From Max"].default_value = .75
        link(inv.outputs[0], sharp.inputs["Value"])
        amount = n.new("ShaderNodeMath")
        amount.operation = 'MULTIPLY'
        amount.inputs[1].default_value = wear
        link(sharp.outputs["Result"], amount.inputs[0])
        light = [min(1.0, c * 1.55 + .02) for c in rgb]
        node = n.new("ShaderNodeMix")
        node.data_type = 'RGBA'
        link(amount.outputs[0], node.inputs["Factor"])
        link(color, node.inputs[6])
        node.inputs[7].default_value = (*light, 1)
        color = node.outputs[2]
    link(color, bsdf.inputs["Base Color"])

    if bump > 0 or relief_height is not None:
        relief = n.new("ShaderNodeBump")
        relief.inputs["Distance"].default_value = .3
        if relief_height is not None:
            relief.inputs["Strength"].default_value = scan_relief
            link(relief_height, relief.inputs["Height"])
        else:
            fine = n.new("ShaderNodeTexNoise")
            fine.inputs["Scale"].default_value = mottle_scale * 7
            fine.inputs["Detail"].default_value = 2.0
            link(coords, fine.inputs["Vector"])
            relief.inputs["Strength"].default_value = bump
            link(fine.outputs["Fac"], relief.inputs["Height"])
        link(relief.outputs["Normal"], bsdf.inputs["Normal"])
    _cache[key] = mat
    return mat


# Materials 01-06 of docs/art/ENVIRONMENT_PRODUCTION.md and the walls' bake palette
# (bake_environment.py, bake_gatehouse.py): the same hex values, so a constructed building
# and the kit beside it share their colours.
PALETTE = {
    "stone": "afa990",      # 01 limestone of the keep
    "mortar": "8d8471",
    "dark": "4c3626",       # 02 dark oak: posts, frames, door boards
    "oak": "6e4a31",        # lighter oak: sills, benches, braces of barn doors
    "planks": "6e5038",     # weathered barn boards
    "slate": "58606c",      # 03 blue-grey slate
    "tile": "9a5c43",       # 05 terracotta
    "straw": "8f7a4e",      # weathered thatch (the kit's THATCH a68d56 reads raw at the camera)
    "plaster": "d4c8a8",
    "shutter": "5d6655",
    "log": "6a4f37",
    "hay": "c2a35c",
    "iron": "3c3d3e",
    "void": "2a2622",       # openings: glass, the dark inside a door
    "underlay": "2e2721",   # roof deck: shows between slates as shadow
}


def library(scans=True):
    """The standard materials by role, keyed like PALETTE. `scans` False keeps every material
    procedural (no texture files): the comparison and a fallback, not the default."""
    def m(role, scan=None, size=24.0, **kw):
        if scans and scan:
            kw.update(scan=scan, scan_size=size)
        return material(f"{role}{' scan' if scans and scan else ''}", PALETTE[role], **kw)
    wood = dict(grain=(.3, .3, 3.0), cavity=.5, wear=.3, scan="planks", size=18)
    return {
        "stone": m("stone", vary=.2, cavity=.7, wear=.35, scan="stone", size=40),
        "mortar": m("mortar", vary=0, cavity=.5, wear=0),
        "plaster": m("plaster", vary=0, mottle=(.86, 1.06), cavity=.6, wear=.15,
                     scan="plaster", size=30),
        "oak": m("oak", vary=.16, **wood),
        "dark": m("dark", vary=.14, **wood),
        "beam": material("beam" + (" scan" if scans else ""), PALETTE["dark"], vary=.12,
                         grain=(3.0, .3, .3), cavity=.5, wear=.3,
                         **(dict(scan="logs", scan_size=22) if scans else {})),
        "planks": m("planks", vary=.2, **dict(wood, cavity=.6)),
        "shutter": m("shutter", vary=.12, **dict(wood, wear=.35)),
        "slate": m("slate", vary=.22, mottle=(.88, 1.12), cavity=.75, cavity_reach=1.2,
                   wear=.3, scan="slate", size=12),
        "tile": m("tile", vary=.18, mottle=(.85, 1.1), cavity=.7, cavity_reach=1.2, wear=.25),
        "straw": m("straw", vary=.08, mottle=(.72, 1.08), mottle_scale=.07, grain=(.5, .5, 3.4),
                   cavity=.6, cavity_reach=2.4, wear=.05, bump=.6, scan="thatch", size=16,
                   soft=True),
        "log": m("log", vary=.2, grain=(.5, 3.0, .5), cavity=.5, wear=.3, scan="logs",
                 size=14),
        "hay": m("hay", vary=.05, grain=(.6, .6, 2.6), cavity=.7, wear=.1, bump=.6,
                 scan="thatch", size=14, soft=True),
        "iron": m("iron", vary=0, cavity=.3, wear=.3, rough=.6),
        "void": m("void", vary=0, cavity=.2, wear=0),
        "underlay": m("underlay", vary=0, cavity=.3, wear=0),
    }
