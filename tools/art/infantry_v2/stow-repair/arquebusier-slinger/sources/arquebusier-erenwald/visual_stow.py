"""Costume-only retaining tab for inert fictional props during ladder posing.

No artwork changes outside the climb pose; existing actor/prop movements and
every actual equipment shape are read-only. Mesh points derive from the visible
wearer's existing leather kit and the already authored art prop surface.
"""
from mathutils import Vector
from mathutils.bvhtree import BVHTree
import bpy
from ranged_mesh import MeshBatch

PREFIX = "Climb-only stitched costume keeper"
V = Vector


def geometry_points(obj):
    dg = bpy.context.evaluated_depsgraph_get()
    ev = obj.evaluated_get(dg)
    mesh = ev.to_mesh()
    try:
        points = [ev.matrix_world @ v.co for v in mesh.vertices]
        faces = [tuple(p.vertices) for p in mesh.polygons]
        normals = [ev.matrix_world.to_3x3() @ v.normal for v in mesh.vertices]
        return points, normals, BVHTree.FromPolygons(points, faces)
    finally:
        ev.to_mesh_clear()


def install(rig, role, materials):
    """Fit a narrow tab to actual bag/sash surfaces; animate only the cloth tab."""
    prop = next(o for o in rig.owns if o.parent == rig.object and
                o.parent_bone == "prop.R")
    wanted = ("Campaign bandolier" if role == "arquebusier" else
              ("Flat mended stone bag", "Arched slinger's stone satchel"))
    if isinstance(wanted, str):
        wanted = (wanted,)
    anchor = next(o for o in rig.owns if o.name.startswith(wanted))
    pose = rig.pose
    pose("climb",0)
    pp, pn, prop_tree = geometry_points(prop)
    ap, an, anchor_tree = geometry_points(anchor)
    bind = rig.delta("spine").inverted()
    # Keep the fixed leather fastening adjacent to the mid-back bag/sash,
    # never a tip in space or a painted, non-load-bearing silhouette.
    choices = []
    for i,p in enumerate(pp):
        bp=bind@p
        if .91 < bp.z < 1.48 and bp.y>.07:
            q,n,index,gap=anchor_tree.find_nearest(p)
            # Score nearest actual skin of the existing utility attachment.
            choices.append((gap, i))
    _, vertex=min(choices)
    # The same prop mesh vertex is tracked in all six poses, preserving index
    # and smooth continuity; strap ends remain anchored on the original bag.
    initial_c=pp[vertex]
    qc,n,_,_=anchor_tree.find_nearest(initial_c)
    delta=rig.delta("spine")

    # Two attachment points on the original garment surface, offset on the
    # stable spine-local kit in the direction of the visible diagonal sash.
    toward=(delta.to_3x3()@V((.52,0,1))).normalized()
    ends=[anchor_tree.find_nearest(qc+toward*s*.049)[0] for s in (-1,1)]
    roots=[bind@q for q in ends]

    def make():
        points, normals, prop_mesh = geometry_points(prop)
        _, _, body_mesh = geometry_points(anchor)
        inv=rig.delta("spine").inverted()
        world=rig.delta("spine")
        center=points[vertex]
        # Clamp the tab ends to actual belt geometry (not the prop position).
        anchors=[body_mesh.find_nearest(world @ r)[0] for r in roots]
        # Skin the thin tab around a small neighborhood of the actual chosen
        # prop contact. It is only visual garment hardware, not prop function.
        lateral=(anchors[1]-anchors[0]).normalized()
        contacts=[prop_mesh.find_nearest(center+lateral*t)[0] for t in (-.016,0,.016)]
        path=[inv@p for p in (
            anchors[0],
            anchors[0].lerp(contacts[0],.54),
            contacts[0], contacts[1], contacts[2],
            contacts[2].lerp(anchors[1],.47),
            anchors[1])]
        # Existing leather/linen palette, narrow stitched edging, no team dye.
        batch=MeshBatch(PREFIX,materials)
        batch.path(path,.020 if role=="arquebusier" else .017,
                   "leather",.38,n=12,ref=(0,0,1))
        # Edges remain sewn into the same tab's actual material.
        edge_axis=V((1,0,0))
        for sign in (-1,1):
            seam=[p+edge_axis*sign*.009+V((0,.003,0)) for p in path]
            batch.path(seam,.0026,"seam",.9,n=8,ref=(0,0,1))
        return batch

    shape=make()
    keeper=rig.attach(shape.obj(),"spine")
    keeper.hide_render=True
    keeper.hide_viewport=True

    def wrapped(action="idle",col=0,variant=0,apply=True):
        result=pose(action,col,variant,apply=apply)
        if apply:
            shown=action=="climb"
            keeper.hide_render=not shown
            keeper.hide_viewport=not shown
            if shown:
                bpy.context.view_layer.update()
                data=make()
                assert len(data.verts)==len(keeper.data.vertices)
                for vert,co in zip(keeper.data.vertices,data.verts):
                    vert.co=co
                keeper.data.update()
            bpy.context.view_layer.update()
        return result

    rig.pose=wrapped
    rig.pose("idle")
