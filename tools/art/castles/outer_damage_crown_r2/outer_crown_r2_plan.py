"""Crown R2: coarse ashlar and broad fractured platform slices using camera-owned physical volumes.

E/W cavity slopes follow the existing projection vector, so the near deck doesn't
hide the excavated core with an unrelated strip of intact paving at lower height.
Each projected opening stays inside the same 64px module; this is art only.
"""
from pathlib import Path
import argparse,json,math,random,sys
from shapely.geometry import Point,LineString,Polygon,box,MultiPoint
from shapely.affinity import translate,scale
from shapely.ops import unary_union
from outer_damage_plan import poly_op
from outer_damage_profiles import module_bounds,wall_mass,parts,PROFILES
from outer_damage_pack import own_pixels


SHEAR=.75/.66
CAP=80.0
# Crown: coarser pale limestone blocks and sloped broken ashlar quoins,
# different contours/fragment scale from Star's narrow red-brick courses.
SHAPE=((-1.12,.54),(-1,-.19),(-.78,-.35),(-.65,-.65),(-.41,-.63),
       (-.30,-.95),(.06,-1),(.29,-.91),(.45,-.56),(.76,-.49),(.90,-.19),(1.12,.49))

def projected(poly,side,z,spread=True):
    top=-CAP*.75
    p=scale(poly,1,-.66,origin=(0,0))
    if side in ('front','rear'):
        # Raked core, all depths project into the same damaged strip.
        return translate(p,0,top).buffer(4 if spread else 0,join_style='bevel')
    return MultiPoint([(x,y-sh*.75) for x,y in p.exterior.coords for sh in (z,94)]).convex_hull.buffer(4,join_style='bevel')

def blocked_towers(c,near_y=None):
    shapes=[]
    for t in c.towers:
        # Ground on the south-facing foreground lip can occlude a tower behind
        # it. Don't score that actual visible facade as hidden by a rectangle.
        if near_y is not None and near_y>t['y']+t['r']*.82:continue
        x,y,r,h=t['x'],t['y']*.66,t['r'],t['h']
        b=box(x-r-1,y-h*.75-r*.52,x+r+1,y+r*.66+2)
        top=Polygon([(x-r-2,y-h*.75),(x,y-(h+r*1.5)*.75-2),(x+r+2,y-h*.75)])
        shapes.append(b.union(top))
    return unary_union(shapes)

def candidate(c,P,mass,rings,gate_cover,tower_cover,side,k,rank,xy,span,grade,primary,seed):
    pt=Point(xy);ring=min(rings,key=lambda r:r.distance(pt));d=ring.project(pt)
    p,q=ring.interpolate((d-1.25)%ring.length),ring.interpolate((d+1.25)%ring.length)
    dx,dy=q.x-p.x,q.y-p.y;length=math.hypot(dx,dy)
    if length<.01:return
    dx,dy=dx/length,dy/length;nx,ny=dy,-dx
    if mass.covers(Point(pt.x+1.4*nx,pt.y+1.4*ny)):nx,ny=-nx,-ny
    vert=side in ('front','rear')
    rr=random.Random(seed)
    # A heavy primary wound reaches 39–46% of the actual platform width.
    # The smaller opposite edge loses an independent tooth/short strip.
    depth=(span*rr.uniform(.39,.46) if primary else span*rr.uniform(.15,.20))
    depth=min(92 if primary else 39,max(26 if primary else 12,depth))
    if grade==1: depth*=.52 if primary else .59
    w=rr.uniform(22,28) if primary else rr.uniform(16,20)
    if grade==1:w*=.68 if primary else .72
    z=rr.uniform(25,32) if grade==2 else rr.uniform(55,61)
    if not primary:z+=8 if grade==2 else 4.5
    sign=rr.choice((-1,1));cut=[]
    for u,v in SHAPE:
        a=u*w*sign*rr.uniform(.96,1.04);b=v*depth*rr.uniform(.95,1.04)
        cut.append((pt.x+a*dx+b*nx,-(pt.y+a*dy+b*ny)))
    owner=own_pixels(P,side,k)
    strip=(box(-9000,-(k+1)*64+3,9000,-k*64-3) if vert else
           box(P.WEST+k*64+2.5,-9000,P.WEST+(k+1)*64-2.5,9000))
    poly=Polygon(cut).buffer(0).intersection(strip)
    # Protect the full pair envelopes at every depth. E/W shear makes the
    # inverse screen rectangle in the z=80 plane valid throughout the incision.
    if vert and not gate_cover.is_empty:
        keep=scale(translate(gate_cover,0,CAP*.75),1,-1/.66,origin=(0,0))
        poly=poly.difference(keep)
    polys=list(parts(poly,'Polygon'))
    if not polys:return
    poly=max(polys,key=lambda p:p.area)
    if poly.area<20:return
    silhouette=projected(poly,side,z).intersection(owner).difference(gate_cover)
    visible=silhouette.difference(blocked_towers(c,pt.y) if not vert else tower_cover)
    visible_area=visible.area
    if silhouette.area<20:return
    # Prefer candidate genuinely outside a tower silhouette. Clipped masonry
    # must also be broad enough in the projected view.
    weight=visible_area*(.52+.48*visible_area/silhouette.area)
    # South-facing masonry genuinely appears in the tactical projection.
    # Favor the near face on N/S while scoring both lips and the tower occlusion.
    if (side=='north' and rank==1) or (side=='south' and rank==0):weight*=1.38
    shape=poly.intersection(scale(mass,1,-1,origin=(0,0)))
    if shape.area<18:return
    edges=poly.boundary.intersection(scale(mass.buffer(-4),1,-1,origin=(0,0)))
    lines=[list(l.coords) for l in parts(edges,'LineString') if l.length>2.5]
    data=dict(side=side,k=k,lip=rank,seed=seed,center=[pt.x,-pt.y],axis=[dx,-dy],outer=[nx,-ny],
              footprint=list(poly.exterior.coords)[:-1],bounds=poly.bounds,width=w,deep=depth,
              ceiling=z,shear=vert,span=span,core_lines=lines,visible_area=round(visible_area,2))
    return (weight,data)

