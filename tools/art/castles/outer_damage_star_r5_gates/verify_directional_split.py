"""Conditional visual/source-selection proof only; no production renderer edits.

Same 120 actual mixed west band cases. Any new removal of a physically
grounded low bank or unoccluded actor is a failure. Top cap and isolated
cases must remain exact. Uses the actual retained R5 source ray caches.
"""
import argparse,base64,json,zlib
from pathlib import Path
import numpy as np
from PIL import Image

p=argparse.ArgumentParser()
for k in ("packed","raw","out"):p.add_argument("--"+k,type=Path,required=True)
p.add_argument("--include-east",action="store_true",help="add the same physical QA over east gate pairs")
a=p.parse_args();stem=a.packed/"castle_2_gate_pairs"
meta=json.loads(stem.with_suffix(".json").read_text())["gates"]
actors=Image.open(stem.with_suffix(".png")).convert("RGBA")
walls=Image.open(stem.with_name(stem.name+"_underlay.png")).convert("RGBA")
def crop(im,rect):
 x,y,w,h=rect;return np.asarray(im.crop((x,y,x+w,y+h))).astype(np.int64)
def pair(key,state,index):
 row=meta[key];A=crop(actors,row["cells"][index]);B=crop(walls,row["wall_cells"][state])
 H,W=A.shape[:2]
 hide=np.frombuffer(zlib.decompress(base64.b64decode(row["visibility"][state])),np.uint8).reshape(16,H,W)[index].astype(np.int64)
 av=(A[...,3]*(255-hide)+127)//255
 wa=av*255;wb=B[...,3]*(255-av);t=wa+wb
 rgb=(A[...,:3]*wa[...,None]+B[...,:3]*wb[...,None]+t[...,None]//2)//np.maximum(t[...,None],1)
 im=np.concatenate((rgb,((t+127)//255)[...,None]),axis=2).astype(np.uint8)
 return im,av,hide
def physical_bank(key,state):
 root=a.raw/key
 alpha=np.asarray(Image.open(root/f"bank_{state}.png").convert("RGBA"))[...,3]
 with np.load(root/f"physical_zero_rays_{state}.npz",allow_pickle=False) as f:
  hit=np.count_nonzero(f["cut_subrays"]&np.isfinite(f["bank_depth"]),axis=-1)
 return (hit>0)&(alpha>=32)
report={};total_lost=0;total_changed=0
gate_cases=(("front9",9),("front16",16),("rear9",9),("rear16",16)) if a.include_east else (("rear9",9),("rear16",16))
for key,centre in gate_cases:
 row=meta[key];wx,wy,ww,wh=row["world_rect"];W,H=row["cells"][0][2:]
 Y=wy+(np.arange(H)+.5)/1.5
 bands=np.floor((Y+60)/(.66*64)).astype(int)
 physical={v:physical_bank(key,v) for v in ("even","odd","all")}
 for index in (5,10,11,14,15):
  for normal in ("intact","heavy"):
   common={v:pair(key,v,index) for v in (normal,"even","odd","all")}
   for ruin in ((centre-1,),(centre+1,),(centre-2,centre-1),(centre+1,centre+2),(centre-1,centre),(centre,centre+1)):
    ruins=set(ruin);before=common[normal][0].copy();after=before.copy()
    may=np.zeros((H,W),bool);bank_lost=np.zeros_like(may);actor_lost=np.zeros_like(may)
    for k in ruins:
      state="all" if k-1 in ruins else "odd" if k%2 else "even"
      owns=bands==k
      before[owns]=common[state][0][owns];after[owns]=before[owns]
      if k-1 not in ruins and k+1 in ruins:
       bottom=owns&(Y>=(k+.5)*.66*64-60)
       may[bottom]=True
       A,av,hide=common[state];B,bv,bhide=common["all"]
       after[bottom]=B[bottom]
       # If an actual bank was visible and the replacement becomes almost
       # empty with no true bank, a genuine supported remnant was lost.
       lost=(A[...,3]>=96)&(B[...,3]<40)
       bank_lost[bottom]=(lost&physical[state]&~physical["all"])[bottom]
       # A living actor cannot disappear into visually empty space. Actual
       # occlusion by new real masonry can legitimately hide it.
       actor_lost[bottom]=((av>=112)&(bv<40)&(B[...,3]<40)&~physical["all"])[bottom]
    delta=np.any(before!=after,axis=-1)
    assert not np.any(delta&~may),("upper cap or isolated changed",key,index,normal,ruin)
    k=f"{key}:{index}:{normal}:{ruin}"
    losses=int(bank_lost.sum()+actor_lost.sum())
    report[k]={"changed":int(delta.sum()),"actual_bank_pixels_lost":int(bank_lost.sum()),
               "actual_actor_pixels_lost_to_empty":int(actor_lost.sum()),"split_applied":bool(may.any())}
    total_lost+=losses;total_changed+=int(delta.sum())
summary={"cases":len(report),"unchanged_isolated_or_upper":True,
         "split_cases":sum(v['split_applied'] for v in report.values()),"changed_texels_total":total_changed,
         "physically_supported_losses":total_lost,"per_case":report}
a.out.write_text(json.dumps(summary,indent=2)+"\n")
print(json.dumps({k:v for k,v in summary.items() if k!="per_case"},indent=2))
raise SystemExit(0 if total_lost==0 else 1)
