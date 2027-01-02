#!/usr/bin/env python3
"""Bake original strategic-board tokens and nine-slices (Inkscape + Pillow)."""

import argparse
import io
import random
import subprocess
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont, ImageOps

SIZE = 96
ROOT = Path(__file__).resolve().parents[3]

DEFS = r"""
<linearGradient id="rim" x1="0" y1="0" x2="1" y2="1">
  <stop offset="0" stop-color="#f1d6a0"/>
  <stop offset=".29" stop-color="#bd965b"/>
  <stop offset=".55" stop-color="#786044"/>
  <stop offset=".76" stop-color="#9a7046"/>
  <stop offset="1" stop-color="#51392a"/>
</linearGradient>
<linearGradient id="lip" x1="0" y1="0" x2=".98" y2="1">
  <stop offset="0" stop-color="#b59561"/>
  <stop offset=".4" stop-color="#624a36"/>
  <stop offset=".65" stop-color="#382c22"/>
  <stop offset="1" stop-color="#a7804d"/>
</linearGradient>
<linearGradient id="ivory" x1="0" y1="0" x2=".5" y2="1">
  <stop offset="0" stop-color="#fff0c8"/>
  <stop offset=".55" stop-color="#e6c999"/>
  <stop offset="1" stop-color="#c38c55"/>
</linearGradient>
<linearGradient id="steel" x1="0" y1="0" x2=".8" y2="1">
  <stop offset="0" stop-color="#efe2c4"/>
  <stop offset=".55" stop-color="#c3c2aa"/>
  <stop offset="1" stop-color="#839080"/>
</linearGradient>
<linearGradient id="green" x1="0" y1="0" x2=".8" y2="1">
  <stop offset="0" stop-color="#668776"/>
  <stop offset=".49" stop-color="#34594c"/>
  <stop offset="1" stop-color="#1d3632"/>
</linearGradient>
<linearGradient id="red" x1="0" y1="0" x2=".8" y2="1">
  <stop offset="0" stop-color="#b66b55"/>
  <stop offset=".5" stop-color="#8d443b"/>
  <stop offset="1" stop-color="#582a28"/>
</linearGradient>
<linearGradient id="amber" x1="0" y1="0" x2=".7" y2="1">
  <stop offset="0" stop-color="#806744"/>
  <stop offset=".52" stop-color="#62452e"/>
  <stop offset="1" stop-color="#3d2a22"/>
</linearGradient>
<linearGradient id="blue" x1="0" y1="0" x2=".6" y2="1">
  <stop offset="0" stop-color="#576768"/>
  <stop offset=".5" stop-color="#394b50"/>
  <stop offset="1" stop-color="#25343a"/>
</linearGradient>
<linearGradient id="ink" x1="0" y1="0" x2=".9" y2="1">
  <stop offset="0" stop-color="#534e40"/>
  <stop offset=".48" stop-color="#35342d"/>
  <stop offset="1" stop-color="#262622"/>
</linearGradient>
<linearGradient id="stone" x1="0" y1="0" x2=".9" y2="1">
  <stop offset="0" stop-color="#e1d2ad"/>
  <stop offset=".55" stop-color="#bca37d"/>
  <stop offset="1" stop-color="#847157"/>
</linearGradient>
<linearGradient id="wood" x1="0" y1="0" x2=".8" y2="1">
  <stop offset="0" stop-color="#b88a58"/>
  <stop offset=".5" stop-color="#986341"/>
  <stop offset="1" stop-color="#67402d"/>
</linearGradient>
"""

