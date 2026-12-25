"""Visual and numeric close/game-scale compare actual contact frames of both attacks."""
from pathlib import Path
import argparse

import numpy as np
from PIL import Image, ImageDraw
from review_specialists_exact import scene, get_atlas, label, ROLES, VIEWS

def review(p, out):
    out.mkdir(exist_ok=True, parents=True)
    sheet = Image.new("RGBA", (925, 630), "#262820")
    d = ImageDraw.Draw(sheet)
    status = {}
    for i, role in enumerate(ROLES):
        report = status[role] = {}
        for j, view in enumerate(VIEWS):
            all_atlases = get_atlas(p, role, view) + get_atlas(p, role, view, 1)
            x, y = 1 + 307 * j, 210 * i
            label(d, (x+3,y+3), role+"/"+view+" A1 then A2", 12)
            for k, state in enumerate(("attack","attack2")):
                d.rectangle((x+150*k,y+22,x+150*k+145,y+142), fill="#6e785f")
                im = scene(all_atlases,view,state,1.45)
                sheet.alpha_composite(im.crop((22,43,168,164)), (x+150*k,y+22))
                im = scene(all_atlases,view,state,.49)
                sheet.alpha_composite(im, (x+150*k,y+135))
            a, b = [np.asarray(scene(all_atlases, view, st, .49), dtype=np.int16)
                    for st in ("attack","attack2")]
            aa, bb = a[...,3]>=96, b[...,3]>=96
            report[view] = {
                "opaque_union_pixels": int(np.count_nonzero(aa|bb)),
                "differing_silhouette_pixels": int(np.count_nonzero(aa^bb)),
                "visibly_different_pixels": int(np.count_nonzero((aa|bb)&(np.max(np.abs(a-b),axis=2)>=32)))}
    sheet.convert("RGB").save(out/"actual-attack-contact-pairs.png",compress_level=7)
    import json
    out.joinpath("alternate-contact-metrics.json").write_text(json.dumps(status,indent=2)+"\n")

if __name__ == "__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("asset_dir",type=Path); p.add_argument("out_dir",type=Path)
    a=p.parse_args();review(a.asset_dir,a.out_dir)
