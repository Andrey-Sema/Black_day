"""Shared Blender kit for environment bakes: the battle camera, the afternoon light of the
siege bakes (bake_gatehouse.py) and painterly procedural materials.

Ground units are world px. A point (x, y, z) - x east, y south on the field, z up - lands on
screen at (x, y * DEPTH - z * HEIGHT) like BattleSpace.project(). The render is 2 px per
world px; the game draws the sprites at half size.
"""
import math
import random

import bpy
from mathutils import Vector

DEPTH = .66
HEIGHT = .75
COS = math.sqrt(1 - DEPTH ** 2)
SCALE = 2  # render px per world px
_materials = {}


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    _materials.clear()
    return bpy.context.scene


def linear(hex_color):
    rgb = [int(hex_color[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return [((x + .055) / 1.055) ** 2.4 if x > .04045 else x / 12.92 for x in rgb]




def mottled(hex_color, scale=.2, spread=(.62, 1.25), bump=.4, rough=.8, grain=None,
            occlusion=0.0, name=None, local=False):
    """A matte material: two noise octaves vary the tone (the walls' stonework recipe),
    optional directional grain (wood, thatch, furrows) and ambient occlusion darkening the
    hollows of a crown or a sheaf."""
    key = (hex_color, scale, spread, bump, rough, grain, occlusion, name, local)
    if key in _materials:
        return _materials[key]
    color = linear(hex_color)
    mat = bpy.data.materials.new(name or f"{hex_color} {scale}")
    mat.diffuse_color = (*color, 1)
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    bsdf = nodes.get("Principled BSDF")
    space = nodes.new("ShaderNodeVectorMath")
    space.operation = 'MULTIPLY'
    space.inputs[1].default_value = grain or (1.0, 1.0, 1.0)
    if local:
        # Object space: copies of one object look alike (seamless tiles repeat objects).
        coords = nodes.new("ShaderNodeTexCoord")
        links.new(coords.outputs["Object"], space.inputs[0])
    else:
        coords = nodes.new("ShaderNodeNewGeometry")
        links.new(coords.outputs["Position"], space.inputs[0])
    broad = nodes.new("ShaderNodeTexNoise")
    broad.inputs["Scale"].default_value = scale
    broad.inputs["Detail"].default_value = 3.0
    links.new(space.outputs["Vector"], broad.inputs["Vector"])
    tint = nodes.new("ShaderNodeValToRGB")
    tint.color_ramp.elements[0].position = .25
    tint.color_ramp.elements[0].color = (*[v * spread[0] for v in color], 1)
    tint.color_ramp.elements[1].position = .75
    tint.color_ramp.elements[1].color = (*[min(1, v * spread[1]) for v in color], 1)
    links.new(broad.outputs["Fac"], tint.inputs["Fac"])
    fine = nodes.new("ShaderNodeTexNoise")
    fine.inputs["Scale"].default_value = scale * 6.0
    fine.inputs["Detail"].default_value = 2.0
    links.new(space.outputs["Vector"], fine.inputs["Vector"])
    speck = nodes.new("ShaderNodeMixRGB")
    speck.blend_type = 'MULTIPLY'
    speck.inputs[0].default_value = .35
    links.new(tint.outputs["Color"], speck.inputs[1])
    links.new(fine.outputs["Fac"], speck.inputs[2])
    out = speck.outputs[0]
    if occlusion > 0:
        ao = nodes.new("ShaderNodeAmbientOcclusion")
        ao.inputs["Distance"].default_value = 9.0
        ao.samples = 8
        shade = nodes.new("ShaderNodeMixRGB")
        shade.blend_type = 'MULTIPLY'
        shade.inputs[0].default_value = occlusion
        links.new(out, shade.inputs[1])
        links.new(ao.outputs["AO"], shade.inputs[2])
        out = shade.outputs[0]
    links.new(out, bsdf.inputs["Base Color"])
    relief = nodes.new("ShaderNodeBump")
    relief.inputs["Strength"].default_value = bump
    relief.inputs["Distance"].default_value = .4
    links.new(fine.outputs["Fac"], relief.inputs["Height"])
    links.new(relief.outputs["Normal"], bsdf.inputs["Normal"])
    bsdf.inputs["Roughness"].default_value = rough
    _materials[key] = mat
    return mat


class Sheet:
    """A grid of sprite cells baked in one render. Every cell's origin is the ground point
    under its foot: `foot` px above the bottom of the cell (game px)."""

    def __init__(self, columns, rows, cell_w, cell_h, foot, seed=7):
        self.columns, self.rows = columns, rows
        self.cell_w, self.cell_h, self.foot = cell_w, cell_h, foot
        self.random = random.Random(seed)
        self.offset = Vector((0, 0, 0))
        self.index = 0

    def cell(self, index):
        """Moves the origin to the foot of cell `index` (row-major)."""
        self.index = index
        column, row = index % self.columns, index // self.columns
        sx = (column + .5) * self.cell_w - self.columns * self.cell_w / 2
        # Screen y of the foot, up from the image centre (game px).
        sy = self.rows * self.cell_h / 2 - (row + 1) * self.cell_h + self.foot
        # Blender +y runs away from the camera (game north): ground depth y shows y * DEPTH
        # above the image centre.
        self.offset = Vector((sx, sy / DEPTH, 0))
        return self

    def place(self, obj):
        obj.location = obj.location + self.offset
        return obj

    def camera_and_light(self, scene, samples=48, sky=(.58, .58, .6), sky_energy=.84, denoise=True):
        camera_data = bpy.data.cameras.new("Oblique")
        cam = bpy.data.objects.new("Camera", camera_data)
        scene.collection.objects.link(cam)
        # Elevation: ground depth shrinks by DEPTH on screen, heights by COS.
        cam.location = (0, -3000 * COS, 3000 * DEPTH)
        cam.rotation_euler = (-cam.location).to_track_quat('-Z', 'Y').to_euler()
        camera_data.type = 'ORTHO'
        camera_data.ortho_scale = max(self.columns * self.cell_w, self.rows * self.cell_h)
        camera_data.clip_end = 9000
        scene.camera = cam
        sun = bpy.data.lights.new("Afternoon sun", 'SUN')
        sun.energy, sun.angle = 2.4, .12
        sun.color = (1, .91, .77)
        light = bpy.data.objects.new("Sun", sun)
        scene.collection.objects.link(light)
        light.rotation_euler = Vector((.6, .48, -1)).to_track_quat('-Z', 'Y').to_euler()
        fill = bpy.data.lights.new("Reflected light", 'SUN')
        fill.energy, fill.angle = .69, .4
        fill.color = (.95, .94, .97)
        reflected = bpy.data.objects.new("Fill", fill)
        scene.collection.objects.link(reflected)
        reflected.rotation_euler = Vector((-.72, .75, -.44)).to_track_quat('-Z', 'Y').to_euler()
        scene.world = bpy.data.worlds.new("Sky")
        scene.world.use_nodes = True
        background = scene.world.node_tree.nodes["Background"]
        background.inputs[0].default_value = (*sky, 1)
        background.inputs[1].default_value = sky_energy
        scene.render.engine = 'CYCLES'
        scene.cycles.samples = samples
        scene.cycles.use_denoising = denoise
        scene.cycles.device = 'CPU'
        scene.render.film_transparent = True
        scene.view_settings.view_transform = 'Standard'
        scene.render.resolution_x = self.columns * self.cell_w * SCALE
        scene.render.resolution_y = self.rows * self.cell_h * SCALE
        if self.columns * self.cell_w < self.rows * self.cell_h:
            camera_data.sensor_fit = 'VERTICAL'
        else:
            camera_data.sensor_fit = 'HORIZONTAL'
        scene.render.resolution_percentage = 100
        scene.render.image_settings.color_mode = 'RGBA'

    def render(self, scene, path):
        scene.render.filepath = str(path)
        bpy.ops.render.render(write_still=True)


def mesh_object(name, verts, faces, mat):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    for poly in mesh.polygons:
        poly.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    obj.data.materials.append(mat)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def up(z):
    """World height to Blender z: the camera shows heights at HEIGHT like the game."""
    return z * HEIGHT / COS


def blob(name, center, radius, mat, rng, lumps=.28, subdiv=2, squash=1.0):
    """A lumpy icosphere: a clump of leaves, a sheaf, a boulder."""
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=subdiv, radius=1.0)
    obj = bpy.context.active_object
    obj.name = name
    mesh = obj.data
    seed = rng.random() * 100
    for v in mesh.vertices:
        n = v.co.normalized()
        wobble = (math.sin(n.x * 3.1 + seed) * math.sin(n.y * 2.7 + seed * .7)
                  * math.sin(n.z * 3.3 + seed * 1.3))
        v.co = n * (1 + lumps * wobble + rng.uniform(-lumps, lumps) * .35)
    obj.scale = (radius[0], radius[1], radius[2] * squash) if isinstance(radius, tuple) \
        else (radius, radius, radius * squash)
    obj.location = Vector(center)
    for poly in mesh.polygons:
        poly.use_smooth = True
    mesh.materials.append(mat)
    return obj


def crag(name, center, size, mat, rng, flat_top=.55):
    """An angular rock: a faceted icosphere jittered hard, sat flat on the ground with a
    tabular top (bedded stone, not a pebble), shaded flat so its facets catch the sun."""
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=2, radius=1.0)
    obj = bpy.context.active_object
    obj.name = name
    mesh = obj.data
    for v in mesh.vertices:
        n = v.co.normalized()
        co = n * (1 + rng.uniform(-.22, .22))
        if co.z > flat_top:
            co.z = flat_top + (co.z - flat_top) * .25
        co.z = max(co.z, -.15)
        v.co = co
    obj.scale = size
    obj.rotation_euler = (rng.uniform(-.12, .12), rng.uniform(-.12, .12),
                          rng.uniform(0, math.tau))
    obj.location = Vector(center)
    for poly in mesh.polygons:
        poly.use_smooth = False
    mesh.materials.append(mat)
    return obj


def cylinder(name, a, b, r0, r1, mat, sides=7):
    a, b = Vector(a), Vector(b)
    axis = b - a
    length = axis.length
    bpy.ops.mesh.primitive_cone_add(vertices=sides, radius1=r0, radius2=r1, depth=length)
    obj = bpy.context.active_object
    obj.name = name
    obj.location = (a + b) / 2
    obj.rotation_euler = axis.to_track_quat('Z', 'Y').to_euler()
    for poly in obj.data.polygons:
        poly.use_smooth = True
    obj.data.materials.append(mat)
    return obj


def box(name, center, size, mat, bevel=0.0):
    bpy.ops.mesh.primitive_cube_add(size=1.0)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = size
    obj.location = Vector(center)
    obj.data.materials.append(mat)
    if bevel > 0:
        mod = obj.modifiers.new("Bevel", 'BEVEL')
        mod.width = bevel
        mod.segments = 1
    return obj


def leafy(obj, size=3.0, strength=.22, subdiv=1, local=False):
    """Breaks a smooth clump into tufts of leaves: a fine displacement by a cloud texture."""
    if subdiv:
        sub = obj.modifiers.new("Subdivide", 'SUBSURF')
        sub.levels = sub.render_levels = subdiv
    tex = bpy.data.textures.get("Leaf tufts %.1f" % size)
    if tex is None:
        tex = bpy.data.textures.new("Leaf tufts %.1f" % size, 'VORONOI')
        tex.noise_scale = size
        tex.distance_metric = 'DISTANCE'
    mod = obj.modifiers.new("Tufts", 'DISPLACE')
    mod.texture = tex
    mod.texture_coords = 'LOCAL' if local else 'GLOBAL'
    mod.strength = strength * max(obj.scale) / max(obj.scale[0], 1e-3) * 4.0
    mod.mid_level = .6
    return obj


def shadow_catcher(name, center, size):
    """A ground plane that keeps only the shadows cast on it (alpha in the bake)."""
    bpy.ops.mesh.primitive_plane_add(size=1.0)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = (size[0], size[1], 1)
    obj.location = Vector(center)
    obj.is_shadow_catcher = True
    return obj


def bake_with_shadows(scene, sheet, path, catchers, shadow=.6, floor=.14):
    """Renders the sheet twice - without and with the shadow catchers - and keeps the shadow
    only where it falls past the objects, so the plane's faint ambient tint never shows."""
    import numpy as np
    for obj in catchers:
        obj.hide_render = True
    bare = str(path) + ".bare.png"
    sheet.render(scene, bare)
    for obj in catchers:
        obj.hide_render = False
    caught = str(path) + ".shadow.png"
    sheet.render(scene, caught)
    a = _pixels(bare)
    b = _pixels(caught)
    shade = np.clip((b[..., 3] - a[..., 3] - floor) / (1 - floor), 0, 1) * shadow
    # A shadow reaching a cell's border fades out instead of ending in a cut.
    h, w = shade.shape
    cw, ch = sheet.cell_w * SCALE, sheet.cell_h * SCALE
    cx = np.arange(w) % cw
    cy = np.arange(h) % ch
    fade_x = np.clip(np.minimum(cx, cw - 1 - cx) / 28.0, 0, 1)
    fade_y = np.clip(np.minimum(cy, ch - 1 - cy) / 28.0, 0, 1)
    shade *= fade_y[:, None] * fade_x[None, :]
    alpha = a[..., 3] + shade * (1 - a[..., 3])
    rgb = a[..., :3] * a[..., 3:4] / np.maximum(alpha[..., None], 1e-6)
    out = np.dstack([rgb, alpha])
    _save(out, str(path))
    import os
    os.remove(bare)
    os.remove(caught)


def _pixels(path):
    import numpy as np
    image = bpy.data.images.load(path)
    w, h = image.size
    data = np.array(image.pixels[:], dtype=np.float32).reshape(h, w, 4)
    bpy.data.images.remove(image)
    return data


def _save(data, path):
    h, w = data.shape[:2]
    image = bpy.data.images.new("out", w, h, alpha=True)
    image.pixels.foreach_set(data.astype("float32").ravel())
    image.filepath_raw = path
    image.file_format = 'PNG'
    image.save()
    bpy.data.images.remove(image)