SHIELD = "M15 18 Q22 20 31 14 Q40 11 48 8 Q57 12 65 14 Q73 19 81 17 L79 50 Q76 72 48 88 Q20 73 17 50 Z"
PENNANT = "M20 11 Q47 4 76 12 L77 75 Q66 77 58 86 L48 74 L37 86 Q28 77 19 75 Z"
HEX = "M28 13 H68 L84 29 V67 L68 83 H28 L12 67 V29 Z"
ROUND = "M48 9 C69 9 87 25 87 48 C87 69 69 87 48 87 C25 87 9 69 9 48 C9 25 25 9 48 9 Z"
DIAMOND = "M48 8 L86 37 L83 65 L48 88 L13 65 L10 37 Z"
ARROW = "M48 9 L83 24 L83 58 L68 76 L48 87 L28 76 L13 58 L13 24 Z"
PLACE = "M26 13 Q48 7 70 13 L85 30 L85 62 L70 83 Q48 89 26 83 L11 62 L11 30 Z"

# Large fills and incised lines carry the read; small bevel nicks never encode state.
PLAYER = r"""
<path d="M27 61 L37 51 L45 61 L45 68 L27 68 Z M42 52 L53 38 L65 51 L65 68 L42 68 Z
 M59 61 L72 49 L79 58 L79 68 L59 68 Z" fill="#172621" opacity=".58"/>
<path d="M27 52 L34 52 L34 43 L41 43 L41 52 L47 52 L47 36 L53 36 L53 53 L59 53
 L59 45 L66 45 L66 53 L71 53 L71 65 L27 65 Z" fill="url(#ivory)" stroke="#202621"
 stroke-width="2.3" stroke-linejoin="round"/>
<path d="M30 58 H68 M35 47 H40 M47 40 H52 M60 48 H65 M41 54 V58 M55 55 V58" fill="none"
 stroke="#866044" stroke-width="1.5" stroke-linecap="round"/>
<path d="M46 65 V59 Q49 54 53 59 V65" fill="#304c3e"/>
<path d="M51 36 V21 L66 23 L60 28 L65 32 L51 31" fill="url(#steel)"
 stroke="#24352f" stroke-width="2.1" stroke-linejoin="round"/>
<path d="M51 23 L63 24" fill="none" stroke="#f4e8c8" stroke-width="1.6"/>
"""

UNION = r"""
<path d="M31 34 Q38 27 43 28 L47 23 L50 31 L53 33 L55 27 L61 36 Q68 41 70 49
 L65 53 L58 51 L53 47 Q48 53 52 61 L58 66 L53 70 H29 L27 65 Q26 54 32 46
 L29 42 Z" fill="url(#ivory)" stroke="#3b2021" stroke-width="3" stroke-linejoin="round"/>
<path d="M34 38 Q40 32 46 32 L50 37 L47 43 M31 51 Q36 43 44 43 M34 61 Q35 55 40 51
 M52 41 Q56 39 59 43 M66 47 L64 49" fill="none" stroke="#8b5842" stroke-width="2.1" stroke-linecap="round"/>
<circle cx="58" cy="42" r="1.8" fill="#342121"/>
<path d="M26 72 H62" fill="none" stroke="#dda36e" stroke-width="2.3" stroke-linecap="round"/>
"""

CONVOY = r"""
<path d="M22 56 H66 L74 49 H79 L78 53 H75 L68 65 H26 Z" fill="url(#wood)"
 stroke="#2a211b" stroke-width="3.4" stroke-linejoin="round"/>
<path d="M25 56 Q22 44 26 35 Q34 28 43 30 Q56 27 63 35 Q68 41 66 56 Z"
 fill="url(#ivory)" stroke="#382820" stroke-width="3.1"/>
<path d="M31 53 Q27 42 34 34 M44 54 Q40 43 46 33 M55 54 Q53 43 58 34"
 fill="none" stroke="#977457" stroke-width="2.5" stroke-linecap="round"/>
<path d="M26 58 H66" fill="none" stroke="#dfb580" stroke-width="2.4"/>
<circle cx="34" cy="66" r="8" fill="#3a2b26" stroke="#201a16" stroke-width="3"/>
<circle cx="60" cy="66" r="8" fill="#3a2b26" stroke="#201a16" stroke-width="3"/>
<path d="M34 61 V71 M29 66 H39 M60 61 V71 M55 66 H65" stroke="#c9a574" stroke-width="2.8"/>
"""

