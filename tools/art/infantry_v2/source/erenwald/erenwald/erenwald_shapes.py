"""Editable lofts, sewn seams and fast sets of cut geometric rivets."""
from math import cos, sin, tau, pi
import bpy
from mathutils import Vector


def mesh(name, verts, faces, mat, part, smooth=True, uvs=None):
    data = bpy.data.meshes.new(name)
    data.from_pydata(verts, [], faces)
    data.update()
    ob = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(ob)
    ob.data.materials.append(mat)
    ob["part"] = part
    for p in data.polygons:
        p.use_smooth = smooth
    if uvs is not None:
        uvd = data.uv_layers.new(name="Cloth UV").data
        for p in data.polygons:
            for i in p.loop_indices:
                idx = data.loops[i].vertex_index
                u, v = uvs[idx]
                if u == 0 and any(uvs[k][0] > .75 for k in p.vertices):
                    u = 1
                uvd[i].uv = u, v
    # Every solid normal is consistent, independent of any edit-mode operator.
    import bmesh
    bm = bmesh.new()
    bm.from_mesh(data)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(data)
    bm.free()
    return ob


def loft(name, levels, mat, part, n=28, wave=0.0, rng=(0, tau), cap=True, deform=None):
    """z, x, y, radius_x, radius_y. Fractional angular spans make separate panels."""
    vertices, faces, uvs = [], [], []
    steps = n if rng == (0, tau) else n + 1
    for i, (z, x, y, rx, ry) in enumerate(levels):
        for j in range(steps):
            a = rng[0] + (rng[1] - rng[0]) * (j/n)
            amp = 1 + wave * (.65*cos(7*a+.19*i) + .35*cos(13*a+.37*i))
            X = x + rx*cos(a)*amp
            Y = y + ry*sin(a)*amp
            Z = z
            if deform:
                X, Y, Z = deform(X, Y, Z, a, i)
            vertices.append((X, Y, Z))
            uvs.append((j/n, i / (len(levels) - 1)))
    for i in range(len(levels)-1):
        for j in range(n):
            k = (j+1)%steps
            faces.append((i*steps+j, i*steps+k, (i+1)*steps+k, (i+1)*steps+j))
    if cap:
        faces.extend([tuple(reversed(range(steps))),tuple(x+(len(levels)-1)*steps for x in range(steps))])
    return mesh(name, vertices, faces, mat, part, True, uvs)


def path(name, coords, radius, mat, part, ring=False, resolution=2):
    cu = bpy.data.curves.new(name, "CURVE")
    cu.dimensions = "3D"; cu.resolution_u = 2; cu.bevel_resolution = resolution; cu.bevel_depth = radius
    spl = cu.splines.new("POLY")
    spl.points.add(len(coords)-1)
    for point, p in zip(spl.points, coords):
        point.co = (*p, 1)
    spl.use_cyclic_u = ring
    ob = bpy.data.objects.new(name, cu)
    bpy.context.collection.objects.link(ob)
    ob.data.materials.append(mat)
    ob["part"] = part
    return ob


def ring(name, center, rx, ry, rad, mat, part, wobble=0.0, n=40):
    x,y,z=center
    return path(name,[(x+rx*cos(a*tau/n),y+ry*sin(a*tau/n),z+wobble*cos(a*tau/n*3)) for a in range(n)],
                rad,mat,part,True)


def ball(name, center, scale, mat, part, n=20, m=12):
    x,y,z=center; X,Y,Z=scale
    levels=[]
    for i in range(1,m):
        angle=pi*i/m
        levels.append((z-Z*cos(angle),x,y,X*sin(angle),Y*sin(angle)))
    return loft(name, levels, mat, part, n=n, cap=True)


def stem(name, start, end, r1, r2, mat, part, n=12, fold=0):
    """A tapered volume with round cross-section from point to point."""
    a,b=Vector(start),Vector(end)
    length=(b-a).length
    ob=loft(name,[(0,0,0,r1,r1),(.12*length,0,0,1.02*r1,1.02*r1),(.74*length,0,0,r1*.18+r2*.82,r1*.18+r2*.82),(length,0,0,r2,r2)],mat,part,n,fold)
    ob.location=a
    ob.rotation_mode="QUATERNION"
    ob.rotation_quaternion=(b-a).to_track_quat("Z","Y")
    return ob


def plate(name, coords, mat, part, thick=.009, bevel=.003):
    ob=mesh(name,coords,[tuple(range(len(coords)))],mat,part,False)
    mod=ob.modifiers.new("Real plate thickness","SOLIDIFY")
    mod.thickness=thick
    mod=ob.modifiers.new("Rounded edge","BEVEL")
    mod.width=bevel; mod.segments=2
    return ob


def rivets(name, coords, r, mat, part):
    vs, fs=[],[]
    for x,y,z in coords:
        k=len(vs)
        vs += [(x+r,y,z),(x-r,y,z),(x,y+r,z),(x,y-r,z),(x,y,z+r),(x,y,z-r)]
        fs += [tuple(k+i for i in t) for t in ((0,2,4),(2,1,4),(1,3,4),(3,0,4),(2,0,5),(1,2,5),(3,1,5),(0,3,5))]
    return mesh(name,vs,fs,mat,part,True)
