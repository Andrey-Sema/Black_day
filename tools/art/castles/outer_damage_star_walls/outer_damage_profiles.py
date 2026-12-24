"""Authored material/shape families for the non-Crown outer perimeters.

All lengths are world pixels. Nothing changes the castle plan, game dimensions or
health. Expanded module strips are art only: they use the existing mass bounds
instead of assuming every hill wall stops at y=+-460.
"""
from dataclasses import dataclass
import math
import random

from shapely.geometry import LineString, Point, Polygon, box
from shapely.ops import unary_union


@dataclass(frozen=True)
class Profile:
    name: str
    width: tuple[float, float]
    reach: tuple[float, float]
    light_z: tuple[float, float]
    heavy_z: tuple[float, float]
    chip: float
    cloud: int
    shape: tuple[tuple[float, float], ...]


# Every pair has a different cut silhouette, ashlar scale and visible recession.
# Star: tiny horizontal courses of weathered brick; shallow, stepped spall.
# Wards: thick squared granite; vertical broken quoins, angular gable of rubble.
# River: pale chalk, curved parapet, fissure running diagonally along the bow.
# Forge: dense dark octagonal masonry; broad hard flake plus narrow acute split.
# Bridge: sandstone blocks from square bridgeheads; offset sloped course loss.
# Bells: green-grey petal wall; coarse wedge with long curved split.
PROFILES = {
    2: Profile("star", (12, 17), (10, 17), (59, 65), (34, 47), .63, 22,
        ((-1.12,.5),(-1,-.16),(-.83,-.18),(-.83,-.5),(-.53,-.5),(-.53,-.84),
         (-.17,-.84),(-.17,-1),(.14,-1),(.14,-.72),(.53,-.72),(.54,-.48),(.89,-.4),(1.1,.45))),
    3: Profile("wards", (13, 19), (12, 18), (61, 67), (32, 46), 1.16, 14,
        ((-1.08,.5),(-.97,-.35),(-.55,-.38),(-.55,-.89),(-.34,-.92),
         (-.34,-1),(.33,-.97),(.67,-.47),(.91,-.41),(1.1,.5))),
    4: Profile("river", (12, 19), (13, 21), (58, 65), (31, 45), .82, 16,
        ((-1.08,.55),(-1,-.14),(-.65,-.3),(-.45,-.85),(-.27,-1),
         (-.07,-.94),(.36,-.67),(.67,-.49),(.83,-.16),(1.12,.5))),
    5: Profile("forge", (11, 18), (11, 18), (62, 67), (35, 47), 1.03, 12,
        ((-1.15,.55),(-1,-.12),(-.72,-.24),(-.35,-.55),(-.05,-1),
         (.18,-.88),(.35,-.53),(.87,-.35),(1.12,.42))),
    6: Profile("bridge", (14, 19), (12, 19), (60, 66), (34, 45), 1.1, 15,
        ((-1.12,.52),(-1,-.22),(-.67,-.22),(-.67,-.52),(-.35,-.77),
         (-.1,-.8),(.08,-1),(.43,-.96),(.43,-.47),(.82,-.41),(1.15,.52))),
    7: Profile("bells", (12, 17), (12, 19), (59, 66), (34, 48), .9, 17,
        ((-1.13,.47),(-.98,-.18),(-.87,-.35),(-.47,-.74),(-.27,-.78),
         (-.18,-1),(.09,-.98),(.42,-.72),(.58,-.6),(.77,-.27),(1.11,.52))),
}


def parts(g, kind):
    if g.is_empty:
        return
    if g.geom_type == kind:
        yield g
    elif hasattr(g, "geoms"):
        for p in g.geoms:
            yield from parts(p, kind)


def wall_mass(c, P):
    return unary_union([p for p, h, _ in c.masses if h == P.HEIGHT])


