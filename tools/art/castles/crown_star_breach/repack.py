#!/usr/bin/env python3
"""Place the authored Crown R2b / Star R5 outer wall layers in the current atlas.

The source is the existing Black Day Blender bake from PR #384. It was
packed into different cells. This is a translation in the original bake's
pixel space, not a resize, a recolor, or a new terrain layer.
"""
from __future__ import annotations

import argparse
import io
import json
from pathlib import Path
import subprocess

from PIL import Image, ImageChops, ImageFilter

from ragged_ends import refine

SOURCE = "9875d11db3150b248fc276fc0489755494129542"
BASE = "c02b1502ff9fdf116b77b4a6732588567ca50267"
KEEPS = Path("assets/art/fortress/keeps")
WALLS = Path("assets/art/damage/walls")
# Same origin used by the original tools/art/castles/pack.py.
ORIGIN = (1860, 680)
STAGES = ("light", "heavy", "even", "odd", "all")


def git_bytes(root: Path, ref: str, path: Path) -> bytes:
    return subprocess.check_output(["git", "show", f"{ref}:{path.as_posix()}"], cwd=root)


def image(root: Path, ref: str, path: Path) -> Image.Image:
    return Image.open(io.BytesIO(git_bytes(root, ref, path))).convert("RGBA")


def rect(cell: list[int], density: float) -> tuple[int, int, int, int]:
    """Canonical integer bake pixels, including half-texel rounding."""
    x, y, w, h = cell[:4]
    ox, oy = ORIGIN
    return tuple(round(i * density) for i in (x + ox, y + oy, x + w + ox, y + h + oy))


def place(
    source: Image.Image, base: Image.Image, source_cells: list, target_cells: list, density: float
) -> tuple[Image.Image, int]:
    # Start blank so a texture lookup cannot pick up the wrong cell's contents from a gutter.
    out = Image.new("RGBA", base.size)
    total = 0
    for new in target_cells:
        x0, y0, x1, y1 = rect(new, density)
        nx, ny = new[4:6]
        # A strip outside the old packing bounds stays identical to main; no new
        # pixels cross the original ownership boundary.
        box = (nx, ny, nx + x1 - x0, ny + y1 - y0)
        if box[2] > out.width or box[3] > out.height:
            raise ValueError(f"target cell outside atlas: {new}")
        out.paste(base.crop(box), (nx, ny))
        for old in source_cells:
            u0, v0, u1, v1 = rect(old, density)
            a, b, c, d = max(x0, u0), max(y0, v0), min(x1, u1), min(y1, v1)
            if a >= c or b >= d:
                continue
            sx, sy = old[4:6]
            patch = (sx + a - u0, sy + b - v0, sx + c - u0, sy + d - v0)
            if patch[2] > source.width or patch[3] > source.height:
                raise ValueError(f"source cell outside atlas: {old}")
            # Copy all four channels; a castled wall must not come back behind a hole.
            out.paste(source.crop(patch), (nx + a - x0, ny + b - y0))
            total += (c - a) * (d - b)
    return out, total



def local_damage(
    painted: Image.Image, reference: Image.Image, intact: Image.Image
) -> Image.Image:
    """Keep current stone between wounds. Anchor the cut/alpha to the authored paint."""
    a = ImageChops.difference(painted.getchannel("A"), reference.getchannel("A"))
    alpha = a.point(lambda n: 255 if n >= 12 else 0)
    common = ImageChops.darker(painted.getchannel("A"), reference.getchannel("A"))
    planes = ImageChops.difference(painted, reference).split()
    rgb = ImageChops.lighter(ImageChops.lighter(planes[0], planes[1]), planes[2])
    ink = ImageChops.darker(
        rgb.point(lambda n: 255 if n >= 32 else 0),
        common.point(lambda n: 255 if n > 90 else 0),
    )
    accepted = ImageChops.lighter(alpha, ink)
    # Reject single-pixel color encoding noise. Real alpha cuts retain every pixel.
    core = ImageChops.lighter(alpha, ink.filter(ImageFilter.MedianFilter(3)))
    feather = core.filter(ImageFilter.MaxFilter(9)).filter(ImageFilter.GaussianBlur(2))
    matte = ImageChops.lighter(feather, accepted.filter(ImageFilter.MaxFilter(3)))
    out = Image.composite(painted, intact, matte)
    return out


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[4])
    parser.add_argument("--output", type=Path, help="Root of output tree (default: checkout)")
    parser.add_argument("--main-ref", default=BASE)
    parser.add_argument("--source-ref", default=SOURCE)
    parser.add_argument("--castle", nargs="+", type=int, choices=(1, 2), default=(1, 2))
    parser.add_argument("--include-live", action="store_true", help="Also build the deferred light/heavy trial")
    parser.add_argument("--skip-all", action="store_true", help="Only re-export isolated breach banks")
    args = parser.parse_args()
    root = args.root.resolve()
    out_dir = args.output or root
    index = KEEPS / "keeps.json"
    current = json.loads(git_bytes(root, args.main_ref, index))
    legacy = json.loads(git_bytes(root, args.source_ref, index))
    density = current["density"]
    if density != legacy["density"] or density != 1.5:
        raise ValueError("incompatible atlas density")
    for number in args.castle:
        new = current[str(number)]
        old = legacy[str(number)]
        pristine = image(root, args.main_ref, KEEPS / f"{number}_intact.webp")
        size = pristine.size
        if old["towers"] != new["towers"]:
            raise ValueError("incompatible tower registration")
        if args.include_live:
            prior_pristine, _ = place(
                image(root, args.source_ref, KEEPS / f"{number}_intact.webp"),
                pristine, old["cells"], new["cells"], density
            )
        for state in STAGES if args.include_live else STAGES[2:]:
            if args.skip_all and state == "all":
                continue
            live = state in ("light", "heavy")
            path = WALLS / f"castle_{number}_{state}.png" if live else KEEPS / f"{number}_{state}.webp"
            fallback = KEEPS / f"{number}_{'intact' if live else state}.webp"
            base = image(root, args.main_ref, fallback)
            if base.size != size:
                raise ValueError(f"{fallback}: inconsistent base dimensions {base.size} != {size}")
            art, count = place(image(root, args.source_ref, path), base, old["cells"], new["cells"], density)
            if live:
                art = local_damage(art, prior_pristine, pristine)
            else:
                art = refine(art, pristine, new["cells"], rect, number, state, ORIGIN)
            if not count or not art.getchannel("A").getbbox():
                raise ValueError(f"empty damage stage {path}")
            dst = out_dir / path
            dst.parent.mkdir(parents=True, exist_ok=True)
            temp = dst.with_name(dst.name + ".tmp")
            if live:
                art.save(temp, format="PNG", compress_level=9)
            else:
                art.save(temp, format="WEBP", lossless=True, quality=92, method=4, exact=True)
            temp.replace(dst)
            print(f"{path.name}: {size[0]}×{size[1]}, {count} registered pixels")


if __name__ == "__main__":
    main()
