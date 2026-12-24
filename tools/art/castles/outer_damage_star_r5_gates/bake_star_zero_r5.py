"""Actual Star R5 zero pair ray/colour compositor: old low rubble + new torn
ends + exact isolated West flank/footing, as physically rendered by authors."""
import sys
import json
from pathlib import Path

a=dict(w[2:].split("=",1) for w in sys.argv if w.startswith("--") and "=" in w)
assert a["castle"]=="2" and a["state"] in ("even","odd","all")
assert a.get("whole-only")=="1", "Exact whole physical meshes only; rejected partial face removal must not enter production."
base=Path(a["base-bake"]).resolve()
sys.path[:0]=[str(Path(a["endcap-helper"]).resolve().parent),str(Path(a["support-helper"]).resolve().parent),
             str(Path(__file__).resolve().parent)]
from star_r5_endcaps import add_endcaps
from star_west_footing import add_star_west_bank
from cull_gate_camera_scene import reduce
if "garden-helper" in a:
    sys.path.insert(0,str(Path(a["garden-helper"]).resolve().parent))
    from star_west_garden_rim import add_star_west_garden_rim
else:
    def add_star_west_garden_rim(env,state):return set()
sites=json.loads(Path(a["endcap-plan"]).read_text())["sites"]
s=base.read_text()
def swap(old,new):
    global s
    assert s.count(old)==1,old
    s=s.replace(old,new)
swap("""    env['materials']()
    env['masonry']()
    original_stock(env)
    for fn in ('gates','guns','rocks','ivy'):
        env[fn]()""",
"""    print('STAR R5 zero canonical materials',state,flush=True)
    env['materials']()
    print('STAR R5 zero canonical masonry start',state,flush=True)
    env['masonry']()
    print('STAR R5 zero canonical stock towers start',state,flush=True)
    original_stock(env)
    for fn in ('gates','guns','rocks','ivy'):
        print('STAR R5 zero canonical',state,fn,flush=True)
        env[fn]()
    print('STAR R5 zero canonical geometry finished',state,flush=True)""")
swap("    banks=set(scene.objects)-before",
'''    banks=set(scene.objects)-before
    # The wall artists' source atlas keeps the accepted old rubble and adds
    # these exact new authored meshes in the fully cut replacement. This
    # is one real physical render/depth group, not opaque overlay patches.
    caps=add_endcaps(env,sites,variant=state,phase='both')
    support=add_star_west_bank(env)
    assert caps and support
    rim=add_star_west_garden_rim(env,state)
    banks |= caps | support | rim
    print('STAR R5 zero bank physical meshes',state,len(caps),len(support),len(rim),flush=True)''')
swap("        if banks:\n            wall_z=np.where(cut,depth(banks),wall_z)",
"""        if banks:
            true_bank_z=depth(banks)
            np.savez_compressed(output/f'physical_zero_rays_{state}.npz',
                                static_depth=wall_z,bank_depth=true_bank_z,
                                stock_depth=orig_z,cut_subrays=cut)
            wall_z=np.where(cut,true_bank_z,wall_z)""")
swap("for key in names:\n    bake_gate(key)",
     "trim_local_scene(globals(),Path(a['out'])/('local-zero-'+state+'-proof.json'))\nfor key in names:\n    bake_gate(key)")
scope={"__file__":str(base),"__name__":"__main__","add_endcaps":add_endcaps,
       "add_star_west_bank":add_star_west_bank,"add_star_west_garden_rim":add_star_west_garden_rim,"sites":sites,"trim_local_scene":reduce}
exec(compile(s,str(base),"exec"),scope)
