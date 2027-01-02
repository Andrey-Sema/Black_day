#!/usr/bin/env python3
"""Registration and non-game chart proof for view-only road polylines."""

import argparse
import hashlib
import json
import math
import re
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[3]
EPS = 1e-8


def distance(a, b):
    return math.dist(a, b)


def length(points):
    return sum(distance(a, b) for a, b in zip(points, points[1:]))


def sample(points, fraction):
    if fraction <= 0:
        return tuple(points[0])
    if fraction >= 1:
        return tuple(points[-1])
    remainder = length(points) * fraction
    for a, b in zip(points, points[1:]):
        arc = distance(a, b)
        if remainder <= arc:
            ratio = remainder / arc
            return a[0] + (b[0]-a[0])*ratio, a[1] + (b[1]-a[1])*ratio
        remainder -= arc
    return tuple(points[-1])


def segment_distance(p, a, b):
    dx, dy = b[0]-a[0], b[1]-a[1]
    t = ((p[0]-a[0])*dx + (p[1]-a[1])*dy) / (dx*dx + dy*dy)
    t = min(1, max(0, t))
    return distance(p, (a[0]+dx*t, a[1]+dy*t))


def orient(a, b, c):
    return (b[0]-a[0])*(c[1]-a[1]) - (b[1]-a[1])*(c[0]-a[0])


def intersects(a, b, c, d):
    # Closed proper or touching segments, including collinear overlap.
    def on(p, q, r):
        return abs(orient(p,q,r)) < EPS and all(
            min(p[i], q[i])-EPS <= r[i] <= max(p[i], q[i])+EPS for i in (0,1)
        )
    p, q, r, s = orient(a,b,c), orient(a,b,d), orient(c,d,a), orient(c,d,b)
    return (p*q < 0 and r*s < 0) or any((on(a,b,c), on(a,b,d), on(c,d,a), on(c,d,b)))


def overlaps_from_shared_endpoint(a, b, c, d, shared):
    """Two rays on the same line and same side overlap, not just touch."""
    v=next(iter(shared)); p=tuple(b) if tuple(a)==v else tuple(a)
    q=tuple(d) if tuple(c)==v else tuple(c)
    return abs(orient(v,p,q)) < EPS and sum((p[i]-v[i])*(q[i]-v[i]) for i in (0,1)) > EPS


def helper_paths(path, variant):
    contents = path.read_text()
    match = re.search(r"const " + variant.upper() + r" := \{(.*?)\n\}", contents, flags=re.S)
    assert match, variant
    paths = {}
    for key, values in re.findall(r'"([^"\n]+)":\s*\[(.*?)\]', match[1], flags=re.S):
        paths[key] = [[int(x), int(y)] for x,y in re.findall(r'Vector2\((\d+),\s*(\d+)\)', values)]
    return paths


def validate(definition, baseline, helper):
    total_edges, total_samples = 0, 0
    for variant in ("classic", "expanded"):
        edges = definition[variant]
        art = baseline / definition[f"{variant}_asset"]
        assert hashlib.sha256(art.read_bytes()).hexdigest() == definition[f"{variant}_asset_sha256"]
        chart_path = baseline / "data" / ("strategy.json" if variant=="classic" else "strategy_expanded.json")
        chart = json.loads(chart_path.read_text())
        nodes = {row['id']:row['at'] for row in chart['nodes']}
        original = {(row['a'],row['b']) for row in chart['roads']}
        assert len(original)==len(edges) and original=={(row['a'],row['b']) for row in edges}
        assert helper_paths(helper,variant)=={e["a"]+">"+e["b"]:e["points"] for e in edges}
        print(f"{variant}: map SHA exact, {len(edges)} graph edges, GDScript points exact")
        completed = []
        for e in edges:
            pts = e["points"]
            assert pts[0] == nodes[e['a']] and pts[-1] == nodes[e['b']]
            assert len(set(tuple(v) for v in pts)) == len(pts)
            assert all(0<=p[0]<=1045 and 0<=p[1]<=550 for p in pts)
            segments = list(zip(pts,pts[1:]))
            for i,(a,b) in enumerate(segments):
                if i > 0:
                    previous, vertex = segments[i-1]
                    shared = {tuple(vertex)}
                    assert not overlaps_from_shared_endpoint(previous,vertex,a,b,shared), (variant,e["a"],"backtrack")
                for j,(c,d) in enumerate(segments[i+2:],i+2):
                    assert not intersects(a,b,c,d), (variant,e["a"],i,j,"self-cross")
                for other,cs,ds in completed:
                    if not intersects(a,b,cs,ds):
                        continue
                    shared = set(map(tuple,(a,b)))&set(map(tuple,(cs,ds)))
                    registered = {tuple(nodes[k]) for k in {e["a"],e["b"]}&{other["a"],other["b"]}}
                    assert len(shared)==1 and shared<=registered, (variant,e["a"],other["a"],a,b,cs,ds,"cross")
                    assert not overlaps_from_shared_endpoint(a,b,cs,ds,shared), (variant,e["a"],other["a"],"overlap")
                # Compare only against earlier edges; current edge checked above.
            completed.extend((e,a,b) for a,b in segments)
            arc=length(pts); straight=distance(pts[0],pts[-1]); previous=pts[0]
            for step in range(101):
                f=step/100
                current=sample(pts,f)
                assert distance(current,sample(pts[::-1],1-f))<EPS
                assert distance(previous,current)<=arc/100+EPS
                assert min(segment_distance(current,a,b) for a,b in segments)<EPS
                previous=current
                total_samples+=1
            assert distance(previous,pts[-1])<EPS
            dev=max(segment_distance(p,pts[0],pts[-1]) for p in pts)
            print(f"  {e['a']} → {e['b']}: {arc/straight:.3f} visual length ratio; departure {dev:.1f} chart units; {e['confidence']}")
            total_edges+=1
    print(f"{total_edges}/15 registered paths; {total_samples}/1515 forward/reverse fractions; 0 invalid crossings, jumps or off-path samples")


