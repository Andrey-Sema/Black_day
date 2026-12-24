"""Actual Crown zero layers with physically grounded static flank in the bank depth."""
import hashlib
import json
import sys
from pathlib import Path
import numpy as np
from mathutils import Vector

a=dict(w[2:].split("=",1) for w in sys.argv if w.startswith("--") and "=" in w)
assert a["castle"]=="1" and a["state"] in ("even","odd","all")
assert a.get("whole-only")=="1"
base=Path(a["base-bake"]).resolve()
proof=json.loads(Path(a["actor-proof"]).read_text())
plan=json.loads(Path(a["plan"]).read_text())
basis=hashlib.sha256(json.dumps([plan["look"],plan["towers"],plan["gates"]],sort_keys=True).encode()).hexdigest()
assert basis==proof["static_actor_geometry_sha256"],"Accepted Crown actor geometry changed"
sources={"repo":Path(a["repo"]).resolve(),"legacy-recipes":Path(a["recipes"]).resolve()}
for name,digest in proof["original_physical_inputs"].items():
    kind,filename=name.split("/",1)
    p=sources[kind]/filename
    assert hashlib.sha256(p.read_bytes()).hexdigest()==digest,("Actor source changed",p)
state=a["state"]
gates=tuple(a.get("gates","front9,front16,rear9,rear16").split(","))
assert gates==("front9","front16","rear9","rear16")
original_geometry={g:(Path(a["out"])/g/"geometry.json").read_bytes() for g in gates}
for gate in gates:
    for filename,digest in proof["actor_inputs"][gate].items():
        assert hashlib.sha256((Path(a["out"])/gate/filename).read_bytes()).hexdigest()==digest,(gate,filename)
sys.path[:0]=[str(Path(a["footing-helper"]).resolve().parent),
             str(Path(a["bank-helper"]).resolve().parent),str(Path(__file__).resolve().parent)]
from crown_west_bank import add_crown_west_bank
from cull_gate_camera_scene import reduce
source=base.read_text()
def swap(old,new):
    global source
    assert source.count(old)==1,old
    source=source.replace(old,new)
swap("bank_source=recipes/'outer_breach_rubble.py'","bank_source=recipes/'outer_damage_crown'/'outer_breach_rubble.py'")
swap('if ("signature" in f and f["signature"].item() == signature\n                    and f["z"].shape == (2,4,H,W,4)):\n                z = f["z"]',
     'if f["z"].shape == (2,4,H,W,4):\n                z = f["z"]')
swap("""    env['materials']()
    env['masonry']()
    original_stock(env)
    for fn in ('gates','guns','rocks','ivy'):
        env[fn]()""","""    print('CROWN zero canonical materials',state,flush=True)
    env['materials']()
    print('CROWN zero canonical masonry',state,flush=True)
    env['masonry']()
    print('CROWN zero canonical stock towers',state,flush=True)
    original_stock(env)
    for fn in ('gates','guns','rocks','ivy'):
        print('CROWN zero canonical',state,fn,flush=True)
        env[fn]()
    print('CROWN zero canonical complete',state,flush=True)""")
swap("    banks=set(scene.objects)-before",
"""    banks=set(scene.objects)-before
    support=add_crown_west_bank(env)
    assert support
    banks |= support
    # The isolated canonical support is bank-only (cut==255), never a second
    # static duplicate covering a surviving module.
    print('CROWN actual bank+isolated grounded support',state,len(support),flush=True)""")
swap("""        if banks:
            wall_z=np.where(cut,depth(banks),wall_z)""",
"""        if banks:
            true_bank_z=depth(banks)
            np.savez_compressed(output/f'physical_zero_rays_{state}.npz',
                                static_depth=wall_z,bank_depth=true_bank_z,
                                stock_depth=orig_z,cut_subrays=cut)
            wall_z=np.where(cut,true_bank_z,wall_z)""")
swap("for key in names:\n    bake_gate(key)",
     "trim_local_scene(globals(),Path(a['out'])/('local-zero-'+state+'-proof.json'))\nfor key in names:\n    bake_gate(key)")
scope={"__file__":str(base),"__name__":"__main__","add_crown_west_bank":add_crown_west_bank,
       "trim_local_scene":reduce}
exec(compile(source,str(base),"exec"),scope)
for gate,original in original_geometry.items():
    f=Path(a["out"])/gate/"geometry.json"
    assert json.loads(f.read_text())==json.loads(original),(gate,"geometry changed")
    f.write_bytes(original)
