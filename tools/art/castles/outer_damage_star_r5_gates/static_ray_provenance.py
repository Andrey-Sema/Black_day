"""Persist a compact reproducibility contract for exact future bank-only art edits.

The static and stock arrays are actual camera rays over canonical geometry,
not masks recovered from aggregate actor visibility. They may be reused ONLY
when the canonical static geometry/plan/camera/rect/ray contract is identical.
"""
import argparse,hashlib,json
from pathlib import Path
import numpy as np
p=argparse.ArgumentParser()
for k in ("repo","raw","old-raw","legacy-recipes","plans","endcap","support","garden","wall-manifest","out"):p.add_argument("--"+k,type=Path,required=True)
a=p.parse_args()
def sha(q):return hashlib.sha256(q.read_bytes()).hexdigest()
def array_sha(arr):return hashlib.sha256(np.ascontiguousarray(arr).tobytes()).hexdigest()
static_sources=[a.repo/"tools/art/castles/bake.py",a.repo/"tools/art/bake_castle.py",a.repo/"tools/art/env_kit.py",
                a.repo/"assets/art/fortress/keeps/keeps.json",
                a.legacy_recipes/"bake_gate_pair_layers_all.py",*sorted((a.repo/"tools/art/bd").glob("*.py"))]
recipe={str(p.name if p.parent==a.legacy_recipes else p.relative_to(a.repo)):sha(p) for p in static_sources}
manifest={"version":1,"castle":2,"physical_ray_sampling":"4 quadrant rays .25/.75; canonical camera, density1.5, 2560x1824",
          "static_sources":recipe,"state_plan_sha256":{state:sha(a.plans/f"ruin_{state}.json") for state in ("even","odd","all")},
          "bank_recipe_sha256":{"legacy":sha(a.legacy_recipes/"outer_breach_rubble.py"),"R5_endcaps":sha(a.endcap),"R5_support":sha(a.support),"R5_garden":sha(a.garden)},
          "wall_source_manifest_sha256":sha(a.wall_manifest),"pairs":{}}
for gate in ("front9","front16","rear9","rear16"):
 r=a.raw/gate;old=a.old_raw/gate;g=json.loads((r/"geometry.json").read_text())
 row={"geometry":g,"actor_depth_sha256":sha(r/"actor_depth.npz"),"walls":{}}
 for state in ("even","odd","all"):
  cache=r/f"physical_zero_rays_{state}.npz"
  with np.load(cache,allow_pickle=False) as z:
   arrays={k:array_sha(z[k]) for k in ("static_depth","stock_depth","bank_depth","cut_subrays")}
   st=z["static_depth"];stock=z["stock_depth"]
   owned=np.rint(255*(np.isfinite(stock)&(stock<=st+.05)).mean(axis=-1)).astype(np.uint8)
  with np.load(old/f"mask_{state}.npz",allow_pickle=False) as f:prior=f["old"]
  row["walls"][state]={"physical_ray_cache_sha256":sha(cache),"array_sha256":arrays,
                        "raw_static_color_sha256":sha(r/f"wall_{state}.png"),
                        "raw_bank_color_sha256":sha(r/f"bank_{state}.png"),
                        "stock_ownership_difference_texels":int(np.count_nonzero(owned!=prior))}
 manifest["pairs"][gate]=row
a.out.write_text(json.dumps(manifest,indent=2)+"\n")
print("Physical static/bank ray provenance",len(manifest["pairs"])*3,"sources saved.")
