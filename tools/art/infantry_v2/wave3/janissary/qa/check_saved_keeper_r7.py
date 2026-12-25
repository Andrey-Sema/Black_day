"""Read-only Blender check of exact stow-kit contact and unchanged posed geometry."""
from hashlib import sha256
import json
from pathlib import Path
import sys

import bpy
from mathutils.bvhtree import BVHTree

old, new, output = map(Path, sys.argv[sys.argv.index("--") + 1:])


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def mesh_pose(obj, graph):
    ev = obj.evaluated_get(graph)
    mesh = ev.to_mesh(preserve_all_data_layers=False, depsgraph=graph)
    mesh.calc_loop_triangles()
    coords = [ev.matrix_world @ v.co for v in mesh.vertices]
    triangles = [tuple(t.vertices) for t in mesh.loop_triangles]
    ev.to_mesh_clear()
    return coords, BVHTree.FromPolygons(coords, triangles, all_triangles=True)


def contact(a, b):
    points, x = a
    other, y = b
    gap = min(min(x.find_nearest(v)[3] for v in other),
              min(y.find_nearest(v)[3] for v in points))
    return dict(vertex_to_surface_distance_mm=gap * 1000,
                triangle_overlaps=len(x.overlap(y)))


def poses(scene, arm):
    result = []
    for f in range(scene.frame_start, scene.frame_end + 1):
        scene.frame_set(f)
        graph = bpy.context.evaluated_depsgraph_get()
        ev = arm.evaluated_get(graph)
        result.append({b.name: tuple(c for row in b.matrix for c in row) for b in ev.pose.bones})
    return result


def load(path):
    bpy.ops.wm.open_mainfile(filepath=str(path))
    scene = bpy.context.scene
    return scene, next(o for o in scene.objects if o.type == 'ARMATURE')


scene, arm = load(old)
old_poses = poses(scene, arm)
scene, arm = load(new)
new_poses = poses(scene, arm)
assert old_poses == new_poses, "Keeper correction changed the skeleton"
keeper = next(o for o in scene.objects if o.name.startswith('Climb-only leather keeper'))
prop = next(o for o in scene.objects if o.name.startswith('Decorated long contract gun'))
sash = next(o for o in scene.objects if o.name.startswith('Field powder and sash pouches'))
start = scene.timeline_markers.get('climb').frame
shown = []
results = []
for f in range(scene.frame_start, scene.frame_end + 1):
    scene.frame_set(f)
    if keeper.hide_render:
        assert keeper.hide_viewport
        continue
    assert not keeper.hide_viewport
    shown.append(f)
    graph = bpy.context.evaluated_depsgraph_get()
    a = mesh_pose(keeper, graph)
    held = contact(a, mesh_pose(prop, graph))
    sewn = contact(a, mesh_pose(sash, graph))
    assert held['triangle_overlaps'] > 0 and sewn['triangle_overlaps'] > 0, (f, held, sewn)
    results.append(dict(frame=f, atlas_column=f-start, keeper_to_stock=held, keeper_to_sash=sewn))
assert shown == list(range(start, start+6)), shown
report = dict(unchanged_bone_frames=len(new_poses), original_sha256=digest(old), portable_sha256=digest(new),
              visible_frames=shown, meshes=[keeper.name, prop.name, sash.name], contacts=results)
output.write_text(json.dumps(report, indent=2)+'\n')
print(json.dumps(report, indent=2))
