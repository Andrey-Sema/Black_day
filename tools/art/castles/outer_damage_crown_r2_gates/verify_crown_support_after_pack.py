"""Physical support coverage in the actual final zero gate-underlay atlas."""
import argparse,ast,json
from pathlib import Path
import numpy as np
from PIL import Image
p=argparse.ArgumentParser()
for k in ("repo","packer","pilot","raw","packed","prior","support","out"):p.add_argument("--"+k,type=Path,required=True)
p.add_argument("--garden-dir",type=Path);p.add_argument("--only-state",choices=("even","odd","all"))
a=p.parse_args()
idx=json.loads((a.repo/"assets/art/fortress/keeps/keeps.json").read_text())
f=next(n for n in ast.parse(a.packer.read_text()).body if isinstance(n,ast.FunctionDef) and n.name=="patch")
scope={'np':np,'cells':idx['1']['cells'],'d':idx['density']};exec(compile(ast.Module([f],[]),str(a.packer),'exec'),scope)
patch=scope['patch'];plane=np.asarray(Image.open(a.support).convert("L"));shape=plane.shape
def rgba(L):
 out=np.zeros((*L.shape,4),np.uint8);out[...,3]=L;return out
support=rgba(plane)
def read(root):
 stem=root/"castle_1_gate_pairs";return json.loads(stem.with_suffix(".json").read_text())["gates"],Image.open(stem.with_name(stem.name+"_underlay.png")).convert("RGBA")
new,nim=read(a.packed);old,oim=read(a.prior)
def alpha(im,r):
 x,y,w,h=r;return np.asarray(im.crop((x,y,x+w,y+h)))[...,3]
result={};total_missing=total_bank_miss=0
states=(a.only_state,) if a.only_state else ("even","odd","all")
for state in states:
 atlas=np.asarray(Image.open(a.pilot/"export"/f"1_{state}.webp").convert("RGBA"))
 garden=rgba(np.asarray(Image.open(a.garden_dir/f"west_garden_rim_{state}_native_L8.png").convert("L"))) if a.garden_dir else None
 for gate in ("front9","front16","rear9","rear16"):
  g=new[gate];geo=g["world_rect"];dims=g["cells"][0][2:]
  ref=patch(atlas,geo,dims)[...,3]
  physical_alpha=patch(support,geo,dims)[...,3]
  garden_alpha=patch(garden,geo,dims)[...,3] if garden is not None else np.zeros_like(physical_alpha)
  r=a.raw/gate
  with np.load(r/f"mask_{state}.npz") as f:cut=f["cut"]
  with np.load(r/f"physical_zero_rays_{state}.npz",allow_pickle=False) as f:
   bank=(f["cut_subrays"]&np.isfinite(f["bank_depth"])).any(axis=-1)
   selected=np.isfinite(np.where(f["cut_subrays"],f["bank_depth"],f["static_depth"])).any(axis=-1)
  base_alpha=alpha(oim,old[gate]["wall_cells"][state]);actual=alpha(nim,g["wall_cells"][state])
  reg=(physical_alpha>=200)&(cut>=200)&(ref>=100)
  old_lost=int(np.count_nonzero(reg&(base_alpha<100)))
  new_lost=int(np.count_nonzero(reg&(actual<100)))
  missing_bank=int(np.count_nonzero(reg&(~bank|~selected)))
  strict=(physical_alpha>=215)&(cut>=215)&(ref>=170)&bank
  rim=(garden_alpha>=200)&(cut>=200)&(ref>=100)
  rim_loss=int(np.count_nonzero(rim&(actual<100)))
  rim_bank_miss=int(np.count_nonzero(rim&(~bank|~selected)))
  reg_loss=(reg&(base_alpha>=100)&(actual<100)).sum()
  result[f"{gate}:{state}"]={"true_support_roi":int(reg.sum()),"old_missing":old_lost,"new_missing":new_lost,
    "true_support_missing_physical_bank_or_selected_rays":missing_bank,"previously_kept_support_lost":int(reg_loss),
    "strict_true_support_roi":int(strict.sum()),"strict_missing":int(np.count_nonzero(strict&(actual<100))),
    "physical_garden_roi":int(rim.sum()),"physical_garden_missing":rim_loss,"garden_missing_physical_bank":rim_bank_miss}
  total_missing+=new_lost+rim_loss;total_bank_miss+=missing_bank+rim_bank_miss
report={"scope":"actual physical R2 zero bank/stock/cut rays + final underlay pixels","states":states,
        "total_supported_missing":total_missing,"total_missing_physical_bank":total_bank_miss,"pairs":result}
a.out.write_text(json.dumps(report,indent=2)+"\n")
print(json.dumps(report,indent=2))
raise SystemExit(0 if total_missing==0 and total_bank_miss==0 else 1)
