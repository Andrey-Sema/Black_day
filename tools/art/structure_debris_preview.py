#!/usr/bin/env python3
"""Render the Godot pilot's exported sprite poses to a comparison sheet and a silent clip."""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import subprocess

from PIL import Image, ImageDraw, ImageFont

W, H = 1380, 1252
FRAMES = 90
PANEL_W, PANEL_H = 431, 340
START_X, START_Y = 28, 139
GAP_X, GAP_Y = 15, 13
HIT_FRAMES = (6, 30, 54)
BOLD = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
REGULAR = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"


def label(draw, xy, text, size, ink="#eeeeE2", bold=False):
    draw.text(xy, text, font=ImageFont.truetype(BOLD if bold else REGULAR, size), fill=ink)


def sprites(repo, yard, court):
    fort = repo / "assets/art/fortress/citadel"
    return [
        [Image.open(fort / f"{kind}.png").convert("RGBA")] +
        [Image.open(folder / f"{kind}_{stage}.png").convert("RGBA")
         for stage in ("light", "heavy", "ruin")]
        for kind, folder in (("smithy_2", yard), ("school", yard), ("cathedral", court))
    ]



class Preview:
    """Keep original assets separate from the exact Godot-emitted debris coordinates."""

    def __init__(self, repo, poses, yard, court):
        self.poses = json.loads(poses.read_text())
        self.atlas = Image.open(poses.with_name(f"{poses.stem}-atlas.png")).convert("RGBA")
        self.assets = sprites(repo, yard, court)
        grass = Image.open(repo / "assets/art/terrain/stonewatch/grass.png").convert("RGBA")
        grass = grass.resize((PANEL_W, 370), Image.Resampling.LANCZOS)
        self.grass = Image.blend(grass.crop((0, 26, PANEL_W, PANEL_H + 26)),
                                 Image.new("RGBA", (PANEL_W, PANEL_H), "#62694F"), 0.40)

    def stamp(self, panel, pose, foot, zoom):
        x, y, w, h, sx, sy, sw, sh, alpha, tone, _ = pose
        if alpha < 0.01:
            return
        tile = self.atlas.crop((round(sx), round(sy), round(sx + sw), round(sy + sh)))
        tile = tile.resize((max(1, round(w * zoom)), max(1, round(h * zoom))),
                           Image.Resampling.LANCZOS)
        r, g, b, a = tile.split()
        tile = Image.merge("RGBA", tuple(c.point(lambda v: min(255, round(v * tone)))
                                         for c in (r, g, b))
                           + (a.point(lambda v: round(v * alpha)),))
        panel.alpha_composite(tile, (round(foot[0] + x * zoom), round(foot[1] + y * zoom)))

    def panel(self, quality, material, phase, zoom):
        panel = self.grass.copy()
        foot = (216, 245)
        stage = sum(phase >= t for t in HIT_FRAMES)
        poses = self.poses[quality][material][phase]
        for pose in poses:
            if pose[-1]:
                self.stamp(panel, pose, foot, zoom)
        source = self.assets[material][stage]
        factor = (130, 110, 165)[material] * zoom / source.width
        anchor = (source.width * 0.5, source.height * 0.96)
        scaled = source.resize((round(source.width * factor), round(source.height * factor)),
                               Image.Resampling.LANCZOS)
        panel.alpha_composite(scaled, (round(foot[0] - anchor[0] * factor),
                                       round(foot[1] - anchor[1] * factor)))
        for pose in poses:
            if not pose[-1]:
                self.stamp(panel, pose, foot, zoom)
        names = ("Кузница II · камень + дерево", "Школа · дерево + стекло", "Собор R3 · камень + стекло")
        label(ImageDraw.Draw(panel), (15, 8), names[material], 15, "#f0efe2", True)
        return panel

    def canvas(self, frame, zoom, note):
        screen = Image.new("RGBA", (W, H), "#191f1d")
        draw = ImageDraw.Draw(screen)
        label(draw, (28, 20), "BLACK DAY  /  ОСКОЛКИ И СЛЕДЫ", 31, bold=True)
        label(draw, (30, 68), note, 18, "#bdc6b7")
        names = ("0  ВЫКЛ", "1  ОБЫЧНЫЕ", "2  УСИЛЕННЫЕ")
        for quality, name in enumerate(names):
            x = START_X + quality * (PANEL_W + GAP_X)
            label(draw, (x, 104), name, 22, "#e5d8b7", True)
            for material in range(3):
                y = START_Y + material * (PANEL_H + GAP_Y)
                screen.alpha_composite(self.panel(quality, material, frame, zoom), (x, y))
        label(draw, (30, 1212),
              "Монтаж спрайтов и реальных поз Godot 4.7.2. "
              "Уровень 2: больше осколков и местная куча; основные повреждения везде сохранены.",
              16, "#a8b0a4")
        return screen.convert("RGB")


def main():
    argp = argparse.ArgumentParser(description=__doc__)
    argp.add_argument("--repo", type=Path, default=Path("."))
    argp.add_argument("--poses", type=Path, required=True)
    argp.add_argument("--yard-damage-dir", type=Path, required=True)
    argp.add_argument("--building-damage-dir", type=Path, required=True)
    argp.add_argument("--out", type=Path, required=True)
    argp.add_argument("--skip-video", action="store_true")
    args = argp.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    project = Preview(args.repo, args.poses, args.yard_damage_dir, args.building_damage_dir)
    project.canvas(36, 1.05, "1,05×  /  через 0,25 с после второго удара").save(
        args.out / "Black-Day-Debris-Quality-Levels.png")
    project.canvas(88, 0.65, "0,65×  /  после третьего удара: осколки осели, следы остались").save(
        args.out / "Black-Day-Debris-Quality-Ground.png")
    if args.skip_video:
        return
    command = [
        "ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-f", "rawvideo",
        "-video_size", f"{W}x{H}", "-pix_fmt", "rgb24", "-framerate", "24",
        "-i", "-", "-an", "-c:v", "libx264", "-threads", "2", "-preset", "fast", "-crf", "22",
        "-pix_fmt", "yuv420p", "-movflags", "+faststart",
        str(args.out / "Black-Day-Debris-Quality-Levels.mp4"),
    ]
    with subprocess.Popen(command, stdin=subprocess.PIPE) as encoder:
        for i in range(FRAMES):
            stage = ("цело", "первый удар", "второй удар", "полное разрушение")[
                sum(i >= t for t in HIT_FRAMES)]
            note = f"1,05×  /  {stage}  ·  {i / 24.0:.2f} с".replace(".", ",")
            encoder.stdin.write(project.canvas(i, 1.05, note).tobytes())
        encoder.stdin.close()
        if encoder.wait():
            raise SystemExit("FFmpeg did not finish.")


if __name__ == "__main__":
    main()
