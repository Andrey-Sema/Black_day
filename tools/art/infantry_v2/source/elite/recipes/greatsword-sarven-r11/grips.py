"""Two anatomically reachable grips and distinct role silhouettes."""

from mathutils import Vector


def carry_anchor(faction_direction, greatsword):
    d=faction_direction
    return (Vector((-d*.12,.179,1.017 if greatsword else .974)),
            Vector((d*.81,.14,.57)).normalized())


def paired_melee(rig, action, frame, alternative):
    if action == "climb":
        # Diagonal harness behind the body; not aligned with either raised
        # forearm or connected to the hand by an apparent straight stripe.
        side = rig.hand
        is_sword = rig.object.get("elite_role") == "greatsword"
        d = -1 if rig.object.get("elite_faction") == "sarven" else 1
        origin, axis = carry_anchor(d, is_sword)
        body = rig.delta("spine")
        orient = body.to_quaternion() @ Vector((0.0,0.0,1.0)).rotation_difference(axis)
        harness = body @ origin
        rig.set_prop(side,harness,orient)
        return
    if not rig.off_grip:
        return
    side = rig.hand
    prop = "prop." + side
    orient = rig.delta(prop).to_quaternion()
    handle = rig.world(prop).translation
    axis = orient @ Vector((0.0, 0.0, 1.0))
    sarven = rig.object.get("elite_faction") == "sarven"
    pose = rig.object.get("elite_role","")
    if action in {"idle","walk","hit","ready"}:
        is_sword = pose == "greatsword"
        bob = handle - rig.neutral_grip(side)
        blend = {"idle":.94,"walk":.74,"hit":.44,"ready":.57}[action]
        if is_sword and not sarven:
            reference = Vector((-.60,-.27,.74))
            pose_handle = Vector((-.135,-.316,1.352))
        elif is_sword:
            reference = Vector((.45,-.33,.83))
            pose_handle = Vector((-.030,-.327,1.298))
        elif not sarven:
            reference = Vector((.10,-.156,.98))
            pose_handle = Vector((-.289,-.245,1.189))
        else:
            reference = Vector((.76,-.29,.64))
            pose_handle = Vector((-.222,-.301,1.174))
        axis = axis.lerp(reference.normalized(),blend).normalized()
        handle = handle.lerp(pose_handle+Vector((.0,bob.y*.22,bob.z*.28)),blend)
    elif action == "attack":
        # Pose 0 is the actual contact. Differ both silhouette and stroke without
        # inserting an anticipation frame into the attack row.
        q = (1.0, .88, .68, .46, .21, 0)[frame]
        if rig.profile == "polearm":
            direction = Vector((.54, -.84, .17 if alternative else -.055))
        else:
            direction = Vector((.45 if alternative else -.35, -.83 if alternative else -.93,
                                -.32 if alternative else .12))
        axis = axis.lerp(direction.normalized(),q).normalized()
        if frame == 5:
            # Finish exactly at the authored grounded rest pose.
            paired_melee(rig, "idle", frame, alternative)
            return
    orient = Vector((0.0, 0.0, 1.0)).rotation_difference(axis)
    rig.paired_grip(side, handle, orient, rig.off_grip)


def drummer(rig, action, frame, alternative):
    """Two distinct hands/sticks, alternating at the real drum surface."""
    from math import cos, pi, sin, tau
    from mathutils import Quaternion

    phases=(1.0,.76,.54,.32,.13,0.0)
    pos=frame*tau/6
    for index,side in enumerate(("R","L")):
        d=-1 if side=="R" else 1
        if action=="climb":
            # Each stick remains a separate prop under the cross-back strap.
            rig.set_prop(side,(d*.074,.189,1.091),Quaternion((0,1,0),pi*.42*d))
            continue
        beat=0.0
        if action=="attack":
            beat=phases[frame]*(.99 if (index==alternative) else -.33)
        elif action=="ready":
            beat=-.45
        elif action=="walk":
            beat=.20*sin(pos+pi*index)
        elif action=="hit":
            beat=-.28*phases[frame]
        p=rig.delta("pelvis") @ Vector((d*.134-.049,-.243,1.284-.108*beat))
        down=Vector((-d*.16, -.37+.21*beat,-.90+.12*cos(pos)))
        rot=Vector((0,0,1)).rotation_difference(down.normalized())
        rig.grip(side,p,rot)


def banner(rig, action, frame, alternative):
    """Support standard keeps a true pole grip while rally/fire events resolve."""
    from math import sin, cos, tau

    if action=="climb":
        return
    a=frame*tau/6
    bump=(1.0,.73,.45,.26,.09,0.0)[frame]
    lift = (.12*bump if action in {"ready","attack"} else -.10*bump if action=="hit" else 0)
    wave = .075*sin(a) if action in {"walk","attack"} else 0
    toward = -1 if alternative else 1
    h=rig.delta("pelvis") @ Vector((-.246,-.236-wave,1.276+lift))
    aim=Vector((.19+.09*toward*bump, -.22+wave, .96)).normalized()
    r=Vector((0,0,1)).rotation_difference(aim)
    rig.paired_grip("R",h,r,.264)


