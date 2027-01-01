#!/usr/bin/env python3
"""Original confirmed strategic-result pictograms (Inkscape + Pillow)."""

import argparse
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont, ImageOps

from ui_tokens import HEX, ROOT, render, token

# The raised unfurled cloth and laurel read in a single pale silhouette.
# This is a conventional outcome symbol, not a heraldic design.
VICTORY = r"""
<path d="M43 71 Q27 67 23 48 M53 71 Q69 67 73 48"
 fill="none" stroke="#2e2b23" stroke-width="6.2" stroke-linecap="round"/>
<path d="M43 71 Q27 67 23 48 M53 71 Q69 67 73 48"
 fill="none" stroke="url(#ivory)" stroke-width="3.3" stroke-linecap="round"/>
<path d="M25 58 Q17 56 20 46 Q28 48 29 57 Z M31 65 Q21 66 22 56 Q31 56 34 62 Z
 M40 70 Q29 75 28 66 Q35 62 40 67 Z M71 58 Q79 56 76 46 Q68 48 67 57 Z
 M65 65 Q75 66 74 56 Q65 56 62 62 Z M56 70 Q67 75 68 66 Q61 62 56 67 Z"
 fill="url(#ivory)" stroke="#574633" stroke-width="1.4" stroke-linejoin="round"/>
<path d="M47 26 V72" stroke="#2b2b22" stroke-width="7.4" stroke-linecap="round"/>
<path d="M47 26 V72" stroke="url(#ivory)" stroke-width="4.3" stroke-linecap="round"/>
<path d="M30 30 Q38 27 47 31 Q57 27 66 30 V55 L58 52 L54 58 L46 54 L37 58 L30 53 Z"
 fill="url(#ivory)" stroke="#2d2c24" stroke-width="3.1" stroke-linejoin="round"/>
<path d="M32 32 Q38 30 44 33 M49 33 Q57 30 64 32 M37 34 V51 M57 33 V50"
 fill="none" stroke="#af8d5a" stroke-width="2.1" stroke-linecap="round"/>
<path d="M40 42 L46 48 L56 38" fill="none" stroke="#385143" stroke-width="4"
 stroke-linecap="round" stroke-linejoin="round"/>
<path d="M47 20 L52 25 L47 29 L42 25 Z" fill="url(#steel)" stroke="#36392e" stroke-width="2"/>
"""

# Lowered wrapped standard + backward arrow. No broken weapon, death marker,
# or suggestion of precisely which troops survived the retreat.
RETREAT = r"""
<path d="M27 29 L68 55" fill="none" stroke="#2f251e" stroke-width="8" stroke-linecap="round"/>
<path d="M27 29 L68 55" fill="none" stroke="url(#ivory)" stroke-width="4.6" stroke-linecap="round"/>
<path d="M24 24 L30 23 L34 30 L28 34 L22 29 Z"
 fill="url(#steel)" stroke="#4b3a2a" stroke-width="2.5" stroke-linejoin="round"/>
<path d="M33 31 Q37 27 41 30 L65 45 Q68 48 65 53 Q62 57 58 55 L34 40
 Q29 37 33 31 Z" fill="url(#ivory)" stroke="#3d2c23" stroke-width="3.1"
 stroke-linejoin="round"/>
<path d="M35 32 Q40 33 36 39 M43 35 L57 44 M57 55 Q62 53 64 48"
 fill="none" stroke="#a48059" stroke-width="2.1" stroke-linecap="round"/>
<path d="M45 34 L41 45 M52 39 L48 50"
 fill="none" stroke="#705641" stroke-width="3.4" stroke-linecap="round"/>
<path d="M69 64 H41 V56 L24 69 L41 80 V73 H69 Z"
 transform="translate(0 -5)" fill="url(#ivory)" stroke="#38291f" stroke-width="2.9"
 stroke-linejoin="round"/>
<path d="M42 59 H67 M27 64 L39 54" fill="none" stroke="#f6dbaf"
 stroke-width="1.9" stroke-linecap="round"/>
"""

VICTORY_ROUND = "M48 11 C68 11 85 28 85 48 C85 68 68 85 48 85 C28 85 11 68 11 48 C11 28 28 11 48 11 Z"


TOKENS = {
    "outcome_victory": (VICTORY_ROUND, "green", VICTORY),
    "outcome_retreat": (HEX, "amber", RETREAT),
}


def contact(out: Path, dst: Path) -> None:
    """Exact-size colour/gray proofs against the modal, plus enlarged inspection."""
    board = Image.new("RGB", (684, 345), "#191916")
    draw = ImageDraw.Draw(board)
    font = ImageFont.truetype("DejaVuSans.ttf", 13)
    title = ImageFont.truetype("DejaVuSans-Bold.ttf", 18)
    draw.text((18, 12), "BLACK DAY / CONFIRMED OUTCOMES", font=title, fill="#ecd3a4")
    draw.text((18, 36), "Art-only scale proof; not an in-game screenshot.", font=font, fill="#b5b1a2")
    for x, label in [(22, "VICTORY"), (354, "RETREAT")]:
        draw.rounded_rectangle((x, 61, x + 307, 326), radius=5, fill="#222621", outline="#806846")
        draw.text((x + 10, 72), label, fill="#e8d3ae", font=title)
        im = Image.open(out / f"ui_outcome_{label.lower()}.png").convert("RGBA")
        board.paste(im, (x + 17, 101), im)
        gray = ImageOps.grayscale(im.convert("RGB")).convert("RGBA")
        gray.putalpha(im.getchannel("A"))
        board.paste(gray, (x + 128, 101), gray)
        draw.text((x + 18, 202), "96px colour", font=font, fill="#cbb892")
        draw.text((x + 128, 202), "96px gray", font=font, fill="#cbb892")
        for offset, variant, pixels in [(16, im, 30), (90, gray, 30), (170, im, 24), (239, gray, 24)]:
            tile = variant.resize((pixels, pixels), Image.Resampling.LANCZOS)
            draw.rectangle((x + offset - 3, 232, x + offset + 46, 282), fill="#222621",
                           outline="#554b38")
            board.paste(tile, (x + offset + 5, 243), tile)
            draw.text((x + offset, 291), f"{pixels}px", font=font, fill="#cbb892")
            draw.text((x + offset, 307), "colour" if variant is im else "gray", font=font,
                      fill="#cbb892")
    dst.parent.mkdir(parents=True, exist_ok=True)
    board.save(dst, optimize=True)


def main() -> None:
    cli = argparse.ArgumentParser()
    cli.add_argument("--output", type=Path, default=ROOT / "assets/art/strategy")
    cli.add_argument("--preview", type=Path)
    cli.add_argument("--source", type=Path)
    args = cli.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    if args.source:
        args.source.mkdir(parents=True, exist_ok=True)
    for i, (name, values) in enumerate(TOKENS.items()):
        markup = token(*values, 1351 + i)
        if args.source:
            (args.source / f"ui_{name}.svg").write_text(markup, encoding="utf-8")
        render(markup, args.output / f"ui_{name}.png")
    if args.preview:
        contact(args.output, args.preview)


if __name__ == "__main__":
    main()
