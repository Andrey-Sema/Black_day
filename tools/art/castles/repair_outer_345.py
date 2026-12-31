"""Repair the registered outer-wall pictures of Wards, River and Forge.

The existing packed sheets and Blender plan are the source art. Work in their
original projected coordinates; never re-register the atlas, paint the grass,
or leave a standing cap across a neighbouring module's boundary. For use with
the first-party atlases from main c02b1502 (before this repair):

    python tools/art/castles/repair_outer_345.py \
        --source /path/to/main/assets/art/fortress/keeps --out /tmp/damage-345

The output tree mirrors assets/art. Set --review DIR for unlit mixed-state
contact sheets (texture compositing, not an in-game capture). No imported art.
"""
import argparse
import hashlib
import json
import math
import random
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from shapely.geometry import LineString
from shapely.ops import unary_union

import plan


D = 1.5
DEPTH = .66
LIFT = 60
WEST_COURT = plan.WEST + 64
EAST_COURT = -32
NORTH_COURT = 72
SOUTH_COURT = plan.SPAN * DEPTH - 232
STATES = ("intact", "light", "heavy", "even", "odd", "all")
LOOK = {
    # Granite: broad beds and flatter, squared fragments.
    3: ("wards", (146, 136, 120), 1.14, .74),
    # Chalk limestone: bright, angular pieces with a short chalky lip.
    4: ("river", (180, 167, 144), .90, .91),
    # Forge: smaller cinder blocks, dark warm bedding and uneven facets.
    5: ("forge", (133, 120, 106), .78, 1.18),
}


def segs(lines):
    if lines.geom_type == "LineString":
        return [lines] if lines.length > 2 else []
    return [child for g in getattr(lines, "geoms", ()) for child in segs(g)]


class Sheet:
    """Keep every unchanged atlas pixel, even outside the projected cells."""

    def __init__(self, path, cells):
        self.native = Image.open(path).convert("RGBA")
        self.bounds = (
            min(c[0] for c in cells),
            min(c[1] for c in cells),
            max(c[0] + c[2] for c in cells),
            max(c[1] + c[3] for c in cells),
        )
        a, b = self.xy(self.bounds[2:])
        self.plane = Image.new("RGBA", (a, b))
        self.ink = Image.new("L", (a, b))
        self.patches = []
        for x, y, width, height, u, v in cells:
            x0, y0 = self.xy((x, y))
            x1, y1 = self.xy((x + width, y + height))
            dst = x0, y0, x1, y1
            src = u, v, u + x1 - x0, v + y1 - y0
            self.plane.paste(self.native.crop(src), dst)
            self.ink.paste(255, dst)
            self.patches.append((src, dst))

    def xy(self, p):
        return tuple(round((v - low) * D) for v, low in zip(p, self.bounds[:2]))

    def save(self, plane, path):
        im = self.native.copy()
        for src, dst in self.patches:
            im.paste(plane.crop(dst), src)
        path.parent.mkdir(parents=True, exist_ok=True)
        if path.suffix == ".webp":
            im.save(path, lossless=True, method=1, exact=True)
        else:
            im.save(path, compress_level=6)
        with Image.open(path) as saved:
            assert saved.size == self.native.size


def supports(sheet, castle, roofs):
    """Projected tower bases and roofs: keep their actual painted pixels."""
    im = Image.new("L", sheet.plane.size)
    p = ImageDraw.Draw(im)
    for row in roofs:
        p.polygon([sheet.xy(q) for q in zip(row[1::2], row[2::2])], fill=255)
    for t in castle.towers:
        if t.get("corbel"):
            continue
        x, y, r, tall = [t[key] for key in ("x", "y", "r", "h")]
        # The shoulder and foot are both part of the projected cylinder, not a
        # rectangular stamp over the neighbouring floor. A hex foot keeps the
        # two turns even for an octagonal tower.
        top, foot = y * DEPTH - .75 * (tall - 1), y * DEPTH
        horn = .44 if t.get("shape") == "square" else .55
        profile = [(-.85, -.37), (-.93, -.16), (-.96, .12), (-.83, horn * .70),
                   (-.48, horn * .93), (.06, horn), (.53, horn * .87),
                   (.86, horn * .56), (.93, .13), (.91, -.36)]
        body = [(x + r * xx, foot + r * yy) for xx, yy in profile]
        body += [(x + r * xx, top + r * yy) for xx, yy in reversed(profile)]
        # Only the right and left side walls are a single hull: the near foot
        # uses the polygon above; draw a narrow shaft before the near base.
        p.polygon([sheet.xy(q) for q in body[:len(profile)] + [body[len(profile)], body[-1]]],
                  fill=255)
        if t["top"] in ("pyramid", "cone", "spire", "hoarding"):
            roof = y * DEPTH - .75 * tall
            p.line([sheet.xy((x, roof - r * 1.75 - 22)),
                    sheet.xy((x, roof - r * .58))], fill=255, width=3)
    return im