SCOUT = r"""
<path d="M22 50 Q47 25 74 50 Q48 74 22 50Z" fill="url(#steel)" stroke="#263034"
 stroke-width="3.4" stroke-linejoin="round"/>
<path d="M24 49 Q47 26 71 49 M30 38 Q47 25 66 36" fill="none" stroke="#e9d9b3"
 stroke-width="2.3" stroke-linecap="round"/>
<circle cx="48" cy="50" r="10" fill="#475d58" stroke="#213132" stroke-width="2.5"/>
<circle cx="48" cy="50" r="4.6" fill="#202a2a"/>
<circle cx="45.5" cy="47.5" r="1.8" fill="#e8d2a8"/>
<path d="M30 65 Q48 75 66 63" fill="none" stroke="#91a09a" stroke-width="2.1" stroke-linecap="round"/>
"""

PURSUIT = r"""
<path d="M23 34 L42 34 L42 27 L59 42 L42 57 L42 50 L23 50 L32 42 Z"
 fill="url(#ivory)" stroke="#372221" stroke-width="2.5" stroke-linejoin="round"/>
<path d="M41 52 H60 V45 L77 60 L60 75 V68 H41 L50 60 Z"
 fill="url(#ivory)" stroke="#372221" stroke-width="2.5" stroke-linejoin="round"/>
<path d="M26 35 H42 M43 53 H60 M61 48 L74 60" fill="none" stroke="#f3ddaf" stroke-width="2"
 stroke-linecap="round"/>
"""

ENCOUNTER = r"""
<path d="M28 27 L69 67 M68 27 L27 68" stroke="#201c17" stroke-width="7.8" fill="none"
 stroke-linecap="round"/>
<path d="M28 27 L69 67 M68 27 L27 68" stroke="#d1a976" stroke-width="4.2" fill="none"
 stroke-linecap="round"/>
<path d="M29 30 L37 39 L45 31 L40 27 L33 25 Z" fill="url(#green)" stroke="#1f2823"
 stroke-width="2.2" stroke-linejoin="round"/>
<path d="M67 30 L59 38 L52 33 L56 26 L63 25 Z" fill="url(#red)" stroke="#3b2322"
 stroke-width="2.2" stroke-linejoin="round"/>
<path d="M40 50 L48 37 L55 46 L62 48 L54 55 L49 64 L45 57 L35 56 Z" fill="url(#ivory)"
 stroke="#403126" stroke-width="2.4" stroke-linejoin="round"/>
"""

FORK = r"""
<path d="M48 72 V52 Q48 41 37 33 L25 25 M48 52 Q51 40 60 36 L73 27"
 stroke="#25211c" stroke-width="12" fill="none" stroke-linecap="round"/>
<path d="M48 72 V52 Q48 41 37 33 L25 25 M48 52 Q51 40 60 36 L73 27"
 stroke="url(#ivory)" stroke-width="6.5" fill="none" stroke-linecap="round"/>
<path d="M24 34 L22 22 L33 23 M67 23 L76 24 L74 35" stroke="#efd8ab" stroke-width="5"
 fill="none" stroke-linecap="round" stroke-linejoin="round"/>
<path d="M38 70 L49 63 L57 72 Z" fill="url(#wood)" stroke="#392b21" stroke-width="2"/>
"""

POST = r"""
<path d="M28 60 V37 L25 35 V26 H34 V32 H40 V26 H47 V32 H53 V26 H62 V35 L59 37 V61 Z"
 fill="url(#stone)" stroke="#302820" stroke-width="3" stroke-linejoin="round"/>
<path d="M33 38 H58 M29 46 H58 M34 54 H40 M47 54 H56 M37 38 V45 M52 39 V45"
 stroke="#806950" stroke-width="1.55" fill="none" stroke-linecap="round"/>
<path d="M41 58 V48 Q45 43 49 48 V59" fill="#574232"/>
<path d="M19 64 Q26 58 34 63 T49 63 T64 63 T77 62 M22 71 Q29 66 36 70 T50 70 T65 70 T73 69"
 fill="none" stroke="#b3c8bd" stroke-width="3.2" stroke-linecap="round"/>
"""

