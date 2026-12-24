"""One Crown physical wall source per Blender process, reuse accepted 64 actor colours/depths.

The original #384 published actor atlas verifies every cached colour texel. The accepted
camera and immutable actor construction inputs are pinned; the R2 work changes only wall
depths and the physically grounded static footing, never an actor pose or world rectangle.
"""
import hashlib
import json
import sys
from pathlib import Path
import numpy as np

a=dict(w[2:].split("=",1) for w in sys.argv if w.startswith("--") and "=" in w)
assert a["castle"]=="1" and a["state"]=="light"
script=Path(a["base-bake"]).resolve()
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
original_geometry={gate:(Path(a["out"])/gate/"geometry.json").read_bytes() for gate in gates}
for gate in gates:
    for filename,digest in proof["actor_inputs"][gate].items():
        assert hashlib.sha256((Path(a["out"])/gate/filename).read_bytes()).hexdigest()==digest,(gate,filename)
sys.path.insert(0,str(Path(a["r2-render"]).resolve().parent))
source=script.read_text()
def swap(old,new):
    global source
    assert source.count(old)==1, old
    source=source.replace(old,new)
swap("live=recipes/'outer_damage_render.py'","live=Path(a['r2-render']).resolve()")
# Existing actor cache has no signature field (original #384 renderer); the
# preflight has checked each SHA, geometry and all 64 accepted atlas cells.
swap('if ("signature" in f and f["signature"].item() == signature\n                    and f["z"].shape == (2,4,H,W,4)):\n                z = f["z"]',
     'if f["z"].shape == (2,4,H,W,4):\n                z = f["z"]')
# With identical geometry the old actor z arrays are kept byte-for-byte; no
# copies into fresh render caches that silently strip provenance.
scope={'__file__':str(script),'__name__':'__main__'}
exec(compile(source,str(script),'exec'),scope)
for gate,original in original_geometry.items():
    f=Path(a["out"])/gate/"geometry.json"
    assert json.loads(f.read_text())==json.loads(original),(gate,"physical gate rectangle changed")
    f.write_bytes(original)
