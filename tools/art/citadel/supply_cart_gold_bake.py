#!/usr/bin/env python3
"""Register original treasury cargo onto the approved cart's unchanged wheel/shaft geometry."""
import argparse
from pathlib import Path
import hashlib

import numpy as np
from PIL import Image,ImageDraw,ImageFont

HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[2]
BASE=ROOT/"assets/art/fortress/citadel/supply_cart.png"
GENERATED=HERE/"supply_cart_gold.png.source"
TARGET=ROOT/"assets/art/fortress/citadel/supply_cart_gold.png"

def clean_alpha(image):
    rgba=np.asarray(image.convert("RGBA")).copy()
    rgba[rgba[:,:,3]<8]=0
    return Image.fromarray(rgba,mode="RGBA")

def build(base=BASE):
    with Image.open(base) as root, Image.open(GENERATED) as generated:
        old=root.convert("RGBA")
        edit=clean_alpha(generated)
    assert old.size==edit.size==(582,226)
    # The entire 582x226 artwork keeps the original pivot/extent.
    array=np.array(old)
    # Old ground cargo occupies x<172, plus sack overhang in front of wagon below y=137.
    # At x>=190 there is an original wheel rim, protected from every extraction.
    array[:,:172]=0
    array[137:,:190]=0
    # Old upper sack is behind the front side-board (whose top edge is y=59).
    array[:59,198:433]=0
    result=Image.fromarray(array,"RGBA")
    # Isolate the two generated rectangular chests; omit any re-rendered left wagon rail.
    left=np.array(edit.crop((0,73,178,225)))
    left[:59,158:]=0
    left_piece=clean_alpha(Image.fromarray(left,"RGBA")).resize((188,170),Image.Resampling.LANCZOS)
    left_arr=np.array(clean_alpha(left_piece))
    # In upper rows, the original wagon corner post remains in front, not re-rendered.
    left_arr[:83,171:]=0
    result.alpha_composite(Image.fromarray(left_arr,"RGBA"),(1,54))
    # Only the top load. Slight width fit, fully behind the original top rail.
    upper=clean_alpha(edit.crop((184,1,460,57)))
    upper=upper.resize((232,59),Image.Resampling.LANCZOS)
    result.alpha_composite(clean_alpha(upper),(199,0))
    new=np.asarray(result)
    original=np.asarray(old)
    # Critical common region: wheel/body/shafts, including underlying transparent pixels.
    assert np.array_equal(new[59:,190:],original[59:,190:])
    # Guard right/left post regions and untouched shaft/background.
    assert np.array_equal(new[:59,433:],original[:59,433:])
    assert np.array_equal(new[:55,172:198],original[:55,172:198])
    return old,result

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--proof",action="store_true")
    p.add_argument("--base",type=Path,default=BASE)
    args=p.parse_args()
    old,new=build(args.base)
    new.save(TARGET,format="PNG",optimize=True)
    assert TARGET.stat().st_size < 350000
    print("PNG",new.size,TARGET.stat().st_size,hashlib.sha256(TARGET.read_bytes()).hexdigest())
    print("alpha bbox original/new",old.getchannel("A").getbbox(),new.getchannel("A").getbbox())
    if args.proof:
        canvas=Image.new("RGB",(660,625),"#27241d")
        d=ImageDraw.Draw(canvas)
        f=ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",13)
        for i,(key,im) in enumerate((("original",old),("gold",new))):
            y=32+i*130
            bg=Image.new("RGBA",(291,113),"#6e785f")
            bg.alpha_composite(im.resize((291,113),Image.Resampling.LANCZOS))
            canvas.paste(bg.convert("RGB"),(16,y))
            d.text((16,y-19),key+" · enlarged proof 291x113",font=f,fill="#e8d2ae")
            for k,(width,zoom) in enumerate(((82,1.0),(53,0.65))):
                h=round(im.height*width/im.width)
                sprite=im.resize((width,h),Image.Resampling.LANCZOS)
                bg=Image.new("RGBA",(116,100),"#6e785f")
                center=(58,70)
                x=round(center[0]-.5*width)
                y0=round(center[1]-.96*h)
                bg.alpha_composite(sprite,(x,y0))
                canvas.paste(bg.convert("RGB"),(326+k*141,y))
                d.text((326+k*141,y-19),f"{zoom:.2f} · {width}px",font=f,fill="#e8d2ae")
        # Grayscale and light-background alpha inspection.
        for i,(key,im) in enumerate((("original",old),("gold",new))):
            y=322+i*102
            d.text((16,y-19),key+" · actual sizes, gray & light",font=f,fill="#e8d2ae")
            for j,(width,bgcolor) in enumerate(((82,"#888888"),(53,"#888888"),(82,"#d1c7af"),(53,"#d1c7af"))):
                h=round(im.height*width/im.width)
                sprite=im.resize((width,h),Image.Resampling.LANCZOS)
                bg=Image.new("RGBA",(150,76),bgcolor)
                bg.alpha_composite(sprite,((150-width)//2,47-h))
                tile=bg.convert("RGB")
                if j<2: tile=tile.convert("L").convert("RGB")
                canvas.paste(tile,(16+154*j,y))
        d.text((16,553),"CitadelBuildings.paint, width 82; pivot (0.5,0.96), z=.65 width≈53.3.",font=f,fill="#e8d2ae")
        d.text((16,575),"Resource mock at actual pixel extents · NOT game renderer.",font=f,fill="#e8d2ae")
        canvas.save(HERE/"gold_cart_registration.jpg",quality=94,subsampling=0)

if __name__=="__main__":
    main()
