"""Skeleton and movement. A pose is a dict of numbers; joints come out as points and frames."""

from math import cos, pi, radians, sin, tau

from mathutils import Matrix, Vector as V

SIDES = {"R": -1.0, "L": 1.0}
HIP, WAIST, SHOULDER, NECK = 0.63, 0.19, (0.285, 0.395), 0.485
UPPER, FORE, PALM = 0.25, 0.23, 0.055
THIGH, SHIN, ANKLE = 0.30, 0.29, 0.085
FADE = (1.0, 0.86, 0.62, 0.38, 0.16, 0.0)


def mix(a, b, k):
    """k = 1 gives a, k = 0 gives b; keys that only one side has are kept."""
    if isinstance(a, dict):
        return {n: mix(a[n], b[n], k) if n in a and n in b else a.get(n, b.get(n)) for n in {**b, **a}}
    if isinstance(a, tuple):
        return tuple(mix(x, y, k) for x, y in zip(a, b))
    if isinstance(a, (int, float)) and not isinstance(a, bool) and b is not None:
        return a * k + b * (1 - k)
    return a if k > 0.5 else b


def turn(yaw=0.0, pitch=0.0, roll=0.0):
    r = Matrix.Rotation
    return r(radians(yaw), 4, "Z") @ r(radians(pitch), 4, "X") @ r(radians(roll), 4, "Y")


def ik(root, goal, pole, a, b):
    d = goal - root
    n = max(1e-4, min(d.length, (a + b) * 0.995))
    d = d.normalized()
    x = (a * a - b * b + n * n) / (2 * n)
    h = max(0.0, a * a - x * x) ** 0.5
    out = pole - d * pole.dot(d)
    return root + d * x + out.normalized() * h, root + d * n


def frame(at, z, y):
    """Matrix at a point with the Z axis along z and the Y axis as close to y as possible."""
    z = z.normalized()
    y = y - z * y.dot(z)
    y = y.normalized() if y.length > 1e-4 else z.orthogonal().normalized()
    x = y.cross(z)
    m = Matrix((x, y, z)).transposed().to_4x4()
    m.translation = at
    return m


def both_reach(grip, along, near, far, chest):
    """Move a two-handed weapon the least that lets both arms hold it in front of the breastplate."""
    ahead, middle = chest.to_3x3() @ V((0, -1, 0)), chest.translation
    span = (UPPER + FORE + PALM) * 0.985
    for _ in range(80):
        for shoulder, offset in ((near, V((0, 0, 0))), (far, along)):
            short = 0.29 - (grip + offset - middle).dot(ahead)
            if short > 0:
                grip = grip + ahead * short
            d = grip + offset - shoulder
            if d.length > span:
                grip = shoulder + d * (span / d.length) - offset
    return grip


