"""Stocky Black Day proportions laid over the shared infantry v2 rig.

Recipes and pose hooks keep working in the original metre space (`Rig.goal`).
Geometry is mapped bone by bone to a shorter, broader skeleton when it is
attached, and every pose is retargeted when it is applied: feet stay planted,
the carried weapon keeps its direction and both hands stay on it.
"""

from dataclasses import dataclass, field
from math import radians

import bpy
from mathutils import Matrix, Quaternion, Vector as V

SIDES = ("R", "L")
SIGN = {"R": -1.0, "L": 1.0}


@dataclass
class Build:
    """One soldier's physique and stance; lengths in metres, the rest are factors."""

    hip: float = 0.745
    knee: float = 0.425
    foot: tuple = (1.28, 1.12, 1.15)
    waist: float = 0.865
    pelvis: tuple = (1.30, 1.42, 1.0)
    chest: tuple = (1.27, 1.40, 0.97)
    shoulder_x: float = 0.252
    shoulder_drop: float = 0.052
    slope: float = 0.060
    head: tuple = (1.27, 1.27, 1.24)
    thigh: float = 1.30
    shin: float = 1.36
    arm: float = 1.24
    hand: float = 1.32
    prop: dict = field(default_factory=lambda: {"R": (1.0, 1.0, 1.0), "L": (1.0, 1.0, 1.0)})
    # Stance: rear foot of the weapon side, forward foot of the other one.
    stagger: tuple = (0.105, -0.125)
    crouch: float = 0.018
    lean: float = 0.075
    twist: float = -0.16
    reach: tuple = (-0.030, -0.075, 0.0)
    stance: float = 0.88
    stride: float = 1.45
    # carry(action, col, variant) -> Hold or None: weapon poses authored for this body.
    carry: object = None


@dataclass
class Hold:
    """Main hand from its shoulder (outward, forward, up), weapon axis, second grip."""

    hand: tuple
    axis: tuple
    roll: float = 0.0
    second: float | None = None
    free: tuple | None = None

    def mix(self, other, k):
        def m(a, b):
            return tuple(x * k + y * (1 - k) for x, y in zip(a, b))

        free = m(self.free, other.free) if self.free and other.free else self.free
        roll = self.roll * k + other.roll * (1 - k)
        return Hold(m(self.hand, other.hand), m(self.axis, other.axis), roll, self.second if k > 0.5 else other.second, free)


