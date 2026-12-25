"""Black Day cosmetic sprites. Physically connected ladder carry keepers.
Only exact frozen Spearman and Rondashier Sarven appearances. No game behavior."""
from pathlib import Path
from math import pi,sin,cos,tau
import argparse,sys
import bpy
from mathutils import Vector,Quaternion
P=Path(__file__).resolve().parent
sys.path[:0]=[str(P/'legacy/sarven-melee'),str(P/'legacy/rig')]
from bake_union import author as legacy_author
from union_kit import bind,mesh,ellipsoid
from infantry_rig import render_frame,render_mask,scene_camera,VIEW_ROWS,SIDE_ROWS

# Existing rear diagonal spine-local strap points in exact frozen source.
# The rest of the authored costume is unchanged.
SPEAR_A=Vector((.005,.131,1.246))
SHIELD_A=Vector((.067,.118,1.181))
N=24

def spec(role):
 if role=='spearman':
    a=SPEAR_A
    c=a+Vector((0,.041,0))
    q=Vector((0,0,1)).rotation_difference(Vector((-.48,0,.877)).normalized())
    return dict(anchor=a,center=c,ring_rot=q,prop_rot=q,prop_origin=c-(q@Vector((0,0,.31))),side='R',inner=.01222,outer=.02022,width=.034)
 a=SHIELD_A
 c=a+Vector((0,.036,0))
 q=Quaternion((0,0,1),pi)
 # The existing curved transverse shield grip is centred near the local origin.
 qr=Vector((0,0,1)).rotation_difference(q@Vector((1,0,0)))
 return dict(anchor=a,center=c,ring_rot=qr,prop_rot=q,prop_origin=c,side='L',inner=.01185,outer=.02085,width=.038)

def add_keeper(r,role,k):
    center,anchor,q=k['center'],k['anchor'],k['ring_rot']
    n=N;w=k['width'];ir,orr=k['inner'],k['outer']
    sling=next(o for o in r.owns if o.name.startswith('Waxed diagonal carrying strap.001'))
    dark=sling.data.materials[0]
    m2=next(m for m in bpy.data.materials if m.name.startswith('SU_oiled_leather'))
    vv=[]
    for z in (-w/2,w/2):
      for rad in (ir,orr):
        for i in range(n):
          phi=tau*i/n
          vv.append(center+q@Vector((rad*cos(phi),rad*sin(phi),z)))
    faces=[]
    for j in range(n):
      i=(j+1)%n
      faces.extend(((j,i,2*n+i,2*n+j),(n+j,3*n+j,3*n+i,n+i),
                   (j,n+j,n+i,i),(2*n+j,2*n+i,3*n+i,3*n+j)))
    ob=mesh('Actual climb leather retaining sleeve',vv,faces,dark)
    bind(r,'spine',ob)
    # Attach both sewn tabs on precise outer ring lines whose Y points toward
    # the existing back harness. Bridge the join with actual leather volume.
    for idx,sg in ((16,-1),(20,1)):
        # both indices are below the ring (negative Y in the shared rest frame)
        i=(idx if role=='spearman' else idx)
        t0,t1=vv[n+i],vv[3*n+i]
        root=anchor+q@Vector((sg*.012,0,0))
        vr=[root+q@Vector((0,0,-w*.73)),t0,t1,root+q@Vector((0,0,w*.73))]
        o=mesh('Actual sewn keeper connector',vr,[(0,1,2,3)],m2,False)
        z=o.modifiers.new('Physical leather thickness','SOLIDIFY');z.thickness=.008
        bind(r,'spine',o)
    # Sew the new fixture into the existing diagonal strap instead of the air.
    vs=[anchor+q@Vector((-.031,0,-w*.82)),anchor+q@Vector((.031,0,-w*.82)),
        anchor+q@Vector((.031,0,w*.82)),anchor+q@Vector((-.031,0,w*.82))]
    o=mesh('Actual keeper bearing patch on original rear strap',vs,[(0,1,2,3)],dark,False)
    z=o.modifiers.new('Bearing patch thickness','SOLIDIFY');z.thickness=.010
    bind(r,'spine',o)

def author(role,samples=24,ss=2):
    r=legacy_author(role,samples,ss)
    k=spec(role)
    add_keeper(r,role,k)
    prior=r.pose_hook
    def pose(r,action,col,var):
        if prior:prior(r,action,col,var)
        if action=='climb':
            f=r.delta('spine')
            r.set_prop(k['side'],f@k['prop_origin'],f.to_quaternion()@k['prop_rot'])
    r.pose_hook=pose
    bpy.context.scene['cosmetic_stow_followup']='Real torso-local retaining sleeve on original rear strap; original pose, weapons, role, culture and body unchanged'
    return r

def main():
 p=argparse.ArgumentParser(description=__doc__)
 p.add_argument('role',choices=('spearman','rondashier'))
 p.add_argument('--mode',choices=('proof','full','source','climb'),default='proof')
 p.add_argument('--out',type=Path,required=True)
 p.add_argument('--samples',type=int,default=24)
 a=p.parse_args(sys.argv[sys.argv.index('--')+1:])
 dest=a.out/a.role;dest.mkdir(parents=True,exist_ok=True)
 r=author(a.role,a.samples,2)
 if a.mode=='source':
    r.bake_actions();r.bake_actions(action_names=('attack',),variant=1);scene_camera('front')
    bpy.ops.wm.save_as_mainfile(filepath=str(dest/f'sarven_{a.role}.blend'),compress=True)
    return
 for v in ('side','front','back'):
    for s in SIDE_ROWS if v=='side' else VIEW_ROWS:
     if s=='reload' or (a.mode=='climb' and s!='climb') or (a.mode=='proof' and s not in ('climb','idle')):continue
     for n in ((0,3) if a.mode=='proof' else range(6)):
      for var in ((0,1) if s=='attack' else (0,)):
       k=f'{v}_{s}_{n}_{var}'
       if (dest/f'{k}.png').is_file() and (dest/f'{k}_mask.png').is_file():continue
       render_frame(r,v,s,n,dest/f'{k}.png',variant=var);render_mask(r,dest/f'{k}_mask.png')
if __name__=='__main__':main()
