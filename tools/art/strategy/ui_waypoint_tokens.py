#!/usr/bin/env python3
"""Original expanded-road waypoint pictograms using the existing brass token recipe."""

import argparse
from pathlib import Path

from ui_tokens import PLACE, ROOT, render, token

# A shelter on the northern track: open-sided roof and two prominent ruts.
# The shelter has no walls/tower or heraldry (it is not a holding).
NORTH_TRACK = r"""
<path d="M28 72 L38 60 M47 72 L55 60" fill="none" stroke="#29251e" stroke-width="8"
 stroke-linecap="round"/>
<path d="M28 72 L38 60 M47 72 L55 60" fill="none" stroke="#c3ae83" stroke-width="4.2"
 stroke-linecap="round"/>
<path d="M29 43 V63 M63 43 V63 M70 40 V55" fill="none" stroke="#251f1b" stroke-width="8"
 stroke-linecap="round"/>
<path d="M29 43 V63 M63 43 V63 M70 40 V55" fill="none" stroke="url(#wood)" stroke-width="4.8"
 stroke-linecap="round"/>
<path d="M16 43 L44 24 L58 26 L80 40 L72 48 L53 35 L25 49 Z"
 fill="url(#wood)" stroke="#342820" stroke-width="3.1" stroke-linejoin="round"/>
<path d="M16 43 L44 24 L58 26 L80 40 L72 48 L53 35 L25 49 Z"
 fill="url(#ivory)" stroke="#51402b" stroke-width="2.4" stroke-linejoin="round"/>
<path d="M44 24 L53 35 L72 48 M31 33 L44 34 M61 30 L75 40" fill="none" stroke="#a58255"
 stroke-width="2.3" stroke-linecap="round"/>
"""

# Layered geological silhouette, distinct from the quarry's pick and work face.
NORTH_RIDGE = r"""
<path d="M17 66 L31 46 L39 48 L48 29 L55 37 L61 27 L79 66 L68 73 H25 Z"
 fill="url(#stone)" stroke="#2b251f" stroke-width="3.1" stroke-linejoin="round"/>
<path d="M48 29 L51 47 L39 48 L41 56 L27 65 L37 72 L50 58 L69 73 L79 66 L61 27
 L57 48 L65 56 L54 51 Z" fill="#8b7257" opacity=".94"/>
<path d="M22 63 L33 51 L40 54 L48 39 L51 45 M57 45 L61 35 L70 54"
 stroke="#e7d2a9" stroke-width="2.8" fill="none" stroke-linecap="round" stroke-linejoin="round"/>
<path d="M20 67 L32 64 L44 67 L56 61 L70 67 L77 65"
 stroke="#594b3c" stroke-width="2.9" fill="none" stroke-linecap="round"/>
<path d="M25 70 L39 72 L53 68 L69 72" stroke="#c6a783" stroke-width="2" fill="none"
 stroke-linecap="round"/>
"""

# A lane bending between cultivated field ends. Single road, no arrow or fork.
SOUTH_TRACK = r"""
<path d="M16 57 L24 37 L43 31 L37 45 L21 55 Z M54 45 L70 39 L78 49 L74 66 L59 61 Z"
 fill="#92764a" stroke="#372b20" stroke-width="2.7" stroke-linejoin="round"/>
<path d="M22 47 L36 40 M24 42 L39 35 M58 49 L73 47 M59 55 L73 53 M63 60 L73 59"
 stroke="#e0bc7a" stroke-width="2.9" fill="none" stroke-linecap="round"/>
<path d="M35 73 C51 62 32 54 45 46 C60 35 56 30 62 22"
 stroke="#30271e" stroke-width="17" fill="none" stroke-linecap="round"/>
<path d="M35 73 C51 62 32 54 45 46 C60 35 56 30 62 22"
 stroke="url(#ivory)" stroke-width="11.5" fill="none" stroke-linecap="round"/>
<path d="M35 73 C51 62 32 54 45 46 C60 35 56 30 62 22"
 stroke="#92754c" stroke-width="2.7" fill="none" stroke-linecap="round"/>
"""

