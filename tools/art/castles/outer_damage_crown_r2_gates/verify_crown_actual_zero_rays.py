"""Re-derive every 16-cell zero visibility mask from the actual retained four-ray depths."""
import argparse,json
from pathlib import Path
import numpy as np
from PIL import Image
p=argparse.ArgumentParser();p.add_argument("--raw",required=True,type=Path);p.add_argument("--out",required=True,type=Path);p.add_argument("--repo",required=True,type=Path);p.add_argument("--pilot",required=True,type=Path);p.add_argument("--only-state",choices=("even","odd","all"));a=p.parse_args()
idx=json.loads((a.repo/"assets/art/fortress/keeps/keeps.json").read_text());cells=idx["1"]["cells"];density=idx["density"]
def native_cut(state,geo):
    plane=np.asarray(Image.open(a.pilot/f"cutaway_{state}.png").convert("L"))
    assert plane.shape==(1832,2560) and set(np.unique(plane))<={0,255}
    plane=plane>127
    wx,wy,ww,wh=geo["world_rect"];W,H=geo["pixels"];result=np.zeros((H,W,4),bool)
    for j,(u,v) in enumerate(((.25,.25),(.75,.25),(.25,.75),(.75,.75))):
        X,Y=np.meshgrid(wx+(np.arange(W)+u)/density,wy+(np.arange(H)+v)/density)
        for x,y,w,h,ax,ay in cells:
            own=(X>=x)&(X<x+w)&(Y>=y)&(Y<y+h)
            result[...,j][own]=plane[np.floor(ay+(Y[own]-y)*density).astype(int),np.floor(ax+(X[own]-x)*density).astype(int)]
    return result
report={}
for gate in ("front9","front16","rear9","rear16"):
 r=a.raw/gate
 geo=json.loads((r/"geometry.json").read_text())
 with np.load(r/"actor_depth.npz",allow_pickle=False) as f:z=f["z"]
 for state in ((a.only_state,) if a.only_state else ("even","odd","all")):
  with np.load(r/f"physical_zero_rays_{state}.npz",allow_pickle=False) as f:
   static=f["static_depth"];bank=f["bank_depth"];stock=f["stock_depth"];cut=f["cut_subrays"]
  assert static.shape==bank.shape==stock.shape==cut.shape==z.shape[2:] and cut.dtype==bool
  assert np.array_equal(cut,native_cut(state,geo)),(gate,state,"actual raw cut differs from pinned native authored source")
  old=np.rint(255*(np.isfinite(stock)&(stock<=static+.05)).mean(axis=-1)).astype(np.uint8)
  c=np.rint(255*cut.mean(axis=-1)).astype(np.uint8)
  wall=np.where(cut,bank,static)
  expected=[]
  for slot in range(16):
   near,far=divmod(slot,4);act=np.minimum(z[0,near],z[1,far]);hits=np.isfinite(act)
   behind=hits&(wall+.05<act)
   expected.append(np.rint(255*behind.sum(axis=-1)/np.maximum(1,hits.sum(axis=-1))).astype(np.uint8))
  with np.load(r/f"mask_{state}.npz",allow_pickle=False) as f:
   assert np.array_equal(old,f["old"]) and np.array_equal(c,f["cut"]) and np.array_equal(expected,f["hide"]),(gate,state)
  report[f"{gate}:{state}"]={"four_subray_samples":int(cut.size),
     "actual_cut_subrays":int(cut.sum()),"physical_bank_hit_subrays_in_cut":int(np.count_nonzero(cut&np.isfinite(bank))),
     "visibility_cells_rederived":int(np.prod(np.asarray(expected).shape)),"exact":True,"authoritative_native_cut_exact":True}
a.out.write_text(json.dumps(report,indent=2)+"\n")
print("Exact actual static/stock/new physical bank/cut -> all",sum(v['visibility_cells_rederived'] for v in report.values()),"zero actor visibility cells re-derived")
