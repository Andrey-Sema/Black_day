"""Read-only independent atlas checks for the Blender faction package."""
from pathlib import Path
from argparse import ArgumentParser
import json

import numpy as np
from PIL import Image

VIEWS=("front","back","side")
CELL=(192,144)


def read(p):
    with Image.open(p) as im:
        if im.mode!="RGBA":
            raise ValueError(f"{p}: {im.mode}, expected RGBA")
        return np.array(im)


def tile(a,row,col):
    x,y=col*CELL[0],row*CELL[1]
    return a[y:y+CELL[1],x:x+CELL[0],:]


def palette_stat(data,mask,stage):
    alpha=data[...,3]>=128
    src=np.where(alpha[105:135,44:86].any(axis=1))[0]
    return {"visible_sole":int(src[-1]+105) if src.size else None,
            "dyed_area":float(mask[...,0][alpha].mean()/255)}


def checks(r, faction, role, min_dye):
    results={}
    for view in VIEWS:
        v=f"_{view}" if view!="side" else ""
        root=r/"factions"/faction
        stem=f"unit_{role}{v}"
        a,m=[read(root/f"{stem}_{s}.png") for s in ("atlas","mask")]
        a2,m2=[read(root/f"{stem}_attack2_{s}.png") for s in ("atlas","mask")]
        assert a.shape==m.shape==(1008,1152,4)
        assert a2.shape==m2.shape==(144,1152,4)
        for body,sem in ((a,m),(a2,m2)):
            assert np.array_equal(body[...,3],sem[...,3])
            assert not sem[...,2].any()
        for sheet in (a,a2):
            for y in range(sheet.shape[0]//144):
                for x in range(6):
                    al=tile(sheet,y,x)[...,3]
                    assert not sum(i.any() for i in (al[:2,:],al[:,:2],al[-2:,:],al[:,-2:])) and al.any(), f"{faction} {role} {view} bad 2px border r{y} c{x}"
        hit = 5 if view=="side" else 6
        assert np.array_equal(tile(a,hit,5),tile(a,0,0)), "hit must come back to exact first idle stance"
        for c in range(6):
            assert not np.array_equal(tile(a,4,c),tile(a,0,c)), "ranged reload must be authored, not idle copy"
        for row in (1,3,4,5,6):
            assert len({tile(a,row,c).tobytes() for c in range(6)})==6
        idle=[palette_stat(tile(a,0,x),tile(m,0,x),0) for x in range(6)]
        hits=[palette_stat(tile(a,hit,x),tile(m,hit,x),hit) for x in range(6)]
        feet={x["visible_sole"] for x in idle + hits}
        assert feet=={121}, f"{faction} {role} {view}: {feet} visible sole support (A>=128)"
        dye=[x["dyed_area"] for x in idle]
        diff=np.count_nonzero(np.any(tile(a,3,0)!=tile(a2,0,0),axis=2))
        assert diff>40, f"{faction} {role} {view}: 2nd strike not discernible; {diff} pixels"
        low=min(dye)
        high=max(dye)
        results[view]={"frame_pairs":48,"visible_sole_px":121,
                       "dye_coverage_min":round(low,4),"dye_coverage_max":round(high,4),
                       "team_area_25_to_50":low>=min_dye and high<=.50,
                       "attack2_contact_changed_pixels":int(diff)}
    return results


if __name__=="__main__":
    ap=ArgumentParser(description=__doc__)
    ap.add_argument("path",type=Path)
    ap.add_argument("faction")
    ap.add_argument("role")
    ap.add_argument("--out",type=Path)
    ap.add_argument("--dye-min",type=float,default=.25)
    ap.add_argument("--strict-dye",action="store_true")
    args=ap.parse_args()
    result=checks(args.path,args.faction,args.role,args.dye_min)
    content=json.dumps(result,indent=2,sort_keys=True)+"\n"
    if args.out:
        args.out.write_text(content)
    print(content,end="")
    if args.strict_dye and not all(item["team_area_25_to_50"] for item in result.values()):
        raise SystemExit("Dye area outside agreed 25–50%")