def owner_boxes(run, k, whole):
    """The original CastleArt.areas partition in screen coordinates."""
    left, top, right, bottom = whole
    if run in ("north", "south"):
        x0 = max(plan.WEST + k * plan.MODULE, WEST_COURT)
        x1 = min(plan.WEST + (k + 1) * plan.MODULE, EAST_COURT)
        if x1 > x0:
            yield x0, top if run == "north" else SOUTH_COURT, x1, (
                NORTH_COURT if run == "north" else bottom
            )
        return
    y0 = top if k == 0 else k * plan.MODULE * DEPTH - LIFT
    y1 = bottom if k == plan.FRONT - 1 else (k + 1) * plan.MODULE * DEPTH - LIFT
    outer = (left, WEST_COURT) if run == "rear" else (EAST_COURT, right)
    yield outer[0], y0, outer[1], y1
    y0, y1 = max(y0, NORTH_COURT), min(y1, SOUTH_COURT)
    if y1 > y0:
        works = (WEST_COURT, WEST_COURT + 160) if run == "rear" else (
            EAST_COURT - 160, EAST_COURT
        )
        yield works[0], y0, works[1], y1


def primary_areas(sheet, castle):
    """Sample true walls, including bastion swell and angled return courses."""
    solid = unary_union([row[0] for row in castle.masses if row[1] == plan.HEIGHT])
    for run, k, _ in plan.modules():
        across = run in ("north", "south")
        if k in (0, (plan.SIDE if across else plan.FRONT) - 1):
            continue
        tests = []
        for t in (.26, .50, .74) if across else (.48,):
            center = (k + t) * plan.MODULE
            if across:
                center += plan.WEST
                limit = (plan.SPAN - 85, plan.SPAN + 690) if run == "south" else (-690, 85)
                line = LineString([(center, n) for n in limit])
            else:
                limit = (plan.WEST - 290, plan.WEST + 100) if run == "rear" else (-75, 100)
                line = LineString([(n, center) for n in limit])
            cut = segs(line.intersection(solid))
            if not cut:
                continue
            wall = max(cut, key=lambda s: s.length)
            lo, hi = sorted(v[int(across)] for v in (wall.coords[0], wall.coords[-1]))
            xy = (center, hi * DEPTH - LIFT) if across else ((lo + hi) / 2, center * DEPTH - LIFT)
            tests.append((xy, lo, hi))
        if tests:
            yield run, k, tests


