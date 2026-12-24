#!/usr/bin/env python3
"""Pack transparent padding without repainting any pixel of a reviewed damage sprite.

Example: python3 tools/art/trim_damage_texture.py source.png \
    assets/art/damage/walls/ring_curtain_64_light.tres
"""
import argparse
from pathlib import Path

from PIL import Image


def trim(source: Path, resource: Path) -> None:
    root = Path.cwd().resolve()
    resource = resource.resolve()
    relative = resource.relative_to(root).as_posix()
    if not relative.startswith("assets/art/damage/") or resource.suffix != ".tres":
        raise ValueError("Choose a .tres path under assets/art/damage/ from the project root.")
    image = Image.open(source)
    if image.mode != "RGBA":
        raise ValueError("Expected a reviewed RGBA sprite.")
    bbox = image.getchannel("A").getbbox()
    if bbox is None:
        raise ValueError("Refusing an empty sprite.")
    width, height = image.size
    x0, y0, x1, y1 = bbox
    x0, y0, x1, y1 = max(0, x0 - 2), max(0, y0 - 2), min(width, x1 + 2), min(height, y1 + 2)
    crop = image.crop((x0, y0, x1, y1))
    if crop.size == image.size:
        raise ValueError("No useful padding to remove; ship the original PNG instead.")
    packed = resource.with_name(resource.stem + "_crop.png")
    resource.parent.mkdir(parents=True, exist_ok=True)
    crop.save(packed, optimize=True)
    crop_path = packed.relative_to(root).as_posix()
    dx, dy = crop.size
    resource.write_text(
        '[gd_resource type="AtlasTexture" load_steps=2 format=3]\n\n'
        f'[ext_resource type="Texture2D" path="res://{crop_path}" id="1"]\n\n'
        '[resource]\n'
        'atlas = ExtResource("1")\n'
        f'region = Rect2(0, 0, {dx}, {dy})\n'
        f'margin = Rect2({x0}, {y0}, {width - dx}, {height - dy})\n'
        'filter_clip = true\n',
        encoding="utf-8",
    )
    print(f"{source.name}: {width}×{height} logical, {dx}×{dy} uploaded")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("resource", type=Path)
    args = parser.parse_args()
    trim(args.source, args.resource)
