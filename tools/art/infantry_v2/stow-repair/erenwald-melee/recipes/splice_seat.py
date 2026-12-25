"""Replace only the twelve proven corrected climb cells; preserve all others."""
import sys, json
from pathlib import Path
from hashlib import sha256
from PIL import Image
from shutil import copyfile
from pack_erenwald import rgba_pair
from validate_erenwald import validate

def digest(p):return sha256(p.read_bytes()).hexdigest()

def splice(base, raw, out, expected):
    out.mkdir(parents=True,exist_ok=True)
    expected=json.loads(expected.read_text())
    records=[]
    unchanged=modified=0
    for name, wanted in expected.items():
        orig=base/name
        assert digest(orig)==wanted, f"wrong accepted {name}"
        target=out/name
        view="front" if "_front_" in name else "back" if "_back_" in name else "side"
        changed=view!="side" and "_attack2_" not in name
        if not changed:
            copyfile(orig,target)
        else:
            atlas=Image.open(orig).convert("RGBA")
            mask=name.endswith("_mask.png")
            for c in range(6):
                cropped=rgba_pair(raw,view,"climb",c)[int(mask)]
                atlas.paste(cropped,(192*c,5*144))
            atlas.save(target,optimize=True)
        prev=Image.open(orig).convert("RGBA")
        fixed=Image.open(target).convert("RGBA")
        assert prev.size==fixed.size
        for r in range(prev.height//144):
            for c in range(6):
                box=(c*192,r*144,(c+1)*192,(r+1)*144)
                eq=prev.crop(box).tobytes()==fixed.crop(box).tobytes()
                assert eq==(not changed or r!=5),(name,c,r)
                unchanged+=int(eq);modified+=int(not eq)
        records.append(dict(path=name,before_sha256=wanted,after_sha256=digest(target),
                            rows_changed=[5] if changed else [],byte_identical=not changed))
    assert unchanged==264 and modified==24,(unchanged,modified)
    report=dict(files=records,unchanged_color_and_mask_cells=unchanged,
                changed_color_and_mask_cells=modified,
                technical=validate(out,["rondashier"]))
    (out/"splice-proof.json").write_text(json.dumps(report,indent=2,sort_keys=True)+'\n')
    print("264/288 color+mask cells byte unchanged; 24 changed in climb only.")
if __name__=='__main__':
    base,raw,out,expected=map(Path,sys.argv[1:])
    splice(base,raw,out,expected)