class Pen:
    """Ragged masonry stencil, textured exclusively with the original wall."""

    def __init__(self, scene, bounds, original, keep, tone, grain, jag):
        self.scene = scene
        self.position = scene.xy(bounds[:2])
        end = scene.xy(bounds[2:])
        self.box = self.position + end
        self.im = original.crop(self.box)
        self.guard = np.asarray(keep.crop(self.box)) > 100
        self.out = self.im.copy()
        self.color = np.array(tone, dtype=float)
        self.grain = grain
        self.jag = jag

    def xy(self, q):
        return tuple(v - o for v, o in zip(self.scene.xy(q), self.position))

    def poly(self, pts, rgb, on_ink=False, texture=.27):
        coords = [self.xy(q) for q in pts]
        xs, ys = zip(*coords)
        box = (max(0, min(xs) - 1), max(0, min(ys) - 1),
               min(self.im.width, max(xs) + 2), min(self.im.height, max(ys) + 2))
        if box[2] <= box[0] or box[3] <= box[1]:
            return
        w, h = box[2] - box[0], box[3] - box[1]
        mask = Image.new("L", (w, h))
        ImageDraw.Draw(mask).polygon([(x - box[0], y - box[1]) for x, y in coords], fill=255)
        a = np.array(mask)
        a[self.guard[box[1]:box[3], box[0]:box[2]]] = 0
        old = np.asarray(self.im.crop(box))
        if on_ink:
            a[old[..., 3] < 186] = 0
        if rgb is None:
            self.out.paste((0, 0, 0, 0), box, Image.fromarray(a))
            return
        # Recover the brightness grain of original ashlar where it is present.
        # Transparent meadow does not become part of the new color layer.
        luma = old[..., :3].astype(float).mean(2)
        gr = np.where(old[..., 3] > 186, np.clip(luma - self.color.mean(), -50, 58), 0)
        col = np.clip(np.asarray(rgb)[None, None, :] + gr[..., None] * texture, 0, 255)
        ink = Image.fromarray(np.dstack((col, np.full(a.shape, 255))).astype(np.uint8))
        self.out.paste(ink, box, Image.fromarray(a))

    def contact(self, x, y, w, h):
        """One short contact occlusion, not a baked castle or ground shadow."""
        u,v = self.xy((x,y))
        r = max(1, round(w*D*.98))
        k = max(1, round(h*D*.39))
        left, top = max(0,u-r),max(0,v-k)
        right,bottom=min(self.im.width,u+r+1),min(self.im.height,v+k+1)
        if left >= right or top >= bottom:
            return
        gx,gy = np.meshgrid(np.arange(left,right)-u,np.arange(top,bottom)-v)
        falloff = (1.-(gx/r)**2-(gy/k)**2).clip(0,1)**1.6
        alpha = (42*falloff).astype(np.uint8)
        alpha[self.guard[top:bottom,left:right]] = 0
        layer = Image.new("RGBA",(right-left,bottom-top),(41,35,25,0))
        layer.putalpha(Image.fromarray(alpha))
        self.out.alpha_composite(layer,(left,top))

    def shade(self, x, y, rng, luma=.98, contact=False):
        """A single block with a bright angular top and two darker flanks."""
        w, h = rng.uniform(2.7, 8.1) * self.grain, rng.uniform(2.5, 6.2) * self.jag
        w *= luma
        h *= luma
        if contact:
            self.contact(x+.6,y+h*.68,w,h)
        a, b, c = rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1)
        face = [(x-w, y+h*.10+a), (x-w*.50, y-h*.71), (x+w*.40, y-h*.77+b),
                (x+w*.58, y-h*.42), (x+w, y-h*.11+c), (x+w*.40, y+h*.30),
                (x-w*.25, y+h*.51)]
        tone = self.color * rng.uniform(.87, 1.15)
        self.poly([face[0], face[6], face[5], (x+w*.39,y+h*.82), (x-w*.21,y+h*.91),
                   (x-w*.85,y+h*.54)], tone*.75)
        self.poly([face[4], face[5], (x+w*.39,y+h*.82), (x+w*.96,y+h*.31)], tone*.64)
        self.poly(face, tone*1.14)
        if h > 3.5:
            self.poly([face[1], face[2], face[3], (x+w*.20,y-h*.34), (x-w*.53,y-h*.45)], tone*1.25)

    def cavity(self, center, w, h, angle, rng, grade, outside=False):
        x, y = center
        angles = np.linspace(0, math.tau, 13, endpoint=False)
        uneven = [rng.uniform(.79, 1.12) for _ in angles]
        # Cumulative light/heavy use the same raw profile and origin.
        co, si = math.cos(angle), math.sin(angle)
        def contour(f, delta=0):
            pts = []
            for a, j in zip(angles, uneven):
                xx, yy = math.cos(a) * w * j * f, math.sin(a) * h * j * f
                pts.append((x + co * xx - si * yy, y + si * xx + co * yy + delta))
            return pts
        self.poly(contour(1.05), self.color*1.20, on_ink=True, texture=.51)
        self.poly(contour(.92, .4), self.color*.53, on_ink=True, texture=.38)
        self.poly(contour(.68, 2.3), self.color*.67, on_ink=True, texture=.43)
        pts, inner = contour(1), contour(.80, .75)
        for i in (1, 2, 3, 4, 5, 7, 9, 10):
            j = (i + 1) % len(pts)
            self.poly([pts[i], pts[j], inner[j], inner[i]],
                      self.color * rng.uniform(.90, 1.25), on_ink=True, texture=.54)
        if outside:
            # Missing parapet pieces receive actual transparent cutouts, not a
            # dark decal over underlying ground.
            self.poly(contour(.70, -1.0), None)
        for _ in range(3 if grade == "light" else 5):
            qx, qy = x + rng.uniform(-.56,.56)*w, y + rng.uniform(.20,.48)*h
            xi, yi = self.xy((qx, qy))
            if (5 < xi < self.im.width-5 and 5 < yi < self.im.height-5
                    and self.im.getpixel((xi, yi))[3] > 192):
                self.shade(qx, qy, rng, .50 if grade == "light" else .70)

    def endcap(self, run, start, finish, origin, rng, width, lintel=None):
        """Visible broken masonry in the vacant module, attached to the intact side."""
        vertical = run in ("front", "rear")
        direction = 1 if finish > start else -1
        if width < 12:
            return
        color = self.color
        count = max(4, round(width / (10*self.grain)))
        outer = np.linspace(origin - width/2, origin + width/2, count+1)
        bottom = []
        elapsed = abs(finish - start)
        for i, cross in enumerate(outer):
            side = i in (0, count)
            reach = elapsed * (.20 if side else rng.uniform(.46,1.04))
            reach *= max(.88,min(1.14,self.jag))
            p = (cross, start + direction*reach) if vertical else (start + direction*reach, cross)
            bottom.append(p)
        if vertical:
            top = [(p,start) for p in outer]
            # Standing neighbors connect at the existing deck level and shade.
            # Actual floor tiles are visible at the old module edge.
            front = direction > 0
            brink = [(x,y + (rng.uniform(8,15) if front else rng.uniform(.5,2.4)))
                     for x,y in bottom]
        else:
            top = [(start,p) for p in outer]
            # The face recedes in crossed courses, with broken quoins at
            # the crest rather than one upright alpha edge.
            front = True
            brink = [(x + direction * rng.uniform(1,6),y+rng.uniform(1,4)) for x,y in bottom]
        if lintel is not None:
            pts = [self.xy(p) for p in top + bottom[::-1]]
            mask = Image.new("L",self.im.size)
            ImageDraw.Draw(mask).polygon(pts,fill=255)
            raw = np.asarray(lintel.getchannel("A"))
            a = np.array(mask)
            a[(raw < 170) | self.guard] = 0
            self.out.paste(lintel,(0,0),Image.fromarray(a))
        else:
            self.poly(top + bottom[::-1], color*.89, texture=.66)
        if front:
            self.poly(bottom + brink[::-1],color*.60,texture=.62)
        # The mineral cut catches a narrow light plane under the broken deck.
        # Wide courses and overlapping face chips suggest wall thickness even
        # against green terrain at the distant battle zoom.
        for i, (p, q) in enumerate(zip(bottom,bottom[1:])):
            u, v = brink[i], brink[i+1]
            w = rng.uniform(.78,1.33)
            neck = (p[0] + (u[0]-p[0])*.34, p[1] + (u[1]-p[1])*.33 + 1)
            shoulder = (q[0] + (v[0]-q[0])*.37, q[1] + (v[1]-q[1])*.36 + 1)
            self.poly([p,q,shoulder,neck],color*w,texture=.42)
            if front:
                self.poly([neck,shoulder,v,u],color*rng.uniform(.63,.92),texture=.62)
                if i % 2 == 0:
                    mx,my = (p[0]+q[0])*.5, (p[1]+q[1])*.5+2
                    self.shade(mx,my,rng,.62)
                self.poly([neck,shoulder,(shoulder[0],shoulder[1]+.7),(neck[0],neck[1]+.85)],
                          color*rng.uniform(.60,.78),texture=.11)

    def pile(self, base, rng, spread, count, orientation=0, bury=1.0):
        """One local collapse cone: big blocks in the center, spalls downhill."""
        x,y = base
        clusters = []
        for _ in range(count):
            dx = rng.uniform(-spread,spread)
            dy = rng.uniform(-5,7)
            if orientation:
                dx,dy=dy,dx*.54
            clusters.append((x+dx,y+dy,rng.uniform(.52,1.16)*bury))
        for px,py,size in sorted(clusters,key=lambda q:q[1]):
            self.shade(px,py,rng,size,contact=True)

    def done(self, image, occupied):
        # Other modules and atlas padding must be bit-identical.
        out = self.out
        alpha = out.getchannel("A")
        alpha = Image.fromarray(np.minimum(np.asarray(alpha), np.asarray(occupied.crop(self.box))))
        out.putalpha(alpha)
        image.paste(out, self.position)


