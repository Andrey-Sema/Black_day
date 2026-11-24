"""Build Black Day's original vertical-slice artwork and sound palette. Requires Pillow."""

import json
import math
import random
import struct
import wave
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[2] / "assets"
RNG = random.Random(7118)
INK = "#26282a"
STONE = ("#626760", "#73766c", "#808275", "#969689", "#a8a694")
WOOD = ("#302624", "#49362b", "#634731", "#8c6444", "#ad825a")
STEEL = ("#373f46", "#616d74", "#849399", "#b5c0bc")


def image(size):
    return Image.new("RGBA", size)


def save(img, path):
    img.save(ROOT / "art" / (path + ".png"), optimize=True)


def meta(path, values):
    (ROOT / "art" / (path + ".json")).write_text(json.dumps(values, indent=2) + "\n")


def polygon(draw, points, fill, edge=INK):
    draw.polygon(points, fill, outline=edge, width=2)


def masonry():
    img = Image.new("RGBA", (1024, 1024), "#434942")
    draw = ImageDraw.Draw(img)
    for row in range(12):
        for col in range(-1, 7):
            x = (col * 170 + (row % 2) * 85) % 1024
            y = row * 85.333
            tint = RNG.randrange(1, 4)
            for shift in (-1024, 0, 1024):
                a = x + shift
                polygon(draw, [(a+3,y+4),(a+163,y+3),(a+169,y+12),(a+164,y+81),
                               (a+8,y+81),(a+3,y+70)], STONE[tint], "#4a514a")
                draw.line((a+7,y+8,a+158,y+7), fill=STONE[tint+1], width=4)
                draw.line((a+10,y+76,a+162,y+77), fill=STONE[tint-1], width=5)
    save(img, "terrain/masonry")
    return img


def ground(churned):
    img = Image.new("RGBA", (1024, 1024), "#454a33" if churned else "#505638")
    draw = ImageDraw.Draw(img)
    for i in range(1900):
        x, y = RNG.randrange(1024), RNG.randrange(1024)
        dx, dy = RNG.randrange(3, 42), RNG.randrange(2, 8)
        color = RNG.choice(("#57503b", "#4a4735", "#53543b", "#4e553a") if churned else
                           ("#444b33", "#5b5e40", "#666444", "#48503b", "#575641"))
        for a in (x-1024, x, x+1024):
            for b in (y-1024, y, y+1024):
                draw.ellipse((a, b, a+dx, b+dy), color)
    save(img.filter(ImageFilter.GaussianBlur(1.1)), "terrain/churned" if churned else "terrain/earth")


def background():
    sky = image((3840,1080))
    d = ImageDraw.Draw(sky)
    for y in range(1080):
        f = y/1080
        d.line((0,y,3839,y), fill=(int(87+81*f),int(108+53*f),int(120+29*f)))
    for x, y, width in [(200,180,1200),(1700,270,1400),(3000,110,1100)]:
        for shift in (-3840,0,3840):
            d.ellipse((x+shift,y,x+width+shift,y+90), fill="#9da8a8")
    save(sky.filter(ImageFilter.GaussianBlur(32)), "terrain/sky")
    for layer in (1, 2):
        img = image((3840,1080))
        d = ImageDraw.Draw(img)
        for band in range(3):
            base = (500 if layer == 1 else 740) + band*89
            points = [(x, base + int(70*math.sin(x/3840*math.tau*(layer+1)+band)
                        + 38*math.sin(x/3840*math.tau*5+band))) for x in range(-8,3849,8)]
            c = (("#687c7c","#607674","#566f6d") if layer == 1 else
                 ("#536d62","#4c6657","#475e4f"))[band]
            d.polygon(points+[(3848,1080),(-8,1080)], c)
            if layer == 2:
                for x, y in points[::12]:
                    height = RNG.randrange(10,38)
                    for j in (-13,0,8):
                        d.polygon([(x+j-8,y+6),(x+j,y-height),(x+j+8,y+6)],
                                  RNG.choice(("#425e51","#4b6657","#557160")))
        if layer == 1:
            d.rectangle((2390,548,2419,593), fill="#596765")
            d.polygon([(2387,552),(2407,515),(2423,552)], "#576361")
        save(img, "terrain/far" if layer == 1 else "terrain/near")


