"""The painter's finish of a baked sheet, after the render (numpy + Pillow, outside Blender).

grade(): a gentle S-curve on value around the sprite's own median and a little more colour,
so sunlit planes and the shade under the eaves part like brushed tone instead of the even
lightness of a render. Keeps alpha; works on straight colour.

Tried and rejected in the pilot (docs/art/BLENDER_FRAMEWORK.md): a Kuwahara "brush" filter.
At radius 2 of a 4 px-per-world-px bake it already smears joints and frames; the ink line and
the per-piece tone give the painted look without losing construction.
"""
import numpy as np

LUMA = np.array([.2126, .7152, .0722], dtype=np.float32)


def grade(rgba, contrast=1.35, saturation=1.15):
    rgb, alpha = rgba[..., :3], rgba[..., 3:4]
    solid = alpha[..., 0] > .9
    lum = rgb @ LUMA
    mid = float(np.median(lum[solid])) if solid.any() else .45
    shaped = np.clip(mid + (lum - mid) * contrast, 0, 1)
    out = rgb * (shaped / np.maximum(lum, 1e-4))[..., None]
    grey = (out @ LUMA)[..., None]
    out = grey + (out - grey) * saturation
    return np.dstack([np.clip(out, 0, 1), alpha])


def load(path):
    """RGBA floats 0..1 (sRGB values), rows top-down; Pillow, or bpy inside Blender."""
    try:
        from PIL import Image
    except ImportError:
        import bpy
        image = bpy.data.images.load(str(path))
        w, h = image.size
        a = np.array(image.pixels[:], dtype=np.float32).reshape(h, w, 4)[::-1].copy()
        bpy.data.images.remove(image)
        return a
    return np.asarray(Image.open(path).convert("RGBA"), dtype=np.float32) / 255.0


def save(rgba, path):
    rgba = np.clip(rgba, 0, 1)
    try:
        from PIL import Image
    except ImportError:
        import bpy
        h, w = rgba.shape[:2]
        image = bpy.data.images.new("graded", w, h, alpha=True)
        image.pixels.foreach_set(rgba[::-1].astype(np.float32).ravel())
        image.filepath_raw = str(path)
        image.file_format = 'PNG'
        image.save()
        bpy.data.images.remove(image)
        return
    Image.fromarray((rgba * 255 + .5).astype(np.uint8), "RGBA").save(path)


def finish(path_in, path_out, cell=None, contrast=1.35, saturation=1.15):
    """Grades every cell of a sheet on its own median (`cell` = (w, h) in image px), or the
    whole image."""
    a = load(path_in)
    if cell is None:
        a = grade(a, contrast, saturation)
    else:
        w, h = cell
        for y in range(0, a.shape[0], h):
            for x in range(0, a.shape[1], w):
                a[y:y + h, x:x + w] = grade(a[y:y + h, x:x + w], contrast, saturation)
    save(a, path_out)