def near_ink(pen, tests, vertical):
    """Select the visible section rather than painting holes behind station towers."""
    selected = []
    for xy, lo, hi in tests:
        x, y = xy
        choices = ((x + dx, y + dy) for dx, dy in (
            (0, -6), (0, 0), (0, -13), (-9, -4), (9, -4), (-16, 1), (16, 1),
            (-23, -6), (23, -6), (0, -20), (0, 6), (-17, 6), (17, 6)
        ))
        best = None
        for q in choices:
            u, v = pen.xy(q)
            if not (8 < u < pen.im.width - 8 and 10 < v < pen.im.height - 10):
                continue
            g = pen.guard[v-7:v+8,u-7:u+8].mean()
            if g > .38 or pen.im.getpixel((u,v))[3] < 200:
                continue
            score = g * 30 + math.dist(q, xy) * .42
            if best is None or score < best[0]:
                best = (score, q, lo, hi)
        if best:
            selected.append(best)
    return min(selected, key=lambda q: q[0]) if selected else None


def live(pen, run, k, tests, state, seed):
    vertical = run in ("front", "rear")
    where = near_ink(pen, tests, vertical)
    if not where:
        return 0
    _, (x, y), lo, hi = where
    rng = random.Random(seed)
    heavy = state == "heavy"
    # The same brickwork opens at a larger height and width in both health
    # grades. Rotate the wound with the curtain and stagger along the deck.
    # Replace no more than a portion of the 64-pixel deck, so one live stage
    # does not read as an already-open passage.
    v = rng.uniform(.92, 1.13)
    along = (19.5 if heavy else 10.4)*v
    cross = (12.8 if heavy else 6.1)*v
    angle = rng.uniform(-.44,.41) + (math.pi / 7 if vertical else 0)
    pen.cavity((x, y), along, cross, angle, rng, state)
    if vertical:
        # Feather the parapets separately, towards the opening. Use their true
        # span at bastions and skip off-canvas corners.
        near = abs(hi - lo) <= 99
        for side, ex in enumerate((lo, hi) if near else (lo,)):
            off = 1 if side == 0 else -1
            py = y + (-6 if side == 0 else 6)
            cx = ex + off * (2.6 if heavy else 1.0)
            uu, vv = pen.xy((cx, py))
            if 1 <= uu < pen.im.width-1 and 8 <= vv < pen.im.height-8 and not pen.guard[vv, uu]:
                # Conservative in the light grade; heavy breaks the silhouette
                # rather than stamping a gray oval on the rampart.
                pen.cavity((cx, py), 10.9 if heavy else 5.8, 9.2 if heavy else 5.5,
                           -.18 * off, rng, state, outside=True)
    else:
        # Broken crenellation and edge against the visible near course.
        py = y + (8.1 if heavy else 6.0)
        pen.cavity((x + 3.6, py), along*.66, cross*.57, angle + .12, rng, state)
        # The far rim's silhouette is at the far edge of the deck, not at
        # the wall's ground line. Chip out a small cluster of merlons there.
        rim = lo*DEPTH-LIFT
        for j in range(2 if heavy else 1):
            rx = x + (j-.32)*13.8
            pts = [(rx-5.2,rim-10),(rx+4.2,rim-10),(rx+6.1,rim+.8),
                   (rx+2.8,rim+2.3),(rx+.8,rim-.5),(rx-2.7,rim+1.4),
                   (rx-4.6,rim-.9)]
            pen.poly(pts,None)
            pen.poly([(rx-4.5,rim+.2),(rx-2.2,rim+.9),(rx+.6,rim-.4),
                      (rx+2.7,rim+1.9),(rx+5.7,rim+.8),(rx+4.6,rim+4.3),
                      (rx-3.4,rim+3.7)],pen.color*1.15,on_ink=True)
        if heavy:
            for j in range(3):
                pen.shade(x - 12 + j*10 + rng.uniform(-3,3), py + 5 + rng.uniform(0,4), rng, .70)
    return 1


