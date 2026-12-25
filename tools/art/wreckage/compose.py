"""The three damage stages of the courtyard buildings: the building's own painting, broken, with
the debris of bake.py laid in, behind and before it. Ordinary Python (numpy, Pillow):

    python3 tools/art/wreckage/compose.py --sizes --work=/tmp/wreck
    blender -b -t 2 -P tools/art/wreckage/bake.py -- --out=/tmp/wreck
    python3 tools/art/wreckage/compose.py --work=/tmp/wreck --out=assets/art/damage/buildings

The canvas and the foot are the original's, so the game swaps the pictures in place.
"""
import argparse
import json
import random
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from specs import CAMP, SPECS  # noqa: E402

ROOT = HERE.parents[2]
SOURCE = ROOT / "assets/art/fortress/citadel"
INK = np.array([.13, .085, .055], dtype=np.float32)
INSIDE = np.array([.115, .08, .06], dtype=np.float32)
FINE = 3  # masks are drawn finer and reduced


def load(path):
    return np.asarray(Image.open(path).convert("RGBA"), dtype=np.float32) / 255


def picture(name):
    """The whole building: its own file, or its cell of a camp atlas."""
    spec = SPECS[name]
    if "atlas" not in spec:
        return Image.open(SOURCE / f"{name}.png").convert("RGBA")
    x, y, w, h = spec["atlas"]
    return Image.open(ROOT / spec.get("sheet", CAMP)).convert("RGBA").crop((x, y, x + w, y + h))


def save(a, path):
    Image.fromarray((np.clip(a, 0, 1) * 255 + .5).astype(np.uint8), "RGBA").save(path)


def over(base, top):
    """`top` on `base`, straight alpha."""
    ta, ba = top[..., 3:], base[..., 3:]
    alpha = ta + ba * (1 - ta)
    rgb = (top[..., :3] * ta + base[..., :3] * ba * (1 - ta)) / np.maximum(alpha, 1e-5)
    return np.dstack([rgb, alpha])


def stepped(points, rng, step=9.0, closed=True):
    """A broken edge follows its material: courses and joints, not a smooth cut."""
    out = []
    pairs = list(zip(points, points[1:] + points[:1])) if closed else list(zip(points, points[1:]))
    for (ax, ay), (bx, by) in pairs:
        n = max(1, round(max(abs(bx - ax), abs(by - ay)) / step))
        x, y = ax, ay
        for k in range(1, n + 1):
            tx = ax + (bx - ax) * k / n + rng.uniform(-.3, .3) * step
            ty = ay + (by - ay) * k / n + rng.uniform(-.36, .36) * step
            if k == n:
                tx, ty = bx, by
            out += [(x, y), (tx, y + rng.uniform(-1.2, 1.2))] if rng.random() < .5 else [
                (x, y), (x + rng.uniform(-1.2, 1.2), ty)]
            x, y = tx, ty
    return out + ([] if closed else [points[-1]])


def ragged(points, rng, step=7.0, jump=.55):
    """A torn upper line: splinters and lumps, no steps."""
    out = []
    for (ax, ay), (bx, by) in zip(points, points[1:]):
        n = max(1, round(max(abs(bx - ax), abs(by - ay)) / step))
        for k in range(n):
            out.append((ax + (bx - ax) * k / n + rng.uniform(-.3, .3) * step,
                        ay + (by - ay) * k / n + rng.uniform(-jump, jump) * step))
    return out + [points[-1]]


def rooted(m, near=None):
    """Only what still hangs together with the foot of the picture: nothing floats. `near`:
    the only place to look (thin things away from the break, a pennant or a lantern, stay)."""
    h, w = m.shape
    solid = Image.fromarray(((grown(m, -2) > .3) * 255).astype(np.uint8), "L")
    top, bottom = solid.getbbox()[1::2]
    foot = bottom - max(4, round((bottom - top) * .14))
    flood = Image.new("L", (w, h + 2), 255)
    flood.paste(solid.crop((0, 0, w, foot)), (0, 0))
    ImageDraw.floodfill(flood, (0, h + 1), 128)
    held = (np.asarray(flood)[:h] == 128).astype(np.float32)
    held[foot:] = 1
    held = grown(held, 5)
    return held if near is None else np.maximum(held, 1 - near)


def mask(size, polygon):
    w, h = size
    image = Image.new("L", (w * FINE, h * FINE), 0)
    ImageDraw.Draw(image).polygon([(x * FINE, y * FINE) for x, y in polygon], fill=255)
    return np.asarray(image.resize((w, h), Image.LANCZOS), dtype=np.float32) / 255


def grown(m, r):
    """The mask dilated (r > 0) or eroded by r px."""
    image = Image.fromarray((np.clip(m, 0, 1) * 255).astype(np.uint8), "L")
    f = ImageFilter.MaxFilter if r > 0 else ImageFilter.MinFilter
    return np.asarray(image.filter(f(2 * abs(r) + 1)), dtype=np.float32) / 255


