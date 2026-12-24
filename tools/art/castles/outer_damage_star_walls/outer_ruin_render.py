"""Canonical castle rupture bake, using the same portable Cycles settings as the two live stages.

The distributed 4.3 LTS build lacks OpenImageDenoise, so explicitly bypass denoising
after the canonical light/camera call. This changes neither the geometry nor the sample
count; retain the genuine post-render castle contrast/saturation finish.
"""
import sys
from pathlib import Path

args = dict(a[2:].split("=", 1) for a in sys.argv if a.startswith("--") and "=" in a)
source = Path(args["source"]).resolve()
text = source.read_text()
needle = "stage.sheet.camera_and_light(stage.scene, samples=stage.samples)"
if text.count(needle) != 1:
    raise RuntimeError("Canonical castle camera entry point has changed")
run = text.replace(needle, needle + "\nstage.scene.cycles.use_denoising = False")
exec(compile(run, str(source), "exec"), {"__file__": str(source), "__name__": "__main__"})
