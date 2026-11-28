"""Paint the ammo atlas. Cell order matches ProjectileArt.ATLAS_TILES."""
from math import cos, sin, tau
from pathlib import Path

from PIL import Image, ImageDraw

CELL = (128, 64)
AA = 3
OUT = Path(__file__).resolve().parents[2] / "assets/art/fx/projectiles.png"
INK = "#29271f"
IRON = "#7d8584"
STEEL = "#c7d0ca"
HICKORY = "#b48a55"
SHAFT = "#5b412b"


class Cell:
    def __init__(self):
        self.image = Image.new("RGBA", (CELL[0] * AA, CELL[1] * AA))
        self.draw = ImageDraw.Draw(self.image)

    @staticmethod
    def points(points):
        return [(round(x * AA), round(y * AA)) for x, y in points]

    def polygon(self, points, color, outline=None):
        self.draw.polygon(self.points(points), fill=color, outline=outline, width=AA)

    def line(self, points, color, width=1):
        self.draw.line(self.points(points), fill=color, width=round(width * AA), joint="curve")

    def ellipse(self, box, color):
        self.draw.ellipse(tuple(round(value * AA) for value in box), fill=color)

    def finish(self):
        return self.image.resize(CELL, Image.Resampling.LANCZOS)


def arrow(heavy=False, crossbow=False):
    cell = Cell()
    left = 13 if not crossbow else 23
    width = 2.8 if heavy else 1.9
    for side in (-1, 1):
        wing = (17 if heavy else 12) * side
        cell.polygon(
            [(left + 1, 32), (left + 2, 32 + wing * .25),
             (left + 22, 32 + wing), (left + 42, 32), (left + 25, 32)],
            "#a87b48" if heavy else "#d3bd8f", INK
        )
        for i in range(4):
            start = left + i * 4 + 10
            cell.line([(start, 32), (start + 11, 32 + wing * .68)], "#70634b")
    cell.line([(left, 32), (108, 32)], INK, width * 3.7)
    cell.line([(left + 3, 32), (106, 32)], SHAFT, width * 2.45)
    cell.line([(left + 4, 30.6), (106, 30.6)], HICKORY, width * .72)
    base = 92 if heavy else 97
    broad = 10 if heavy else 6.5
    cell.polygon([(base, 32 - broad), (121, 32), (base, 32 + broad), (base + 3, 32)], IRON, INK)
    cell.polygon([(base + 1, 32 - broad + 1.5), (119, 32), (base + 3, 32)], STEEL)
    if heavy:
        for x in (55, 59, 88, 92):
            cell.line([(x, 29), (x, 35)], "#a18658", 1.45)
    return cell.finish()


def orb(cx, cy, radius, dark, light, edge=INK):
    cell = Cell()
    cell.ellipse((cx - radius - 1, cy - radius - 1, cx + radius + 1, cy + radius + 1), edge)
    for layer in range(24):
        t = layer / 24
        r = radius * (1 - t * .91)
        x, y = cx - radius * t * .39, cy - radius * t * .42
        value = t ** .72
        color = tuple(round(a + (b - a) * value) for a, b in zip(dark, light))
        cell.ellipse((x - r, y - r, x + r, y + r), color)
    return cell


