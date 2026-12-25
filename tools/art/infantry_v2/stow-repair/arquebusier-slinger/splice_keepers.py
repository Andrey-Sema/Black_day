"""Replace only authored ladder cells in a frozen Wave2 canonical atlas set."""
import json,sys
from hashlib import sha256
from pathlib import Path
from shutil import copy2
from PIL import Image
from argparse import ArgumentParser

HERE=Path(__file__).resolve().parent
p=ArgumentParser(description=__doc__)
p.add_argument("old_factions",type=Path)
p.add_argument("frames",type=Path)
p.add_argument("output",type=Path)
p.add_argument("--baseline",type=Path,required=True)
p.add_argument("--report",type=Path,required=True)
a=p.parse_args()
sys.path.insert(0,str(HERE/'sources/arquebusier-erenwald'))
from pack_ranged import sample,validate
baseline=json.loads(a.baseline.read_text())
def digest(path):
    return sha256(path.read_bytes()).hexdigest()
def packed_cell(img,r,c):
    return img.crop((c*192,r*144,(c+1)*192,(r+1)*144))
report=[]
for kind in ("arquebusier","slinger"):
    for faction in ("erenwald","sarven"):
        id=f"{faction}_{kind}"
        old=a.old_factions/faction
        dst=a.output/'factions'/faction;dst.mkdir(parents=True,exist_ok=True)
        raw=a.frames/id
        known=sorted(old.glob(f"unit_{kind}_*.png"))
        assert len(known)==12
        for path in known:
            k=f'{faction}/{path.name}'
            assert digest(path)==baseline[k],"frozen base changed: "+k
            copy2(path,dst/path.name)
            if path.with_suffix('.png.import').exists():
                copy2(path.with_suffix('.png.import'), dst/(path.name+".import"))
        changed_cells=[]; untouched_count=0; exact_sample_count=0
        for view in ("front","back"):
            prefix=f"unit_{kind}_{view}"
            paths=[dst/(prefix+s+".png") for s in ("_atlas","_mask")]
            old_pair=[Image.open(x).convert("RGBA") for x in paths]
            images=[i.copy() for i in old_pair]
            for state,col,row in (("idle",0,0),("attack",0,3),("hit",4,6),("reload",3,4)):
                resp=sample(raw/view/f"{state}_{col}.png",raw/view/f"{state}_{col}_mask.png")
                for im,canonical in zip(resp,old_pair):
                    assert im.tobytes()==packed_cell(canonical,row,col).tobytes(), f"{id} {view} unrelated {state} differed"
                    exact_sample_count+=1
            for col in range(6):
                resp=sample(raw/view/f"climb_{col}.png",raw/view/f"climb_{col}_mask.png")
                validate(*resp,f"{id}/{view}/climb/{col}")
                for im,new in zip(images,resp):im.paste(new,(col*192,5*144))
                changed_cells.append(dict(view=view,column=col,rgba_changed=[
                    new.tobytes()!=packed_cell(canonical,5,col).tobytes() for new,canonical in zip(resp,old_pair)]))
            for original,im,path in zip(old_pair,images,paths):
                for row in range(7):
                    for col in range(6):
                        if row==5: continue
                        assert packed_cell(original,row,col).tobytes()==packed_cell(im,row,col).tobytes()
                        untouched_count+=1
                # retain metadata-free canonical packing format
                im.save(path,optimize=True)
        changed_paths=[]
        for path in known:
            new=dst/path.name
            if digest(new)!=digest(path):changed_paths.append(path.name)
            if path.name not in {f"unit_{kind}_{v}_{t}.png" for v in ("front","back") for t in ("atlas","mask")}:
                assert digest(new)==digest(path)
                untouched_count+=(Image.open(path).height//144)*6
        assert untouched_count==264,(id,untouched_count)
        assert exact_sample_count==16
        assert set(changed_paths)<={
            f"unit_{kind}_{v}_{t}.png" for v in ("front","back") for t in ("atlas","mask")}
        report.append(dict(id=id,changed_paths=changed_paths,unchanged_body_and_mask_cells=untouched_count,
            unrelated_rebaked_samples_exact=exact_sample_count,ladder_cells=changed_cells,
            hashes={x.name:digest(dst/x.name) for x in known}))
a.report.write_text(json.dumps(report,indent=2)+"\n")
print([(r['id'],len(r['changed_paths']),r['unchanged_body_and_mask_cells'],r['unrelated_rebaked_samples_exact']) for r in report])