def soft(m, r):
    image = Image.fromarray((np.clip(m, 0, 1) * 255).astype(np.uint8), "L")
    return np.asarray(image.filter(ImageFilter.GaussianBlur(r)), dtype=np.float32) / 255


def moved(m, dx, dy):
    out = np.zeros_like(m)
    h, w = m.shape
    out[max(0, dy):h + min(0, dy), max(0, dx):w + min(0, dx)] = (
        m[max(0, -dy):h - max(0, dy), max(0, -dx):w - max(0, dx)])
    return out


def tint(a, m, color, strength=1.0):
    a[..., :3] += (np.asarray(color, dtype=np.float32) - a[..., :3]) * (m * strength)[..., None]


def darken(a, m, k):
    a[..., :3] *= 1 - (1 - k) * m[..., None]


def hexed(color):
    return np.array([int(color[i:i + 2], 16) / 255 for i in (0, 2, 4)], dtype=np.float32)


def crack(a, line, rng):
    """A split in the wall: a dark jagged line that thins out, a lit lip on its right."""
    h, w = a.shape[:2]
    points = [line[0]]
    for (ax, ay), (bx, by) in zip(line, line[1:]):
        for k in (1, 2, 3):
            points.append((ax + (bx - ax) * k / 3 + rng.uniform(-3, 3), ay + (by - ay) * k / 3))
    image = Image.new("L", (w * FINE, h * FINE), 0)
    draw = ImageDraw.Draw(image)
    for i, (p, q) in enumerate(zip(points, points[1:])):
        width = round(FINE * (4.4 * (1 - i / len(points)) + 1.2))
        draw.line([(p[0] * FINE, p[1] * FINE), (q[0] * FINE, q[1] * FINE)], fill=255, width=width)
        if i % 3 == 1:
            draw.line([(p[0] * FINE, p[1] * FINE),
                       ((p[0] + rng.choice((-9, 9))) * FINE, (p[1] + 6) * FINE)], fill=230,
                      width=FINE * 2)
    m = np.asarray(image.resize((w, h), Image.LANCZOS), dtype=np.float32) / 255
    solid = a[..., 3]
    a[..., :3] = np.clip(a[..., :3] + (moved(m, 2, 1) * solid * .16)[..., None], 0, 1)
    tint(a, m * solid, INK, .92)


