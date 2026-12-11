"""The bake: env_kit's battle camera and afternoon light (the walls and the countryside kit
use the same), the painter's ink line and the sheet render with baked ground shadows.

    stage = Stage(columns, rows, cell_w, cell_h, foot)    # world px, like env_kit.Sheet
    for i, build in enumerate(builds):
        b = bd.build.Builder(seed=i, offset=stage.cell(i))
        build(b, materials)
        b.finish(stage.inked, soft=stage.soft)
    stage.bake(path)                                       # PNG, 4 px per world px
"""
import math
import sys
from pathlib import Path

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import env_kit as K  # noqa: E402  (tools/art, run outside a package by Blender)

DENSITY = 4  # render px per world px: the painted citadel sprites are drawn at ~4.4


class Stage:
    def __init__(self, columns, rows, cell_w, cell_h, foot, density=DENSITY, samples=48):
        K.SCALE = density
        self.scene = K.reset()
        self.sheet = K.Sheet(columns, rows, cell_w, cell_h, foot)
        self.samples = samples
        self.catchers = []
        self.inked = bpy.data.collections.new("inked")
        self.scene.collection.children.link(self.inked)
        self.soft = bpy.data.collections.new("soft")
        self.scene.collection.children.link(self.soft)
        self.quiet = bpy.data.collections.new("quiet")
        self.scene.collection.children.link(self.quiet)

    def cell(self, index):
        """Moves to cell `index`, lays its ground shadow catcher, returns the builder offset."""
        sheet = self.sheet.cell(index)
        south = -sheet.foot / K.DEPTH * .95
        north = (sheet.cell_h - sheet.foot) / K.DEPTH * .95
        self.catchers.append(sheet.place(K.shadow_catcher(
            "ground", (0, (south + north) / 2, 0), (sheet.cell_w * .98, north - south))))
        return sheet.offset.copy()

    def bake(self, path, ink=True, shadow=.6):
        self.sheet.camera_and_light(self.scene, samples=self.samples)
        if ink:
            self.ink()
        K.bake_with_shadows(self.scene, self.sheet, Path(path), self.catchers, shadow=shadow)

    def ink(self, thickness=1.7, color=(.11, .07, .04), alpha=.85):
        """Freestyle lines on the outline and where materials meet (beam on plaster, frame on
        an opening, roof on wall): the painter's dark accent. Not on every stone or slate: the
        joints are shaded by the materials' cavity term. Only objects in `inked` get lines; straw
        and hay (`soft`) none: a line on every bundle makes thatch read as boards."""
        scene = self.scene
        scene.render.use_freestyle = True
        scene.render.line_thickness_mode = 'ABSOLUTE'
        layer = scene.view_layers[0]
        layer.use_freestyle = True
        settings = layer.freestyle_settings
        settings.crease_angle = math.radians(120)
        style = bpy.data.linestyles.new("ink")
        style.color = color
        style.alpha = alpha
        style.thickness = thickness * self.sheet_density() / DENSITY
        style.chaining = 'PLAIN'
        # A new view layer already holds one lineset (without a style): reuse it.
        lineset = settings.linesets[0] if settings.linesets else settings.linesets.new("ink")
        lineset.select_by_collection = True
        lineset.collection = self.inked
        lineset.select_silhouette = True
        lineset.select_border = True
        lineset.select_crease = False
        lineset.select_material_boundary = True
        lineset.select_external_contour = True
        lineset.linestyle = style
        if self.quiet.objects:
            # Masonry laid block by block: its outer contour only.
            outline = settings.linesets.new("contour")
            outline.select_by_collection = True
            outline.collection = self.quiet
            outline.select_silhouette = False
            outline.select_border = False
            outline.select_crease = False
            outline.select_material_boundary = False
            outline.select_external_contour = True
            outline.linestyle = style

    def holdout(self, obj):
        """Makes `obj` cut the picture where it stands in front (a wall the game draws
        itself): a holdout material, so it also hides the ink behind it, and no shadow."""
        mat = bpy.data.materials.get("holdout")
        if mat is None:
            mat = bpy.data.materials.new("holdout")
            mat.use_nodes = True
            nodes = mat.node_tree.nodes
            nodes.remove(nodes.get("Principled BSDF"))
            cut = nodes.new("ShaderNodeHoldout")
            mat.node_tree.links.new(cut.outputs[0], nodes.get("Material Output").inputs[0])
        obj.data.materials.append(mat)
        obj.visible_shadow = False
        return obj

    def sheet_density(self):
        return K.SCALE
