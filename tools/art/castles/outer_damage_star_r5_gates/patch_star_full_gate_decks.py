"""Apply only physically changed gate-deck samples to the authored Star R5 heavy atlas."""
import argparse
import hashlib
import json
from pathlib import Path
import numpy as np
from PIL import Image
from scipy.ndimage import map_coordinates

p=argparse.ArgumentParser(description=__doc__)
for k in ("repo","source","raw","owner","out"):p.add_argument("--"+k,type=Path,required=True)
p.add_argument("--sha256",required=True);a=p.parse_args()
def digest(f):return hashlib.sha256(f.read_bytes()).hexdigest()
assert digest(a.source)==a.sha256
source=np.asarray(Image.open(a.source).convert("RGBA")).copy()
owner=np.asarray(Image.open(a.owner).convert("L"))
assert source.shape==(1824,2560,4) and owner.shape==source.shape[:2]
out=source.copy();idx=json.loads((a.repo/"assets/art/fortress/keeps/keeps.json").read_text());cells=idx["2"]["cells"];d=idx["density"]
assert d==1.5
allowed=np.zeros(source.shape[:2],bool)
proof={}
for key in ("front9","front16","rear9","rear16"):
    r=a.raw/key
    meta=json.loads((r/"full_deck_geometry.json").read_text())
    wx,wy,ww,wh=meta["world_rect"];W,H=meta["pixels"]
    assert (W,H)==(150,171)
    prior=np.asarray(Image.open(r/"full_deck_before.png").convert("RGBA"))
    after=np.asarray(Image.open(r/"full_deck_after.png").convert("RGBA"))
    assert prior.shape==after.shape==(H,W,4)
    with np.load(r/"full_deck_proof.npz",allow_pickle=False) as f:
        changed=f["changed"];exposed=f["exposed"];dep=f["depth_change"]
    assert changed.shape==exposed.shape==dep.shape==(H,W)
    # Require actual visible physical depth difference or new exposed liner,
    # and not rendering noise alone. Keep original straight alpha/transit.
    delta=np.max(np.abs(after.astype(np.int16)-prior.astype(np.int16)),axis=2)
    physical=(changed>0)&(delta>=5)
    assert int(physical.sum())>=150,key
    strength=np.minimum(255,changed.astype(np.float32)*1.40)
    strength[~physical]=0
    disputed=np.zeros((H,W),np.float32)
    comparison=r/"trimmed_comparison.json"
    if comparison.is_file():
        evidence=json.loads(comparison.read_text())
        if evidence.get("conservative_intersection"):
            for entry in evidence["mismatch_diagnostics"]:
                disputed[entry["y"],entry["x"]]=1.0
            assert not strength[disputed>0].any()
    excluded_native=0
    # CastleArt.areas gives each section a 64*0.66 y band with WALK_LIFT=60.
    # Verify the new cavity is visible in the gate's own HP slice, not only
    # in the unrelated neighbouring module's heavy art.
    centre_y=(608 if key.endswith("9") else 1056)*.66-60
    lo,hi=centre_y-32*.66,centre_y+32*.66
    own_rows=(wy+(np.arange(H)+.5)/d>=lo)&(wy+(np.arange(H)+.5)/d<hi)
    liner_in_band=int(np.count_nonzero(exposed[own_rows]))
    assert liner_in_band>=80,(key,"cavity hidden from gate HP band",liner_in_band)
    visible=(exposed>=128)&(after[...,3]>=128)
    assert visible.any(),key
    luma=after[...,:3]@np.asarray([.2126,.7152,.0722])
    levels=np.percentile(luma[visible],[1,10,50])
    black=int(np.count_nonzero(luma[visible]<4))
    assert black==0,(key,"near-black cavity fill",black)
    count=0;in_own_band=0;matching_stock=0;projected_covered=0;region=np.zeros(source.shape[:2],bool)
    for cx,cy,cw,ch,ax,ay in cells:
        w,h=round(cw*d),round(ch*d)
        X,Y=np.meshgrid(cx+(np.arange(w)+.5)/d,cy+(np.arange(h)+.5)/d)
        own=(X>=wx)&(X<wx+ww)&(Y>=wy)&(Y<wy+wh)
        if not own.any():continue
        coords=np.asarray([(Y[own]-wy)*d-.5,(X[own]-wx)*d-.5])
        weight=map_coordinates(strength,coords,order=1,mode="nearest")/255.
        rgb=np.column_stack([map_coordinates(after[...,i],coords,order=1,mode="nearest") for i in range(3)])
        mask=owner[ay:ay+h,ax:ax+w][own]
        tile=out[ay:ay+h,ax:ax+w]
        pixels=tile[own].copy()
        matching_stock+=int(np.count_nonzero((mask>0)&(weight>0)))
        # A bilinear native atlas sample touching the one explicitly excluded
        # local proof texel is also excluded; it must remain byte-identical.
        excluded=map_coordinates(disputed,coords,order=1,mode="nearest")>0
        excluded_native+=int(np.count_nonzero(excluded))
        weight[(mask>0)|(pixels[...,3]==0)|excluded]=0.
        weight=np.clip(weight,0,1)
        coverage=weight>0
        projected_covered+=int(np.count_nonzero(coverage))
        result=np.rint(pixels[:,:3]*(1-weight[:,None])+rgb*weight[:,None]).astype(np.uint8)
        different=np.any(result!=pixels[:,:3],axis=1)
        assert np.all(coverage[different]) and np.all(mask[different]==0) and np.all(pixels[...,3][different]>0),(key,"changed outside physical projected rays")
        count+=int(np.count_nonzero(different))
        in_own_band+=int(np.count_nonzero(different&(Y[own]>=lo)&(Y[own]<hi)))
        tile[own,:3]=result
        tile_region=region[ay:ay+h,ax:ax+w]
        tile_region[own]=different
    assert 80<=count<=projected_covered and in_own_band>=60,(key,count,projected_covered,in_own_band)
    assert not np.any(region&allowed),(key,"gate patches overlap")
    allowed|=region
    proof[key]={**meta,"changed_native_rgb":count,"exact_projected_nonzero_ray_support":projected_covered,"protected_stock_samples":matching_stock,"disputed_native_samples_excluded":excluded_native,"visible_liner_cells_in_gate_band":liner_in_band,"native_rgb_changes_in_gate_own_hp_band":in_own_band,"liner_luminance_p1_p10_median":[round(float(v),2) for v in levels],"near_black_liner_texels":black}
assert np.array_equal(out[...,3],source[...,3])
assert np.array_equal(out[owner>0],source[owner>0])
assert np.array_equal(np.any(out!=source,axis=2),allowed)
a.out.mkdir(parents=True,exist_ok=True);dest=a.out/"castle_2_heavy.png"
Image.fromarray(out).save(dest,optimize=True)
proof={"source_sha256":digest(a.source),"final_sha256":digest(dest),"gates":proof,
       "physical_source_alpha_preserved":True,"stock_owner_rgba_exact":True,
       "changed_only_ray_proven_gate_deck_pixels":int(allowed.sum())}
(a.out/"star-r5-gate-physical-scope.json").write_text(json.dumps(proof,indent=2)+"\n")
print(json.dumps(proof,indent=2))