def opened(a, polygon, sky, rng, trusses, reach):
    """Takes `polygon` out of the picture: open air inside `sky`, the dark of the house under
    it, the broken edge inked and lit, the timbers of `trusses` in the gap."""
    size = (a.shape[1], a.shape[0])
    was = a[..., 3].copy()
    gone = mask(size, stepped(polygon, rng)) * (was > .02)
    air = mask(size, ragged(sky + sky[:1], rng, 9)) * gone if sky else np.zeros_like(gone)
    # The covering that is left shows its cut edge: a pale lip, then ink against the dark.
    lip = np.clip(grown(gone, 3) - gone, 0, 1) * (was > .5)
    a[..., :3] = np.clip(a[..., :3] * (1 + .3 * lip[..., None]) + .05 * lip[..., None], 0, 1)
    h = size[1]
    ys = np.linspace(0, 1, h, dtype=np.float32)[:, None]
    # The far wall of the house in shade: boards one beside another, lighter to the open sky.
    seed = np.random.default_rng(3)
    boards = np.repeat(seed.uniform(.72, 1.2, size[0] // 9 + 1), 9)[:size[0]].copy()
    boards[::9] *= .45
    near = soft(air, 14)[..., None]
    inner = INSIDE * boards[None, :, None] * (1.3 - .5 * ys[..., None]) * (1 + 1.5 * near)
    a[..., :3] += (inner - a[..., :3]) * gone[..., None]
    edge = np.clip(grown(gone, 1) - grown(gone, -1), 0, 1)
    tint(a, edge * (was > .3), INK, .9)
    rim = np.clip(grown(air, 3) - air, 0, 1) * gone
    tint(a, rim, (.42, .29, .19), .8)
    tint(a, np.clip(grown(air, 1) - air, 0, 1) * gone, INK, .9)
    a[..., 3] = was * (1 - air)
    if sky:
        a[..., 3] *= rooted(a[..., 3], grown(gone, 8))
    seen = trusses.copy()
    room = np.clip(grown(gone, 5) if reach else gone, 0, 1)
    seen[..., 3] *= room if not reach else np.maximum(room, moved(grown(gone, 7), 0, -6))
    # Timbers throw their shade on the dark behind them and stand clear of it.
    shade = moved(seen[..., 3], 3, 4) * gone * (1 - air)
    darken(a, shade, .55)
    return over(a, seen), gone


def soot(a, gone, k=.62):
    """Smoke stains the wall above and beside the gap."""
    spread = soft(moved(grown(gone, 6), 0, -6), 13) * (1 - gone)
    darken(a, np.clip(spread * 1.15, 0, 1) * a[..., 3], k)


def quenched(a, spec):
    h, w = a.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    for x, y, rx, ry in spec["dead"]:
        m = np.clip(2.2 - 1.6 * np.hypot((xx - x) / rx, (yy - y) / ry), 0, 1)
        warm = np.clip((a[..., 0] - a[..., 2]) * 2.2 + (a[..., 0] - .4) * 2, 0, 1)
        grey = a[..., :3].mean(axis=2, keepdims=True) * np.array([.42, .37, .34])
        a[..., :3] += (grey - a[..., :3]) * (m * warm)[..., None]


def light(source, spec, cells, rng):
    a = source.copy()
    for line in spec["cracks"]:
        crack(a, line, rng)
    if spec["light"]:
        a, gone = opened(a, spec["light"], None, rng, cells[0], False)
        soot(a, gone, .72)
    return a


def heavy(source, spec, cells, rng):
    a = source.copy()
    for line in spec["cracks"]:
        crack(a, line, rng)
    a, gone = opened(a, spec["heavy"], spec["sky"], rng, cells[1], True)
    soot(a, gone)
    pile = cells[2]
    darken(a, np.clip(soft(moved(pile[..., 3], 4, -3), 4), 0, 1) * a[..., 3], .55)
    a = over(a, pile)
    a[..., 3] *= rooted(a[..., 3], np.maximum(grown(gone, 14), grown(pile[..., 3], 2)))
    return a


def ruin(source, spec, cells, rng):
    h, w = source.shape[:2]
    standing = source.copy()
    line = []
    for part in zip(spec["ruin"], spec["ruin"][1:]):
        line += (ragged(list(part), rng, 7, .8) if spec.get("timber") else
                 stepped(list(part), rng, rng.uniform(15, 30), False))
    keep = mask((w, h), line + [(w, h), (0, h)])
    for polygon in spec["keep"]:
        keep = np.maximum(keep, mask((w, h), stepped(polygon, rng, 11)))
    standing[..., 3] *= keep
    quenched(standing, spec)
    if "burnt" in spec:
        grey = standing[..., :3].mean(axis=2, keepdims=True)
        ash = np.linspace(.75, 1.2, h, dtype=np.float32)[:, None, None]  # the top burnt most
        standing[..., :3] = (standing[..., :3] * .72 + grey * .28) * spec["burnt"] * ash
    body = standing[..., 3]
    # The top of a broken wall has a thickness the painting never showed: a pale band of its
    # core above the cut, inked on both sides.
    rise = -3 if spec.get("timber") else -7
    core = hexed(spec["wood"]) * 1.25 if spec.get("timber") else hexed(spec["stone"]) * .99
    cut = np.clip(moved(body, 2, rise) - body, 0, 1) * (source[..., 3] > .3)
    band = np.dstack([np.ones((h, w, 3), dtype=np.float32) * core, cut])
    noise = np.random.default_rng(7).uniform(.84, 1.1, (h // 5 + 1, w // 8 + 1))
    band[..., :3] *= np.kron(noise, np.ones((5, 8)))[:h, :w, None]
    ring = np.clip(grown(cut, 1) - grown(cut, -1), 0, 1)
    tint(band, ring, INK, .85)
    band[..., 3] = np.maximum(band[..., 3], ring * .9 * (source[..., 3] > .1))
    under = np.clip(body - grown(body, -2), 0, 1)
    tint(standing, under, INK, .8)
    burnt = np.clip(1 - soft(moved(keep, 0, 16), 9), 0, 1)
    darken(standing, burnt * body, .72)
    front = cells[4]
    darken(standing, soft(moved(front[..., 3], 3, -4), 4) * body, .5)
    back = cells[3].copy()
    darken(back, soft(moved(np.maximum(body, cut), 5, 4), 5), .6)
    a = over(over(over(back, band), standing), front)
    a[..., 3] *= rooted(a[..., 3])
    return a


STAGES = {"light": light, "heavy": heavy, "ruin": ruin}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--work", type=Path, required=True)
    parser.add_argument("--out", type=Path)
    parser.add_argument("--only", default=",".join(SPECS))
    parser.add_argument("--sizes", action="store_true")
    args = parser.parse_args()
    if args.sizes:
        args.work.mkdir(parents=True, exist_ok=True)
        sizes = {n: picture(n).size for n in SPECS}
        (args.work / "sizes.json").write_text(json.dumps(sizes))
        return
    args.out.mkdir(parents=True, exist_ok=True)
    for name in args.only.split(","):
        source = np.asarray(picture(name), dtype=np.float32) / 255
        sheet = load(args.work / f"{name}.png")
        width = source.shape[1]
        cells = [sheet[:, i * width:(i + 1) * width].copy() for i in range(5)]
        for label, paint in STAGES.items():
            if "atlas" in SPECS[name] and label != "ruin":
                continue
            rng = random.Random(f"{name} {label}")
            save(paint(source, SPECS[name], cells, rng), args.out / f"{name}_{label}.png")


if __name__ == "__main__":
    main()