def smooth(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


def new_rest(core, b):
    old, out = core.REST, {}
    head = V((0, 0, old["spine"][1].z - old["spine"][0].z)) * b.chest[2]
    neck = V((0, 0, b.waist)) + head
    out["pelvis"] = (V((0, 0, b.hip - 0.022)), V((0, 0, b.waist)))
    out["spine"] = (V((0, 0, b.waist)), neck)
    out["head"] = (neck, neck + (old["head"][1] - old["head"][0]) * b.head[2])
    for s in SIDES:
        d = SIGN[s]
        ankle = V((d * 0.168, 0, old["foot." + s][0].z * b.foot[2]))
        hip, knee = V((d * 0.128, 0, b.hip)), V((d * 0.150, -0.050, b.knee))
        toe = old["foot." + s][1] - old["foot." + s][0]
        out["thigh." + s] = (hip, knee)
        out["shin." + s] = (knee, ankle)
        out["foot." + s] = (ankle, ankle + V([toe[i] * b.foot[i] for i in range(3)]))
        a, e, _ = old["upper_arm." + s]
        w = old["forearm." + s][1]
        top = (a.z - old["spine"][0].z) * b.chest[2] + b.waist - b.shoulder_drop
        shoulder = V((d * b.shoulder_x, 0, top))
        out["upper_arm." + s] = (shoulder, shoulder + (e - a))
        out["forearm." + s] = (shoulder + (e - a), shoulder + (w - a))
        wrist = shoulder + (w - a)
        out["hand." + s] = (wrist, wrist + (old["hand." + s][1] - w) * b.hand)
        grip = wrist + (old["prop." + s][0] - w) * b.hand
        out["prop." + s] = (grip, grip + V((0, 0, 0.18)))
    return out


def scale(x, y, z):
    return Matrix.Diagonal((x, y, z, 1.0))


def maps(core, b, new):
    """Bind-space map old body part -> new body part, one affine per bone."""
    out = {}
    for name, (a, e, _) in core.REST.items():
        na, ne = new[name]
        part = name.split(".")[0]
        if part in ("thigh", "shin", "upper_arm", "forearm"):
            r = {"thigh": b.thigh, "shin": b.shin}.get(part, b.arm)
            up = (e - a).to_track_quat("Z", "Y").to_matrix().to_4x4()
            turn = (e - a).rotation_difference(ne - na).to_matrix().to_4x4()
            k = (ne - na).length / (e - a).length
            m = turn @ up @ scale(r, r, k) @ up.inverted()
        elif part == "foot":
            m = scale(*b.foot)
        elif part == "hand":
            m = scale(b.hand, b.hand, b.hand)
        elif part == "prop":
            m = scale(*b.prop[name[-1]])
        elif part == "pelvis":
            k = (ne - na).length / (e - a).length
            m = scale(b.pelvis[0], b.pelvis[1], k * b.pelvis[2])
        else:
            m = scale(*getattr(b, "chest" if part == "spine" else "head"))
        out[name] = Matrix.Translation(na) @ m @ Matrix.Translation(-a)
    return out


def install(core, build):
    """Patch the imported `infantry_rig` module so each new Rig is stocky."""
    Rig = core.Rig
    if getattr(Rig, "heroic", None):
        raise RuntimeError("one build per Blender run")
    Rig.heroic = build
    rest = new_rest(core, build)
    skin = maps(core, build, rest)
    init = Rig.__init__

    def __init__(self, name="BD_Infantry"):
        init(self, name)
        self.bind2 = None

    def settle(self):
        """Recipes read joints from the armature, so it turns stocky only once they are done."""
        bpy.context.view_layer.objects.active = self.object
        bpy.ops.object.mode_set(mode="EDIT")
        for n, (a, e) in rest.items():
            bone = self.object.data.edit_bones[n]
            bone.head, bone.tail = a, e
        bpy.ops.object.mode_set(mode="OBJECT")
        self.bind2 = {b.name: b.matrix_local.copy() for b in self.object.data.bones}
        self.goal2 = dict(self.bind2)
        for obj in self.owns:
            if obj.parent_type == "BONE":
                socket(self, obj, obj.parent_bone)

    def socket(self, obj, bone):
        length = self.object.data.bones[bone].length
        parent = self.object.matrix_world @ self.bind2[bone] @ Matrix.Translation((0, length, 0))
        obj.matrix_parent_inverse = parent.inverted() @ skin[bone]

    def slope(obj):
        """Rounded deltoid line: the outer shoulder falls away from the neck."""
        if obj.type != "MESH":
            return
        if obj.data.users > 1:
            obj.data = obj.data.copy()
        basis = obj.matrix_basis.copy()
        back = basis.inverted()
        for v in obj.data.vertices:
            p = basis @ v.co
            t = smooth((abs(p.x) - 0.060) / 0.150) * smooth((p.z - 1.30) / 0.15)
            if t:
                p.z -= build.slope * t
                v.co = back @ p

    def attach(self, obj, bone, part=None):
        before = obj.matrix_world.copy() if obj.parent else obj.matrix_basis.copy()
        if bone == "spine":
            slope(obj)
        obj.parent = self.object
        obj.parent_type, obj.parent_bone = "BONE", bone
        if self.bind2:
            socket(self, obj, bone)
        obj.matrix_basis = before
        self.owns.append(obj)
        if part:
            obj["body_part"] = part
            self.base_geom[part].append(obj)
        return obj

    weighted = Rig.add_weighted_mesh

    def add_weighted_mesh(self, obj, weights):
        basis = obj.matrix_basis.copy()
        back = basis.inverted()
        total, moved = {}, {}
        for bone, entries in weights.items():
            for i, w in entries.items():
                p = skin[bone] @ (basis @ obj.data.vertices[i].co)
                moved[i] = moved.get(i, V((0, 0, 0))) + p * w
                total[i] = total.get(i, 0.0) + w
        for i, p in moved.items():
            if total[i] > 1e-6:
                obj.data.vertices[i].co = back @ (p / total[i])
        return weighted(self, obj, weights)

    def turned(name, at, q):
        return Matrix.Translation(at) @ q.to_matrix().to_4x4() @ Matrix.Translation(-rest[name][0])

    def retarget(self):
        old = {n: self.delta(n) for n in self.goal}
        q = {n: m.to_quaternion() for n, m in old.items()}
        act, new = self.action, {}
        planted = act not in ("walk", "climb", "death")
        if act in ("idle", "reload", "hit", "walk"):
            k = 0.45 if act == "walk" else 1.0
            sway = Quaternion((0, 0, 1), build.twist * k) @ Quaternion((1, 0, 0), build.lean * k)
            q["spine"] = q["spine"] @ sway
        hip = self.goal["pelvis"].translation.copy()
        if act == "death":
            hip.z *= rest["pelvis"][0].z / core.REST["pelvis"][0].z
        else:
            hip.z = rest["pelvis"][0].z + (hip.z - 0.897) * 0.8 - build.crouch
        new["pelvis"] = turned("pelvis", hip, q["pelvis"])
        new["spine"] = turned("spine", new["pelvis"] @ rest["spine"][0], q["spine"])
        new["head"] = turned("head", new["spine"] @ rest["head"][0], q["head"])

        def limb(name, a, b):
            d = rest[name][1] - rest[name][0]
            new[name] = turned(name, a, d.rotation_difference(b - a))

        for s in SIDES:
            t, n, f = "thigh." + s, "shin." + s, "foot." + s
            root = new["pelvis"] @ rest[t][0]
            if act == "death":
                new[t] = turned(t, root, q[t])
                new[n] = turned(n, new[t] @ rest[n][0], q[n])
                new[f] = turned(f, new[n] @ rest[f][0], q[f])
                continue
            a = self.goal[f].translation.copy()
            a.x *= build.stance
            a.z = rest[f][0].z + (a.z - core.REST[f][0].z) * 0.86
            if act == "walk":
                a.y *= build.stride
            if planted:
                a.y += build.stagger[0 if s == self.hand else 1]
            lengths = [(rest[x][1] - rest[x][0]).length for x in (t, n)]
            knee, a = core.ik(root, a, root + V((SIGN[s] * 0.09, -0.5, -0.30)), *lengths)
            limb(t, root, knee)
            limb(n, knee, a)
            new[f] = turned(f, a, q[f])

        # Arms. The hand keeps its old offset from the shoulder, a little further out.
        grip_new = {s: rest["prop." + s][0] - rest["hand." + s][0] for s in SIDES}
        grip_old = {s: core.REST["prop." + s][0] - core.REST["hand." + s][0] for s in SIDES}
        lengths = [(rest[x + ".R"][1] - rest[x + ".R"][0]).length for x in ("upper_arm", "forearm")]
        shoulder = {s: new["spine"] @ rest["upper_arm." + s][0] for s in SIDES}
        hold, wrist = {}, {}
        for s in SIDES:
            w = self.goal["hand." + s].translation
            hold[s] = w + q["hand." + s] @ grip_old[s]
            rel = w - old["spine"] @ core.REST["upper_arm." + s][0]
            out = V((SIGN[s] * -build.reach[0], build.reach[1], build.reach[2]))
            if act in ("climb", "death"):
                out = V((0, 0, 0))
            wrist[s] = shoulder[s] + rel + out

        held = build.carry(act, self.col, self.variant) if build.carry else None
        main = self.hand
        other = "L" if main == "R" else "R"

        def outward(s, v):
            return shoulder[s] + V((SIGN[s] * v[0], -v[1], v[2]))

        if held:
            axis = V((SIGN[main] * held.axis[0], -held.axis[1], held.axis[2])).normalized()
            turn = V((0, 0, 1)).rotation_difference(axis) @ Quaternion((0, 0, 1), held.roll)
            q["prop." + main] = q["hand." + main] = turn
            wrist[main] = outward(main, held.hand)
            if held.free and held.second is None:
                wrist[other] = outward(other, held.free)
                q["hand." + other] = Quaternion((1, 0, 0), radians(-35))

        def carried(s):
            if held and s == main:
                return True
            return (self.goal["prop." + s].translation - hold[s]).length < 0.04

        def on_prop(p):
            """Old world point -> new offset from the main grip, following the weapon."""
            m = "prop." + main
            local = old[m].inverted() @ p - core.REST[m][0]
            k = build.prop[main]
            return q[m] @ V([local[i] * k[i] for i in range(3)])

        both = False
        if self.mounts[main] and carried(main) and act != "climb" and not self.left_is_shield:
            local = old["prop." + main].inverted() @ hold[other] - core.REST["prop." + main][0]
            both = V((local.x, local.y)).length < 0.10 and -0.8 < local.z < 1.1
            if self.profile == "bow":
                both = act == "ready" or (act == "reload" and self.col >= 3)
            elif not self.off_grip and self.profile in ("sword", "short", "club"):
                both = False
        if held:
            both = held.second is not None
            if both:
                q["hand." + other] = q["hand." + main]
        if both:
            h1, h2 = (q["hand." + s] @ grip_new[s] for s in (main, other))
            span = q["prop." + main] @ V((0, 0, held.second)) if held else on_prop(hold[other])
            p = wrist[main] + h1
            limit = sum(lengths) - 0.006
            for _ in range(60):
                for c, off in ((shoulder[main], -h1), (shoulder[other], span - h2)):
                    d = p + off - c
                    if d.length > limit:
                        p = c + d.normalized() * limit - off
            wrist[main], wrist[other] = p - h1, p + span - h2
        for s in SIDES:
            u, f, h = "upper_arm." + s, "forearm." + s, "hand." + s
            pole = shoulder[s] + (self.goal[f].translation - old["spine"] @ core.REST[u][0])
            elbow, w = core.ik(shoulder[s], wrist[s], pole, *lengths)
            limb(u, shoulder[s], elbow)
            limb(f, elbow, w)
            new[h] = turned(h, w, q[h])
            self.wrist_errors["heroic." + s] = (w - wrist[s]).length
        for s in SIDES:
            n = "prop." + s
            if carried(s):
                at = new["hand." + s] @ rest[n][0]
            elif self.profile == "bow" and s != main and act in ("ready", "reload"):
                at = new["hand." + s] @ rest[n][0]
            else:
                body = "pelvis" if self.profile in ("sword", "club", "short") and s == main else "spine"
                at = new[body] @ skin[body] @ old[body].inverted() @ self.goal[n].translation
            new[n] = turned(n, at, q[n])
        self.goal2 = {n: new[n] @ self.bind2[n] for n in new}

    def apply(self):
        if not self.bind2:
            return
        retarget(self)
        for bone in self.object.pose.bones:
            n, p = bone.name, bone.parent
            if p is None:
                bone.matrix_basis = self.bind2[n].inverted() @ self.goal2[n]
            else:
                local = self.bind2[p.name].inverted() @ self.bind2[n]
                bone.matrix_basis = local.inverted() @ self.goal2[p.name].inverted() @ self.goal2[n]
        bpy.context.view_layer.update()

    Rig.__init__, Rig.attach, Rig.apply = __init__, attach, apply
    Rig.add_weighted_mesh, Rig.settle = add_weighted_mesh, settle


def retone(rig, steel=0.62, cloth=1.75, trim=1.35, leather=1.0, grain=0.35, mottle=0.45):
    """Separate the big value masses: dark steel, light dyed cloth, warm leather."""
    seen = set()
    for obj in rig.owns:
        for mat in obj.data.materials:
            if mat is None or mat.name in seen:
                continue
            seen.add(mat.name)
            nodes, link = mat.node_tree.nodes, mat.node_tree.links
            p = next((n for n in nodes if n.type == "BSDF_PRINCIPLED"), None)
            if p is None:
                continue
            metal = p.inputs["Metallic"].default_value > 0.3
            value, sat = mat.get("tone", leather), 1.12
            if mat.get("team_r"):
                value, sat = cloth, 0.35
            elif mat.get("team_g"):
                value, sat = trim, 0.8
            elif metal and "brass" not in mat.name.lower() and "bronze" not in mat.name.lower():
                value, sat = steel * (1.45 if "mail" in mat.name.lower() else 1.0), 0.9
                # Mostly diffuse iron: a mirror shows only the black of the empty studio.
                p.inputs["Metallic"].default_value = min(0.35, p.inputs["Metallic"].default_value)
                p.inputs["Roughness"].default_value = max(0.30, p.inputs["Roughness"].default_value * 0.80)
            socket = p.inputs["Base Color"]
            tone = nodes.new("ShaderNodeHueSaturation")
            tone.inputs["Value"].default_value = value
            tone.inputs["Saturation"].default_value = sat
            if socket.is_linked:
                link.new(socket.links[0].from_socket, tone.inputs["Color"])
            else:
                tone.inputs["Color"].default_value = socket.default_value
            link.new(tone.outputs[0], socket)
            for n in nodes:
                if n.type == "VALTORGB" and "mail" not in mat.name.lower():
                    # Mottling was as strong as the light: at 0.49 it turned into noise.
                    stops = n.color_ramp.elements
                    mean = [sum(e.color[i] for e in stops) / len(stops) for i in range(3)]
                    for e in stops:
                        e.color = (*(mean[i] + (e.color[i] - mean[i]) * mottle for i in range(3)), 1)
                if n.type == "BUMP":
                    n.inputs["Strength"].default_value *= grain
