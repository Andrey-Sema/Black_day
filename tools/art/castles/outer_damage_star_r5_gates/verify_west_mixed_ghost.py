"""Check exact previously reproduced unsupported rear16 strip in actual mixed state.

The general mixed visual sheet remains needed: an alpha-disconnected stone on
the ground is not a flying object. Here the prior strip is proven by source
band, original cut, bank alpha and actor occlusion; 0 is not merely cosmetic.
"""
import argparse,json,base64,zlib
from pathlib import Path
import numpy as np
from PIL import Image

p=argparse.ArgumentParser()
p.add_argument("--packed",type=Path,required=True);p.add_argument("--raw",type=Path,required=True)
p.add_argument("--out",type=Path,required=True);p.add_argument("--split-end",action="store_true");a=p.parse_args()
stem=a.packed/"castle_2_gate_pairs"
m=json.loads(stem.with_suffix(".json").read_text())["gates"]["rear16"]
under=Image.open(stem.with_name(stem.name+"_underlay.png")).convert("RGBA")
actor=Image.open(stem.with_suffix(".png")).convert("RGBA")
def crop(im,r):
 x,y,w,h=r;return np.asarray(im.crop((x,y,x+w,y+h)))
def alpha_from_pair(state,index):
 A=crop(actor,m["cells"][index]);B=crop(under,m["wall_cells"][state]);h,w=A.shape[:2]
 visibility=np.frombuffer(zlib.decompress(base64.b64decode(m["visibility"][state])),np.uint8).reshape(16,h,w)[index]
 av=np.rint(A[...,3]*(255.-visibility)/255.).astype(np.uint8)
 output=av.astype(np.float32)+B[...,3]*(255.-av)/255.
 return output,av,B[...,3]
raw=a.raw/"rear16"
# y97 is the last projected row of k14, before adjacent k15. k14 uses even.
wy=m["world_rect"][1];assert int((wy+(97+.5)/1.5+60)//(.66*64))==14
S=np.s_[97:98,120:141]
selected="all" if a.split_end else "even"
alpha,av,plate_alpha=alpha_from_pair(selected,10)
other,_,_=alpha_from_pair("all",10)
bank=np.asarray(Image.open(raw/f"bank_{selected}.png").convert("RGBA"))
with np.load(raw/f"mask_{selected}.npz",allow_pickle=False) as f:
 cut=f["cut"];old=f["old"]
# Physical old bank and actual now-authored cap/footing count as support.
physical_bank=(bank[...,3]>=16)&(cut>0)
ray_cache=raw/f"physical_zero_rays_{selected}.npz"
if ray_cache.is_file():
    with np.load(ray_cache,allow_pickle=False) as proof:
        actual_hits=(proof["cut_subrays"]&np.isfinite(proof["bank_depth"])).any(axis=-1)
    physical_bank &= actual_hits
# A strip with no physical bank/actor is unsupported in this known two-
# adjacent-ruin boundary, even if a changed ALL reference also became opaque.
ghost=(alpha>=112)&~physical_bank&(av<16)
count=int(np.count_nonzero(ghost[S]))
proof={"rear16_case":"k14+k15 actual ruins, k16 heavy, pair cell10",
       "native_rect":[120,97,21,1],"band":14,
       "unsupported_row_pixels":count,"selected_physical_source":selected,"all_source_opaque_pixels":int(np.count_nonzero(other[S]>=112)),
       "cut_values":sorted(set(int(v) for v in cut[S].ravel())),
       "static_owner_pixel_count":int(np.count_nonzero(old[S])),
       "physical_bank_pixels":int(np.count_nonzero(physical_bank[S])),"actual_bank_rays_used":ray_cache.is_file(),
       "actual_actor_pixels":int(np.count_nonzero(av[S]>=16))}
a.out.write_text(json.dumps(proof,indent=2)+"\n")
print(a.out.read_text())
raise SystemExit(0 if count==0 else 1)
