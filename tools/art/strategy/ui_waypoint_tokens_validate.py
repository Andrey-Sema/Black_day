#!/usr/bin/env python3
"""Validate all five waypoint sprites and create a non-game map contact sheet."""

import argparse
import hashlib
import json
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont, ImageOps
from ui_tokens import ROOT

NEW = {
    "north_track": "north_track",
    "north_ridge": "north_ridge",
    "south_track": "south_track",
    "south_bank": "south_bank",
    "west_road": "west_road",
}
OLD = {
    "west_fork": "fork",
    "river_post": "river_post",
    "river_mill": "mills",
    "quarry_post": "quarry",
    "reinhard_lands": "reinhard",
}
LABELS = {
    "north_track": "North track",
    "north_ridge": "North ridge",
    "south_track": "South track",
    "south_bank": "South bank",
    "west_road": "West road",
}


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def sprite(folder: Path, key: str) -> Path:
    return folder / f"ui_place_{key}.png"


def verify(folder: Path, recipe: Path) -> None:
    with tempfile.TemporaryDirectory(prefix="bd-waypoints-check-") as tmp:
        output = Path(tmp)
        subprocess.run([sys.executable, "-B", str(recipe), "--output", str(output)], check=True)
        for key in NEW.values():
            source = sprite(folder, key)
            rebuilt = sprite(output, key)
            im = Image.open(source)
            assert im.mode == "RGBA" and im.size == (96, 96), source
            alpha = im.getchannel("A")
            bbox = alpha.getbbox()
            assert bbox == (7, 6, 91, 94), (source, bbox)
            assert all(alpha.getpixel(p) == 0 for p in [(0, 0), (95, 0), (0, 95), (95, 95)]), source
            assert digest(source) == digest(rebuilt), (source, "rebuild mismatch")
            print(f"{source.name}: RGBA {im.size} bounds {bbox}, {source.stat().st_size} B, SHA256 {digest(source)}")


def chart_proof(folder: Path, baseline: Path, out: Path) -> None:
    data = json.loads((baseline / "data/strategy_expanded.json").read_text())
    points = {row["id"]: row["at"] for row in data["nodes"]}
    assert set(points) == set(OLD) | set(NEW)
    art = baseline / "assets/art/strategy"
    width, height = 512, 269
    chart = Image.open(art / "map_reinhard_p6.webp").convert("RGB").resize((width, height), Image.Resampling.LANCZOS)
    # This proof models a 0.49-scale chart only; it is not a screenshot or a proposed change to pin positioning.
    font = ImageFont.truetype("DejaVuSans.ttf", 13)
    title = ImageFont.truetype("DejaVuSans-Bold.ttf", 15)
    board = Image.new("RGB", (max(2 * width + 36, 1080), height + 220), "#191915")
    draw = ImageDraw.Draw(board)
    draw.text((12, 10), "Black Day expanded chart / 0.49 scale / art study only (not UI or gameplay capture)", font=title, fill="#f3d8ad")
    for idx, augmented in enumerate((False, True)):
        offset = (12 + idx * (width + 12), 56)
        panel = chart.copy()
        p = ImageDraw.Draw(panel)
        projected = {key: (round(x * width / 1045), round(y * height / 550)) for key, (x,y) in points.items()}
        for link in data["roads"]:
            a, b = projected[link["a"]], projected[link["b"]]
            p.line([a, b], fill="#211810", width=3)
            p.line([a, b], fill="#cba76c", width=1)
        for key, (x,y) in projected.items():
            if key in OLD or augmented:
                path = sprite(art, OLD[key]) if key in OLD else sprite(folder, NEW[key])
                icon = Image.open(path).convert("RGBA").resize((24,24), Image.Resampling.LANCZOS)
                panel.paste(icon, (x-12, y-12), icon)
            else:
                p.ellipse((x-4,y-4,x+4,y+4), fill="#48432d", outline="#d3b083", width=1)
        board.paste(panel, offset)
        draw.text((offset[0], 33), "Before: no waypoint pictograms" if not augmented else "After: five place-specific pictograms", font=font, fill="#f6dfb6")
    # Also show the exact icons at 24, 32 and 64 pixels on the panel and in grayscale.
    off_y = height + 75
    for i,(key,title_name) in enumerate(LABELS.items()):
        ox = 12+i*213
        draw.rounded_rectangle((ox,off_y,ox+200,off_y+130),radius=7,fill="#34271b",outline="#896642")
        draw.text((ox+9,off_y+8),title_name,font=font,fill="#f6dfb6")
        src=Image.open(sprite(folder,NEW[key])).convert("RGBA")
        for j,(scale,x) in enumerate(((64,9),(32,82),(24,122),(24,160))):
            im=src.resize((scale,scale),Image.Resampling.LANCZOS)
            if j==3:
                gray=ImageOps.grayscale(im.convert("RGB")).convert("RGBA")
                gray.putalpha(im.getchannel("A")); im=gray
            yy=off_y+42+(64-scale)//2
            bg="#696b56" if j!=2 else "#b4a17b"
            draw.rectangle((ox+x,yy,ox+x+scale-1,yy+scale-1),fill=bg)
            board.paste(im,(ox+x,yy),im)
            draw.text((ox+x,off_y+109),str(scale) if j<3 else "gray",font=font,fill="#dfc299")
    out.parent.mkdir(parents=True,exist_ok=True)
    if out.suffix.lower() in {".jpg", ".jpeg"}:
        board.save(out, quality=92, subsampling=0, optimize=True)
    else:
        board.save(out, optimize=True)


def main() -> None:
    cli=argparse.ArgumentParser()
    cli.add_argument("--assets",type=Path,default=ROOT/"assets/art/strategy")
    cli.add_argument("--baseline",type=Path,default=ROOT)
    cli.add_argument("--proof",type=Path)
    args=cli.parse_args()
    verify(args.assets,Path(__file__).with_name("ui_waypoint_tokens.py"))
    if args.proof:
        chart_proof(args.assets,args.baseline,args.proof)


if __name__ == "__main__":
    main()
