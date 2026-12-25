# Erenwald rondashier: climb shield repair — follow-up to approved Wave 1

Scope is only the off-hand shield in the climb row. Original source SHA256
f9c0baf4cbdd91a069d23bc79be5178bc697239ef46b79e4c806da79aa5a19e2.
The original orbit of the shield was independent of the back. This fixture
places its original round shell and handle relative to the spine, using a
separate folded leather tab that extends only on the climb Action and remains
physically joined to the brigandine and handle. No body or weapon substitution,
no game state change, no new visual effects. Ground carry and attacks unchanged.

Editable corrected scene: scenes/rondashier-erenwald.blend. Includes original
procedural materials, all original detached Actions, and the exact six
corrected shield transforms. New body-bone property toggles only the visible
carry tab. No external meshes or images; authored for Black Day.

## Reproduce

Blender 4.3.2 + Python 3 with Pillow and NumPy, old accepted PNGs and source.
From this directory, substitute ORIGINAL_BLEND and ORIGINAL_TEXTURE_DIR with
the Wave 1 accepted files (the scripts verify old SHA256 receipts).

    blender -b -t 2 --python-exit-code 2 --python recipes/seat_shield.py -- bake scenes/rondashier-erenwald.blend ./rebuilt-raw
    python recipes/splice_seat.py ORIGINAL_TEXTURE_DIR ./rebuilt-raw ./rebuilt-png proof/original-png-sha256.json
    (cd ./rebuilt-png && sha256sum -c ../proof/runtime-png-sha256.txt)

To reproduce the corrected scene from the approved original:

    blender -b -t 2 --python-exit-code 2 --python recipes/seat_shield.py -- patch ORIGINAL_BLEND ./recreated.blend
    blender -b -t 2 --python-exit-code 2 --python recipes/verify_seat.py -- ORIGINAL_BLEND ./recreated.blend ./geometry-proof.json

The .blend binary may include incidental save metadata. Raster verification is
by exact decoded RGBA and canonical packed PNG SHA. The patch changes only
12 climb frames in color + matching masks (24 cells). 264/288 total
color/mask cells have identical bytes; eight whole PNG files are untouched.
All 54 source poses were compared: 912 exact unchanged matrices,
only six prop.L climb matrices changed, all other bones exactly identical.
The carry tab is hidden for every non-climb pose. Real mesh intersections
and nearest surface distances in all 6 corrected phases:
handle→tab maximum nearest distance 0.570 mm (20 triangle pairs);
tab→armor maximum 0.124 mm (36 triangle pairs).
The round outer shell/lining remain behind the armor, not intersecting it.
The previous floating handle gap is gone via genuine support.
Two independently executed twelve-frame bakes produced identical 24 raw
RGBA rasters and 12/12 exact canonical PNGs. Validation and isolated Godot
4.7.2 texture import 12/12 pass. No real-time renderer/FPS claim.