MILLS = r"""
<path d="M23 60 V41 L39 32 L57 42 V60 Z" fill="url(#stone)" stroke="#302924"
 stroke-width="2.8" stroke-linejoin="round"/>
<path d="M18 42 L38 23 L61 41 L58 45 L38 33 L22 46 Z" fill="url(#wood)"
 stroke="#342923" stroke-width="2.7" stroke-linejoin="round"/>
<path d="M30 47 H38 V60 H30 Z" fill="#4b392b"/>
<circle cx="59" cy="54" r="13" fill="#49392d" stroke="#30241f" stroke-width="3.3"/>
<circle cx="59" cy="54" r="11" fill="none" stroke="#d9b581" stroke-width="2.5"/>
<path d="M59 43 V65 M48 54 H70 M52 47 L66 61 M66 47 L52 61"
 stroke="#d9b581" stroke-width="2.8" fill="none"/>
<path d="M20 68 Q28 64 36 67 T51 68 T66 67 T76 67" fill="none" stroke="#acc1b9"
 stroke-width="3" stroke-linecap="round"/>
"""

QUARRY = r"""
<path d="M22 66 L27 49 L33 45 L33 37 L46 29 L57 32 L63 46 L72 49 L76 65 L61 70 L40 69 Z"
 fill="url(#stone)" stroke="#302720" stroke-width="3" stroke-linejoin="round"/>
<path d="M33 45 L45 46 L57 32 L63 46 L54 55 L61 70 L40 69 L34 57 Z" fill="#ad9070"/>
<path d="M29 51 L35 56 L47 55 L55 61 L65 57 L73 62 M33 38 L45 39 M44 47 L54 46 M35 64 L42 62"
 fill="none" stroke="#7e614b" stroke-width="2.2" stroke-linecap="round"/>
<path d="M42 67 L63 36" fill="none" stroke="#382722" stroke-width="6.6" stroke-linecap="round"/>
<path d="M42 67 L63 36" fill="none" stroke="#d1a271" stroke-width="3.3" stroke-linecap="round"/>
<path d="M51 27 Q64 29 71 42 Q61 36 55 36 L47 36 Z" fill="url(#steel)"
 stroke="#393329" stroke-width="2.5" stroke-linejoin="round"/>
"""

ESTATE = r"""
<path d="M23 65 V47 L32 36 L40 45 V34 L48 27 L58 35 V44 L67 36 L74 47 V65 Z"
 fill="url(#stone)" stroke="#332822" stroke-width="3" stroke-linejoin="round"/>
<path d="M18 48 L32 32 L43 45 L39 48 L32 40 L22 52 Z M35 36 L48 20 L62 35 L58 39
 L48 30 L39 39 Z M56 46 L67 32 L80 47 L76 51 L67 40 L60 49 Z" fill="url(#wood)"
 stroke="#473028" stroke-width="2.5" stroke-linejoin="round"/>
<path d="M45 65 V52 Q49 46 53 52 V65 M28 51 H34 V57 H28 Z M64 51 H70 V57 H64 Z"
 fill="#4d392b"/>
<path d="M22 66 H75" stroke="#dbbe8d" stroke-width="2.2" stroke-linecap="round"/>
"""

RISK = r"""
<path d="M49 22 L73 67 H24 Z" fill="url(#ivory)" stroke="#392821" stroke-width="3"
 stroke-linejoin="round"/>
<path d="M49 37 V52" fill="none" stroke="#54402c" stroke-width="5.8" stroke-linecap="round"/>
<circle cx="49" cy="59.5" r="3.15" fill="#54402c"/>
"""

