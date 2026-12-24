"""Flag detached matter and ownership disagreement for review, not game acceptance."""
import argparse
import base64
import json
from pathlib import Path
import zlib

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage

parser = argparse.ArgumentParser(description=__doc__)
for name in ('packed', 'existing-owner', 'measured-owner', 'output'):
    parser.add_argument(f'--{name}', type=Path, required=True)
args = parser.parse_args()
output = args.output
output.mkdir(parents=True, exist_ok=True)
stem = args.packed / 'castle_2_gate_pairs'
meta = json.loads(stem.with_suffix('.json').read_text())
actors = Image.open(stem.with_suffix('.png')).convert('RGBA')
walls = Image.open(stem.with_name(stem.name+'_underlay.png')).convert('RGBA')
existing_raw = np.asarray(Image.open(args.existing_owner).convert('L'))
measured_raw = np.asarray(Image.open(args.measured_owner).convert('L'))
assert existing_raw.shape == measured_raw.shape == (1824, 2560)
existing = existing_raw > 0
measured = measured_raw > 0
core = existing_raw >= 128
intersect = int((existing & measured).sum())
union = int((existing | measured).sum())
assert union and np.any(core)
owner = {
    'preexisting': int(existing.sum()), 'preexisting_core': int(core.sum()), 'measured': int(measured.sum()),
    'iou': intersect/union,
    'iou_of_original_alpha_ge_128': int((core & measured).sum())/int((core | measured).sum()),
    'soft_iou': int(np.minimum(existing_raw, measured_raw).sum())/int(np.maximum(existing_raw, measured_raw).sum()),
    'new_pixels_beyond_2_px': int((measured & (ndimage.distance_transform_edt(~existing) > 2)).sum()),
    'original_pixels_beyond_2_px': int((existing & (ndimage.distance_transform_edt(~measured) > 2)).sum()),
}
if owner['iou'] < 1:
    diagnostic = np.zeros((*existing.shape, 3), dtype=np.uint8)
    diagnostic[existing & measured] = (188, 188, 188)
    diagnostic[existing & ~measured] = (255, 128, 0)
    diagnostic[measured & ~existing] = (72, 188, 255)
    Image.fromarray(diagnostic).save(output/'owner-difference.png')

def crop(img, r):
    x, y, w, h = r
    return np.asarray(img.crop((x, y, x+w, y+h))).astype(np.int64)

def compose(a, b, depth):
    a = a.astype(np.int64, copy=False)
    b = b.astype(np.int64, copy=False)
    alpha = (a[..., 3]*(255-depth)+127)//255
    wa = alpha*255
    wb = b[..., 3]*(255-alpha)
    total = wa+wb
    rgb = (a[..., :3]*wa[..., None]+b[..., :3]*wb[..., None]+total[..., None]//2)//np.maximum(total[..., None],1)
    return np.concatenate((rgb, ((total+127)//255)[..., None]), axis=2).astype(np.uint8)

def flecks(alpha):
    labels, count = ndimage.label(alpha >= 112, structure=np.ones((3, 3), np.uint8))
    if not count:
        return []
    populations = np.bincount(labels.ravel())
    main = (populations[labels] > 180) & (labels > 0)
    if not np.any(main):
        return []
    dist = ndimage.distance_transform_edt(~main)
    entries = []
    for i, box in enumerate(ndimage.find_objects(labels), 1):
        if box is None or not 4 <= populations[i] <= 180:
            continue
        trace = labels[box] == i
        nearest = float(dist[box][trace].min())
        if nearest <= 1.5:
            continue
        y, x = box
        entries.append((int(populations[i]), round(nearest, 2), [x.start,y.start,x.stop,y.stop]))
    return sorted(entries, reverse=True)

font = ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf', 12)
report = {}
for gate, row in meta['gates'].items():
    samples = np.array([crop(actors, r) for r in row['cells']])
    gate_report = {}
    candidates = []
    for stage, wrect in row['wall_cells'].items():
        wall = crop(walls, wrect)
        h, w = wall.shape[:2]
        visibility = np.frombuffer(zlib.decompress(base64.b64decode(row['visibility'][stage])),
                                   np.uint8).reshape(16, h, w)
        for index in range(16):
            image = compose(samples[index], wall, visibility[index])
            hits = flecks(image[..., 3])
            if not hits:
                continue
            gate_report[f'{stage}:{index}'] = hits
            priority = max(n*g for n, g, _ in hits)
            candidates.append((priority, stage, index, image, hits))
    report[gate] = gate_report
    candidates.sort(key=lambda c: c[0], reverse=True)
    # Visualize only highest-priority flagged regions. Some pieces of genuinely
    # supported low rubble look detached in alpha, so this cannot be a test failure.
    shortlist = candidates[:8]
    if not shortlist:
        continue
    width = 4*200
    height = (len(shortlist)+3)//4*(h+34)
    page = Image.new('RGB',(width,height),(43,46,47))
    draw = ImageDraw.Draw(page)
    for i, (_,stage,index,image,hits) in enumerate(shortlist):
        x=(i%4)*200+8
        y=(i//4)*(h+34)+26
        obj=Image.fromarray(image)
        page.paste(obj,(x,y),obj)
        draw.text((x,y-19),f'{gate} {stage} [{index}]',font=font,fill=(225,225,225))
        for _,_,(x0,y0,x1,y1) in hits:
            draw.rectangle((x+x0-1,y+y0-1,x+x1,y+y1),outline=(255,151,57),width=1)
    page.save(output/(gate+'-flags.png'))

data = {'scope': 'offline image connectivity flags; inspect physically before disposition',
        'ownership': owner, 'flagged_combinations': {k:len(v) for k,v in report.items()},
        'flags': report}
(output/'edge-qa.json').write_text(json.dumps(data,indent=2)+'\n')
print(json.dumps({k:v for k,v in data.items() if k!='flags'},indent=2))
