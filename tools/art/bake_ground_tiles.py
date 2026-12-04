"""Seamless top-down crop textures for the countryside around the battlefield.

python3 tools/art/bake_ground_tiles.py

Every tile wraps exactly (periodic noise), so the game repeats it at 1:1 scale instead of
stretching one painting over the field. The game maps a tile by ground coordinates (world px,
y not yet foreshortened), so rows turn and recede with the camera. Light comes from the
upper left like the Blender bakes; tones follow materials 06 (packed earth) and the hay of the
environment kit. Output: assets/art/environment/ground/crops.png, nine 512 px tiles for 256 world px each.
"""
from pathlib import Path

import numpy as np
from PIL import Image

OUT = Path(__file__).resolve().parents[2] / "assets/art/environment/ground"
SIZE = 512
LIGHT = np.array([-.55, -.45, .70])
LIGHT = LIGHT / np.linalg.norm(LIGHT)


def value_noise(rng, cells, size=SIZE):
    """Smooth periodic value noise: `cells` lattice cells across the tile."""
    lattice = rng.random((cells, cells))
    t = np.arange(size) * cells / size
    i0 = np.floor(t).astype(int) % cells
    i1 = (i0 + 1) % cells
    f = t - np.floor(t)
    f = f * f * (3 - 2 * f)
    rows = lattice[i0][:, i0] * (1 - f)[None, :] + lattice[i0][:, i1] * f[None, :]
    rows2 = lattice[i1][:, i0] * (1 - f)[None, :] + lattice[i1][:, i1] * f[None, :]
    return rows * (1 - f)[:, None] + rows2 * f[:, None]


def fractal(rng, base, octaves=5, gain=.5):
    total = np.zeros((SIZE, SIZE))
    amp, norm = 1.0, 0.0
    for o in range(octaves):
        total += value_noise(rng, base * 2 ** o) * amp
        norm += amp
        amp *= gain
    return total / norm


def shade(height, strength):
    gy, gx = np.gradient(np.pad(height, 1, mode="wrap"))
    gx, gy = gx[1:-1, 1:-1] * strength, gy[1:-1, 1:-1] * strength
    normal = np.dstack([-gx, -gy, np.ones_like(height)])
    normal /= np.linalg.norm(normal, axis=2, keepdims=True)
    return np.clip(normal @ LIGHT, 0, 1)


def hexrgb(value):
    return np.array([int(value[i:i + 2], 16) for i in (0, 2, 4)], dtype=float) / 255


def ramp(t, colors):
    """Maps t in 0..1 through evenly spaced colours."""
    t = np.clip(t, 0, 1) * (len(colors) - 1)
    i = np.minimum(np.floor(t).astype(int), len(colors) - 2)
    f = (t - i)[..., None]
    palette = np.array([hexrgb(c) for c in colors])
    return palette[i] * (1 - f) + palette[i + 1] * f


def save(name, rgb):
    OUT.mkdir(parents=True, exist_ok=True)
    image = Image.fromarray((np.clip(rgb, 0, 1) * 255).astype(np.uint8), "RGB")
    image.save(OUT / f"{name}.png", optimize=True)


def rows(period, wobble, rng):
    """Phase of rows running along x: `period` rows per tile, wobbling a little."""
    y = np.arange(SIZE)[:, None] / SIZE
    bend = (fractal(rng, 2, 2) - .5) * wobble
    return (y * period + bend) % 1.0


def furrows(rng):
    phase = rows(16, .9, rng)
    ridge = np.cos(phase * 2 * np.pi) * .5 + .5
    clods = fractal(rng, 24, 4)
    height = ridge * 1.0 + clods * .55
    light = shade(height, 9.0)
    tone = ramp(clods * .7 + ridge * .3, ["4d3b2a", "6e573d", "8a7152"])
    weeds = np.clip((fractal(rng, 16, 4) - .62) * 4, 0, 1)[..., None]
    tone = tone * (1 - weeds * .6) + hexrgb("5f6b34") * weeds * .6
    return tone * (.55 + .6 * light[..., None])


def wheat(rng):
    phase = rows(22, .5, rng)
    streak = fractal(rng, 6, 3)
    ears = fractal(rng, 64, 3)
    height = np.cos(phase * 2 * np.pi) * .25 + ears * .9
    light = shade(height, 6.0)
    tone = ramp(streak * .6 + ears * .4, ["a2843f", "c4a453", "dcc173"])
    gap = np.clip((np.cos(phase * 2 * np.pi) - .82) * 6, 0, 1)[..., None]
    tone = tone * (1 - gap * .45) + hexrgb("6b5a3a") * gap * .45
    return tone * (.6 + .55 * light[..., None])