def ruin(pen, intact, run, k, tests, state, seed, bounds):
    # Retain original standing actors. The legacy ruin sheet is the source
    # for low rubble near them, but its stray rows of high cutaway geometry
    # and repeated straight upper bands must not fill the new lane.
    x0, y0, x1, y1 = bounds
    vertical = run in ("front", "rear")
    rng = random.Random(seed)
    (_x, _y), lo, hi = tests[len(tests)//2]
    if vertical:
        top = k * plan.MODULE * DEPTH - LIFT
        bottom = (k+1) * plan.MODULE * DEPTH - LIFT
        mid = (top + bottom)/2
        width = hi - lo
        if width < 30:
            return 0
        # Wide bastions keep their grounded tower foot, but their gate-side
        # deck loses every hanging terrace/notch.
        l, r = max(lo-8, x0+1), min(hi+8, x1-1)
        if r-l < 27:
            return 0
        # The old cliff could project further than the deck at a curved or
        # stepped bastion. Clear its whole owned band, not merely a rectangle
        # the width of one cross section; supports exclude real tower pixels.
        profile = [(x0, top), (x1, top), (x1, bottom), (x0, bottom)]
        pen.poly(profile, None)
        base = (lo+hi)/2
        span = min(width + .75, r-l-6)
        clean = intact.crop(pen.box)
        if state != "all":
            pen.endcap(run, top-.30, top+10.1, base, rng, span, clean)
            # In an adjacent east/west pair CastleArt only considers the
            # previous neighbour. The first break can still use a parity
            # sheet; its trailing shoulder must not run across the passage.
            # Leave two separate fragments at the foot of that side.
            for sign in (-1,1):
                pen.pile((base+sign*span*.37,bottom-6.5),rng,4.6,3,0,.65)
        else:
            for u in (l+8, r-8):
                if rng.random() < .84:
                    pen.pile((u, bottom-7),rng,4.1,4,1)
        # The culled courtyard clip remains clear between the toe piles.
        # Drop fragments down into the ends, not in a line across the route.
        for side in (-1, 1):
            px = base + side * span * rng.uniform(.34, .39)
            py = mid + rng.uniform(-4, 7)
            pen.pile((px,py),rng,7.1,7,1, .88 if state == "all" else 1.09)
        pen.shade(base + rng.uniform(-.14,.14)*span, mid+rng.uniform(-4,4), rng, .50)
    else:
        x = (x0+x1)/2
        if hi-lo < 34 or x1-x0 < 30:
            return 0
        ground = hi * DEPTH
        # Follow the diagonal return. A corner's terrain is untouched, and its
        # hanging remnants are clipped to their actual still-standing footprint.
        edge = [(q[0], high*DEPTH) for q, low, high in tests]
        dy = ((edge[-1][1]-edge[0][1])/(edge[-1][0]-edge[0][0])) if len(edge) > 1 else 0
        g0, g1 = ground + dy*(x0-x), ground + dy*(x1-x)
        mask = [(x0, g0-120), (x1, g1-120), (x1, g1+3.3), (x0, g0+3.3)]
        pen.poly(mask, None)
        if state != "all":
            clean = intact.crop(pen.box)
            pen.endcap(run, x0-.1, x0+12.6, g0-32, rng, 60, clean)
            pen.endcap(run, x1+.1, x1-11.7, g1-32, rng, 60, clean)
        else:
            # ALL may be selected at either edge of a pair. Low, grounded
            # toe banks work on both edges; no upright middle jamb or skyline
            # stump can be drawn on this sheet without knowing the other side.
            for boundary, floor, sign in ((x0,g0,1),(x1,g1,-1)):
                x_edge=boundary+sign*1.0
                y_edge=floor-2.8
                ridge=[(x_edge,y_edge-9.0),(x_edge+sign*3.6,y_edge-11.0),
                       (x_edge+sign*6.0,y_edge-8.8),(x_edge+sign*8.3,y_edge-9.5),
                       (x_edge+sign*12.3,y_edge-2.3),(x_edge+sign*16.4,y_edge-1.6),
                       (x_edge+sign*13.1,y_edge+4.1),(x_edge+sign*4.8,y_edge+5.1),
                       (x_edge,y_edge+2.9)]
                pen.poly(ridge,pen.color*.70,texture=.47)
                pen.poly(ridge[:6]+[(x_edge+sign*10.1,y_edge+.4),
                                    (x_edge+sign*5.4,y_edge-2.0),(x_edge,y_edge-3.8)],
                         pen.color*1.01,texture=.48)
                pen.pile((x_edge+sign*10.4,y_edge+.15),rng,4.4,4,0,.94)
        if state != "all":
            for side in (-1,1):
                px = x + side*rng.uniform(15,20)
                py = ground + dy*(px-x) - rng.uniform(2, 6)
                pen.pile((px,py),rng,8.8,8,0,1.07)
            pen.shade(x + rng.uniform(-8,8), ground-rng.uniform(-1,4), rng, .59)
    return 1


def atlas_import(path, example):
    source = "res://assets/art/damage/walls/" + path.name
    h = hashlib.md5(source.encode(), usedforsecurity=False).hexdigest()
    dest = "res://.godot/imported/" + path.name + "-" + h + ".ctex"
    text = example[example.index("[params]"):]
    path.with_suffix(".png.import").write_text(
        '[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n'
        + f'path="{dest}"\nmetadata={{\n"vram_texture": false\n}}\n\n[deps]\n\n'
        + f'source_file="{source}"\ndest_files=["{dest}"]\n\n' + text,
        encoding="utf8",
    )


def visible(im, box, zoom):
    part = im.crop(box)
    bg = Image.new("RGBA", part.size, "#68744e")
    bg.alpha_composite(part)
    scale = zoom / D
    return bg.resize((round(bg.width*scale), round(bg.height*scale)), Image.Resampling.LANCZOS)


def review(stage, baseline, sheet, directory, castle, modules):
    """Draw isolated/mixed-state contact sheets following CastleArt.sheet_of."""
    selections = (
        ("east", "front", 11, (-69, 370, 108, 517)),
        ("west", "rear", 13, (-1725, 437, -1465, 579)),
        ("north", "north", 14, (-630, -410, -385, 69)),
        ("south", "south", 18, (-630, 866, -370, 1450)),
    )
    preview_states = tuple(n for n in ("intact","light","heavy","ruin","pair")
                           if n in stage or (n in ("ruin","pair") and "all" in stage))
    for side, run, k, rough in selections:
        tests = modules[(run,k)]
        # Focus the camera on that wall instead of assuming all three have
        # straight returns in the same part of the picture.
        if run in ("north","south"):
            (x, y), lo, hi = tests[len(tests)//2]
            rough = (x-112, y-59, x+112, hi*DEPTH+23)
        for n, zoom in enumerate((.65, 1.05)):
            frames = []
            for label, current in (("BEFORE",baseline),("AFTER",stage)):
                for state in preview_states:
                    prototype = current["intact"].copy()
                    for j in range(k-1,k+2):
                        if state == "ruin":
                            chosen = ("odd" if j % 2 else "even") if j == k else "intact"
                        elif state == "pair":
                            chosen = "all" if j == k or (j == k-1 and run in ("north","south")) else (
                                "odd" if j % 2 else "even") if j == k-1 else "heavy"
                        else:
                            chosen = state if j == k else "intact"
                        for rect in owner_boxes(run,j,sheet.bounds):
                            rect = sheet.xy(rect[:2]) + sheet.xy(rect[2:])
                            prototype.paste(current.get(chosen, current["intact"]).crop(rect),rect)
                    px = sheet.xy(rough[:2]) + sheet.xy(rough[2:])
                    frames.append((visible(prototype, px, zoom),label+" "+state))
            w,h = frames[0][0].size
            columns = len(preview_states)
            preview = Image.new("RGB",(w*columns, (h+20)*2),"#2a2d23")
            tag = ImageDraw.Draw(preview)
            for i, (frame, label) in enumerate(frames):
                pos = (i % columns * w, i // columns * (h+20))
                preview.paste(frame,(pos[0],pos[1]+20))
                tag.text((pos[0]+4,pos[1]+4), label, fill="#f1ead1")
            directory.mkdir(parents=True,exist_ok=True)
            preview.save(directory/f"{castle}_{side}_{n}.png")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--source", type=Path, required=True)
    p.add_argument("--out", type=Path, required=True)
    p.add_argument("--review", type=Path)
    phase = p.add_mutually_exclusive_group()
    phase.add_argument("--ruin-only", action="store_true")
    phase.add_argument("--live-only", action="store_true")
    p.add_argument("--castle", type=int, choices=LOOK, nargs="+", default=list(LOOK))
    p.add_argument("--states", nargs="+", choices=STATES[1:], help="Rebuild only these variants")
    args = p.parse_args()
    index = json.loads((args.source/"keeps.json").read_text())
    roofs = json.loads((args.source/"roofs.json").read_text())
    assert index["density"] == D
    summary = {}
    for castle_id in args.castle:
        name, rgb, grain, jag = LOOK[castle_id]
        cells = index[str(castle_id)]["cells"]
        castle = plan.PLANS[name]()
        intact = Sheet(args.source/f"{castle_id}_intact.webp",cells)
        support = supports(intact,castle,roofs[str(castle_id)])
        cuts = {(s,k):t for s,k,t in primary_areas(intact,castle)}
        gate_bands = {
            (gate["face"], math.floor((gate["x"]-plan.WEST)/plan.MODULE))
            for gate in castle.gates if gate["face"] in ("north","south")
        }
        stage, baseline = {"intact":intact.plane}, {"intact":intact.plane}
        summary[castle_id] = {}
        for state in args.states or STATES[1:]:
            alive = state in ("light","heavy")
            if (args.ruin_only and alive) or (args.live_only and not alive):
                continue
            sheet = intact if alive else Sheet(args.source/f"{castle_id}_{state}.webp",cells)
            baseline[state] = sheet.plane
            result = sheet.plane.copy()
            counts = {side:0 for side in ("front","rear","north","south")}
            for (run,k), tests in cuts.items():
                # The transverse gatehouse is a single legacy actor across
                # its registered arch and towers. Do not hollow its centre
                # while leaving a suspended parapet and a floating grille.
                # The actual gate column remains the old art until gate actors
                # can be separated independently of the curtain.
                if not alive and (run,k) in gate_bands:
                    continue
                if state in ("even","odd") and k % 2 != (state == "odd"):
                    continue
                for bounds in owner_boxes(run,k,sheet.bounds):
                    pen = Pen(sheet,bounds,sheet.plane,support,rgb,grain,jag)
                    seed = 54917*castle_id + 4524*list(counts).index(run) + 919*k
                    if alive:
                        counts[run] += live(pen,run,k,tests,state,seed)
                    else:
                        protected = support.crop(pen.box)
                        # Footings were often split between the old underlay
                        # and intact neighbor. Restore only the real torso/foot
                        # actor, never the old platform, yard or ground.
                        guard = Image.fromarray(
                            np.array(protected)*(np.asarray(intact.plane.crop(pen.box).getchannel("A")) > 128).astype(np.uint8)
                        )
                        a = np.asarray(pen.out.getchannel("A"))
                        # Fill only genuinely missing tower pixels; walls in
                        # front of a tower retained in the old bakes stay in front.
                        missing = Image.fromarray(np.array(guard)*(a < 110).astype(np.uint8))
                        pen.out.paste(intact.plane.crop(pen.box),(0,0),missing)
                        counts[run] += ruin(pen,intact.plane,run,k,tests,state,seed,bounds)
                    pen.done(result,sheet.ink)
            path = (
                args.out/"damage/walls"/f"castle_{castle_id}_{state}.png"
                if alive else args.out/"fortress/keeps"/f"{castle_id}_{state}.webp"
            )
            sheet.save(result,path)
            if alive:
                atlas_import(path,(args.source/f"{castle_id}_intact.webp.import").read_text())
            stage[state] = result
            summary[castle_id][state] = {
                "edited_areas": counts,
                "bytes": path.stat().st_size,
                "sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
            }
        if args.review:
            for state in STATES[1:]:
                if state in stage:
                    continue
                alive = state in ("light", "heavy")
                path = (args.out/"damage/walls"/f"castle_{castle_id}_{state}.png" if alive
                        else args.out/"fortress/keeps"/f"{castle_id}_{state}.webp")
                if not path.exists():
                    continue
                stage[state] = Sheet(path,cells).plane
                if not alive:
                    baseline[state] = Sheet(args.source/f"{castle_id}_{state}.webp",cells).plane
            review(stage,baseline,intact,args.review,castle_id,cuts)
    print(json.dumps(summary,indent=2))


if __name__ == "__main__":
    main()