def solve(p, main="R"):
    """Pose -> joints. World offsets are written (outward, forward, up)."""
    j = {}
    pelvis = Matrix.Translation((p.get("x", 0), -p["y"], HIP + p["z"])) @ turn(*p["hips"])
    chest = pelvis @ Matrix.Translation((0, 0, WAIST)) @ turn(*p["chest"])
    head = chest @ Matrix.Translation((0, 0, NECK)) @ turn(*p["head"])
    j.update(pelvis=pelvis, chest=chest, head=head)
    # Helmets sit high and tipped back: the camera looks down and would lose the face.
    j["helm"] = head @ Matrix.Translation((0, 0.020, 0.036)) @ turn(0, -7, 0)
    level = chest @ V((0, 0.01, SHOULDER[1]))
    reach = {s: level + V((d * SHOULDER[0], 0, 0)) for s, d in SIDES.items()}
    for s, d in SIDES.items():
        out, fwd, up, pitch = p["foot" + s]
        ankle = V((d * out, -fwd, ANKLE + up))
        hip = pelvis @ V((d * 0.105, 0, 0))
        knee, ankle = ik(hip, ankle, V((d * p.get("knees", 0.25), -1, 0.1)), THIGH, SHIN)
        j["hip" + s], j["knee" + s], j["ankle" + s] = hip, knee, ankle
        j["foot" + s] = Matrix.Translation(ankle) @ turn(d * p.get("toes", 0.0), pitch)
        j["shoulder" + s] = chest @ V((d * SHOULDER[0], 0.01, SHOULDER[1]))

    def world(s, v):
        return V((SIDES[s] * v[0], -v[1], v[2]))

    def arm(s, grip, pole=(0.55, -0.45, -0.75)):
        top = j["shoulder" + s]
        elbow, grip = ik(top, grip, world(s, pole), UPPER, FORE + PALM)
        j["elbow" + s], j["grip" + s] = elbow, grip
        j["wrist" + s] = grip - (grip - elbow).normalized() * PALM
        return grip

    other = "L" if main == "R" else "R"
    axis = world(main, p["axis"])
    goal = reach[main] + world(main, p["hand"])
    if p.get("second") is not None:
        goal = both_reach(goal, axis.normalized() * p["second"], j["shoulder" + main], j["shoulder" + other], chest)
    grip = arm(main, goal, p.get("elbow", (0.30, -0.55, -0.80)))
    # The flat of a blade or a tool faces between the side and the front cameras.
    face = V((1.0, 1.0, 0.25)) if "face" not in p else world(main, p["face"])
    j["weapon"] = frame(grip, axis, face)
    if p.get("second") is not None:
        arm(other, j["weapon"] @ V((0, 0, p["second"])), p.get("free_elbow", (0.60, 0.10, -0.80)))
    else:
        arm(other, reach[other] + world(other, p["free"]), p.get("free_elbow", (0.30, -0.55, -0.80)))
    for s in SIDES:
        held = s == main or p.get("second") is not None
        along = (j["grip" + s] - j["elbow" + s]).normalized()
        j["hand" + s] = frame(j["grip" + s], axis if held else V((0.0, -0.35, 1.0)), along)
        if not held:
            j["hand" + s] = frame(j["grip" + s], along.cross(V((SIDES[s], 0.2, 0.3))), along)
    # What the other hand carries: a shield, a drumstick. Its Y axis is the face of a shield.
    j["offhand"] = frame(j["grip" + other], world(other, p.get("axis2", (0, 0, 1))), world(other, p.get("face2", (0, 1, 0))))
    if p.get("slung"):
        j["weapon"] = chest @ p["slung"]
        if p.get("slung2"):
            j["offhand"] = chest @ p["slung2"]
    j["phase"], j["side"] = p.get("phase", 0.0), p.get("side", False)
    # Where the cup of a sling hangs or flies, from the throwing hand.
    j["pouch"] = j["grip" + main] + world(main, p.get("cord", (0, 0.05, -0.30)))
    j["draw"] = p.get("draw", 0.0)
    j["arrow"] = p.get("arrow", False)
    if p.get("fall"):
        k = p["fall"]
        heel = Matrix.Translation((0, 0.17, 0))
        g = Matrix.Translation((0, -p.get("slide", 0.62) * k, 0.02 * k)) @ heel @ turn(0, -88 * k, 0) @ heel.inverted()
        for n, v in j.items():
            if isinstance(v, (Matrix, V)):
                j[n] = g @ v
    return j


def stand(view, **more):
    """Relaxed soldier: a three-quarter chest from the side, feet level with each other on screen."""
    base = {"side": view == "side", "y": 0.0, "z": 0.0, "hips": (0, 3, 0), "chest": (0, 2, 0), "head": (0, -13, 0)}
    if view == "side":
        base.update(hips=(-12, 3, 0), chest=(-20, 2, 0), head=(16, -9, 0), toes=0.0, knees=0.05)
        base.update(footR=(0.06, -0.15, 0, 0), footL=(0.05, 0.16, 0, 0))
    else:
        # A little lower from the front: the crown is then as high on the screen as from the side.
        base.update(z=-0.045 if view == "front" else -0.012, footR=(0.185, 0.0, 0, 0), footL=(0.185, 0.03, 0, 0), toes=14.0)
    base.update(more)
    return base