TREASURY = r"""
<path d="M23 45 Q26 35 34 35 H63 Q72 36 74 45 L71 64 H26 Z" fill="url(#wood)"
 stroke="#33271f" stroke-width="3.3" stroke-linejoin="round"/>
<path d="M24 46 H73 M30 62 H68" stroke="#c5a278" stroke-width="2.2" fill="none"/>
<path d="M34 37 V62 M63 37 V62" stroke="#dfba80" stroke-width="4.7" fill="none"/>
<path d="M44 44 H54 V57 H44 Z" fill="url(#ivory)" stroke="#5d402e" stroke-width="2.2"/>
<circle cx="49" cy="50" r="1.9" fill="#463427"/>
<path d="M49 51 V54" stroke="#463427" stroke-width="1.8"/>
"""

POWDER = r"""
<path d="M32 32 Q48 27 63 32 Q70 41 69 50 Q69 62 62 67 Q47 72 34 67 Q27 61 26 50
 Q27 39 32 32 Z" fill="url(#wood)" stroke="#33271f" stroke-width="3.4"/>
<path d="M36 34 Q32 51 38 66 M56 35 Q62 52 57 68" fill="none" stroke="#d6b081"
 stroke-width="2.4" stroke-linecap="round"/>
<path d="M31 39 Q47 45 66 39 M30 60 Q45 65 66 59" fill="none" stroke="#3d352d"
 stroke-width="5.5"/>
<path d="M33 37 Q47 41 64 37 M31 58 Q47 62 65 57" fill="none" stroke="#b9a68c"
 stroke-width="1.7"/>
<path d="M42 31 V27 L55 26 V31" fill="url(#ivory)" stroke="#473528" stroke-width="2.3"
 stroke-linejoin="round"/>
<path d="M50 47 L55 51 L50 55 L45 51 Z" fill="#efe0b6" stroke="#674733" stroke-width="1.8"/>
"""

TOKENS = {
    "army_player": (SHIELD, "green", PLAYER),
    "army_union": (PENNANT, "red", UNION),
    "convoy": (HEX, "amber", CONVOY),
    "scout": (ROUND, "blue", SCOUT),
    "pursuit": (ARROW, "red", PURSUIT),
    "encounter": (DIAMOND, "amber", ENCOUNTER),
    "place_fork": (PLACE, "ink", FORK),
    "place_river_post": (PLACE, "blue", POST),
    "place_mills": (PLACE, "blue", MILLS),
    "place_quarry": (PLACE, "ink", QUARRY),
    "place_reinhard": (PLACE, "amber", ESTATE),
    "risk": (DIAMOND, "amber", RISK),
    "treasury": (ROUND, "amber", TREASURY),
    "powder": (HEX, "ink", POWDER),
}


def scratches(seed: int, width: int, height: int, count: int, margin: int) -> str:
    """Deterministic restrained patina, kept between large forms."""
    rng = random.Random(seed)
    marks = []
    for i in range(count):
        x, y = rng.uniform(margin, width - margin), rng.uniform(margin, height - margin)
        dx, dy = rng.uniform(0.35, 3.2), rng.uniform(-1.6, 0.65)
        fill = "#dfc49c" if i % 3 == 0 else "#281f1b"
        alpha = 0.07 + rng.random() * 0.12
        marks.append(
            f'<path d="M{x:.2f} {y:.2f} l{dx:.2f} {dy:.2f}" fill="none" '
            f'stroke="{fill}" opacity="{alpha:.3f}" stroke-width="{rng.uniform(.38, .91):.2f}"/>'
        )
    return "".join(marks)


def svg(body: str, extra: str = "", width: int = SIZE, height: int = SIZE) -> str:
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" '
        f'viewBox="0 0 {width} {height}"><defs>{DEFS}{extra}</defs>{body}</svg>'
    )


