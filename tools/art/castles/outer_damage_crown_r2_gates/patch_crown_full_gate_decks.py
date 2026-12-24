"""Apply only physically changed gate-deck samples to the authored Crown R2 heavy atlas."""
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
assert source.shape==(1832,2560,4) and owner.shape==source.shape[:2]
out=source.copy();idx=json.loads((a.repo/"assets/art/fortress/keeps/keeps.json").read_text());cells=idx["1"]["cells"];d=idx["density"]
assert d==1.5
allowed=np.zeros(source.shape[:2],bool)
proof={}
for key in ("front9","front16","rear9","rear16"):
    r=a.raw/key
    meta=json.loads((r/"full_deck_geometry.json").read_text())
    wx,wy,ww,wh=meta["world_rect"];W,H=meta["pixels"]
    assert (W,H)==(150,171)
    assert (wx,ww,wh)==((-50 if key.startswith('front') else -1586),100,114)
    # No N/S arched gate pixels are eligible. Those have a separate source.
    assert wx+ww < -1400 or wx > -150
    exact=json.loads((r/"whole_scene_depth_comparison.json").read_text())
    assert all(v["matches"]==W*H*4 and v["same_hit_mask"] and
               v["depth_max_difference"]<=.02 for v in exact.values()),(key,exact)
    assert set(exact)=={"rays_B","rays_liner"}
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
    excluded_native=0;excluded_native_samples=[]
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
    raw_black=(luma<4)&(after[...,3]>=128)&(changed>0)
    black=int(raw_black.sum())
    expected={"front9":[],"front16":[],"rear9":[[125,121]],"rear16":[[96,46],[97,72],[123,45]]}
    assert np.argwhere(raw_black).tolist()==expected[key],(key,"measured nearblack raw scope changed")
    exclusion_receipt=[]
    raw_hashes={
      "rear9":["837cca2e037cb8370e3e804b8c9ded34d82da792256eadd211e6e94d4fbde5d8",
               "652ddb5d2bfae6df34337372636a37bfaa792c4b5eb1d56a1f91e2f2aa28ace8",
               "72ac73dd18af75665c099de118ad71244685c981530d6af930e3cd485047f403"],
      "rear16":["f8f4da6895905a8765ab331d56ef1db3b5e1942f994e625779791c1a33b8452e",
                "52744250d3d73bc11e239682c31e3ff351e3a64311cc094d9362461c825b5417",
                "7780852b76c062862386ae3fb4dcf0820d02f354a40953af6ca61328e897149e"]}
    if black:
        assert [digest(r/f) for f in ("full_deck_after.png","full_deck_proof.npz","full_deck_reference_rays.npz")]==raw_hashes[key]
        with np.load(r/"full_deck_reference_rays.npz",allow_pickle=False) as q:
            for py,px in expected[key]:
                z=q["rays_B"][py,px];liner=q["rays_liner"][py,px]
                assert np.isfinite(z).all() and changed[py,px]==255
                assert prior[py,px,3]>0 and float(prior[py,px,:3]@np.asarray([.2126,.7152,.0722]))>60
                # Exclude only four physically captured unsuitable dark color
                # samples. Never erase or adjust the actual geometric source.
                exclusion_receipt.append({"actual_raw_xy":[px,py],"actual_raw_rgba":after[py,px].tolist(),
                  "prior_raw_rgba":prior[py,px].tolist(),"actual_raw_luminance":float(luma[py,px]),
                  "actual_depth_change":float(dep[py,px]),"actual_new_depth_rays":z.tolist(),
                  "actual_visible_liner":int(exposed[py,px]),"source_colour_preserved":True})
        disputed[raw_black]=1.
        strength[raw_black]=0
    assert not (raw_black&(strength>0)).any(),(key,"near-black colour eligible for transfer")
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
        if excluded.any():
            ij=np.argwhere(own)[excluded]
            for (py,px),rgb0 in zip(ij,pixels[excluded]):
                assert rgb0[3]==0 or float(rgb0[:3]@np.asarray([.2126,.7152,.0722]))>=4,(key,"prior itself nearblack",rgb0.tolist())
                excluded_native_samples.append({"native_xy":[int(ax+px),int(ay+py)],"preserved_prior_rgba":rgb0.tolist()})
        weight[(mask>0)|(pixels[...,3]==0)|excluded]=0.
        weight=np.clip(weight,0,1)
        coverage=weight>0
        projected_covered+=int(np.count_nonzero(coverage))
        result=np.rint(pixels[:,:3]*(1-weight[:,None])+rgb*weight[:,None]).astype(np.uint8)
        different=np.any(result!=pixels[:,:3],axis=1)
        assert not np.any(different&excluded),(key,"excluded raw shadow leaked to native pixels")
        assert np.all((result[different]@np.asarray([.2126,.7152,.0722]))>=4),(key,"near-black native RGB introduced")
        assert np.all(coverage[different]) and np.all(mask[different]==0) and np.all(pixels[...,3][different]>0),(key,"changed outside physical projected rays")
        count+=int(np.count_nonzero(different))
        in_own_band+=int(np.count_nonzero(different&(Y[own]>=lo)&(Y[own]<hi)))
        tile[own,:3]=result
        tile_region=region[ay:ay+h,ax:ax+w]
        tile_region[own]=different
    assert 80<=count<=projected_covered and in_own_band>=60,(key,count,projected_covered,in_own_band)
    assert not np.any(region&allowed),(key,"gate patches overlap")
    allowed|=region
    proof[key]={**meta,"changed_native_rgb":count,"exact_projected_nonzero_ray_support":projected_covered,"protected_stock_samples":matching_stock,"disputed_native_samples_excluded":excluded_native,"excluded_native_prior_samples":excluded_native_samples,"visible_liner_cells_in_gate_band":liner_in_band,"native_rgb_changes_in_gate_own_hp_band":in_own_band,"liner_luminance_p1_p10_median":[round(float(v),2) for v in levels],"raw_near_black_changed_texels":black,"near_black_liner_texels_transferred":0,"actual_dark_sample_exclusion":exclusion_receipt,"actual_whole_scene_depth_proof":exact}
assert np.array_equal(out[...,3],source[...,3])
assert np.array_equal(out[owner>0],source[owner>0])
assert np.array_equal(np.any(out!=source,axis=2),allowed)
a.out.mkdir(parents=True,exist_ok=True);dest=a.out/"castle_1_heavy.png"
Image.fromarray(out).save(dest,optimize=True)
proof={"source_sha256":digest(a.source),"final_sha256":digest(dest),"gates":proof,
       "physical_source_alpha_preserved":True,"stock_owner_rgba_exact":True,
       "changed_only_ray_proven_gate_deck_pixels":int(allowed.sum())}
(a.out/"crown-r2-gate-physical-scope.json").write_text(json.dumps(proof,indent=2)+"\n")
print(json.dumps(proof,indent=2))