def module_bounds(c, P):
    """Expand the canonical cut strips for each actual fortress's authored overhang."""
    wall = wall_mass(c, P)
    x0, y0, x1, y1 = wall.bounds
    for side, k, b in P.modules():
        l, t, r, d = b
        if side == "north":
            t = min(t, y0 - 9)
        elif side == "south":
            d = max(d, y1 + 9)
        elif side == "front":
            r = max(r, x1 + 9)
        elif side == "rear":
            l = min(l, x0 - 9)
        yield side, k, (l, t, r, d)


def side_clip(P, side, k):
    if side == "front":
        return box(-32, k*64*.66-58.75, 800, (k+1)*64*.66-61.25)
    if side == "rear":
        return box(-2800, k*64*.66-58.75, P.WEST+64, (k+1)*64*.66-61.25)
    x0 = P.WEST+k*64 + 1.5
    x1 = P.WEST+(k+1)*64 - 1.5
    return box(x0, -1400 if side=="north" else P.SPAN*.66-232,
               x1, 72 if side=="north" else 2200)


def occlusion_penalty(c, x, y, z):
    """Cheap projected silhouette penalty; not a claim of renderer visibility.

    Consider towers in camera projection and prefer uncovered masonry over cuts
    underneath a roof. A final registered sprite comparison is authoritative.
    """
    dy = y*.66 - z*.75
    cost=0
    for t in c.towers:
        h, r = t["h"], t["r"]
        if t["top"] in ("cone","spire","pyramid","hoarding"):
            h += r*1.25
        tx = abs(x-t["x"])
        ty = t["y"]*.66
        if tx < r+6 and ty-h*.75-4 < dy < ty+r*.66+4:
            cost += 15 if t.get("key","")[:4] in ("fron","rear") else 7
    return cost