def token(shape: str, enamel: str, art: str, seed: int) -> str:
    return svg(
        f"""
<path d="{shape}" transform="translate(1 3)" fill="#140f0d" stroke="#140f0d"
 stroke-width="5" opacity=".36" stroke-linejoin="round"/>
<path d="{shape}" fill="url(#rim)" stroke="#271d17" stroke-width="3.1" stroke-linejoin="round"/>
<path d="{shape}" transform="translate(4.8 4.8) scale(.9)" fill="url(#{enamel})"
 stroke="url(#lip)" stroke-width="2.6" stroke-linejoin="round"/>
<g clip-path="url(#surface)">
 <path d="M0 12 L96 0 V20 Q43 32 0 53 Z" fill="#ecd9b4" opacity=".09"/>
 <path d="M1 72 Q43 69 96 46 V96 H0 Z" fill="#171412" opacity=".11"/>
 {scratches(seed, SIZE, SIZE, 126, 12)}
</g>
<path d="{shape}" transform="translate(2.4 2.4) scale(.95)" fill="none" stroke="#ddba7c"
 stroke-width="1" opacity=".54"/>
<path d="M20 27 Q20 22 26 20 M71 19 L75 24 M23 67 L28 73 M70 75 L76 69"
 fill="none" stroke="#e8c88c" stroke-width="1.25" stroke-linecap="round" opacity=".63"
 clip-path="url(#rim_clip)"/>
<g transform="translate(.7 1.4)" opacity=".24">{art}</g>
{art}
""",
        f'<clipPath id="surface"><path d="{shape}" transform="translate(6 6) scale(.875)"/></clipPath>'
        f'<clipPath id="rim_clip"><path d="{shape}"/></clipPath>',
    )


def panel(selected: bool) -> str:
    """96x96 with four 20px texture margins, neutral interior."""
    field = "#302b22" if selected else "#222621"
    ring = "#d9b47a" if selected else "#ad8b5a"
    low = "#694a30" if selected else "#4d3e2c"
    # The normal panel is used as a large 9-slice backdrop. Patina in its
    # 56x56 stretchable center grows into blurry spots on wide/tall cards.
    # Keep marks inside the four fixed 20px corners, with a 3px filter
    # guard. Preserve the existing selected variant and all frame geometry.
    patina_clip = (
        '<clipPath id="panel_center"><rect x="9" y="9" width="78" height="78" rx="4"/></clipPath>'
        if selected
        else (
            '<clipPath id="panel_center"><rect x="9" y="9" width="8" height="8"/>'
            '<rect x="79" y="9" width="8" height="8"/>'
            '<rect x="9" y="79" width="8" height="8"/>'
            '<rect x="79" y="79" width="8" height="8"/></clipPath>'
        )
    )
    corner = """
<path d="M7 17 L7 9 Q7 7 9 7 H17 L13 10 L10 13 Z" fill="url(#rim)" stroke="#33271e"
 stroke-width="1.4" stroke-linejoin="round"/>
<path d="M8 15 Q9 10 15 8" fill="none" stroke="#ecd3a3" stroke-width="1.05" opacity=".82"/>
<circle cx="10.9" cy="10.9" r="1.65" fill="#6e5438"/>
<circle cx="10.6" cy="10.3" r=".62" fill="#eed4a4"/>"""
    return svg(
        f"""
<rect x="2.4" y="3.5" width="91.1" height="91" rx="9" fill="#130f0e" opacity=".55"/>
<rect x="2.8" y="2.8" width="90.4" height="90.4" rx="8.5" fill="{field}"
 stroke="#221c16" stroke-width="2.6"/>
<rect x="4.6" y="4.6" width="86.8" height="86.8" rx="7" fill="none" stroke="{low}" stroke-width="2.6"/>
<path d="M12 4.7 H84 Q91.3 4.7 91.3 12 V84 M4.7 84 V12 Q4.7 4.7 12 4.7"
 fill="none" stroke="{ring}" stroke-width="1.6" opacity=".86"/>
<rect x="8" y="8" width="80" height="80" rx="4" fill="none" stroke="#c8a476" stroke-width=".8"
 opacity=".26"/>
<g clip-path="url(#panel_center)">{scratches(2027, SIZE, SIZE, 165, 9)}</g>
<rect x="8.4" y="8.4" width="79.2" height="79.2" rx="3.2" fill="none" stroke="#100e0e"
 stroke-width=".8" opacity=".49"/>
{corner}<g transform="translate(96 0) scale(-1 1)">{corner}</g>
<g transform="translate(0 96) scale(1 -1)">{corner}</g>
<g transform="translate(96 96) scale(-1 -1)">{corner}</g>
""",
        patina_clip,
    )