# Reeds and exposed shingle of the real bank. No invented ford or bridge.
SOUTH_BANK = r"""
<path d="M18 60 Q29 54 40 57 Q49 62 57 54 Q69 47 78 51 L78 72 H18 Z"
 fill="url(#blue)" stroke="#292b29" stroke-width="2.7" stroke-linejoin="round"/>
<path d="M18 54 Q29 48 41 54 T60 50 Q69 45 79 49 L79 53 Q68 51 61 57 T42 59 Q30 54 18 61 Z"
 fill="url(#stone)" stroke="#5e533e" stroke-width="1.8" stroke-linejoin="round"/>
<path d="M21 66 Q29 62 36 66 T51 66 M52 71 Q61 66 70 70 T79 68"
 stroke="#b6cfc3" stroke-width="3.4" fill="none" stroke-linecap="round"/>
<path d="M35 54 L31 32 M39 54 L42 25 M43 54 L48 36 M31 48 L24 38 M47 47 L55 35"
 stroke="#29271e" stroke-width="4.7" fill="none" stroke-linecap="round"/>
<path d="M35 54 L31 32 M39 54 L42 25 M43 54 L48 36 M31 48 L24 38 M47 47 L55 35"
 stroke="#bfa66c" stroke-width="2.5" fill="none" stroke-linecap="round"/>
<path d="M31 27 L32 34 M42 22 L41 30 M48 33 L46 40" fill="none" stroke="#e5c487"
 stroke-width="5.1" stroke-linecap="round"/>
"""

# Weathered field boundary and lane, not a royal milestone or new holding.
WEST_ROAD = r"""
<path d="M20 69 L26 58 L35 48 L49 38 L68 28 L77 37 L57 48 L44 57 L36 67 L30 75 Z"
 fill="url(#ivory)" stroke="#30271f" stroke-width="3.1" stroke-linejoin="round"/>
<path d="M26 68 L33 59 L44 50 L55 43 L70 34" stroke="#a38150" stroke-width="2.7"
 fill="none" stroke-linecap="round"/>
<path d="M40 72 L46 58 L55 53 L62 44 L73 42 L78 54 L69 62 L59 66 L50 76 Z"
 fill="#95856a" stroke="#322a22" stroke-width="3" stroke-linejoin="round"/>
<path d="M41 69 L52 60 L61 57 L70 49 L75 49 M46 58 L54 61 M55 53 L62 57 M60 65 L55 61 M68 60 L67 53"
 fill="none" stroke="#5b5042" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round"/>
<path d="M45 63 L50 58 M61 53 L66 48 M53 69 L58 66" stroke="#dcc8a2" stroke-width="2.1"
 fill="none" stroke-linecap="round"/>
"""

TOKENS = {
    "place_north_track": (PLACE, "ink", NORTH_TRACK),
    "place_north_ridge": (PLACE, "ink", NORTH_RIDGE),
    "place_south_track": (PLACE, "amber", SOUTH_TRACK),
    "place_south_bank": (PLACE, "blue", SOUTH_BANK),
    "place_west_road": (PLACE, "amber", WEST_ROAD),
}


def main() -> None:
    cli = argparse.ArgumentParser()
    cli.add_argument("--output", type=Path, default=ROOT / "assets/art/strategy")
    cli.add_argument("--source", type=Path)
    cli.add_argument("--preview", type=Path)
    args = cli.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    if args.source:
        args.source.mkdir(parents=True, exist_ok=True)
    for i, (name, values) in enumerate(TOKENS.items()):
        markup = token(*values, 20270102 + i)
        if args.source:
            (args.source / f"ui_{name}.svg").write_text(markup, encoding="utf-8")
        render(markup, args.output / f"ui_{name}.png")
    if args.preview:
        import ui_tokens
        ui_tokens.TOKENS = TOKENS
        ui_tokens.preview(args.output, args.preview)


if __name__ == "__main__":
    main()
