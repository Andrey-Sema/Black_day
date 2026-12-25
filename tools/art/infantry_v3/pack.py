"""Turn supersampled Blender frames into game cells: neutral cloth, crisp forms, exact masks."""

import argparse
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

SIZE = (192, 144)
LUMA = np.array([0.3, 0.6, 0.1], np.float32)
VIEW_ROWS = ("idle", "walk", "ready", "attack", "reload", "climb", "hit")
SIDE_ROWS = ("idle", "walk", "ready", "attack", "reload", "hit", "death")
RANGED = {"archer", "crossbowman", "arquebusier", "slinger"}


def shrink(path):
    """Area reduction on premultiplied colour, so the edge keeps no dark fringe."""
    a = np.asarray(Image.open(path).convert("RGBA"), np.float32) / 255.0
    k = a.shape[1] // SIZE[0]
    a[..., :3] *= a[..., 3:]
    a = a.reshape(SIZE[1], k, SIZE[0], k, 4).mean((1, 3))
    rgb = np.divide(a[..., :3], a[..., 3:], out=np.zeros_like(a[..., :3]), where=a[..., 3:] > 0)
    return rgb, a[..., 3]


def blur(x, alpha, radius):
    """Blur inside the figure only: the background never leaks into the forms."""

    def g(y):
        im = Image.fromarray(np.clip(y * 255, 0, 255).astype(np.uint8))
        return np.asarray(im.filter(ImageFilter.GaussianBlur(radius)), np.float32) / 255.0

    w = g(alpha)
    return np.divide(g(x * alpha), w, out=x.copy(), where=w > 0.02)


def cell(stem):
    rgb, alpha = shrink(f"{stem}.png")
    mask, _ = shrink(f"{stem}_mask.png")
    alpha[alpha < 0.03] = 0
    luma = rgb @ LUMA
    # Local contrast at two sizes: folds and rivets, then whole plates.
    detail = 0.55 * (luma - blur(luma, alpha, 1.0)) + 0.45 * (luma - blur(luma, alpha, 3.2))
    # Painted-style contour: the last pixel of the figure is darker.
    inner = np.asarray(
        Image.fromarray((alpha * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.1)), np.float32
    ) / 255.0
    contour = np.clip((inner - 0.42) / 0.42, 0, 1) * 0.42 + 0.58
    # Light falls from above: the hem and the legs sit deeper than the shoulders.
    ys = np.nonzero(alpha.max(1) > 0.4)[0]
    fall = np.interp(np.arange(SIZE[1]), (ys[0], ys[-1]), (1.08, 0.84))[:, None]
    goal = np.clip(luma + detail, 0.02, 1.0) * contour * fall
    rgb = np.clip(rgb * (goal / np.maximum(luma, 0.02))[..., None], 0, 1)
    dye = np.clip(mask[..., :2].max(-1), 0, 1)
    grey = np.clip(rgb @ LUMA, 0, 1)
    rgb = rgb * (1 - dye[..., None]) + grey[..., None] * dye[..., None]
    out = np.dstack([rgb, alpha])
    out = np.rint(out * 255).astype(np.uint8)
    m = np.zeros_like(out)
    m[..., :2] = np.rint(np.clip(mask[..., :2], 0, 1) * 255)
    m[..., 3] = out[..., 3]
    out[out[..., 3] == 0] = 0
    m[m[..., 3] == 0] = 0
    return Image.fromarray(out), Image.fromarray(m)


def source_of(kind, action, col):
    """Melee reloads by standing; the last frame of a hit is the stance again."""
    if (action == "reload" and kind not in RANGED) or (action == "hit" and col == 5):
        return "idle", 0 if action == "hit" else col
    return action, col


def pack(frames, out, kind):
    problems = []
    for view in ("side", "front", "back"):
        tag = "" if view == "side" else "_" + view
        rows = SIDE_ROWS if view == "side" else VIEW_ROWS
        for suffix, names in (("", rows), ("_attack2", ("attack2",))):
            sheets = [Image.new("RGBA", (SIZE[0] * 6, SIZE[1] * len(names))) for _ in range(2)]
            for r, action in enumerate(names):
                for c in range(6):
                    a, k = source_of(kind, action, c)
                    pair = cell(frames / f"{view}-{a}-{k}")
                    alpha = np.asarray(pair[0])[..., 3]
                    edge = np.r_[alpha[:2].ravel(), alpha[-2:].ravel(), alpha[:, :2].ravel(), alpha[:, -2:].ravel()]
                    if edge.any() or not alpha.any():
                        problems.append(f"{kind} {view} {action} {c}: art touches the cell edge or is empty")
                    for sheet, im in zip(sheets, pair):
                        sheet.paste(im, (c * SIZE[0], r * SIZE[1]))
            for sheet, what in zip(sheets, ("atlas", "mask")):
                sheet.save(out / f"unit_{kind}{tag}{suffix}_{what}.png", optimize=True)
    return problems


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("frames", type=Path, help="folder <faction>-<type> written by bake.py")
    p.add_argument("--out", type=Path, required=True)
    a = p.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    bad = pack(a.frames, a.out, a.frames.name.split("-", 1)[1])
    print("\n".join(bad) or f"packed {a.frames.name}")
    sys.exit(bool(bad))
