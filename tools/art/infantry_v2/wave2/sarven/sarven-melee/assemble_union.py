"""Pack exact game RGBA atlases from oversampled neutral and semantic PNGs."""
import argparse
from pathlib import Path
from PIL import Image, ImageChops
import numpy as np

WIDTH,HEIGHT=192,144
VIEW_ROWS=("idle","walk","ready","attack","reload","climb","hit")
SIDE_ROWS=("idle","walk","ready","attack","reload","hit","death")

def checked_pair(path,stem):
    beauty=Image.open(path/(stem+".png")).convert("RGBA").resize((WIDTH,HEIGHT),Image.Resampling.LANCZOS)
    raw=np.asarray(beauty).copy()
    # Kill insignificant alpha from Lanczos halos; the exact silhouette alpha
    # is copied to the mask rather than sampled in a second render pass.
    raw[raw[:,:,3]<3]=0
    beauty=Image.fromarray(raw)
    alpha=beauty.getchannel("A")
    bounds=alpha.getbbox()
    if not bounds or bounds[0]<2 or bounds[1]<2 or bounds[2]>WIDTH-2 or bounds[3]>HEIGHT-2:
        raise ValueError(f'{stem}: unsafe bounds {bounds}')
    mask=Image.open(path/(stem+"_mask.png")).convert("RGBA").resize((WIDTH,HEIGHT),Image.Resampling.LANCZOS)
    arr=np.asarray(mask).copy()
    arr[:,:,3]=raw[:,:,3]
    arr[:,:,2]=0
    arr[arr[:,:,3]==0]=0
    mask=Image.fromarray(arr)
    if ImageChops.difference(mask.getchannel("A"),alpha).getbbox() is not None:
        raise ValueError('Mask alpha mismatch: '+stem)
    return beauty,mask


def pack(path,out,view,variant=None):
    rows=SIDE_ROWS if view=="side" else VIEW_ROWS
    if variant==1:
        rows=("attack",)
    img,mask=[Image.new("RGBA",(WIDTH*6,HEIGHT*len(rows))) for i in range(2)]
    for r,action in enumerate(rows):
        seen=set()
        for c in range(6):
            stem=f"{view}_{'idle' if action=='reload' else action}_{c}_{variant or 0}"
            pair=checked_pair(path,stem)
            spot=(c*WIDTH,r*HEIGHT)
            img.paste(pair[0],spot)
            mask.paste(pair[1],spot)
            seen.add(pair[0].tobytes())
        if action in ("attack","walk","hit","climb") and len(seen)<3:
            raise ValueError(f'{view} {action}: stale animation ({len(seen)} frames)')
    suffix="_attack2" if variant==1 else ""
    prefix=f"unit_{path.name}"+("" if view=="side" else f"_{view}")+suffix
    img.save(out/f"{prefix}_atlas.png",compress_level=9)
    mask.save(out/f"{prefix}_mask.png",compress_level=9)


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("render_dir",type=Path)
    p.add_argument("out_dir",type=Path)
    p.add_argument("--variants",action="store_true")
    a=p.parse_args()
    a.out_dir.mkdir(parents=True,exist_ok=True)
    for v in ("front","side","back"):
        pack(a.render_dir,a.out_dir,v)
        if a.variants:
            pack(a.render_dir,a.out_dir,v,variant=1)


if __name__=="__main__":
    main()
