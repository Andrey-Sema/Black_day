"""Paint Black Day's speech bubbles: eight looks, a nine-slice body and a tail each.

The body is drawn without a tail so a StyleBoxTexture can stretch it to any line; the tail is
a separate small sprite placed under the bubble, over the speaker. Painted at 4x and reduced
for smooth ink. Looks differ by paper, ink colour, outline and a small corner mark; the winks
at the player (meta lines) use the plain look on purpose.
"""

from math import cos, sin, pi
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

OUT = Path(__file__).resolve().parents[2] / "assets/art/ui/talk"
SS = 4
BODY = (72, 52)  # nine-slice margins 18 px on every side
TAIL = (20, 14)
INK = (39, 33, 36, 255)

# paper, ink, accent, mark
LOOKS = {
    "neutral": ((239, 230, 207), (62, 50, 40), None, None),
    "cheer": ((246, 234, 196), (120, 86, 30), (212, 170, 72), "star"),
    "fear": ((222, 226, 228), (70, 78, 90), (120, 132, 148), "drops"),
    "anger": ((244, 222, 200), (128, 40, 28), (196, 72, 44), "spikes"),
    "order": ((236, 230, 214), (36, 52, 86), (70, 98, 150), "chevron"),
    "joke": ((238, 236, 206), (62, 82, 44), (124, 150, 80), "curl"),
    "threat": ((52, 40, 44), (150, 34, 34), (196, 56, 48), "fangs"),
    "odd": ((232, 226, 238), (78, 64, 104), (150, 126, 184), "dots"),
}


def rounded(draw, box, radius, fill, outline, width):
    draw.rounded_rectangle(box, radius=radius, fill=fill, outline=outline, width=width)


def body(name, paper, ink, accent, mark):
    w, h = BODY[0] * SS, BODY[1] * SS
    image = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    pad = 3 * SS
    shadow = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
        (pad + SS, pad + 2 * SS, w - pad + SS, h - pad + 2 * SS), radius=12 * SS, fill=(0, 0, 0, 70)
    )
    image.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(2 * SS)))
    rounded(draw, (pad, pad, w - pad, h - pad), 12 * SS, paper + (244,), ink + (255,), int(2.2 * SS))
    if accent is not None:
        inner = 5 * SS
        rounded(draw, (inner, inner, w - inner, h - inner), 9 * SS, None, accent + (150,), SS)
    if mark == "spikes":
        for x in (10, w // SS - 10):
            for y in (8, h // SS - 8):
                cx, cy = x * SS, y * SS
                draw.polygon([(cx, cy - 4 * SS), (cx + 2 * SS, cy), (cx, cy + 4 * SS), (cx - 2 * SS, cy)], fill=accent + (210,))
    elif mark == "star":
        cx, cy = 11 * SS, 10 * SS
        points = []
        for k in range(10):
            r = (4.0 if k % 2 == 0 else 1.7) * SS
            a = -pi / 2 + k * pi / 5
            points.append((cx + r * cos(a), cy + r * sin(a)))
        draw.polygon(points, fill=accent + (230,))
    elif mark == "drops":
        for k, (x, y) in enumerate(((10, 9), (14, 12))):
            cx, cy = x * SS, y * SS
            draw.ellipse((cx - 1.6 * SS, cy - SS, cx + 1.6 * SS, cy + 2.2 * SS), fill=accent + (200,))
    elif mark == "chevron":
        cx, cy = 11 * SS, 10 * SS
        draw.line([(cx - 4 * SS, cy - SS), (cx, cy + 3 * SS), (cx + 4 * SS, cy - SS)], fill=accent + (235,), width=int(1.8 * SS))
        draw.line([(cx - 4 * SS, cy - 4 * SS), (cx, cy), (cx + 4 * SS, cy - 4 * SS)], fill=accent + (235,), width=int(1.8 * SS))
    elif mark == "curl":
        cx, cy = 11 * SS, 10 * SS
        draw.arc((cx - 4 * SS, cy - 4 * SS, cx + 4 * SS, cy + 4 * SS), 30, 320, fill=accent + (230,), width=int(1.6 * SS))
    elif mark == "fangs":
        for x in (w // SS // 2 - 6, w // SS // 2 + 6):
            cx = x * SS
            draw.polygon([(cx - 2 * SS, h - pad - SS), (cx + 2 * SS, h - pad - SS), (cx, h - pad - 6 * SS)], fill=(226, 214, 190, 230))
    elif mark == "dots":
        for k in range(3):
            cx, cy = (9 + k * 3.5) * SS, 10 * SS
            draw.ellipse((cx - SS, cy - SS, cx + SS, cy + SS), fill=accent + (210,))
    return image.resize(BODY, Image.LANCZOS)


def tail(paper, ink):
    w, h = TAIL[0] * SS, TAIL[1] * SS
    image = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    top = 0
    points = [(3 * SS, top), (w - 3 * SS, top), (w // 2 + SS, h - SS), (w // 2 - SS, h - 2 * SS)]
    draw.polygon(points, fill=paper + (244,))
    draw.line([points[0], points[3], points[2], points[1]], fill=ink + (255,), width=int(2.2 * SS), joint="curve")
    return image.resize(TAIL, Image.LANCZOS)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, (paper, ink, accent, mark) in LOOKS.items():
        body(name, paper, ink, accent, mark).save(OUT / f"bubble_{name}.png", optimize=True)
        tail(paper, ink).save(OUT / f"tail_{name}.png", optimize=True)
        print(name)


if __name__ == "__main__":
    main()
