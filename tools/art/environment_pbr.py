"""Shared Black Day Blender-only material presets. No PBR maps ship with Godot."""
import hashlib
from pathlib import Path

import bpy

import env_kit as env

URL_ROOT = "https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k/dark_wooden_planks/"
MAPS = {
    "color": ("diff", "e8216baa6b2d701b5523fcb904d45570acf7b96d160ef815e96e2dbfa82bdd9b"),
    "height": ("disp", "3ba2a281f99da6b75589984f9e2c2c7f24a43a13ad0d874984406bab1a073b09"),
    "roughness": ("rough", "a10ea0b52fe395a7ad205cacfd28bd1aea48ef8545d171209f528dcf58d0a8d3"),
}


def timber(folder: Path, axis="Z", tint=(0.83, 0.75, 0.66)):
    """Pin the relief maps and direct grain along the long dimension of each module."""
    mat = bpy.data.materials.new("BD • dry timber • " + axis)
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    bsdf = nodes.get("Principled BSDF")
    coords = nodes.new("ShaderNodeTexCoord")
    mapping = nodes.new("ShaderNodeVectorRotate")
    mapping.rotation_type = "EULER_XYZ"
    mapping.inputs["Rotation"].default_value = (0, 0, 1.5708) if axis == "X" else (1.5708, 0, 0)
    links.new(coords.outputs["Generated"], mapping.inputs["Vector"])
    images = {}
    for channel, (_, digest) in MAPS.items():
        entry = folder / (channel + ".jpg")
        if not entry.is_file() or hashlib.sha256(entry.read_bytes()).hexdigest() != digest:
            raise ValueError(f"Missing or wrong map: {entry}. See BLENDER_FRAMEWORK.md.")
        tex = nodes.new("ShaderNodeTexImage")
        tex.image = bpy.data.images.load(str(entry), check_existing=True)
        tex.image.colorspace_settings.name = "sRGB" if channel == "color" else "Non-Color"
        tex.projection = "BOX"
        tex.projection_blend = 0.16
        links.new(mapping.outputs["Vector"], tex.inputs["Vector"])
        images[channel] = tex
    glaze = nodes.new("ShaderNodeMixRGB")
    glaze.blend_type = "MULTIPLY"
    glaze.inputs[0].default_value = 1
    glaze.inputs[2].default_value = (*tint, 1)
    links.new(images["color"].outputs["Color"], glaze.inputs[1])
    links.new(glaze.outputs["Color"], bsdf.inputs["Base Color"])
    rough = nodes.new("ShaderNodeMapRange")
    rough.inputs["To Min"].default_value = 0.63
    rough.inputs["To Max"].default_value = 0.95
    links.new(images["roughness"].outputs["Color"], rough.inputs["Value"])
    links.new(rough.outputs["Result"], bsdf.inputs["Roughness"])
    micro = nodes.new("ShaderNodeBump")
    micro.inputs["Strength"].default_value = 0.17
    micro.inputs["Distance"].default_value = 0.12
    links.new(images["height"].outputs["Color"], micro.inputs["Height"])
    links.new(micro.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def canvas():
    return env.mottled(
        "897655", scale=.15, spread=(.59, 1.45), bump=.23, rough=.94,
        grain=(1.15, .85, 1), occlusion=.32, name="BD • unbleached camp canvas",
    )