def fortress(stone):
    for gate in (False, True):
        width = 384 if gate else 256
        for state in range(5 if gate else 4):
            img = image((width,640))
            d = ImageDraw.Draw(img)
            if state != 3:
                img.alpha_composite(stone.crop((0,0,width,512)), (0,122))
                polygon(d, [(0,129),(30,77),(width-31,77),(width-1,129)], "#80735b")
                for y in (89,102,115,127):
                    d.line((9,y,width-10,y), fill="#52483a", width=3)
                for i in range(4):
                    if i == 1 and state in (1,2) or i == 2 and state == 2:
                        continue
                    a = i*width//4
                    d.rectangle((a,45,a+width//7,117), fill=STONE[2], outline="#424642", width=4)
                    d.line((a+4,47,a+width//7-5,47), fill=STONE[4], width=6)
                d.rectangle((0,116,width-1,130), fill=STONE[1])
                if state in (1,2):
                    d.line([(width//2,132),(width//3,235),(width*2//3,305),
                            (width//2,390),(width*2//3,527)], fill="#353d3a", width=8+state*4)
                if state == 2:
                    for x,y in [(30,403),(width-81,334),(width//2,481)]:
                        polygon(d, [(x,y),(x+63,y-13),(x+73,y+42),(x+11,y+64)], "#39403b")
            if gate:
                center = width//2
                if state != 3:
                    d.rounded_rectangle((center-113,285,center+113,637), 97, fill="#504d42")
                    leaf = WOOD[2] if state < 4 else "#292b29"
                    d.rounded_rectangle((center-100,306,center+100,636), 90, fill=leaf, outline=INK, width=4)
                    if state < 4:
                        for x in range(center-80,center+100,20):
                            d.line((x,366,x,635), fill=WOOD[1], width=4)
                        for y in (420,476,578):
                            d.rectangle((center-97,y,center+97,y+14), fill=STEEL[0])
                            for x in range(center-81,center+84,24):
                                d.ellipse((x,y+3,x+6,y+9), fill=STEEL[2])
                        if state:
                            polygon(d, [(center-21,469),(center+30,493),(center-6,553),
                                       (center-35,576),(center-45,534)], "#282a27")
                else:
                    for x in (0,width-70):
                        img.alpha_composite(stone.crop((0,0,70,244)), (x,390))
            if state >= 2 and state != 4:
                for _ in range(15):
                    x,y = RNG.randrange(0,width-28), RNG.randrange(574,628)
                    if state == 3 and width//3 < x < width*2//3:
                        continue
                    polygon(d, [(x,y+20),(x+8,y),(x+31,y+4),(x+37,y+21)], RNG.choice(STONE[:4]))
            prefix = "bld_gate" if gate else "bld_wall_segment"
            save(img, f"fortress/{prefix}_{state}")
    for side in ("left", "right"):
        img = image((64,640))
        d = ImageDraw.Draw(img)
        polygon(d, [(3,85),(44,115),(60,630),(6,638)], STONE[0])
        for y in range(140,620,44):
            d.line((7,y,49,y+10), fill="#42473e", width=4)
        save(img, f"fortress/bld_wall_endcap_{side}")
    meta("fortress/bld_wall", {"size":[256,640],"foot":[128,640],"walk":119})
    meta("fortress/bld_gate", {"size":[384,640],"foot":[192,640],"walk":119,"opening":[92,306,200,320]})
    grate = image((208,330))
    d = ImageDraw.Draw(grate)
    for x in range(11,206,26):
        polygon(d,[(x,0),(x+8,0),(x+8,311),(x+4,329),(x,311)],STEEL[0])
        d.line((x+2,0,x+2,309),fill=STEEL[2],width=2)
    for y in (117,215):
        d.rectangle((5,y,205,y+11),fill=STEEL[1])
    save(grate,"fortress/bld_gate_portcullis")
    ladder=image((104,576))
    d=ImageDraw.Draw(ladder)
    for y in range(25,560,46):
        d.rectangle((11,y,90,y+11),fill=WOOD[3],outline=INK,width=2)
    for x in (7,87):
        d.rectangle((x,4,x+11,570),fill=WOOD[3],outline=INK,width=2)
    save(ladder,"fortress/prop_siege_ladder")
    for state in range(4):
        img = image((320,900))
        d = ImageDraw.Draw(img)
        body_top=275 if state != 2 else 531
        img.alpha_composite(stone.crop((0,0,272,885-body_top)),(24,body_top))
        d.rectangle((238,body_top,296,884), fill="#252c2c65")
        for y in (410, 565, 696):
            if y > body_top:
                d.rounded_rectangle((108,y,147,y+83),9,fill="#252b2c",outline=STONE[0],width=5)
        if state == 1:
            d.line([(105,306),(185,470),(135,508),(204,579)],fill="#353b38",width=11)
        if state != 2:
            for x in (43,217):
                d.rectangle((x,206,x+21,354), fill=WOOD[2], outline=INK,width=3)
            polygon(d,[(19,284),(160,59),(307,280),(235,313),(73,313)],"#4e5960")
            for i in range(4):
                y=150+i*39
                d.line((160-int((y-59)*0.56),y,160+int((y-59)*0.56),y+8),fill="#737e83",width=4)
            d.line((160,62,160,12),fill=WOOD[0],width=8)
            if state == 3:
                for x in (25,87,149,211,262):
                    polygon(d,[(x,331),(x+34,331),(x+24,374),(x+7,374)],STONE[3])
        save(img,f"fortress/bld_tower_{state}")
    meta("fortress/bld_tower",{"size":[320,900],"foot":[160,900],"arrow_slits":[[127,440],[127,593]],"archer":[160,291],"flag":[160,20]})
    flag = image((80,44))
    d = ImageDraw.Draw(flag)
    polygon(d, [(0,4),(76,12),(57,23),(75,40),(0,35)], "#c3a571")
    d.line((4,9,56,16), fill="#e3d8ae", width=4)
    save(flag, "fortress/bld_tower_flag")


def ram():
    for state in range(4):
        img=image((480,300))
        d=ImageDraw.Draw(img)
        if state != 3:
            polygon(d,[(88,114),(431,114),(451,204),(102,217)],WOOD[0])
            for i in (159,216,274,331):
                polygon(d,[(i,186),(i+14,184),(i+9,236),(i+25,251),(i-1,254),(i-9,236)],WOOD[3])
            polygon(d,[(65,142),(154,49),(382,61),(462,153),(418,168),(109,161)],
                    "#78654c" if state<2 else "#514038")
            polygon(d,[(65,142),(154,49),(211,77),(109,161)],"#a28561")
            for x in range(147,401,43):
                d.line((x,88,x-33,156),fill="#544536",width=5)
                d.line((x+4,91,x-29,157),fill="#a4865e",width=3)
            if state in (1,2):
                polygon(d,[(227,74),(310,77),(282,126),(208,130)],"#352c27")
            for x in (135,387):
                d.line((x,147,x,224),fill=WOOD[3],width=12)
            polygon(d,[(101,163),(144,168),(129,206),(105,200)],"#a44235")
            d.line((106,170,130,174),fill="#d8aa51",width=6)
        else:
            for i in range(13):
                x=RNG.randrange(72,411)
                y=RNG.randrange(178,254)
                polygon(d,[(x,y),(x+48,y-12),(x+62,y+1),(x+10,y+12)],RNG.choice(WOOD))
        save(img,f"fortress/siege_ram_{state}")
    wheel=image((78,78))
    d=ImageDraw.Draw(wheel)
    d.ellipse((1,1,76,76),fill=WOOD[1],outline=INK,width=4)
    for angle in range(0,360,45):
        a=math.radians(angle)
        d.line((39,39,39+33*math.cos(a),39+33*math.sin(a)),fill=WOOD[3],width=5)
    d.ellipse((28,28,51,51),fill=STEEL[0],outline=INK,width=3)
    save(wheel,"fortress/siege_ram_wheel")
    log=image((362,56))
    d=ImageDraw.Draw(log)
    polygon(d,[(13,9),(350,9),(358,39),(17,44)],WOOD[3])
    polygon(d,[(1,27),(30,4),(74,4),(74,48),(28,48)],STEEL[1])
    d.line((79,16,343,16),fill=WOOD[4],width=4)
    save(log,"fortress/siege_ram_log")
    meta("fortress/siege_ram",{"size":[480,300],"foot":[240,292],"pivot":[253,143],"wheels":[[131,237],[377,237],[173,248],[405,248]],"strike":[14,213]})


def unit(kind):
    size=(320,384 if kind=="pikeman" else 256)
    # (piece, parent, joint in reference space, local image size, pivot).
    foot=size[1]-20
    specs=[
        ("hip","", (150,foot-45),(42,38),(21,12)),
        ("far_thigh","hip",(164,foot-38),(19,26),(9,5)),
        ("far_shin","far_thigh",(166,foot-20),(14,22),(7,4)),
        ("far_boot","far_shin",(167,foot-5),(24,11),(8,4)),
        ("thigh","hip",(142,foot-39),(23,31),(11,6)),
        ("shin","thigh",(141,foot-18),(16,24),(8,5)),
        ("boot","shin",(141,foot-5),(26,12),(8,5)),
        ("torso","hip",(150,foot-75),(48,52),(24,19)),
        ("head","torso",(151,foot-104),(42,43),(21,21)),
        ("far_arm","torso",(167,foot-91),(17,23),(9,6)),
        ("far_fore","far_arm",(171,foot-77),(36,14),(7,7)),
        ("arm","torso",(135,foot-90),(21,28),(10,6)),
        ("fore","arm",(133,foot-72),(42,18),(8,9)),
        ("weapon","fore",(163,foot-70),(151,25) if kind!="pikeman" else (17,296),
         (31,12) if kind!="pikeman" else (8,219)),
    ]
    pieces=image((512,512))
    mask=image((512,512))
    layout=[]
    # The weapon gets a dedicated lane, the remaining parts fit in a compact grid.
    for i,(name,parent,joint,dim,pivot) in enumerate(specs):
        part=image(dim)
        layer=image(dim)
        d=ImageDraw.Draw(part)
        colors=ImageDraw.Draw(layer)
        w,h=dim
        far=name.startswith("far_")
        fabric="#717270" if far else "#92928c"
        if name=="weapon":
            if kind=="pikeman":
                d.rectangle((7,16,11,h-2),fill=WOOD[3],outline=WOOD[1])
                polygon(d,[(9,0),(15,11),(10,28),(4,13)],STEEL[2])
            else:
                polygon(d,[(4,11),(125,6),(146,13),(105,16),(18,22),(1,20)],WOOD[3])
                d.rectangle((33,6,149,11),fill=STEEL[0],outline=INK)
                d.line((33,7,149,7),fill=STEEL[2],width=2)
                d.arc((45,11,61,23),0,180,fill=STEEL[2],width=2)
                d.ellipse((47,10,51,14),fill="#e6ae57")
        elif name == "head":
            polygon(d,[(8,14),(29,11),(36,22),(29,33),(17,35),(10,28)],"#c99875")
            d.line((26,24,33,22),fill="#3c3028",width=2)
            polygon(d,[(6,17),(12,7),(22,4),(31,7),(37,17),(39,21),(3,21)],STEEL[1])
            d.line((12,11,23,7,32,14),fill=STEEL[3],width=2)
            d.line((13,8,5,1),fill=fabric,width=4)
            colors.line((13,8,5,1),fill="#ff0000",width=4)
        elif "boot" in name:
            polygon(d,[(3,1),(15,1),(w-2,5),(w-1,9),(1,9)],WOOD[1])
        else:
            polygon(d,[(4,1),(w-5,2),(w-2,h//2),(w-8,h-2),(6,h-2),(1,h//2)],fabric)
            colors.polygon([(5,3),(w-6,4),(w-4,h//2),(w-9,h-4),(7,h-4),(3,h//2)],
                           fill="#ff0000")
            for offset in range(8,w-7,9):
                d.line((offset,6,offset+2,h-7),fill="#babab0",width=2)
                colors.line((offset,6,offset+2,h-7),fill="#00ff00",width=2)
            if name == "torso":
                polygon(d,[(10,3),(w-13,5),(w-12,25),(w//2,37),(9,27)],
                        STEEL[1] if kind=="pikeman" else fabric)
                if kind=="pikeman":
                    colors.polygon([(11,4),(w-14,6),(w-13,24),(w//2,36),(10,26)],fill="#000000")
                    d.line((12,6,13,25,w//2,33),fill=STEEL[2],width=2)
                else:
                    d.line((12,6,35,35),fill=WOOD[2],width=3)
                    colors.line((12,6,35,35),fill="#000000",width=3)
                    for x in (17,23,28):
                        d.rectangle((x,x-6,x+3,x+4),fill=WOOD[4])
                        colors.rectangle((x,x-6,x+3,x+4),fill="#000000")
            if name.endswith("fore") and w>20:
                d.ellipse((w-11,3,w-3,h-4),fill="#c79775",outline=INK)
                colors.ellipse((w-11,3,w-3,h-4),fill="#000000")
        layer.putalpha(part.getchannel("A"))
        xy=(i%6*60+2,i//6*64+2) if name!="weapon" else (356,200)
        pieces.alpha_composite(part,xy)
        mask.alpha_composite(layer,xy)
        layout.append({"id":name,"parent":parent,"joint":list(joint),"pivot":list(pivot),
                       "rect":[*xy,w,h]})
    save(pieces,f"units/unit_{kind}_parts")
    save(mask,f"units/unit_{kind}_parts_mask")
    meta(f"units/unit_{kind}_parts",{"size":list(size),"foot":[150,foot+1],
                                    "muzzle":[279,foot-73],"pieces":layout})


def audio():
    rate=22050
    for name,length,frequency in [("shot",.25,90),("hit",.19,145),("cry",.42,260),
                                   ("alarm",1.1,390),("impact",.48,62),
                                   ("quiet",8,110),("combat",8,82)]:
        samples=[]
        for i in range(int(rate*length)):
            t=i/rate
            if name in ("quiet","combat"):
                bar=int(t*2)
                note=(1,1.5,1.333,1.125,1,1.333,1.125,1)[bar//2]
                swell=math.sin(math.pi*(t%1))**0.6
                voice=sum(math.sin(math.tau*frequency*note*k*t)*v
                          for k,v in ((1,.24),(2,.11),(3,.04),(1.5,.06)))
                beat=math.sin(math.tau*48*t)*math.exp(-26*(t%.5))*(.23 if name=="combat" else .05)
                value=voice*swell+beat
            else:
                envelope=max(0,1-t/length)**2
                noise=RNG.uniform(-1,1)
                phase=math.tau*frequency*(t+0.45*t*t)
                tonal=math.sin(phase)+0.22*math.sin(phase*2.07)
                mix=.84 if name in ("shot","impact") else .17
                value=(noise*mix+tonal*(1-mix))*.67*envelope
                value*=1-math.exp(-i/17)
            samples.append(struct.pack("<h",int(29000*max(-1,min(1,value)))))
        with wave.open(str(ROOT/"audio"/(name+".wav")),"wb") as file:
            file.setparams((1,2,rate,0,"NONE","not compressed"))
            file.writeframes(b"".join(samples))


if __name__=="__main__":
    ground(False)
    ground(True)
    background()
    fortress(masonry())
    ram()
    unit("pikeman")
    unit("arquebusier")
    audio()