def choose(c,P,R):
    mass=wall_mass(c,P);rings=[r for p in parts(mass,'Polygon') for r in (p.exterior,*p.interiors)]
    gate_cover=Polygon()
    towers=blocked_towers(c);light=[];heavy=[]
    for side,k,bounds in module_bounds(c,P):
        vert=side in ('front','rear')
        if k in (0,(P.FRONT if vert else P.SIDE)-1):continue
        possible=[]
        for a in (.50,.33,.67,.19,.81,.42,.58,.12,.88,.25,.75):
            u=k*64+64*a+(0 if vert else P.WEST)
            cross=(LineString([(-3600,u),(800,u)]) if vert else LineString([(u,-1800),(u,3600)]))
            for g in parts(cross.intersection(mass).intersection(box(*bounds)),'LineString'):
                if g.length<9:continue
                pts=list(g.coords)
                order=lambda p:{'front':-p[0],'rear':p[0],'north':p[1],'south':-p[1]}[side]
                for lip,xy in enumerate(sorted((pts[0],pts[-1]),key=order)):
                    if mass.boundary.distance(Point(xy))>1.5:continue
                    possible.append((lip,xy,g.length))
        seed=734397+('front','rear','north','south').index(side)*8173+k*1487
        def opts(primary,restrict=None):
            found=[]
            for lip,xy,width in possible:
                if restrict is not None and lip!=restrict:continue
                s=seed+lip*13747
                h=candidate(c,P,mass,rings,gate_cover,towers,side,k,lip,xy,width,2,primary,s)
                l=candidate(c,P,mass,rings,gate_cover,towers,side,k,lip,xy,width,1,primary,s)
                if not h or not l:continue
                score=h[0]+l[0]*.62
                found.append((score,l[1],h[1]))
            return sorted(found,key=lambda t:t[0])
        primary=opts(True)
        if not primary:
            raise ValueError(f'no primary {side} {k}')
        _,l,h=primary[-1]
        second=opts(False,1-h['lip'])
        pairs=[(l,h)]
        if second and second[-1][0]>90:
            l2,h2=second[-1][1:]
            # Never merge two holes into an accidental through-breach.
            if Polygon(h['footprint']).distance(Polygon(h2['footprint']))>6:
                pairs.append((l2,h2))
        for l,h in pairs:
            joined=Polygon(h['footprint']).union(Polygon(l['footprint'])).buffer(0)
            if joined.geom_type!='Polygon':raise ValueError((side,k,'nonnested footprint'))
            h['bounds']=joined.bounds;h['footprint']=list(joined.exterior.coords)[:-1]
            h['ceiling']=min(l['ceiling']-10,h['ceiling'])
            h['core_lines']=[list(g.coords) for g in parts(joined.boundary.intersection(scale(mass.buffer(-4),1,-1,origin=(0,0))),'LineString') if g.length>2.5]
            light.append(l);heavy.append(h)
    assert len({(a['side'],a['k']) for a in light})==94
    return light,heavy