def medic(rig, action, frame, alternative):
    """Item-handling service pose; no dummy weapon attack animation."""
    from math import sin, tau

    if action=="climb":
        return
    q=(1.0,.77,.54,.33,.11,0.0)[frame]
    for side in ("R","L"):
        d=-1 if side=="R" else 1
        if action=="attack":
            k=q if ((side=="L")==bool(alternative)) else q*.55
            w=Vector((d*(.21-.06*k),-.208-.29*k,1.21-.22*k))
        elif action=="walk":
            w=Vector((d*.29,-.13+.073*d*sin(frame*tau/6),1.13))
        elif action=="ready":
            w=Vector((d*.156,-.311,1.135))
        elif action=="hit":
            w=Vector((d*.23,-.14+.050*q,1.15-.111*q))
        else:
            w=Vector((d*.242,-.155,1.14))
        rig.arm(side,w)


def readable_greatsword(rig, action, frame, alternative):
    """One physical blade pose shared by the three capture cameras.

    Roll around the weapon axis, not around the camera.  Keep the same
    coupled IK grip at both tangs, so opening the blade face never draws a
    detached wrist. Climb/death and early primary contact stay from the
    reviewed cut.
    """
    from math import cos, radians, sin, tau
    from mathutils import Quaternion

    paired_melee(rig, action, frame, alternative)
    if action in {"climb", "death"} or (action == "attack" and not alternative and frame < 3):
        return
    main = rig.hand
    prop = "prop." + main
    stowed = rig.delta(prop).to_quaternion()
    z_axis = Vector((0., 0., 1.))
    initial_axis = stowed @ z_axis
    old_handle = rig.world(prop).translation
    sarven = rig.object.get("elite_faction") == "sarven"
    if sarven:
        base_axis = Vector((.66, -.50, .56))
        base_handle = Vector((-.10, -.303, 1.229))
        ready_axis = Vector((.69, -.53, .48))
        ready_handle = Vector((-.075, -.371, 1.215))
        alt_axis = Vector((.74, -.55, -.42))
        alt_handle = Vector((-.057, -.396, 1.220))
        rest_roll = -37.
        ready_roll = -37.
        alt_roll = -43.
    else:
        base_axis = Vector((-.32, -.47, .83))
        base_handle = Vector((-.258, -.302, 1.278))
        ready_axis = Vector((-.45, -.31, .84))
        ready_handle = Vector((-.253, -.338, 1.348))
        alt_axis = Vector((-.60, -.74, .17))
        alt_handle = Vector((-.237, -.394, 1.298))
        rest_roll = 51.
        ready_roll = 56.
        alt_roll = 45.
    axis = base_axis.normalized()
    target = base_handle
    roll = rest_roll
    if action == "walk":
        phase = frame*tau/6
        # A massy carried blade settles with the body, not a detached pivot swap.
        axis = (axis+Vector((.024*sin(phase), .029*cos(phase), .025*cos(phase)))).normalized()
        target = base_handle+Vector((.017*cos(phase), .029*cos(phase), -.022*abs(sin(phase))))
        roll += 4.5*cos(phase)
    elif action == "ready":
        axis = ready_axis.normalized()
        target = ready_handle
        roll = ready_roll
    elif action == "hit":
        q = (1., .78, .50, .27, .105, 0.)[frame]
        axis = axis.lerp(initial_axis, q*.43).normalized()
        target = base_handle.lerp(old_handle, q*.84)
        roll = rest_roll*(1-.67*q)
    elif action == "attack":
        q = (1., .88, .64, .41, .17, .0)[frame]
        if alternative:
            axis = axis.lerp(alt_axis.normalized(), q).normalized()
            target = base_handle.lerp(alt_handle,q)
            roll = rest_roll+(alt_roll-rest_roll)*q
        else:
            # First three contact/follow-through samples remain byte-exact.
            # The final samples land in this cut's own neutral guard.
            k = (1., 1., 1., .64, .26, 0.)[frame]
            axis = axis.lerp(initial_axis,k).normalized()
            target = base_handle.lerp(old_handle,k)
            roll = rest_roll*(1-k)
    elif action == "idle":
        target = base_handle+Vector((0.,0., .004*cos(frame*tau/6)))
    else:
        return
    orient = z_axis.rotation_difference(axis) @ Quaternion(z_axis,radians(roll))
    rig.paired_grip(main,target,orient,rig.off_grip)