def sites(c,P,castle_id,grade):
    prof=PROFILES[castle_id]
    mass=wall_mass(c,P)
    rings=[r for p in parts(mass,"Polygon") for r in (p.exterior,*p.interiors)]
    out=[]
    # Sample both masonry lips, including a whole steep designed face beyond
    # the nominal ring, then lock the identical anatomical site in both stages.
    for side,k,bounds in module_bounds(c,P):
        if k in (0,(P.FRONT if side in ("front","rear") else P.SIDE)-1):
            continue
        vertical=side in ("front","rear")
        candidates=[]
        clip=side_clip(P,side,k)
        for a in (.5,.39,.62,.28,.73,.19,.81):
            u=k*64+64*a+(0 if vertical else P.WEST)
            trace=(LineString([(-3600,u),(800,u)]) if vertical
                   else LineString([(u,-1800),(u,3600)]))
            for seg in parts(trace.intersection(mass).intersection(box(*bounds)),"LineString"):
                if seg.length<3:
                    continue
                pts=list(seg.coords)
                rank_dir=lambda q: {"front":-q[0],"rear":q[0],"north":q[1],"south":-q[1]}[side]
                for rank,xy in enumerate(sorted([pts[0],pts[-1]],key=rank_dir)):
                    pt=Point(xy)
                    if mass.boundary.distance(pt)>1.5:
                        continue
                    dist=min((math.dist((t["x"],t["y"]),xy)-t["r"] for t in c.towers
                              if not t.get("corbel")),default=100)
                    # Light notch keeps z=~62 and must project into the same own
                    # strip; avoid choosing an impact which will only affect its neighbour.
                    px=Point(pt.x,pt.y*.66-63*.75)
                    pr=Point(pt.x,pt.y*.66-80*.75)
                    projection=8 if clip.covers(px) and clip.covers(pr) else -6
                    score=(min(26,dist)*.52 - 4.5*rank - 11*abs(a-.5)+projection
                           - occlusion_penalty(c,*xy,70))
                    candidates.append((score,xy,a))
        if not candidates:
            raise ValueError(f"{prof.name} has no wall lip for {side} {k}")
        _,xy,a=max(candidates,key=lambda s:s[0])
        pt=Point(xy); ring=min(rings,key=lambda r:r.distance(pt))
        d=ring.project(pt)
        p,q=ring.interpolate((d-1.3)%ring.length),ring.interpolate((d+1.3)%ring.length)
        dx,dy=q.x-p.x,q.y-p.y
        length=math.hypot(dx,dy)
        if length<.01:
            raise ValueError(f"degenerate tangent for {side} {k}")
        dx,dy=dx/length,dy/length;nx,ny=dy,-dx
        if mass.covers(Point(pt.x+1.4*nx,pt.y+1.4*ny)):
            nx,ny=-nx,-ny
        r=random.Random((castle_id*97+("front","rear","north","south").index(side))*8192+k)
        seed=r.getrandbits(30)
        w0=r.uniform(*prof.width);d0=r.uniform(*prof.reach)
        # Width/reach, offset and irregular contour retain the same seed. Later
        # levels explicitly union the earlier loss; never regrow a brick.
        w=w0*(.88 if grade==1 else 1.45)
        reach=d0*(1.02 if grade==1 else 1.84)
        if vertical: # strengthen edge-on read without stealing its neighbour
            w*=1.12;reach*=1.17
        cut=[]
        repeat=(-1 if r.random()<.5 else 1)
        for a0,f0 in prof.shape:
            u=repeat*a0*w*r.uniform(.96,1.04)
            v=f0*reach*r.uniform(.96,1.04)
            cut.append((pt.x+u*dx+v*nx,-(pt.y+u*dy+v*ny)))
        b=(box(-9e3,-(k+1)*64+4,9e3,-k*64-4) if vertical
           else box(P.WEST+k*64+3,-9e3,P.WEST+(k+1)*64-3,9e3))
        shape=Polygon(cut).buffer(0).intersection(b)
        if shape.geom_type!="Polygon" or shape.is_empty:
            raise ValueError(f"{prof.name}: malformed {side} {k} grade {grade}")
        z=r.uniform(*(prof.light_z if grade==1 else prof.heavy_z))
        out.append(dict(side=side,k=k,seed=seed,footprint=list(shape.exterior.coords)[:-1],
                        bounds=shape.bounds,center=[pt.x,-pt.y],axis=[dx,-dy],outer=[nx,-ny],
                        width=w,deep=reach,ceiling=z))
    assert len(out)==2*(P.FRONT-2)+2*(P.SIDE-2),len(out)
    return out


def metadata(prof):
    return dict(name=prof.name, chip=prof.chip, cloud=prof.cloud)


def ruined_ground(c, P, castle_id, variant):
    """The same ragged section edge is used in all three authored zero-HP sources."""
    ground=[]
    for side,k,bounds in module_bounds(c,P):
        last=(P.FRONT if side in ("front","rear") else P.SIDE)-1
        if k in (0,last) or (variant!="all" and k%2!=(variant=="odd")):
            continue
        r=random.Random(9731*castle_id+331*k+1279*("front","rear","north","south").index(side))
        ground.append(P.jagged(r,bounds,tooth=8+PROFILES[castle_id].chip*2))
    return unary_union(ground).buffer(0)


def passages(c,P):
    """Actual east/west wall section width, including a rear spur (ground XY)."""
    mass=wall_mass(c,P)
    out=[]
    for side in ('front','rear'):
        for k in range(1,P.FRONT-1):
            y=(k+.5)*P.MODULE
            q=mass.intersection(LineString([(-2800,y),(900,y)]))
            q=q.intersection(box(-300,-200,500,P.SPAN+200) if side=='front'
                             else box(P.WEST-400,-200,P.WEST+100,P.SPAN+200))
            if q.is_empty:
                raise ValueError((side,k,'no passage width'))
            l,_,r,_=q.bounds
            out.append(dict(side=side,k=k,x0=l,x1=r,y=y))
    return out
