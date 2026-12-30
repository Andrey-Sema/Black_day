"""Bridge (6) and Bells (7) fracture paint-over; canonical whole-castle registration.

Geometry follows the battle screen projection and CastleArt.areas. The base is the
project's own intact render, so pixels outside the fracture and all joints remain
exactly as before. This is a 2D paint/pack pass, not a new Blender render.
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
from random import Random

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[4]
KEEP = ROOT / "assets/art/fortress/keeps"
DEPTH = .66
LIFT = 60
DENSITY = 1.5
MODULE = 64
SPAN = 1664
WEST = -1568
AXIS = -768
STAGES = ("light", "heavy", "even", "odd", "all")
# The low, unroofed Bridges aprons and Bells' west petals. Widths vary along
# the canted projection. Only ruin may expose these earthen retaining backs.
WEST_APRONS = {
    6: {3:57, 4:28, 10:42, 11:72, 14:72, 15:67, 21:26, 22:54},
    7: {2:70, 3:115, 4:130, 5:125, 6:83,
        10:67, 11:94, 12:125, 13:146, 14:142, 15:105,
        19:38, 20:106, 21:128, 22:120, 23:66},
}
PROFILES = {
    # Rose sandstone: pale freshly exposed limestone seams over warm block faces.
    6: dict(core=(110, 73, 56), chip=(167, 119, 92), rim=(206, 159, 127),
            floor=(134, 98, 76), light=(218, 177, 147), width=19, course=8),
    # Grey-green coursed stone: larger, angular siliceous fragments under pale rims.
    7: dict(core=(75, 76, 64), chip=(121, 126, 107), rim=(160, 165, 144),
            floor=(105, 109, 91), light=(189, 192, 165), width=23, course=11),
}


def bounds(cells):
    return (min(a[0] for a in cells), min(a[1] for a in cells),
            max(a[0] + a[2] for a in cells), max(a[1] + a[3] for a in cells))


def px(v):
    return round(v * DENSITY)


def unpack(sheet, cells, box):
    out = Image.new("RGBA", (px(box[2] - box[0]), px(box[3] - box[1])))
    for x, y, w, h, u, v in cells:
        out.paste(sheet.crop((u, v, u + px(w), v + px(h))),
                  (px(x - box[0]), px(y - box[1])))
    return out


def repack(canvas, baseline, original, cells, box):
    out = original.copy()
    for x, y, w, h, u, v in cells:
        x, y = px(x - box[0]), px(y - box[1])
        rect = (x, y, x + px(w), y + px(h))
        cell = canvas.crop(rect)
        edited = np.any(np.asarray(cell) != np.asarray(baseline.crop(rect)), axis=2)
        # Some half-pixel slots touch a virtual canvas row. Only transfer edits;
        # untouched canonical pixels must survive even where rounding shared a row.
        mask = Image.fromarray(edited.astype(np.uint8) * 255)
        out.paste(cell, (u, v), mask)
    return out


def transverse_restore(painted, previous, cells, stage):
    """Mix E/W cuts only; keep all released N/S/corner atlas samples verbatim."""
    old = np.asarray(previous).copy()
    art = np.asarray(painted)
    for x,y,w,h,u,v in cells:
        xs = x + (np.arange(px(w))+.5)/DENSITY
        ys = y + (np.arange(px(h))+.5)/DENSITY
        row = np.floor((ys+LIFT)/(MODULE*DEPTH)).astype(int)
        start = row*MODULE*DEPTH-LIFT
        end = (row+1)*MODULE*DEPTH-LIFT
        y_ok = (start>=72) & (end<=SPAN*DEPTH-232)
        if stage!="all":
            y_ok &= row % 2 == (stage=="odd")
        x_ok = (xs<=-1495) | (xs>=-41)
        take = y_ok[:,None] & x_ok[None,:]
        sl=(slice(v,v+px(h)),slice(u,u+px(w)))
        old[sl][take]=art[sl][take]
    return Image.fromarray(old)


def tint(col, amount):
    return tuple(max(0, min(255, round(channel + amount))) for channel in col)


class Painter:
    """Small AA patch with exact write boundaries at the module's ownership rect."""

    def __init__(self, patch, absolute, side, index, profile, seed):
        self.patch = patch
        self.absolute = absolute
        self.side = side
        self.index = index
        self.profile = profile
        self.seed = seed
        self.scale = DENSITY * 2
        self.over = Image.new("RGBA", (patch.width * 2, patch.height * 2))
        self.mask = Image.new("L", self.over.size)
        self.ink = ImageDraw.Draw(self.over)
        self.cut = ImageDraw.Draw(self.mask)

    def pos(self, coord):
        a, b = coord
        x, y = ((b, a) if self.side in ("east", "west") else (a, b))
        return (round((x - self.absolute[0]) * self.scale),
                round((y - self.absolute[1]) * self.scale))

    def polygon(self, pts, color):
        self.ink.polygon([self.pos(p) for p in pts], fill=color)

    def erase(self, pts):
        self.cut.polygon([self.pos(p) for p in pts], fill=255)

    def line(self, pts, color, width):
        self.ink.line([self.pos(p) for p in pts], fill=color, width=max(1, round(width * self.scale)))

    def fracture(self, points, fill, rng, scale=1):
        """The bevel stays on stone; recesses use coarse internal stones, not black ink."""
        self.polygon(points, fill)
        self.line(points + [points[0]], self.profile["rim"], 1.25 * scale)
        for i in range(len(points)):
            a, b = points[i - 1], points[i]
            if b[1] > a[1] or (self.side in ("east", "west") and b[0] > a[0]):
                self.line([a, b], tint(self.profile["light"], rng.randrange(-10, 13)), .6 * scale)

    def stone(self, a, b, w, h, rng, rubble=False, dense=False):
        """One irregular chipped block: low shaded face and pale, oblique fracture plane."""
        heel = rng.uniform(.28, .47) * h
        ox = rng.uniform(-.27, .25) * w
        v = rng.uniform(-13, 17)
        if self.side in ("east", "west"):
            # On end walls the projection axes are swapped but light is still above-left.
            pts = [(a-h, b-w*.39+ox), (a-h*.96, b+w*.28+ox), (a-heel, b+w*.53),
                   (a, b+w*.25), (a-h*.05, b-w*.33), (a-heel, b-w*.51)]
            top = [pts[0], pts[1], pts[2], (a-heel*.91, b-w*.12), pts[5]]
            edge = [pts[5], pts[0], pts[1]]
            if rubble and not dense:
                self.polygon([(a-h*.15, b-w*.48), (a-h*.23, b+w*.52),
                              (a+h*.22, b+w*.33), (a+h*.17, b-w*.51)], (35, 28, 21, 89))
        else:
            pts = [(a-w*.39+ox, b-h), (a+w*.28+ox, b-h*.96), (a+w*.53, b-heel),
                   (a+w*.25, b), (a-w*.33, b-h*.05), (a-w*.51, b-heel)]
            top = [pts[0], pts[1], pts[2], (a-w*.12, b-heel*.91), pts[5]]
            edge = [pts[5], pts[0], pts[1]]
            if rubble and not dense:
                self.polygon([(a-w*.48, b-h*.15), (a+w*.52, b-h*.23),
                              (a+w*.33, b+h*.22), (a-w*.51, b+h*.17)], (35, 28, 21, 89))
        self.polygon(pts, tint(self.profile["core"] if rubble else self.profile["chip"], v))
        self.polygon(top, tint(self.profile["chip"] if rubble else self.profile["rim"], v))
        if w > 3.5:
            self.line(edge, tint(self.profile["rim"] if rubble else self.profile["light"], v), .55)

    def finish(self, allow_outside=False, protective=None):
        rgba = np.asarray(self.patch).copy()
        mask = np.asarray(self.mask.resize(self.patch.size, Image.Resampling.BOX)).copy()
        over = np.asarray(self.over.resize(self.patch.size, Image.Resampling.BOX)).copy()
        # Mineral grain is locally correlated rather than an outlined flat color.
        # The existing image supplies worn-stone tonal variation at native scale.
        lab = np.asarray(self.patch.convert("L"), dtype=np.int16)
        lo = np.asarray(self.patch.convert("L").resize((
            max(1, self.patch.width // 5), max(1, self.patch.height // 5)
        ), Image.Resampling.BILINEAR).resize(self.patch.size, Image.Resampling.BICUBIC),
          dtype=np.int16)
        grain = (lab - lo) * (rgba[..., 3] > 200) * .32
        grain += np.random.default_rng(self.seed).normal(0, 2.1, lab.shape)
        inked = (over[...,3] > 0) & (over[...,:3].max(axis=2)>60)
        over[inked,:3] = np.clip(over[inked,:3] + grain[inked,None],0,255).astype(np.uint8)
        if protective is not None:
            safe = protective > 0
            mask[safe] = 0
            over[safe] = 0
        if not allow_outside:
            over[..., 3] = np.minimum(over[..., 3], rgba[..., 3])
        old_alpha = rgba[..., 3].copy()
        rgba[..., 3] = (old_alpha.astype(np.uint16) * (255 - mask) // 255).astype(np.uint8)
        rgba[(rgba[..., 3] == 0) & (old_alpha > 0)] = 0
        combined = Image.alpha_composite(Image.fromarray(rgba), Image.fromarray(over))
        if not allow_outside:
            capped = np.minimum(np.asarray(combined)[..., 3], old_alpha)
            combined.putalpha(Image.fromarray(capped))
        return combined


def outer_line(castle, side, x):
    if castle == 6:
        y = -416 if -1056 < x < -480 else 0
    else:
        y = -20
        for center, at, width, radius in ((AXIS, -170, 330, 390),
                                          (AXIS - 500, -40, 300, 370),
                                          (AXIS + 500, -40, 300, 370)):
            d = (x - center) / width
            if abs(d) < 1:
                y = min(y, at - radius * math.sqrt(1 - d * d))
    return y if side == "north" else SPAN - y


def centered_wound(p, a0, a1, stage, cross0, cross1, at, gate):
    """Same mouth on all live grades; expose deck depth before exposing the passage."""
    rng = Random(p.seed)
    horizontal = p.side in ("north", "south")
    width = a1 - a0
    if horizontal:
        # Deck and visible facade follow the same local grade on the petal's slope.
        slope = (cross1 - cross0) / width
        top = lambda a: cross0 + (a - a0) * slope
    else:
        top = lambda _a: cross0
    c = a0 + at * width
    w = min(width * (.54 if stage == "heavy" else .34) * rng.uniform(.80,1.18),
            p.profile["width"] + (4 if gate else 0))
    dent = (min(38, abs(cross1-cross0) * .56) if not horizontal else
            (26 if stage == "heavy" else 12)) * rng.uniform(.82,1.16)
    flip = -1 if not horizontal and cross1 < cross0 else 1
    if not horizontal and stage == "light":
        dent *= .64
    def pts(pairs):
        return [(c + x, top(c+x) + flip*y) for x, y in pairs]
    # The outer wall lip is broken in both stages. Heavy extends the same notch.
    mouth = pts([(-w*.55,-2), (-w*.37,5), (-w*.39,10), (-w*.14,dent*.93),
                (w*.16,dent), (w*.25,dent*.69), (w*.31,8), (w*.54,-2)])
    p.erase(mouth)
    bank = pts([(-w*.61,0),(-w*.47,11),(-w*.25,14),(-w*.29,dent+6),
                (-w*.03,dent+9),(w*.24,dent+4),(w*.50,13),(w*.54,4),
                (w*.60,0),(w*.49,6),(w*.30,8),(w*.18,dent*.78),
                (-w*.11,dent*.79),(-w*.34,11),(-w*.29,7)])
    p.fracture(bank, p.profile["core"], rng)
    for u, v in ((-.27, .71), (.02, .92), (.20, .81), (.35, .61)):
        x, y = c+u*w, top(c+u*w)+flip*v*dent
        p.stone(x, y, rng.uniform(4, 8), rng.uniform(2, 5), rng)
    if stage == "heavy":
        far = min(27, abs(cross1-cross0)*.40) if not horizontal else 20
        # The opposed parapet also loses blocks, with a completely different profile.
        pos2 = c + rng.uniform(-w*.24,w*.24)
        depth_line = (lambda a: top(a) + 44) if horizontal else (lambda _a: cross1)
        z = depth_line(pos2)
        rev = -1 if (horizontal or cross1 > cross0) else 1
        impact = [(pos2-w*.38,z),(pos2-w*.61,z+rev*10),(pos2-w*.47,z+rev*20),
                  (pos2-w*.13,z+rev*far),(pos2+w*.39,z+rev*(far-4)),
                  (pos2+w*.57,z+rev*9),(pos2+w*.39,z)]
        if not horizontal:
            p.erase(impact)
        p.fracture(impact, p.profile["floor"], rng)
        for u,v in ((-.31,.42),(.03,.76),(.32,.53)):
            p.stone(pos2+u*w,z+rev*far*v,rng.uniform(5,9),rng.uniform(2,5),rng)
    # Local crack from a real notch: a short offset seam and a pale crushed rim.
    start = (c + w*.13, top(c+w*.13)+flip*(dent+6))
    ray = [start, (start[0]+rng.uniform(1.5,3),start[1]+flip*5),
           (start[0]+2,start[1]+flip*10), (start[0]+5,start[1]+flip*13)]
    p.line(ray, p.profile["core"], 1.25)
    p.line([(a+.56,b-.7) for a,b in ray], p.profile["rim"], .58)


def ground_banks(p, castle, a0, a1, far0, far1):
    """Compact chunks next to the standing feet, with no cross-lane sill."""
    rng = Random(p.seed+2920)
    feet = []
    for gate in (9,16):
        for delta in (-50,50):
            wy=(gate+.5)*MODULE+delta
            # Lower side of the cylindrical footing, not the raised wall deck.
            y=wy*DEPTH+19
            x=52 if p.side=="east" else -1588
            feet.append((y,x,31))
    if p.side=="west":
        feet.append((832*DEPTH+26, -1602 if castle==6 else -1638, 42 if castle==6 else 48))
    for y,x,r in feet:
        if not a0+4.0<y<a1+1:
            continue
        # Two overlapping courses restricted to the outward and inboard corners of
        # the footing. The larger contours remain local to same-size visual slots.
        for direction in (-1,1):
            span=x+direction*(r+5.4)
            for j in range(rng.randrange(4,7)):
                a=min(a1-3,max(a0+10,y+rng.uniform(-7,3)))
                b=span+direction*rng.uniform(0,9)
                p.stone(a,b,rng.uniform(5.5,13),rng.uniform(3.5,7.5),rng,True)
    # At irregular intervals a little bank remains beside the vertical curtain.
    # The two sides never meet, even at the largest rubble widths.
    if p.index%3!=1:
        a=a1-rng.uniform(5,8)
        flank=far0+12 if (p.index+castle)%2 else far1-12
        for j in range(rng.randrange(3,5)):
            b=flank+rng.uniform(-6,8)
            p.stone(a-rng.uniform(0,5),b,rng.uniform(5.5,11.5),rng.uniform(3,7.5),rng,True)


def breach(p, castle, a0, a1, c0, c1, stage):
    """Torn retaining shoulders taper into actual transparent ground.

    An E/W module followed by another ruin still uses its isolated sheet when its
    earlier neighbor stands. Consequently its outgoing edge never keeps a high
    strip; 'all' omits both high shoulders. Across walls use 'all' for either neighbor.
    """
    rng = Random(p.seed)
    width = a1-a0
    vertical = p.side in ("east","west")
    far0, far1 = (min(c0,c1)-4,max(c0,c1)+4) if vertical else (-54, 130)
    top = lambda a: c0 + (a-a0)*(c1-c0)/width
    def screen(pts):
        return [(a, top(a)+b) for a,b in pts] if not vertical else pts

    # A deliberate sloped tear, not a clipped thin copy of intact battlements.
    # The same bases remain visible through moderate and extreme erosion profiles.
    peak = rng.uniform(.19,.79)
    lo, hi = [], []
    for i in range(17):
        t = i/16
        b = far0 + t*(far1-far0)
        shoulder = (2.7 + rng.uniform(-2,1.2) + (11 if vertical else 16) *
                    max(0,1-abs(t-peak)/.38))
        incoming = -.8 if stage=="all" else shoulder
        outgoing = -.9 if stage=="all" or vertical else shoulder * rng.uniform(.56,.94)
        lo.append((a0+incoming,b))
        hi.append((a1-outgoing,b))
    p.erase(screen(lo + hi[::-1]))

    for line,sign in ((lo,1),(hi,-1)):
        if stage=="all" or (sign < 0 and vertical):
            continue
        h = []
        for i,(a,b) in enumerate(line):
            step = 1.1 + 2.8 * math.sin(math.pi*i/(len(line)-1)) * rng.uniform(.65,1.55)
            h.append((a+sign*step,b))
        p.polygon(screen(line + h[::-1]),p.profile["core"])
        for i in range(len(h)-1):
            if 2 <= i <= len(h)-4 and h[i][0]-a0 > 4:
                p.line(screen([h[i],h[i+1]]),tint(p.profile["rim"],rng.uniform(-18,9)),.7)
        for i in (3,5,7,8,11,14):
            a,b=h[i]
            if (a-a0 if sign>0 else a1-a) >= 5:
                p.stone(*screen([(a,b)])[0],rng.uniform(3,7),rng.uniform(1.8,3.7),rng,dense=True)
    # Ground contact comes from individual small blocks. Spread varies by module;
    # do not lay a continuous curb or a dark rectangle across the passage.
    for edge in (-1,1):
        locus = rng.uniform(.24,.39) if edge<0 else rng.uniform(.61,.77)
        n = rng.randrange(5,10) if stage != "all" else rng.randrange(3,7)
        for j in range(n):
            t = min(.95,max(.05,rng.gauss(locus,.11)))
            width_b = far1-far0
            b = far0 + t*width_b if vertical else rng.uniform(42,95)
            if vertical:
                a = (a0+rng.uniform(10,16) if edge<0 else a1-rng.uniform(3.4,10))
            else:
                a = (a0+rng.uniform(4.8,15) if edge<0 else a1-rng.uniform(4.8,15))
            p.stone(*screen([(a,b)])[0], rng.uniform(3,8),rng.uniform(1.8,5),rng,True)
    if stage == "all" and vertical:
        ground_banks(p,castle,a0,a1,far0,far1)
    if stage != "all":
        a = (a1+a0)*.5 + rng.uniform(-4,4)
        b = rng.uniform(far0+10,far1-10) if vertical else rng.uniform(42,66)
        p.stone(*screen([(a,b)])[0],rng.uniform(2.8,4.4),rng.uniform(1.5,2.4),rng,True)


def section_boxes(box):
    x0, y0, x1, y1 = box
    for side in ("east", "west"):
        for k in range(1,25):
            top = k*MODULE*DEPTH-LIFT
            bottom = (k+1)*MODULE*DEPTH-LIFT
            # The side also owns the short inboard continuation of WORKS. The
            # inner lip lands about 2–6 px across the primary rectangle boundary.
            # No crossing into a north/south wall ownership at the corners.
            over = 9 if top>=72 and bottom<=SPAN*DEPTH-232 else 0
            yield side,k,(x0 if side=="west" else -32-over, max(y0,top),
                          -1504+over if side=="west" else x1, min(y1,bottom))
    s = SPAN*DEPTH-232
    for side in ("north","south"):
        for k in range(1,24):
            x = WEST + k*MODULE
            yield side,k,(x,y0 if side=="north" else s,x+MODULE,72 if side=="north" else y1)


def anchored_mask(width, height, rect, side, castle, index, ruined):
    """Preserve separately staged roofs, gate towers and large flank bodies."""
    x0,y0,x1,y1 = rect
    mask = Image.new("L", (width,height))
    d = ImageDraw.Draw(mask)
    def keep(bounds):
        l,t,r,b = bounds
        d.rectangle((px(l-x0),px(t-y0),px(r-x0),px(b-y0)),fill=255)
    def polygon(pts):
        d.polygon([(px(x-x0), px(y-y0)) for x,y in pts], fill=255)
    def tower(cx, wy, radius, rise):
        cy=wy*DEPTH
        # Follow the projected shoulder and the grounded arc, not a rectangle
        # through the turf behind the shaft.
        polygon([(cx,cy-rise-5),(cx-radius*.77,cy-rise*.87),
                 (cx-radius-3,cy-rise*.61),(cx-radius-3,cy+8),
                 (cx-radius*.58,cy+radius*.65),(cx,cy+radius*.73),
                 (cx+radius*.58,cy+radius*.65),(cx+radius+3,cy+8),
                 (cx+radius+3,cy-rise*.61),(cx+radius*.77,cy-rise*.87)])
    if side == "east":
        for n in (9,16):
            for offset in (-50,50):
                tower(52,(n+.5)*64+offset,31,139)
        if index <= 3 or index >= 23:
            keep((9,-400,250,1500))
    elif side == "west":
        # Aprons can open without exposing a planar turf stencil at the mast.
        apron = WEST_APRONS[castle].get(index, 0) if ruined else 0
        keep((-1850,-400,-1567-apron,1500))
        for n in (9,16):
            for offset in (-50,50):
                tower(-1588,(n+.5)*64+offset,31,139)
        if castle == 6:
            polygon([(-1649,336),(-1567,335),(-1557,484),(-1554,517),
                     (-1565,563),(-1580,575),(-1618,570),(-1651,548),(-1661,505)])
        else:
            tower(-1638,832,50,255)
            polygon([(-1702,497),(-1673,483),(-1615,490),(-1576,516),(-1584,545),
                     (-1612,560),(-1647,570),(-1681,556),(-1703,533)])
        if index<=2 or index>=23:
            keep((-1850,-400,-1525,1500))
    else:
        # Two side gate towers flank the actual opening in module 12. Leave the
        # towers and the portcullis/arch below the top course untouched in live HP.
        # Boxes follow the canonical estate layouts rather than a shared generic
        # tower profile at all sides.
        towers = ((-1024, -800, -736, -512) if castle == 6
                  else (-1268, -1043, -826, -710, -493, -268))
        xp = (x0+x1)*.5
        if index in (1,23):
            hi = min(44,x1-x0)
            keep((x0,-650,x0+hi,1800) if index==1 else (x1-hi,-650,x1,1800))
        if index != 12 and any(abs(xp - tx) < 28 for tx in towers):
            return None  # draw is skipped on these tower-dominated modules
    return np.asarray(mask)


def edit(base, box, castle, stage):
    output = base.copy()
    counts = {key: 0 for key in ("east","west","north","south")}
    for side,k,rect in section_boxes(box):
        if stage in ("even","odd") and k%2!=(stage=="odd"):
            continue
        x0,y0,x1,y1 = rect
        ruined = stage not in ("light","heavy")
        if ruined and (side in ("north","south") or y0<72 or y1>SPAN*DEPTH-232):
            continue
        xy = tuple(px(v-base_v) for v,base_v in zip(rect,box[:2]*2))
        patch = output.crop(xy)
        pxrect = (box[0] + xy[0]/DENSITY, box[1] + xy[1]/DENSITY)
        guard = anchored_mask(*patch.size, pxrect+rect[2:],side,castle,k,ruined)
        if guard is None:
            continue
        p = Painter(patch, pxrect+rect[2:], side, k, PROFILES[castle],
                    961*castle + 89*k + 831*("east","west","north","south").index(side))
        horizontal = side in ("north","south")
        if horizontal:
            a0, a1 = x0,x1
            mid = (x0+x1)*.5
            if castle == 6 and k in (7,8,16,17):
                # At the bridgehead return the live face needs a dedicated shape;
                # bind the wound to the solid side of the step, away from the tower.
                live_at = .32 if k in (7,16) else .69
            else:
                live_at = .48 + Random(p.seed).uniform(-.14,.14)
            y = outer_line(castle,side,mid)
            face = (34 if side=="north" else -6)
            c0 = (y+face)*DEPTH-LIFT
            c1 = c0 + (outer_line(castle,side,mid+14)-outer_line(castle,side,mid-14))*DEPTH*(64/28)
            if castle == 6:
                c1 = c0
        else:
            a0,a1=y0,y1
            if side == "east":
                c0,c1=(-40,36) if ruined else (-33,33)
            else:
                c0,c1=(-1494,-1570) if ruined else (-1503,-1570)
                if ruined:
                    c1 -= WEST_APRONS[castle].get(k, 0)
            live_at = .52 + Random(p.seed).uniform(-.12,.12)
        gate = (k==12 if horizontal else k in (9,16))
        if stage in ("light","heavy"):
            if gate and horizontal:
                # Keep arch through HP > 0; open a smaller cavity in the coping.
                c0 += 5
                c1 += 5
            centered_wound(p,a0,a1,stage,c0,c1,live_at,gate)
        else:
            breach(p,castle,a0,a1,c0,c1,stage)
        result = p.finish(allow_outside=stage not in ("light","heavy"),protective=guard)
        if result.tobytes() != patch.tobytes():
            counts[side] += 1
        output.paste(result, xy[:2])
    return output, counts


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--source", type=Path, default=KEEP)
    ap.add_argument("--ruins-source", type=Path, help="Defaults to --source; preserves already released N/S.")
    ap.add_argument("--castle", type=int, choices=PROFILES, action="append")
    ap.add_argument("--stage", choices=STAGES, action="append")
    ns = ap.parse_args()
    index = json.loads((ns.source / "keeps.json").read_text())
    if index["density"] != DENSITY:
        raise ValueError("unexpected density")
    ns.out.mkdir(parents=True, exist_ok=True)
    for castle in ns.castle or PROFILES:
        source = Image.open(ns.source/f"{castle}_intact.webp").convert("RGBA")
        expected = (2560,1788 if castle==6 else 1852)
        if source.size != expected:
            raise ValueError(f"castle {castle} does not have size {expected}")
        cells = index[str(castle)]["cells"]
        box = bounds(cells)
        base = unpack(source,cells,box)
        previous = None
        stages = tuple(s for s in STAGES if not ns.stage or s in ns.stage)
        for stage in stages:
            damaged, counts = edit(base,box,castle,stage)
            out = repack(damaged,base,source,cells,box)
            if stage == "light":
                previous = out.getchannel("A")
            if stage == "heavy":
                if previous is None:
                    light, _ = edit(base,box,castle,"light")
                    previous = repack(light,base,source,cells,box).getchannel("A")
                cap = np.minimum(np.asarray(out)[...,3],np.asarray(previous))
                out.putalpha(Image.fromarray(cap))
            ruined = stage not in ("light","heavy")
            if ruined:
                canon = (ns.ruins_source or ns.source) / f"{castle}_{stage}.webp"
                previous_ruins = Image.open(canon).convert("RGBA")
                if previous_ruins.size != expected:
                    raise ValueError(f"{canon} does not have size {expected}")
                out = transverse_restore(out,previous_ruins,cells,stage)
                # Derive the active longitudinal damage against the intact base,
                # not from re-encoding differences or unrelated original ruins.
                required_counts = (counts[k] for k in ("east","west"))
            else:
                required_counts = counts.values()
            changed = np.any(np.asarray(source) != np.asarray(out), axis=2)
            if not changed.any() or any(count < 5 for count in required_counts):
                raise ValueError(f"missing damage {castle} {stage}: {counts}")
            path = ns.out/(f"{castle}_{stage}.webp" if ruined else f"castle_{castle}_{stage}.png")
            fmt = dict(lossless=True,quality=85,method=4,exact=True) if ruined else {}
            out.save(path,**fmt)
            print(f"{castle} {stage}: {counts}; {np.count_nonzero(changed)} changed packed pixels")


if __name__ == "__main__":
    main()