def stone(radius):
    cell = Cell()
    x, y = 66, 31
    # Irregular silhouette and fractured planes; rotate the whole rock in flight.
    points = [(-.89, -.22), (-.55, -.85), (.06, -.97), (.63, -.78), (.93, -.22),
              (.87, .48), (.48, .91), (-.26, .94), (-.89, .53)]
    cell.polygon([(x + a * radius, y + b * radius) for a, b in points], "#6d6957", INK)
    for corners, color in [
        ([(-.84, -.23), (-.53, -.81), (.06, -.92), (.32, -.47), (-.18, -.08)], "#d0c2a2"),
        ([(.06, -.9), (.6, -.73), (.87, -.24), (.42, .09), (.32, -.47)], "#a1997f"),
        ([(-.84, -.17), (-.2, -.07), (.12, .47), (-.22, .87), (-.84, .47)], "#9f9173"),
        ([(-.16, -.06), (.41, .11), (.12, .44)], "#b7a98a"),
    ]:
        cell.polygon([(x + a * radius, y + b * radius) for a, b in corners], color)
    for i in range(34):
        angle = i * 2.4
        r = radius * (.16 + (i % 6) * .095)
        px, py = x + cos(angle) * r, y + sin(angle) * r
        cell.ellipse((px - .7, py - .4, px + .7, py + .4), "#827861" if i % 2 else "#c8baa0")
    return cell.finish()


def shell(cannon=False, grenade=False):
    radius = 19 if cannon else 21
    cell = orb(68, 33, radius, (37, 36, 31), (146, 149, 133))
    cell.line([(53, 45), (60, 48), (75, 47), (84, 41)], "#5b5c50", 1.1)
    if not cannon:
        cell.polygon([(65, 12), (76, 11), (77, 19), (65, 18)], "#9e8155", INK)
        cell.line([(70, 13), (70, 8), (63, 4), (59, 7)], "#d2ae77", 2.8)
        x = 57 if grenade else 61
        cell.polygon([(x - 4, 6), (x, 0), (x + 3, 7), (x + 2, 11)], "#fbd58a")
    return cell.finish()


def tar_pot():
    cell = Cell()
    cell.polygon([(51, 17), (47, 25), (44, 39), (47, 50), (57, 55),
                  (78, 55), (87, 45), (88, 34), (83, 25), (77, 17)], "#79533b", INK)
    cell.polygon([(54, 23), (53, 48), (60, 52), (66, 45), (64, 26)], "#aa7450")
    cell.ellipse((49, 13, 79, 23), "#322624")
    cell.line([(49, 23), (79, 23)], "#bb9564", 3.2)
    cell.line([(57, 16), (61, 10), (66, 9), (67, 4)], "#e6a153", 2)
    return cell.finish()


def spell(light, mid, deep, frost=False):
    cell = Cell()
    for i in range(3):
        y = 16 + i * 13
        cell.line([(20 + i * 9, y), (56, 29 + i * 2), (85, 32)], deep, 2 + i)
    points = [(32, 32), (60, 22), (70, 11), (86, 19), (107, 32), (90, 46), (73, 51), (59, 40)]
    cell.polygon(points, deep)
    cell.polygon([(53, 32), (75, 16), (91, 22), (106, 32), (88, 43), (74, 45)], mid)
    cell.polygon([(68, 32), (84, 22), (103, 32), (86, 39)], light)
    if frost:
        for i in range(5):
            angle = i * tau / 5
            cell.line([(86, 32), (86 + cos(angle) * 16, 32 + sin(angle) * 13)], light, 1.4)
    return cell.finish()


def main():
    sprites = [
        arrow(), arrow(crossbow=True), arrow(heavy=True),
        orb(68, 32, 13, (63, 51, 38), (190, 182, 156)).finish(),
        shell(cannon=True), stone(28), shell(), tar_pot(),
        spell("#f0d0f4", "#ad74bd", "#613b7a"),
        spell("#ecfaff", "#8ac5cb", "#417a91", frost=True),
        spell("#ffe8aa", "#ea9b42", "#953d26"), shell(grenade=True), stone(22),
        spell("#d5ecff", "#80aaff", "#3e518e"),
    ]
    atlas = Image.new("RGBA", (CELL[0] * 4, CELL[1] * 4))
    for index, sprite in enumerate(sprites):
        atlas.paste(sprite, (index % 4 * CELL[0], index // 4 * CELL[1]))
    OUT.parent.mkdir(parents=True, exist_ok=True)
    atlas.save(OUT, optimize=True)


if __name__ == "__main__":
    main()
