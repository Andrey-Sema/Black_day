"""Plan physically chipped crowns in castle-local ground space, on both rings of the walk.

Run beside plan.py, or give --recipes tools/art/castles. Vertices here are game/world
XY; exported polygon/ashlar coordinates are Blender XY (its Y is flipped).
"""
import argparse
import json
import math
import random
import sys
from pathlib import Path

from shapely import constrained_delaunay_triangles
from shapely.affinity import scale
from shapely.geometry import LineString, Point, Polygon, box
from shapely.ops import unary_union


def runs(g, kind):
    if g.is_empty:
        return
    if g.geom_type == kind:
        yield g
    elif hasattr(g, 'geoms'):
        for part in g.geoms:
            yield from runs(part, kind)


def poly_op(op, geom, z=None):
    for p in runs(geom, 'Polygon'):
        if p.area < .04:
            continue
        rs = [list(p.exterior.coords)[:-1]] + [list(r.coords)[:-1] for r in p.interiors]
        tris = [list(t.exterior.coords)[:3] for t in constrained_delaunay_triangles(p).geoms]
        yield dict(op, rings=rs, tris=tris, z1=z if z is not None else op['z1'])


def sites(c, P, castle_id, grade):
    if castle_id > 1:
        from outer_damage_profiles import sites as authored_sites
        return authored_sites(c, P, castle_id, grade)
    # Constructed by architecture: not camera-facing mortar faces, since those miss
    # entire edge-on runs and curved/raked stretches split into short edges.
    mass = unary_union([p for p, h, _ in c.masses if h == P.HEIGHT])
    out = []
    for side, k, bounds in P.modules():
        if k in (0, (P.FRONT if side in ('front', 'rear') else P.SIDE) - 1):
            continue
        vertical = side in ('front','rear')
        rng = random.Random((castle_id*97 + ('front','rear','north','south').index(side))*8192+k)
        pick = []
        for a in (.5,.33,.68,.23,.79):
            u = k*64+64*a+(0 if vertical else P.WEST)
            line = LineString([(-3600,u),(800,u)]) if vertical else LineString([(u,-1800),(u,3600)])
            segs = list(runs(line.intersection(mass).intersection(box(*bounds)), 'LineString'))
            segs.sort(key=lambda s: -s.length)
            for s in segs:
                if s.length < 4:
                    continue
                pts = list(s.coords)
                # Give the exterior lip priority: Crown's wall is set back behind round towers.
                key = lambda p: {'front': -p[0], 'rear': p[0], 'north': p[1], 'south':-p[1]}[side]
                for lip_rank, p in enumerate(sorted([pts[0],pts[-1]],key=key)):
                    p = Point(p)
                    nearest = mass.boundary.interpolate(mass.boundary.project(p))
                    if nearest.distance(p)>1.5: # this is the edge of a gameplay clip, not masonry
                        continue
                    d0 = min(math.dist((t['x'],t['y']),p.coords[0])-t['r']
                             for t in c.towers if not t.get('corbel'))
                    sc = min(32, d0) - 11*lip_rank - 14*abs(a-.5)
                    pick.append((sc, p, a, d0))
        if not pick:
            continue
        sc, pt, a, clear = max(pick,key=lambda t:t[0])
        # Gates and decorative turrets can cover both lips. The normal wall still
        # fractures underneath: actual visibility is determined by rendering all towers.
        ring = min([r for poly in runs(mass,'Polygon') for r in [poly.exterior,*poly.interiors]],
                   key=lambda r:r.distance(pt))
        n = ring.project(pt)
        v0,v1 = ring.interpolate((n-1.3)%ring.length),ring.interpolate((n+1.3)%ring.length)
        dx,dy = v1.x-v0.x,v1.y-v0.y
        length = math.hypot(dx,dy)
        if length<.01:
            continue
        dx,dy=dx/length,dy/length
        nx,ny=dy,-dx
        if mass.covers(Point(pt.x+nx*1.4,pt.y+ny*1.4)):
            nx,ny=-nx,-ny
        # Same seed and centroid at both health grades. Contour B is the union
        # with contour A (not a second unrelated random notch).
        seed = rng.getrandbits(30)
        width = rng.uniform(12,19)*(1.38 if grade==2 else .80)
        reach = rng.uniform(11,17)*(1.8 if grade==2 else .9)
        points=[]
        for a0,frac in [(-1.1,.35),(-1,-.15),(-.76,-.23),(-.68,-.63),(-.42,-.62),
                        (-.40,-.87),(-.05,-1),(.32,-.96),(.4,-.65),(.73,-.61),(.81,-.29),(1.04,-.19),(1.15,.55)]:
            l=a0*width*rng.uniform(.96,1.04); m=frac*reach*rng.uniform(.95,1.04)
            points.append((pt.x+l*dx+m*nx, -(pt.y+l*dy+m*ny)))
        # Keep the notch within the owning ground strip; imposed only tangentially.
        b=box(-9e3,-(k+1)*64+4,9e3,-k*64-4) if vertical else box(P.WEST+k*64+3,-9e3,P.WEST+(k+1)*64-3,9e3)
        poly=Polygon(points).buffer(0).intersection(b)
        if poly.geom_type!='Polygon' or poly.is_empty:
            continue
        out.append(dict(side=side,k=k,seed=seed,footprint=list(poly.exterior.coords)[:-1],
                        bounds=poly.bounds,center=[pt.x,-pt.y],axis=[dx,-dy],outer=[nx,-ny],
                        width=width,deep=reach,ceiling=(rng.uniform(37,49) if grade==2 else rng.uniform(63,71))))
    return out


