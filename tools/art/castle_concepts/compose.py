"""Lays a rendered castle on the game's own ground with paved ways, water and the game's buildings."""
import math, random, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageChops
import plans
S, REPO, name = sys.argv[1:4]
W, H, FOOT, GX = 2400, 1900, 960, 640
ART = REPO + "/assets/art/"
def pt(x, y, z=0): return (W / 2 + GX + x, H - FOOT + y * .66 - z * .75)
rnd = np.random.default_rng(4)
def noise(scale):
    n = rnd.random((H // scale + 2, W // scale + 2)) * 255
    return np.asarray(Image.fromarray(n.astype("uint8")).resize((W, H), Image.BICUBIC), float) / 255
N = noise(9) * .55 + noise(40) * .45
def tile(path, k=1.0, light=1.0):
    t = Image.open(path).convert("RGB"); t = t.resize((int(t.width * k), int(t.height * k)), Image.LANCZOS)
    out = Image.new("RGB", (W, H))
    for x in range(0, W, t.width):
        for y in range(0, H, t.height): out.paste(t, (x, y))
    return out.point(lambda v: int(min(255, v * light)))
def lay(ground, tex, mask, blur=5, rough=.5, strength=1.0):
    m = np.asarray(mask.filter(ImageFilter.GaussianBlur(blur)), float) / 255
    m = np.clip((m - .5 + (N - .5) * rough) * 5 + .5, 0, 1) * strength
    return Image.composite(tex, ground, Image.fromarray((m * 255).astype("uint8")))
def mask(): return Image.new("L", (W, H), 0)
def road(m, pts, w):
    d = ImageDraw.Draw(m); q = [pt(*p) for p in pts]
    d.line(q, fill=255, width=int(w), joint="curve")
    for x, y in q: d.ellipse((x - w / 2, y - w / 2, x + w / 2, y + w / 2), fill=255)
def poly(m, pts, fill=255): ImageDraw.Draw(m).polygon([pt(*p) for p in pts], fill=fill)
g = Image.open(S + "/ground.png").convert("RGB")
pave = tile(ART + "terrain/march/fortress_paving.png", .6, .92)
water = tile(ART + "terrain/stonewatch/water.png", .8, .8)
earth = tile(ART + "terrain/stonewatch/track.png", .8, .95)
def grown(p, d):
    n = len(p); cx = sum(q[0] for q in p) / n; cy = sum(q[1] for q in p) / n
    return [(cx + (x - cx) * (1 + d / math.hypot(x - cx, y - cy)), cy + (y - cy) * (1 + d / math.hypot(x - cx, y - cy))) for x, y in p]
CY = plans.CY
def stroke(m, pts, d):
    """The outline pushed out by d field px, round at the corners."""
    hh = int(H / .66); big = Image.new("L", (W, hh), 0); q = [(W / 2 + GX + x, (H - FOOT) / .66 + y) for x, y in pts]
    dr = ImageDraw.Draw(big); dr.polygon(q, fill=255); dr.line(q + q[:2], fill=255, width=int(2 * d), joint="curve")
    m.paste(255, (0, 0), big.resize((W, H)))
# the old wall's cobbled foot: cover it with the meadow beside it
o_ = Image.open(S + "/ground.png").convert("RGB"); strip = mask(); ImageDraw.Draw(strip).rectangle((1835, 130, 1960, 1840), fill=255)
shift_ = Image.new("RGB", (W, H)); shift_.paste(o_, (-190, 0)); g = Image.composite(shift_, g, strip.filter(ImageFilter.GaussianBlur(12))); CLEAN = g.copy()
B = []  # sprite, width, x, y
if name == "a":
    e = mask(); poly(e, plans.A_OUT); g = lay(g, earth, e, 14, .9, .42)
    p = mask(); poly(p, plans.A_IN)
    road(p, [(760, 10), (0, 0), (-240, 0), (-330, 240), (-430, 240)], 44)
    road(p, [(-430, 240), (-1050, 240)], 50)
    road(p, [(-1480, 200), (-1900, 200)], 38); road(p, [(-1480, 200), (-1240, 200), (-1210, 760), (-330, 760), (-240, 0)], 34)
    road(p, [(-740, 430), (-740, 1140), (-740, 1500)], 34); road(p, [(-1210, 300), (-1210, -360), (-740, -470), (-250, -360), (-240, 0)], 34)
    road(p, [(-740, -470), (-740, -740), (-740, -1000)], 30)
    g = lay(g, pave, p)
    B = [("keep", 205, -800, 170), ("cathedral_2", 122, -570, 60), ("well", 46, -640, 190), ("stable", 96, -950, 215),
         ("barracks_2", 135, -1080, -500), ("guild_2", 112, -880, -520), ("school_2", 118, -570, -520), ("war_school_2", 115, -390, -500),
         ("warehouse_2", 118, -190, 260), ("market_2", 118, -170, -260), ("smithy_2", 112, -1330, -60), ("armory_2", 105, -1330, 420),
         ("infirmary_2", 110, -1050, 960), ("tenement_2", 86, -900, 960), ("house_2", 90, -570, 960), ("house", 62, -450, 960),
         ("bakehouse", 88, -330, 960), ("tiltyard_2", 130, -160, 700), ("house_3", 60, -1000, 660), ("income_house", 96, -560, 690)]
if name == "b":
    out = plans.star(); m = mask(); stroke(m, out, 105); stroke(m, plans.B_RAV, 90)
    bank = mask(); stroke(bank, out, 126); stroke(bank, plans.B_RAV, 111)
    g = lay(g, pave, bank, 4, .25); g = lay(g, water, m, 3, .1)
    inside = mask(); poly(inside, out); g = lay(g, CLEAN, inside, 2, .1)
    e = mask(); poly(e, plans.B_HEX); g = lay(g, earth, e, 14, .9, .42)
    cx, cy = plans.BC; p = mask()
    ImageDraw.Draw(p).ellipse((pt(cx - 270, 0)[0], pt(0, cy - 270)[1], pt(cx + 270, 0)[0], pt(0, cy + 270)[1]), fill=255)
    for i in range(6):
        v = plans.B_HEX[i]; road(p, [(cx, cy), (cx + (v[0] - cx) * .86, cy + (v[1] - cy) * .86)], 34)
        w = plans.B_HEX[(i + 1) % 6]; k = .7
        road(p, [(cx + (v[0] - cx) * k, cy + (v[1] - cy) * k), (cx + (w[0] - cx) * k, cy + (w[1] - cy) * k)], 28)
    road(p, [(cx, cy), (0, cy)], 40); road(p, [(cx, cy), (-1580, cy)], 40); road(p, [(-1680, cy), (-1980, cy)], 34); road(p, [(500, cy + 40), (760, 10)], 40)
    g = lay(g, pave, p)
    # timber bridges: main gate -> ravelin -> field; west gate -> field
    d = ImageDraw.Draw(g)
    for (x0, y0, x1, y1) in ((20, cy, 112, cy), (260, cy + 78, 520, cy + 60), (-1590, cy, -1740, cy)):
        a, b = pt(x0, y0), pt(x1, y1); n = int(math.dist(a, b) / 6)
        d.line([(a[0], a[1] + 24), (b[0], b[1] + 24)], fill=(28, 34, 34), width=10)
        for i in range(n + 1):
            x = a[0] + (b[0] - a[0]) * i / n; y = a[1] + (b[1] - a[1]) * i / n; s = random.randint(-14, 14)
            d.rectangle((x - 2.6, y - 17, x + 2.6, y + 17), fill=(118 + s, 90 + s, 62 + s))
        for o in (-18, 17): d.line([(a[0], a[1] + o), (b[0], b[1] + o)], fill=(70, 52, 36), width=4)
    B = [("keep", 215, cx, cy + 60), ("well", 48, cx + 170, cy + 130)]
    ring = [("cathedral_2", 130), ("market_2", 120), ("guild_2", 112), ("barracks_2", 135), ("smithy_2", 112), ("infirmary_2", 112), ("school_2", 115), ("warehouse_2", 118),
            ("tenement_2", 86), ("armory_2", 105), ("bakehouse", 88), ("war_school_2", 112)]
    for i, (n_, w_) in enumerate(ring):
        a = math.radians(15 + 30 * i); r = 455 if i % 2 else 470
        B.append((n_, w_, cx + r * math.cos(a), cy + r * math.sin(a) + 30))
    for i, n_ in enumerate(("house", "house_2", "house_3", "income_house", "stable", "house_2")):
        a = math.radians(90 + 60 * i + 33); B.append((n_, 74, cx + 640 * math.cos(a), cy + 640 * math.sin(a) + 20))
if name == "c":
    e = mask(); poly(e, plans.C_UNION); g = lay(g, earth, e, 14, .9, .42)
    p = mask()
    up = [(x, y - 84 * .75 / .66) for x, y in plans.C_UP]; poly(p, up)
    road(p, [(760, 330), (330, 330), (140, 260), (140, 0), (0, 0), (-300, 40), (-420, 260), (-640, 60), (-800, -20)], 42)
    road(p, [(-800, -20), (-1000, -20), (-1120, 60), (-1240, -120), (-1090, -300)], 40)
    road(p, [(-1690, 120), (-1960, 120)], 36); road(p, [(-1690, 120), (-1120, 60)], 32)
    road(p, [(-300, 40), (-310, 700), (-400, 1130), (-400, 1500)], 34); road(p, [(-1120, 60), (-1060, 620)], 30)
    g = lay(g, pave, p)
    B = [("market_2", 122, -190, 150), ("warehouse_2", 118, -170, -180), ("stable", 105, -520, -210), ("smithy_2", 112, -480, 480), ("house_2", 90, -150, 500),
         ("house", 62, -160, 350), ("house_3", 60, -500, 640), ("bakehouse", 88, -500, 780), ("income_house", 96, -150, 660), ("tenement_2", 86, -500, 950), ("tiltyard_2", 120, -262, 890),
         ("barracks_2", 135, -1370, 330), ("guild_2", 112, -1530, 300), ("school_2", 116, -1340, 610), ("war_school_2", 112, -1180, 330), ("armory_2", 104, -920, 380), ("infirmary_2", 112, -900, 620),
         ("cathedral_2", 136, -1290, 60), ("quarry_2", 110, -1530, -130), ("well", 46, -1010, 170)]
r = np.asarray(Image.open(S + "/castle/%s.png" % name).convert("RGBA"), float).copy()
rgb = r[..., :3]; l = rgb @ np.array([.3, .59, .11]); tone = {"a": (.86, .84, .80), "b": (.9, .87, .83), "c": (.88, .87, .84)}[name]
rgb = (l[..., None] + (rgb - l[..., None]) * .78) * np.array(tone); r[..., :3] = np.clip(rgb, 0, 255)
def sprites(low, high):
    lay_ = Image.new("RGBA", (W, H))
    for n_, w_, x, y in sorted(B, key=lambda b: b[3]):
        s = Image.open(ART + ("fortress/grounded/keep_3.png" if n_ == "keep" else "fortress/citadel/%s.png" % n_)).convert("RGBA")
        s = s.crop(s.getbbox()); s = s.resize((int(w_), int(s.height * w_ / s.width)), Image.LANCZOS)
        px, py = pt(x, y); sh = Image.new("RGBA", (W, H)) if False else None
        sd = ImageDraw.Draw(SHADE); sd.polygon([(px - w_ * .46, py - 6), (px + w_ * .46, py - 4), (px + w_ * .46 + s.height * .38, py - s.height * .32), (px + w_ * .1 + s.height * .38, py - s.height * .36)], fill=95)
        lay_.alpha_composite(s, (int(px - w_ / 2), int(py - s.height)))
    return lay_
import os
if not os.path.exists(ART + "fortress/grounded/keep_3.png"): raise SystemExit("keep path")
SHADE = Image.new("L", (W, H), 0)
sp = sprites(0, 0)
g = Image.composite(Image.new("RGB", (W, H), (24, 22, 14)), g, SHADE.filter(ImageFilter.GaussianBlur(4)))
g = g.convert("RGBA")
g.alpha_composite(Image.fromarray(r.astype("uint8"), "RGBA"))
g.alpha_composite(sp)
g.convert("RGB").save(S + "/castle/full_%s.png" % name)
