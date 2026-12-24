# Black Day — editable Sarven infantry, wave 1

Five Sarven Union appearances: swordsman, spearman, pikeman, rondashier,
militia. Black Day original procedural production; project property. All
mesh shapes, texture nodes, material wear, hand and weapon pivots are
authored in Blender. No external image maps, HDRI, linked libraries,
add-ons, external models, downloads or user machine paths are required.
The existing narrative inputs were read from main 0a66375b; these are
artist interpretations, not new canonical costume rules.

The five .blend files expose the current armature, true separate weapon,
shape collections, per-pose editable Actions, and neutral team shades.
They are exact source copies and not the input to the scripted Blender
rebake: the Python sources are authoritative reproducible recipes. Do not
rebake with a different Blender version and assume bytes match. Blender
4.3.2 CPU/Cycles (no OpenImageDenoise) and Python with NumPy/Pillow were
used. Blender itself must include NumPy for the geometry-envelope check.

Run from this directory, with the `rig/` directory next to this directory:
```sh
# Change only the role argument for another appearance.
role=swordsman
out=${TMPDIR:-/tmp}/black-day-sarven-wave1
mkdir -p "$out"
blender -b -t 2 --python-exit-code 1 --python bake_union.py -- "$role" \
  --mode atlas --samples 24 --scale 2 --variants --output "$out/frames"
python3 assemble_union.py "$out/frames/$role" "$out/packed/sarven" --variants
blender -b -t 2 --python-exit-code 1 --python bake_union.py -- "$role" \
  --mode source --variants --output "$out/editable"
blender -b -t 1 --python-exit-code 1 --python check_camera_bounds.py -- "$out/camera-bounds.json"
blender -b -t 1 --python-exit-code 1 --python check_kinematics.py -- "$out/kinematic.json"
```

Use a fresh output directory when testing art revisions. The baker resumes a
folder by skipping existing beauty+mask pairs. Do not re-use raw frames
from a different source revision. Raw Blender PNG metadata contains wall
clock/date and render time; when downsampled and packed, only decoded
pixels are used. Packed atlases are deterministic. The source version
compared 2 fresh runs of the swordsman's rear alternate-contact frame and
got identical RGBA and canonical PNG hashes, recorded in `receipts/`.

Normal three direction atlases are 1152 × 1008, alternate attack strips
1152 × 144. Pixel pivot is (64,121) nominal, real orthographic sole biases
are fixed in shared rig. Cycles samples 24, supersample 2, packed atlas
straight RGBA. The script copies actual beauty alpha to paired R/G team
mask and zeros B; atlas coordinate strip format remains unchanged.
Legacy source/gameplay are not edited. Complete final at offline QA time:
60 PNGs, 720 packed frames, 630 camera-envelope checks, 240 actual
kinematic checks; no out-of-bounds vertices or loose grip in that audit.
The 52.3%-thresholded back area on the pikeman is actual quilt coat, not
iron tinted to make a score. Root owns in-game verification and release.

Verify the five exact Blender sources and frozen scripts by running
`sha256sum -c sarven-melee/receipts/source-sha256.txt` from the parent
directory of this folder. The corresponding game-runtime atlas hashes
use repo-root asset paths in `receipts/runtime-sha256.txt`.