def compile(c, P, idx, grade):
    loc=sites(c,P,idx,grade)
    if grade==2:
        old = {(s['side'],s['k']):Polygon(s['footprint']) for s in sites(c,P,idx,1)}
        for s in loc:
            both=Polygon(s['footprint']).union(old[(s['side'],s['k'])]).buffer(0)
            if both.geom_type != 'Polygon':
                raise ValueError((idx, s['side'], s['k'], 'non-contiguous nested damage'))
            s.update(footprint=list(both.exterior.coords)[:-1],bounds=both.bounds)
    total = unary_union([Polygon(s['footprint']) for s in loc])
    generated=[]
    for o in P.parts(c):
        if o['op']!='prism' or o['mat'] not in ('bed','mortar','dressed','flag','turf') or o['z1']<32:
            generated.append(o)
            continue
        poly=Polygon(o['rings'][0],o['rings'][1:])
        if not poly.is_valid:
            poly=poly.buffer(0)
        if not poly.intersects(total):
            generated.append(o)
            continue
        generated.extend(poly_op(o,poly.difference(total)))
        for s in loc:
            if o['z0']<s['ceiling'] and poly.intersects(box(*s['bounds'])):
                generated.extend(poly_op(o,poly.intersection(Polygon(s['footprint'])),min(o['z1'],s['ceiling'])))
    result = dict(look=c.look,towers=c.towers,gates=c.gates,guns=c.guns,ops=generated,impact_sites=loc)
    if idx > 1:
        from outer_damage_profiles import PROFILES, metadata, passages
        result["debris_profile"] = metadata(PROFILES[idx])
        result["passages"] = passages(c,P)
    return result


if __name__=='__main__':
    a=argparse.ArgumentParser()
    a.add_argument('keep');a.add_argument('index',type=int);a.add_argument('grade',type=int);a.add_argument('out',type=Path)
    a.add_argument('--recipes',type=Path,default=Path(__file__).resolve().parent)
    a.add_argument('--ruin',choices=('even','odd','all'))
    f=a.parse_args();sys.path.insert(0,str(f.recipes.resolve()))
    import plan
    c=plan.PLANS[f.keep]()
    if f.ruin:
        # Whole physical variant. Expand only these art strips, not plan.py or
        # any game rule; keep the original seeds and baked castle details.
        if f.index>1:
            from outer_damage_profiles import ruined_ground
            # P.ruins is called by P.parts in the original ground XY coordinates.
            cut=ruined_ground(c,plan,f.index,f.ruin)
            plan.ruins=lambda variant,rng:cut
            c.guns=[g for g in c.guns if not cut.covers(Point(g[0],g[1]))]
        formed=dict(look=c.look,towers=c.towers,gates=c.gates,guns=c.guns,ops=plan.parts(c,f.ruin),impact_sites=[])
    else:
        formed=compile(c,plan,f.index,f.grade)
    f.out.write_text(json.dumps(formed,separators=(',',':')))
    print(f.keep,f.grade,'physical notches:',len(formed['impact_sites']))