def stride(pose, view, col):
    """Six-frame walk: opposite feet, a lifted knee, the body lowest at contact."""
    p = dict(pose)
    a = tau * col / 6
    span = 0.21 if view == "side" else 0.15
    for s, shift in (("R", 0.0), ("L", pi)):
        c, lift = cos(a + shift), max(0.0, -sin(a + shift))
        out = 0.05 if view == "side" else 0.12
        pitch = -16 * max(0.0, c) * (1 - lift) + 30 * max(0.0, -c) * (0.4 + lift)
        p["foot" + s] = (out, span * c, 0.13 * lift + 0.02 * max(0.0, -c), pitch)
    p["z"] = pose["z"] - 0.012 + 0.018 * abs(sin(a))
    p["y"] = pose["y"] + 0.02
    yaw, pitch, roll = pose["chest"]
    p["chest"] = (yaw + 7 * cos(a), pitch + 5, roll + (0 if view == "side" else 2.5 * sin(a)))
    o, f, u = pose["hand"]
    p["hand"] = (o, f - 0.04 * cos(a), u + 0.012 * cos(2 * a))
    if pose.get("free"):
        o, f, u = pose["free"]
        p["free"] = (o, f + 0.11 * cos(a), u + 0.02 * abs(cos(a)))
    return p


def act(kit, view, action, col, variant):
    """Numbers for one frame. kit(view) gives stance, ready, strikes and extras of a weapon."""
    k = kit("side" if view == "side" else "front")
    a = tau * col / 6
    base = stand(view, **k["stance"], phase=a if action in ("idle", "walk", "ready", "reload") else 0.0)
    # Tall headgear is levelled with the side view: a few centimetres lower in this one.
    base["z"] -= k.get(view, 0.0)

    def lifted(p, amount):
        o, f, u = p["hand"]
        return {**p, "hand": (o, f, u + amount), "z": p["z"] + amount * 0.5}

    def over(p, more):
        q = dict(p)
        for n, v in more.items():
            q[n] = v
        return q

    if action == "reload" and "reload" in k:
        return over(base, k["reload"][col])
    if action in ("idle", "reload"):
        return lifted(base, 0.010 * sin(a))
    if action == "walk":
        return stride(base, view, col)
    if action == "ready":
        if isinstance(k["ready"], tuple):
            return over(base, k["ready"][col])
        return lifted(over(base, k["ready"]), 0.012 * sin(a))
    if action == "attack":
        return mix(over(base, k["strikes"][variant]), base, FADE[col])
    if action == "hit":
        hurt = over(base, {"y": -0.10, "z": -0.05, "hips": (base["hips"][0], -10, 0)})
        yaw = base["chest"][0]
        hurt.update(chest=(yaw + 14, -14, 5), head=(base["head"][0], 16, -6), **k["hurt"])
        if view != "side":
            # Stepping back would lift him on the screen, so he buckles and folds instead.
            hurt.update(y=0.03, z=base["z"] - 0.10, hips=(8, 10, 4), chest=(10, 12, k["hurt"].get("roll", 7)), head=(-10, 0, -10), knees=0.7)
        return mix(hurt, base, FADE[col])
    if action == "climb":
        # A ladder: the raised hand and the raised knee are on opposite sides.
        s, c = sin(a), cos(a)
        p = over(base, {"slung": k["slung"], "slung2": k.get("slung2"), "second": None, "y": 0.05, "z": 0.012 * s})
        rise = {"R": 0.5 + 0.5 * c, "L": 0.5 - 0.5 * c}
        main = k.get("main", "R")
        other = "L" if main == "R" else "R"
        p["hand"] = (-0.03, 0.17, 0.14 + 0.29 * rise[main])
        p["free"] = (-0.03, 0.17, 0.14 + 0.29 * rise[other])
        p["elbow"] = p["free_elbow"] = (0.8, 0.2, -0.6)
        # The feet follow the hands, so that no two of the six frames are the same.
        late = {"R": 0.5 + 0.5 * cos(a - 0.8), "L": 0.5 - 0.5 * cos(a - 0.8)}
        for f, opposite in (("R", "L"), ("L", "R")):
            p["foot" + f] = (0.14, 0.10, 0.04 + 0.20 * late[opposite], 12)
        p["knees"], p["chest"], p["head"] = 0.8, (6 * c, 6, 5 * cos(a - 0.8)), (6 * s, -14, 0)
        return p
    if action == "death":
        t = (0.10, 0.34, 0.66, 0.92, 1.0, 1.0)[col]
        limp = over(base, {"chest": (base["chest"][0] * 0.5, -6, 6), "head": (30, 10, 12), **k["limp"]})
        limp["footR"], limp["footL"] = (0.13, -0.05, 0.02, 20), (0.16, 0.10, 0.10, 25)
        p = mix(limp, base, min(1.0, 0.25 + t))
        p["fall"] = t if col else 0.10
        return p
    raise KeyError(action)