def decorative_scars(c,P,light,heavy):
    # North/south side-gate and flank turrets are authored masonry in the
    # same wall texture. The four independent gate pairs and corner actors
    # must never be damaged through this path.
    from collections import defaultdict
    groups=defaultdict(list)
    for q in light:groups[q['side'],q['k']].append(q)
    result={1:[],2:[]}
    for (side,k),sites in groups.items():
        if side not in ('north','south') or sum(v['visible_area'] for v in sites)>230:continue
        lo=P.WEST+k*64+5;hi=P.WEST+(k+1)*64-5
        candidates=[]
        for i,t in enumerate(c.towers):
            if t['key']=='corner' or t['key'].startswith(('front','rear')):continue
            if side=='north' and t['y']>=80:continue
            if side=='south' and t['y']<=P.SPAN-80:continue
            if t['shape']!='round':continue
            xmin=max(lo,t['x']-t['r']*.72);xmax=min(hi,t['x']+t['r']*.72)
            if xmax-xmin<8:continue
            # The near/south face of a North tower can be hidden by the wall.
            # Put its scar above the walking surface if the wall is in front.
            zz=100 if side=='north' else 55
            rank=(xmax-xmin)-abs((lo+hi)*.5-t['x'])*.1
            candidates.append((rank,i,t,xmin,xmax,zz))
        if not candidates:continue
        _,i,t,left,right,z=max(candidates,key=lambda q:q[0])
        rr=random.Random(63319+('north','south').index(side)*983+k*153)
        x=rr.uniform(left+(right-left)*.35,left+(right-left)*.65)
        z+=rr.uniform(-4,4)
        physical_y=t['y']+math.sqrt(max(1,t['r']**2-(x-t['x'])**2))
        for grade in (1,2):
            span=(9.5,17.9)[grade-1];height=(8.5,17.5)[grade-1]
            result[grade].append(dict(side=side,k=k,tower_index=i,seed=sites[0]['seed']+777,
                tower_x=t['x'],tower_y=t['y'],radius=t['r'],x=x,z=z, half_w=span,half_h=height,
                depth=(3.1,8.5)[grade-1],face_world_y=physical_y,
                x_limits=[P.WEST+k*64+3,P.WEST+(k+1)*64-3]))
    return result

def plane(loc,z):
    geom=[]
    for a in loc:
        if z<=a['ceiling']:continue
        p=Polygon(a['footprint'])
        if a['shear']:p=translate(p,0,max(0,CAP-z)*SHEAR)
        geom.append(p)
    return unary_union(geom)

def compile_plan(c,P,loc):
    ops=[];ls=sorted({a['ceiling'] for a in loc})
    layers=[0,20,30,40,50,60,70,80,100]
    # Quantize floor levels to native course multiples. At every interval,
    # subtract one actual translated clip, not a fake dark texture.
    for a in loc:a['ceiling']=max(t for t in layers if t<=a['ceiling'])
    masks={}; source=P.parts(c)
    def gone(z):
        if z not in masks:masks[z]=plane(loc,z)
        return masks[z]
    for op in source:
        if op['op']!='prism' or op['mat'] not in ('bed','mortar','dressed','flag','turf') or op['z1']<20:
            ops.append(op);continue
        p=Polygon(op['rings'][0],op['rings'][1:])
        if not p.is_valid:p=p.buffer(0)
        z0,z1=op['z0'],op['z1']
        # The actual load-bearing mass is carved into a raked staircase.
        # Other masonry parts retain their exact originals outside the cut.
        heights=[z0]+[t for t in layers if z0<t<z1]+[z1]
        pieces=[]
        for lo,hi in zip(heights,heights[1:]):
            cut=gone((lo+hi)*.5)
            if cut.is_empty or not p.intersects(cut):q=p
            else:q=p.difference(cut)
            pieces.append((lo,hi,q))
        if len(pieces)==1 and pieces[0][2].equals(p):
            ops.append(op);continue
        # Join adjacent identical slices, avoiding coincident caps on unchanged areas.
        joined=[]
        for lo,hi,q in pieces:
            if joined and joined[-1][2].equals(q):joined[-1]=(joined[-1][0],hi,q)
            else:joined.append((lo,hi,q))
        for lo,hi,q in joined:
            ops.extend(poly_op(dict(op,z0=lo,z1=hi),q))
    return dict(look=c.look,towers=c.towers,gates=c.gates,guns=c.guns,ops=ops,impact_sites=loc,
                debris_profile=dict(name='crown_r2',chip=1.13,cloud=20),crown_r2=True)

def main():
    a=argparse.ArgumentParser()
    a.add_argument('--recipes',type=Path,required=True);a.add_argument('--source',type=Path,required=True);a.add_argument('--work',type=Path,required=True)
    f=a.parse_args();sys.path.insert(0,str(f.recipes));import plan as P
    row=json.loads((f.source/'keeps.json').read_text())['1'];c=P.crown();f.work.mkdir(parents=True,exist_ok=True)
    light,heavy=choose(c,P,row)
    facades=decorative_scars(c,P,light,heavy)
    for stage,loc in [(1,light),(2,heavy)]:
        plan=compile_plan(c,P,loc);plan['facade_scars']=facades[stage]
        (f.work/f'crown_{stage}.json').write_text(json.dumps(plan,separators=(',',':')))
        print('grade',stage,'sites',len(loc),'original module keys',len(set((a['side'],a['k']) for a in loc)),'ops',len(plan['ops']),'static stone fascia scars',len(facades[stage]))
    for l,h in zip(light,heavy):
        assert [l[k] for k in ('side','k','lip','center','seed')]==[h[k] for k in ('side','k','lip','center','seed')]
        assert Polygon(l['footprint']).difference(Polygon(h['footprint'])).area<1e-6
    print('Nested staged physical cut geometry, pair tower definitions untouched')
if __name__=='__main__':main()
