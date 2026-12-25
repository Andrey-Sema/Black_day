"""Original Blender shader recipes. No images or third-party character assets."""
import bpy
from math import pi


def rgb(h):
    def linear(x):
        return x / 12.92 if x < .04045 else ((x + .055) / 1.055) ** 2.4
    return tuple(linear(int(h[i:i+2], 16) / 255) for i in (0, 2, 4)) + (1,)


def material(name, colors, roughness=.7, metal=0, grain=28, bump=.10, kind="plain", mask=0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.diffuse_color = rgb(colors[1])
    m["team_channel"] = mask
    m["team_r"] = float(mask == 1)
    m["team_g"] = float(mask == 2)
    nd, li = m.node_tree.nodes, m.node_tree.links
    p = nd.get("Principled BSDF")
    p.inputs["Roughness"].default_value = roughness
    p.inputs["Metallic"].default_value = metal
    p.inputs["Specular IOR Level"].default_value = .36
    coord = nd.new("ShaderNodeTexCoord")
    noise = nd.new("ShaderNodeTexNoise")
    li.new(coord.outputs["Object"], noise.inputs["Vector"])
    noise.inputs["Scale"].default_value = grain
    noise.inputs["Detail"].default_value = 3.2
    noise.inputs["Roughness"].default_value = .70
    ramp = nd.new("ShaderNodeValToRGB")
    li.new(noise.outputs["Fac"], ramp.inputs[0])
    ramp.color_ramp.elements[0].position = .18
    ramp.color_ramp.elements[0].color = rgb(colors[0])
    ramp.color_ramp.elements[1].position = .82
    ramp.color_ramp.elements[1].color = rgb(colors[2])
    ramp.color_ramp.elements.new(.52).color = rgb(colors[1])
    li.new(ramp.outputs["Color"], p.inputs["Base Color"])
    h = noise.outputs["Fac"]
    if kind == "cloth":
        p.inputs["Sheen Weight"].default_value = .22
        fine = nd.new("ShaderNodeTexNoise")
        fine.inputs["Scale"].default_value = 510
        fine.inputs["Detail"].default_value = 1.3
        li.new(coord.outputs["Object"], fine.inputs["Vector"])
        h = fine.outputs["Fac"]
    if kind == "wood":
        stretch = nd.new("ShaderNodeVectorMath")
        stretch.operation = "MULTIPLY"
        stretch.inputs[1].default_value = (4.0, 4.0, .16)
        li.new(coord.outputs["Object"], stretch.inputs[0])
        li.new(stretch.outputs[0], noise.inputs["Vector"])
    if kind == "steel":
        stretch = nd.new("ShaderNodeVectorMath")
        stretch.operation = "MULTIPLY"
        stretch.inputs[1].default_value = (2.0, 1.0, .18)
        finer = nd.new("ShaderNodeTexNoise")
        finer.inputs["Scale"].default_value = 130
        finer.inputs["Detail"].default_value = 1.5
        li.new(coord.outputs["Object"], stretch.inputs[0])
        li.new(stretch.outputs[0], finer.inputs["Vector"])
        h = finer.outputs["Fac"]
        p.inputs["Coat Weight"].default_value = .08
    if kind == "mail":
        def calc(op, a, b=None):
            n = nd.new("ShaderNodeMath")
            n.operation = op
            for i, v in enumerate((a, b)):
                if v is None:
                    continue
                if isinstance(v, (float, int)):
                    n.inputs[i].default_value = v
                else:
                    li.new(v, n.inputs[i])
            return n.outputs[0]

        uv = nd.new("ShaderNodeSeparateXYZ")
        li.new(coord.outputs["UV"], uv.inputs[0])
        xx = calc("MULTIPLY", uv.outputs["X"], 50)
        yy = calc("MULTIPLY", uv.outputs["Y"], 26)
        stagger = calc("MULTIPLY", calc("MODULO", calc("FLOOR", yy), 2), .5)
        x = calc("MULTIPLY", calc("SUBTRACT", calc("FRACT", calc("ADD", xx, stagger)), .5), .91)
        y = calc("MULTIPLY", calc("SUBTRACT", calc("FRACT", yy), .5), 1.21)
        r = calc("SQRT", calc("ADD", calc("MULTIPLY", x, x), calc("MULTIPLY", y, y)))
        link = calc("MAXIMUM", 0, calc("SUBTRACT", 1, calc("MULTIPLY", calc("ABSOLUTE", calc("SUBTRACT", r, .34)), 8)))
        tint = nd.new("ShaderNodeMixRGB")
        tint.inputs[1].default_value = rgb("201f20")
        li.new(link, tint.inputs[0]); li.new(ramp.outputs["Color"], tint.inputs[2])
        li.new(tint.outputs["Color"], p.inputs["Base Color"])
        h = link
    relief = nd.new("ShaderNodeBump")
    relief.inputs["Strength"].default_value = bump
    relief.inputs["Distance"].default_value = .013 if kind != "mail" else .009
    li.new(h, relief.inputs["Height"])
    li.new(relief.outputs[0], p.inputs["Normal"])
    return m


def library():
    return {
        "linen": material("Calico · cross-woven flax", ("7d725f","a89d84","c9bea5"), .88, 0, 31, .12, "cloth"),
        "seam_linen": material("Basting · soft shadow in raw linen", ("615647","7c705d","958572"), .89, 0, 42, .18, "cloth"),
        "navy": material("Erenwald · slate wool", ("2b3748","415671","546a83"), .85, 0, 21, .14, "cloth", 1),
        "navy_dark": material("Erenwald · overdyed boot-blue wool", ("222b36","35465d","4b5c70"), .86, 0, 23, .14, "cloth", 1),
        "edging": material("Erenwald · undyed wool tablet braid", ("766448","a28d69","c7b690"), .79, 0, 51, .21, "cloth", 2),
        "pants": material("Boot-grey broadcloth", ("34332b","49483f","5b584e"), .90, 0, 24, .16, "cloth"),
        "felt": material("Umber felt", ("3b322a","514034","69523e"), .89, 0, 31, .13, "cloth"),
        "hood": material("Brown cloak wool", ("443226","624630","805f44"), .90, 0, 29, .15, "cloth"),
        "ochre": material("Patched working jerkin", ("604930","826344","a17d58"), .9, 0, 29, .16, "cloth"),
        "bronze": material("Rivets · worn brass", ("3c2f22","806341","baa77c"), .43, .68, 64, .14, "steel"),
        "steel": material("Konrad steel · grey forged plate", ("61625d","858882","a7a79b"), .47, .60, 51, .06, "steel"),
        "edge": material("Fresh steel · burnished bevels", ("5e605d","a6abab","d4d4c5"), .37, .64, 73, .05, "steel"),
        "iron": material("Hammered oiled iron", ("282a25","57574c","84847a"), .54, .59, 39, .17, "steel"),
        "mail": material("Konrad steel · alternating iron mail", ("525754","828980","bcc1b2"), .42, .62, 29, .51, "mail"),
        "leather": material("Dark oxhide · grease and cracked grain", ("39291e","59412e","785c43"), .78, 0, 44, .23),
        "boot_black": material("Armor boot · blackened leather", ("241e18","423931","70634e"), .72, 0, 55, .14),
        "leather_worn": material("Buff leather · worn edges", ("483323","8a6240","b58b58"), .72, 0, 48, .17),
        "wood": material("Oiled elm · long grain", ("332619","715038","ab8051"), .72, 0, 33, .19, "wood"),
        "sapwood": material("Ash spear shaft · planed sapwood", ("6b5739","a38658","c3ad7e"), .69, 0, 33, .12, "wood"),
        "bone": material("Oiled ash haft", ("4a3c27","8b6b42","c0a373"), .63, 0, 34, .18, "wood"),
        "skin": material("Skin · weathered, no faction tint", ("865137","ae7352","d4a181"), .68, 0, 32, .10),
        "skin_brown": material("Skin · weathered deep tone", ("573721","946246","c08561"), .68, 0, 40, .10),
        "lip": material("Skin · lips and creases", ("572f2b","935044","a56352"), .73, 0, 48, .06),
        "hair": material("Hair · warm dark", ("171413","372721","5c422f"), .83, 0, 115, .18, "wood"),
        "ivory": material("Eye · light reduced for sprite", ("67594c","a49983","d4bc94"), .66, 0, 0.0, 0),
        "ink": material("Eye · dark", ("151a1d","272827","3a3d39"), .46, 0, 0.0, 0),
    }