def render(markup: str, output: Path) -> None:
    # Export at four samples per axis, then filter in premultiplied alpha;
    # Pillow RGBA resize handles the premultiply/unpremultiply internally.
    with tempfile.TemporaryDirectory(prefix="bd-strategy-ui-") as tmp:
        raw = Path(tmp) / "inkscape.png"
        subprocess.run(
            ["inkscape", "--pipe", f"--export-filename={raw}", "--export-width=384", "--export-height=384"],
            input=markup.encode(),
            check=True,
            stdout=subprocess.DEVNULL,
        )
        im = Image.open(io.BytesIO(raw.read_bytes())).convert("RGBA")
        im.resize((SIZE, SIZE), Image.Resampling.LANCZOS).save(output, optimize=True)


def preview(out: Path, dst: Path) -> None:
    """A scale/contrast contact sheet, not a game capture."""
    names = list(TOKENS)
    cols = 5
    rows = (len(names) + cols - 1) // cols
    w, h = 215, 176
    board = Image.new("RGB", (cols * w + 24, rows * h + 53), "#191916")
    draw = ImageDraw.Draw(board)
    font = ImageFont.truetype("DejaVuSans.ttf", 13)
    title = ImageFont.truetype("DejaVuSans-Bold.ttf", 17)
    draw.text((16, 15), "BLACK DAY · TRAVEL BOARD COUNTERS", fill="#efd3a4", font=title)
    for i, name in enumerate(names):
        x, y = 12 + i % cols * w, 43 + i // cols * h
        draw.rounded_rectangle(
            (x, y, x + w - 7, y + h - 8), radius=5, fill="#222520", outline="#55452e"
        )
        draw.text((x + 10, y + 8), name.replace("_", " "), fill="#ead7b4", font=font)
        im = Image.open(out / f"ui_{name}.png").convert("RGBA")
        for offset, scale, bg in [(9, 76, "#687564"), (94, 40, "#b2a378"), (145, 24, "#334744")]:
            xx, yy = x + offset, y + 31
            draw.rectangle((xx, yy, xx + scale - 1, yy + scale - 1), fill=bg)
            sized = im.resize((scale, scale), Image.Resampling.LANCZOS)
            board.paste(sized, (xx, yy), sized)
            draw.text((xx, yy + scale + 3), str(scale), fill="#cab892", font=font)
        gray = ImageOps.grayscale(im.convert("RGB")).convert("RGBA")
        gray.putalpha(im.getchannel("A"))
        gray = gray.resize((24, 24), Image.Resampling.LANCZOS)
        draw.rectangle((x + 176, y + 31, x + 199, y + 54), fill="#5e5e5e")
        board.paste(gray, (x + 176, y + 31), gray)
        draw.text((x + 173, y + 59), "gray", fill="#cab892", font=font)
    dst.parent.mkdir(parents=True, exist_ok=True)
    board.save(dst, optimize=True)


def main() -> None:
    cli = argparse.ArgumentParser()
    cli.add_argument("--output", type=Path, default=ROOT / "assets/art/strategy")
    cli.add_argument("--preview", type=Path)
    cli.add_argument("--source", type=Path, help="optional directory for editable SVG exports")
    args = cli.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    if args.source:
        args.source.mkdir(parents=True, exist_ok=True)
    files = {
        "panel": panel(False),
        "panel_selected": panel(True),
        **{name: token(*val, i + 118) for i, (name, val) in enumerate(TOKENS.items())},
    }
    for name, markup in files.items():
        if args.source:
            (args.source / f"ui_{name}.svg").write_text(markup, encoding="utf-8")
        render(markup, args.output / f"ui_{name}.png")
    if args.preview:
        preview(args.output, args.preview)


if __name__ == "__main__":
    main()