def stubble(rng):
    phase = rows(28, .6, rng)
    straw = fractal(rng, 48, 3)
    height = np.cos(phase * 2 * np.pi) * .3 + straw * .5
    light = shade(height, 5.0)
    tone = ramp(straw * .7 + fractal(rng, 4, 3) * .3, ["8c7a52", "b19d6a", "c8b483"])
    soil = np.clip((fractal(rng, 10, 4) - .58) * 3, 0, 1)[..., None]
    tone = tone * (1 - soil * .5) + hexrgb("6a5640") * soil * .5
    return tone * (.62 + .5 * light[..., None])


def greens(rng):
    phase = rows(12, .7, rng)
    x = np.arange(SIZE)[None, :] / SIZE
    plant = np.cos(phase * 2 * np.pi) * .5 + .5
    heads = np.cos(x * 2 * np.pi * 48 + fractal(rng, 8, 2) * 3) * .5 + .5
    leaves = np.clip(plant * heads * 1.6 - .25 + fractal(rng, 40, 3) * .35, 0, 1)
    light = shade(leaves, 8.0)
    soil = ramp(fractal(rng, 30, 3), ["4f3e2d", "6a5440"])
    crop = ramp(fractal(rng, 12, 3), ["3f5a2c", "5d7a36", "7d9446"])
    mix = np.clip(leaves * 1.6 - .2, 0, 1)[..., None]
    return (soil * (1 - mix) + crop * mix) * (.55 + .6 * light[..., None])


def pasture(rng):
    blades = fractal(rng, 80, 3)
    broad = fractal(rng, 4, 4)
    clover = np.clip((fractal(rng, 20, 3) - .6) * 4, 0, 1)
    height = blades * .8 + broad * .3
    light = shade(height, 5.0)
    tone = ramp(broad * .55 + blades * .45, ["4f6a2c", "6b8638", "8c9a48"])
    tone = tone * (1 - clover[..., None] * .3) + hexrgb("8a9d55") * clover[..., None] * .3
    flowers = (fractal(rng, 128, 1) > .86) & (broad > .55)
    tone[flowers] = tone[flowers] * .4 + hexrgb("e6dcb4") * .6
    return tone * (.62 + .5 * light[..., None])


def fallow(rng):
    weeds = fractal(rng, 40, 4)
    patches = fractal(rng, 5, 4)
    height = weeds * .9
    light = shade(height, 6.0)
    grass = ramp(weeds, ["5b6630", "7d8240", "9a9452"])
    soil = ramp(weeds, ["5c4a36", "776049"])
    bare = np.clip((patches - .52) * 3.5, 0, 1)[..., None]
    return (grass * (1 - bare) + soil * bare) * (.6 + .55 * light[..., None])


def ash(rng):
    """Burnt ground for the scorched scenes: soot, cinders and grey ash."""
    soot = fractal(rng, 6, 5)
    grit = fractal(rng, 70, 3)
    light = shade(grit * .6 + soot * .4, 5.0)
    tone = ramp(soot * .7 + grit * .3, ["24201d", "3d3631", "6b625a"])
    embers = np.clip((fractal(rng, 50, 2) - .8) * 6, 0, 1)[..., None]
    tone = tone * (1 - embers * .5) + hexrgb("8a4a2a") * embers * .5
    return tone * (.6 + .5 * light[..., None])


def marsh(rng):
    """Boggy grass with standing water for the marsh scenes."""
    tufts = fractal(rng, 48, 3)
    pools = fractal(rng, 4, 4)
    light = shade(tufts, 6.0)
    grass = ramp(tufts, ["3f4f2a", "5b6a34", "7a7c44"])
    water = ramp(fractal(rng, 8, 3), ["2f3e3a", "45574f"])
    wet = np.clip((pools - .56) * 5, 0, 1)[..., None]
    rgb = grass * (.6 + .5 * light[..., None])
    return rgb * (1 - wet) + water * wet


def snow(rng):
    drift = fractal(rng, 5, 5)
    grit = fractal(rng, 60, 3)
    light = shade(drift * .7 + grit * .2, 4.0)
    tone = ramp(drift * .6 + grit * .4, ["b9c0c4", "d9dee0", "eef1f2"])
    grass = np.clip((fractal(rng, 30, 3) - .66) * 4, 0, 1)[..., None]
    tone = tone * (1 - grass * .5) + hexrgb("6b7258") * grass * .5
    return tone * (.75 + .3 * light[..., None])


TILES = {
    "furrows": furrows, "wheat": wheat, "stubble": stubble, "greens": greens,
    "pasture": pasture, "fallow": fallow, "ash": ash, "marsh": marsh, "snow": snow,
}


def main():
    # One 3 x 3 atlas in this order (CountrysideLayout.CROPS): the ground shader has a
    # limited number of texture units.
    atlas = np.zeros((SIZE * 3, SIZE * 3, 3))
    for index, (name, paint) in enumerate(TILES.items()):
        tile = paint(np.random.default_rng(31 + index))
        row, column = divmod(index, 3)
        atlas[row * SIZE:(row + 1) * SIZE, column * SIZE:(column + 1) * SIZE] = tile
    save("crops", atlas)


if __name__ == "__main__":
    main()
