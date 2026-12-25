"""Sarven mercenaries R5: physically retained torso-local ladder stow.

Only the two existing mercenary appearances are touched. Author a permanent
visible keeper as real mesh attached to the existing rear sling; no image
paint, object visibility changes, body or ground-action animation changes.
"""
from pathlib import Path
import sys, math, argparse
from mathutils import Vector,Quaternion
import bpy
P=Path(__file__).resolve().parent
sys.path[:0]=[str(P.parent),str(P.parent/'g-r4')]
import bake_mercenaries as base
from gallowglass_r4_bake import author as previous_axe
from union_kit import mesh,bind,ellipsoid,ribbon,tube
from infantry_rig import render_frame,render_mask,scene_camera,VIEW_ROWS,SIDE_ROWS
previous_sword=base.author

# Spine-local coordinates in the agreed fictional model's authored rest space.
# Both keepers are sewn to the existing diagonal rear harness, not suspended
# from an invisible animation transform. The actual back strap passes here.
ATTACH=Vector((-.031375,.1623,1.320))
CENTER=Vector((-.031375,.1975,1.320))

def mount(role):
    g=role=='gallowglass'
    axis=Vector((-.700,0,.714) if g else (.720,0,-.694)).normalized()
    q=Vector((0,0,1)).rotation_difference(axis)
    # Blade broad face remains parallel to the back. Keep hand guard seated
    # immediately above its keeper; axe sleeve grips the shaft itself.
    station=.420 if g else .303
    p=CENTER-axis*station
    return p,q,station

def topology_ring(r,role,m,center,q,t):
    """Closed padded keeper/liner, connected at the actual back strap."""
    g=role=='gallowglass'
    n=24; axial=.040 if g else .035
    loops=[]
    for z in (-axial/2,axial/2):
        for outside in (False,True):
            v=[]
            for j in range(n):
                a=math.tau*j/n
                if g:
                    # Contoured lining seats on the shaft itself.
                    rx=.01495+(.007 if outside else 0)
                    ry=rx
                else:
                    # Flattened contour around the authored blade cross-section.
                    rx=.0437+(.009 if outside else 0); ry=.0052+(.008 if outside else 0)
                v.append(center+q@Vector((rx*math.cos(a),ry*math.sin(a),z)))
            loops.extend(v)
    faces=[]
    for j in range(n):
        k=(j+1)%n
        faces.extend(((j,k,2*n+k,2*n+j),(n+j,3*n+j,3*n+k,n+k),
                      (j,n+j,n+k,k),(2*n+j,2*n+k,3*n+k,3*n+j)))
    ob=mesh('Real padded leather retention keeper',loops,faces,m['dark'])
    # The seam and lining keep their natural shadowing during every action.
    bind(r,'spine',ob)
    # Material-specific stronger edge. Bronze dots anchor ends to the actual
    # carrying strap. This is deliberately a worn, unornamented equipment detail.
    vv=[]
    # Work in the same cross-section coordinates as both sleeve and sword.
    # Two stitched tabs physically bridge outer ring to base strap. Closed
    # dark pad intersects old ribbon, eliminating floating token geometry.
    # Seat both tongue ends on actual evaluated sleeve vertices, not an
    # approximate nearby position. That matters for the flat blade keeper.
    outer_rx=.01495+.007 if g else .0437+.009
    outer_ry=.01495+.007 if g else .0052+.008
    for sign in (-1,1):
        cp=center+q@Vector((sign*outer_rx*math.cos(math.pi/6),-outer_ry*.5,0))
        root=ATTACH+q@Vector((sign*(.014 if g else .025),0,0))
        # A short continuous strap from original leather to actual keeper shell.
        vs=[root+q@Vector((0,0,-.027)),cp+q@Vector((0,0,-.023)),
            cp+q@Vector((0,0,.023)),root+q@Vector((0,0,.027))]
        ob=mesh('Retention keeper stitched connecting tab',vs,[(0,1,2,3)],m['tan'],False)
        mod=ob.modifiers.new('Real sewn tab thickness','SOLIDIFY');mod.thickness=.008
        bind(r,'spine',ob)
        bind(r,'spine',ellipsoid('Keeper strap rivet',root+Vector((0,.006,0)),(.009,.006,.009),m['brass']))
    # Spine-bound bearing pad directly follows the former visible diagonal
    # strap's actual geometry at the point where it carries the keeper.
    vs=[ATTACH+q@Vector((-.029,0,-.034)),ATTACH+q@Vector((.029,0,-.034)),
        ATTACH+q@Vector((.029,0,.034)),ATTACH+q@Vector((-.029,0,.034))]
    ob=mesh('Retention keeper bearing patch on rear harness',vs,[(0,1,2,3)],m['dark'],False)
    mod=ob.modifiers.new('Real stitched bearing thickness','SOLIDIFY');mod.thickness=.012
    bind(r,'spine',ob)


def author(role,samples=24,ss=2):
    r=(previous_axe if role=='gallowglass' else previous_sword)(role,samples,ss)
    # Reuse exactly the existing materials to maintain the art vocabulary.
    mats={}
    # Blender can number the second copy; use existing harness/material on rig.
    sling=[ob for ob in r.owns if ob.name.startswith('Load-bearing visual leather equipment sling') and ob.type=='MESH']
    assert len(sling)==2
    mats['dark']=sling[0].data.materials[0]
    for key,prefix in (('tan','SU_oiled_leather'),('brass','SU_old_brass')):
        ob=next(ob for ob in r.owns if ob.type=='MESH' and any(mat.name.startswith(prefix) for mat in ob.data.materials if mat))
        mats[key]=next(mat for mat in ob.data.materials if mat and mat.name.startswith(prefix))
    p,q,t=mount(role);topology_ring(r,role,mats,CENTER,q,t)
    before=r.pose_hook
    def movement(r,action,i,var):
        before(r,action,i,var)
        if action!='climb':return
        b=r.delta('spine')
        r.set_prop('R',b@p,b.to_quaternion()@q)
    r.pose_hook=movement
    bpy.context.scene['real_stow_keeper']='Spine-local retained prop, permanent visible padded keeper joined to existing leather harness; both hands stay unchanged'
    return r


def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('role',choices=('gallowglass','landsknecht'))
    p.add_argument('--samples',type=int,default=24);p.add_argument('--mode',choices=('preview','full','source','climb'),default='preview')
    p.add_argument('--out',type=Path,required=True);a=p.parse_args(sys.argv[sys.argv.index('--')+1:]);dest=a.out/a.role;dest.mkdir(parents=True,exist_ok=True)
    r=author(a.role,a.samples,3 if a.mode=='preview' else 2)
    if a.mode in ('preview','source'):
        r.bake_actions();r.bake_actions(action_names=('attack',),variant=1);scene_camera('front')
        bpy.ops.wm.save_as_mainfile(filepath=str(dest/('sarven_'+a.role+'.blend')),compress=True)
    if a.mode=='source':return
    for view in ('front','side','back'):
        for state in SIDE_ROWS if view=='side' else VIEW_ROWS:
            if state=='reload' or a.mode=='climb' and state!='climb':continue
            if a.mode=='preview' and state not in ('idle','climb'):continue
            for f in range(6) if a.mode!='preview' else (0,3):
                for var in (0,1) if state=='attack' else (0,):
                    n=f'{view}_{state}_{f}_{var}';c=dest/(n+'.png');m=dest/(n+'_mask.png')
                    if c.exists() and m.exists():continue
                    render_frame(r,view,state,f,c,variant=var);render_mask(r,m)
if __name__=='__main__':main()