def render_chart(art, edges, width, curved):
    # Draw at a higher internal scale for antialiased route overlays, then shrink.
    high_width = width*3
    high_height = round(high_width*550/1045)
    scale = high_width/1045
    img = Image.open(art).convert("RGB").resize((high_width,high_height),Image.Resampling.LANCZOS)
    draw=ImageDraw.Draw(img,'RGBA')
    for e in edges:
        points = e["points"] if curved else [e["points"][0],e["points"][-1]]
        projected = [(x*scale,y*scale) for x,y in points]
        # Same widths for A/B. Navy/brass rather than a fake terrain modification.
        draw.line(projected, fill=(35,26,16,228), width=round(6*3), joint='curve')
        draw.line(projected, fill=(201,159,91,223), width=round(2*3), joint='curve')
        for xy in (projected[0],projected[-1]):
            x,y=xy;r=10
            draw.ellipse((x-r,y-r,x+r,y+r),fill='#33291a',outline='#edcc92',width=3)
    # One selected edge demonstrates exactly the same fractional progress points before/after.
    selected=next(e for e in edges if e["a"]=="river_post")
    selected=selected["points"] if curved else [selected["points"][0],selected["points"][-1]]
    for f in (.25,.5,.75):
        x,y=sample(selected,f); x*=scale;y*=scale;r=11
        draw.ellipse((x-r,y-r,x+r,y+r),fill='#a0c59a',outline='#18281e',width=3)
    return img.resize((width,round(width*550/1045)),Image.Resampling.LANCZOS)


def proof(definition, baseline, dest):
    font=ImageFont.truetype('DejaVuSans.ttf',13)
    bold=ImageFont.truetype('DejaVuSans-Bold.ttf',15)
    base_width=512; narrow=366
    # Each map gets its own source and row. The narrow view is not a phone screenshot.
    board=Image.new('RGB',(2*base_width+36,1160),'#211a13'); draw=ImageDraw.Draw(board)
    draw.text((12,10),'Black Day • view-only road alignment / unchanged authored coordinates',font=bold,fill='#f4d9aa')
    draw.text((12,33),'Green pips = 25/50/75% elapsed on the same road. Art proof, not a game frame.',font=font,fill='#d6c29c')
    y=66
    for variant in ('classic','expanded'):
        art=baseline/definition[f'{variant}_asset']
        for width in (base_width,narrow):
            label=f'{variant.upper()} • {width/1045:.2f} chart scale'
            draw.text((12,y),label+' • linear (current)',font=bold,fill='#f4d9aa')
            draw.text((24+base_width,y),label+' • registered trail',font=bold,fill='#f4d9aa')
            y+=23
            for side,curved in enumerate((False,True)):
                img=render_chart(art,definition[variant],width,curved)
                x=12+side*(base_width+12)
                board.paste(img,(x,y))
            y+=round(width*550/1045)+13
    board=board.crop((0,0,board.width,min(board.height,y)))
    dest.parent.mkdir(parents=True,exist_ok=True)
    board.save(dest,quality=92,subsampling=0,optimize=True)


def main():
    cli=argparse.ArgumentParser()
    cli.add_argument('--baseline',type=Path,default=ROOT)
    cli.add_argument('--helper',type=Path,default=ROOT/'src/view/strategic_route_geometry.gd')
    cli.add_argument('--proof',type=Path)
    args=cli.parse_args()
    definition=json.loads(Path(__file__).with_name('route_geometry.json.source').read_text())
    validate(definition,args.baseline,args.helper)
    if args.proof:
        proof(definition,args.baseline,args.proof)


if __name__=='__main__':
    main()
