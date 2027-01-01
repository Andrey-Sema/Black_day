#!/usr/bin/env python3
"""Original mission pictograms sharing the Black Day strategic UI token materials."""

import argparse
from pathlib import Path

from ui_tokens import ARROW, DIAMOND, HEX, PLACE, ROOT, preview, render, token

BANDITS = r"""
<path d="M22 65 Q24 55 35 50 L32 43 Q31 33 40 27 Q49 20 57 27 L64 38 L60 47 L64 53
 Q73 58 75 65 L66 68 H28 Z"
 fill="url(#ivory)" stroke="#2f2820" stroke-width="3" stroke-linejoin="round"/>
<path d="M35 45 Q37 34 49 31 Q58 35 61 41 L55 45 L55 50 Q53 56 45 54 Z"
 fill="#45352b" stroke="#725139" stroke-width="2"/>
<path d="M44 43 L47 42 M54 42 L56 42 M35 50 Q37 58 44 61 M62 55 L58 61"
 stroke="#e0bd89" stroke-width="2.4" fill="none" stroke-linecap="round"/>
<path d="M27 66 H68" fill="none" stroke="#a28358" stroke-width="2.1" stroke-linecap="round"/>
"""

ESCORT = r"""
<path d="M19 51 Q18 39 25 35 Q36 31 46 35 Q51 39 50 51 Z"
 fill="url(#ivory)" stroke="#2f2a22" stroke-width="3" stroke-linejoin="round"/>
<path d="M24 50 Q24 40 29 36 M37 50 Q36 41 42 36 M19 51 H59 L53 57 H21 Z"
 fill="none" stroke="#ae8c64" stroke-width="2.45" stroke-linecap="round" stroke-linejoin="round"/>
<path d="M20 52 H57 L53 58 H22 Z" fill="url(#wood)" stroke="#47372a" stroke-width="2"/>
<circle cx="29" cy="60" r="6.3" fill="#3d3229" stroke="#d4b177" stroke-width="2.4"/>
<circle cx="47" cy="60" r="6.3" fill="#3d3229" stroke="#d4b177" stroke-width="2.4"/>
<path d="M55 41 Q64 41 70 37 Q73 40 80 40 L79 53 Q76 63 68 69 Q60 65 56 56 Z"
 fill="url(#green)" stroke="#d4b482" stroke-width="3.3" stroke-linejoin="round"/>
<path d="M61 51 L67 57 L75 46" fill="none" stroke="#e8d6ac" stroke-width="3.5"
 stroke-linecap="round" stroke-linejoin="round"/>
"""

ASSAULT = r"""
<path d="M23 63 V39 H30 V32 H37 V39 H44 V32 H51 V39 H57 V49 L52 55 L58 64 Z"
 fill="url(#stone)" stroke="#302620" stroke-width="3" stroke-linejoin="round"/>
<path d="M26 43 H51 M24 51 H48 M27 59 H42 M33 43 V50 M42 51 V59" fill="none"
 stroke="#80654d" stroke-width="1.8" stroke-linecap="round"/>
<path d="M70 30 L56 43 L60 48 L73 42 L76 49 L80 31 Z"
 fill="url(#ivory)" stroke="#3e2621" stroke-width="2.7" stroke-linejoin="round"
 transform="rotate(5 67 40)"/>
<path d="M60 70 L67 62 L73 66 L77 71 Z M31 68 L37 65 L46 70 Z"
 fill="url(#stone)" stroke="#433029" stroke-width="1.9" stroke-linejoin="round"/>
"""

DANGEROUS_DEFENSE = r"""
<path d="M22 28 Q35 29 46 23 Q55 27 68 28 L65 48 Q62 65 46 74 Q31 65 25 51 Z"
 fill="url(#steel)" stroke="#302920" stroke-width="3.1" stroke-linejoin="round"/>
<path d="M27 32 Q38 32 46 27 Q55 31 63 32 L60 48 Q56 61 46 68 Q36 61 30 47 Z"
 fill="#6b5947" stroke="#9f8b6b" stroke-width="2" stroke-linejoin="round"/>
<path d="M48 33 L42 43 L49 47 L40 57 L45 62"
 fill="none" stroke="#221d19" stroke-width="3.7" stroke-linecap="round" stroke-linejoin="round"/>
<path d="M65 46 L80 72 H51 Z" fill="url(#ivory)" stroke="#39271d" stroke-width="2.7"
 stroke-linejoin="round"/>
<path d="M65.5 55 V62" fill="none" stroke="#5c3c28" stroke-width="3.5" stroke-linecap="round"/>
<circle cx="65.5" cy="67" r="1.8" fill="#5c3c28"/>
"""

TOKENS = {
    "mission_bandits": (PLACE, "ink", BANDITS),
    "mission_escort": (HEX, "green", ESCORT),
    "mission_assault": (ARROW, "red", ASSAULT),
    "mission_dangerous_defense": (DIAMOND, "amber", DANGEROUS_DEFENSE),
}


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
        markup = token(*values, 1194 + i)
        if args.source:
            (args.source / f"ui_{name}.svg").write_text(markup, encoding="utf-8")
        render(markup, args.output / f"ui_{name}.png")
    if args.preview:
        # Reuse the stable contact-sheet physical sizes and three background tones.
        import ui_tokens
        ui_tokens.TOKENS = TOKENS
        preview(args.output, args.preview)


if __name__ == "__main__":
    main()
