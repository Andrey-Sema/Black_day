"""Inspect the ACTUAL generated infantry pixels at integer 3x and at game scale.

Four named poses are shown in both directions. Never scale an illustration
made just for this sheet or use a separate review-only rig.
"""
import argparse
import io
from pathlib import Path
from PIL import Image, ImageDraw
from bake_soldier_views import colorize, player_colors, rgba, visible_floor_and_head
from soldier_views_wave_catalog import BG, WAVES


ROOT=Path(__file__).resolve().parents[2]
DEST=ROOT/"docs/art/soldier_views"
POSES=((0,0,"idle"),(3,0,"impact/release"),(5,2,"ladder"),(6,0,"hurt/contact"))
KINDS=("atlas","mask")


def frame(im,row,f):
    return im.crop((f*192,row*144,(f+1)*192,(row+1)*144))


def directions(unit,colors):
    for view in ("front","back"):
        base=ROOT/"assets/art/units/army/views"/f"unit_{unit}_{view}"
        im,mask=[rgba(f"{base}_{t}.png") for t in KINDS]
        if view=="front":
            idle,hit,last=(frame(im,r,i) for r,i in ((0,0),(6,0),(6,5)))
            head0,feet0=visible_floor_and_head(unit,idle)
            head1,feet1=visible_floor_and_head(unit,hit)
            if head1<head0 or feet0!=feet1 or feet1!=[121,121]:
                raise ValueError(f"{unit}: front contact jumps: crown {head0}/{head1}, soles {feet0}/{feet1}")
            if last.tobytes()!=idle.tobytes() or frame(mask,6,5).tobytes()!=frame(mask,0,0).tobytes():
                raise ValueError(f"{unit}: front hit recovery is not idle frame 0")
            print(f"{unit}: frontal crown {head0}->{head1}; both soles 121; final RGBA+mask = idle")
        yield view,[colorize(frame(im,r,f),frame(mask,r,f),colors) for r,f,_ in POSES]


def make_board(n,scale):
    names=WAVES[n];colors=player_colors()
    poses=[(u,v,imgs) for u in names for v,imgs in directions(u,colors)]
    # The same tight bounding rectangle across each sheet retains all visible
    # weapons, gloves and boots; no crop is tailored to a flattering pose.
    boxes=[im.getbbox() for _,_,frames in poses for im in frames]
    box=(min(x[0] for x in boxes)-2,max(0,min(x[1] for x in boxes)-2),
         max(x[2] for x in boxes)+2,min(144,max(x[3] for x in boxes)+2))
    width=round((box[2]-box[0])*scale);height=round((box[3]-box[1])*scale)
    cw=max(width+6,112 if scale==3 else 78);ch=height+23
    out=Image.new("RGB",(4*cw+112,len(poses)*ch+54),BG);d=ImageDraw.Draw(out)
    d.rectangle((0,0,out.width,52),fill="#293629")
    d.text((6,4),f"BLACK DAY / Wave {n} / {scale:g}x / actual exported frames",fill="#efe6c8")
    for i,(_,f,tag) in enumerate(POSES):
        d.text((116+i*cw,31),f"{tag} : {f}",fill="#f4e8cf")
    for row,(u,v,frames) in enumerate(poses):
        y=53+row*ch
        d.text((7,y+ch//2-7),u,fill="#fff2d3");d.text((7,y+ch//2+8),v,fill="#e2dcbd")
        for i,tile in enumerate(frames):
            tail=tile.crop(box).resize((width,height),Image.Resampling.NEAREST if scale==3 else Image.Resampling.LANCZOS)
            out.paste(tail,(112+i*cw+(cw-width)//2,y+8),tail)
        d.line((3,y+ch-1,out.width-3,y+ch-1),fill="#8d957d")
    return out


def all_waves_clip():
    """Every phase, in motion, using the same scale a player actually sees."""
    colors=player_colors();frames=[]
    width=850;height=530;data={}
    for n,us in enumerate(WAVES[:3]):
        for u in us:
            for view in ("front","back"):
                base=ROOT/"assets/art/units/army/views"/f"unit_{u}_{view}"
                data[(u,view)]=tuple(rgba(f"{base}_{k}.png") for k in KINDS)
    for row,tag in ((0,"idle"),(3,"contact/release"),(5,"climb"),(6,"hit/recover")):
        for f in range(6):
            out=Image.new("RGB",(width,height),BG);d=ImageDraw.Draw(out)
            d.rectangle((0,0,width,50),fill="#263528")
            d.text((10,4),f"BLACK DAY / W0-2 / {tag}  {f} of 5  /  exact 0.49x",fill="#f5ecd9")
            for n,us in enumerate(WAVES[:3]):
                x=n*282
                d.text((x+7,29),f"Wave {n}                 front           back",fill="#eee4d2")
                for k,u in enumerate(us):
                    y=53+78*k;d.text((x+5,y+30),u,fill="#fcf1dc")
                    for o,v in enumerate(("front","back")):
                        im,mask=data[(u,v)]
                        a=colorize(frame(im,row,f),frame(mask,row,f),colors).resize((94,71),Image.Resampling.LANCZOS)
                        out.paste(a,(x+100+72*o,y),a)
            frames.append(out)
    miniature=Image.new("RGB",(6*212,4*132))
    for i,a in enumerate(frames):miniature.paste(a.resize((212,132),Image.Resampling.NEAREST),((i%6)*212,(i//6)*132))
    pal=miniature.quantize(256,method=Image.Quantize.MEDIANCUT,dither=Image.Dither.NONE)
    q=[v.quantize(palette=pal,dither=Image.Dither.NONE) for v in frames];stream=io.BytesIO()
    q[0].save(stream,"GIF",save_all=True,append_images=q[1:],duration=[260,150,130,130,130,190]*4,loop=0,optimize=False,disposal=1)
    return stream.getvalue()


def combined(check):
    path=DEST/"review_w012_049.png"
    sheets=[Image.open(DEST/f"review_w{i}_049.png").convert("RGB") for i in range(3)]
    out=Image.new("RGB",(sum(a.width for a in sheets),max(a.height for a in sheets)),BG);x=0
    for a in sheets:
        out.paste(a,(x,0));x+=a.width
    stream=io.BytesIO();out.save(stream,"PNG",optimize=True)
    for dest,blob in ((path,stream.getvalue()),(DEST/"review_w012.gif",all_waves_clip())):
        if check:
            if dest.read_bytes()!=blob:raise ValueError(f"Different cross-wave proof: {dest}")
        else:dest.write_bytes(blob)
        print(f"{dest.name}: {len(blob)} bytes")


def main():
    args=argparse.ArgumentParser(description=__doc__);args.add_argument("--check",action="store_true")
    args.add_argument("--wave",type=int,choices=range(4),help="review only the specified wave")
    options=args.parse_args();read_only=options.check
    for n in ((options.wave,) if options.wave is not None else (0,1,2,3)):
        for mag,tag in ((3,"3x"),(.49,"049")):
            path=DEST/f"review_w{n}_{tag}.png";sheet=make_board(n,mag)
            if read_only:
                with Image.open(path) as saved:
                    if saved.mode!=sheet.mode or saved.size!=sheet.size or saved.tobytes()!=sheet.tobytes():
                        raise ValueError(f"Different atlas or proof sheet: {path}")
            else:sheet.save(path,optimize=True)
            print(f"{path.name} {sheet.size[0]} x {sheet.size[1]}")

    if options.wave is None:combined(read_only)


if __name__=="__main__":
    main()
