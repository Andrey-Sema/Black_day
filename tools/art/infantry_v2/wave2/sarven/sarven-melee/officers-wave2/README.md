# Black Day — three Sarven senior-infantry variants

Roles: `swordmaster`, `drill_captain`, `war_captain`. Their effects on the
simulation and roster are unchanged; this is optional renderer artwork.
The craft/supply style derives from narrative BD-C122/453/559 (art
interpretations, not new uniform canon). Shared human rig is fixed at
wave-1 vR4, with separate left/right arm, thigh, shin, head, palm, fingers
and equipment sockets. No third-party models, images, HDRIs or add-ons.
The procedural sources and Blender scenes are original Black Day, project
property. Baseline editor main 0a66375b. See BRIEF.md.

- Swordmaster: narrower estoc, swept quillons, crested iron sallet,
  made-to-fit diagonal half-cloak with freely articulated limbs.
- Drill captain: natural gold officer sash visibly continuous over the
  back and chest, felt hat with offside feather, braided sabre grip.
- War captain: enclosed armored visor, blackened shallow breastplate,
  heavy fauld, real broad axe rotated around its separated haft. Neutral
  carrying pose exposes its silhouette in the side camera without
  covering the face. On the ladder all three stow their weapons while
  gripping real rungs with separate hands.

For a runtime atlas rebake from this directory:
```sh
role=swordmaster
out=${TMPDIR:-/tmp}/black-day-sarven-officers
blender -b -t 2 --python-exit-code 1 --python bake_officers.py -- "$role" \
  --mode full --samples 24 --out "$out/raw"
python3 ../assemble_union.py "$out/raw/$role" "$out/factions/sarven" --variants
blender -b -t 2 --python-exit-code 1 --python bake_officers.py -- "$role" \
  --mode source --out "$out/source"
```

Sibling layout: `../union_kit.py`, `../assemble_union.py`,
`../../rig/infantry_rig.py` (shared source). No absolute cloud path. For
the atlas packer use Python3 with NumPy and Pillow. Keep officer scripts
separate from the accepted first five; no edits to those images are
required. New Blender versions can change the rendered appearance.
Blender 4.3.2 Cycles CPU, 24 samples, 2x supersampling, transparent PNG
and honest paired RG alpha mask with B=0. See source QA. Army code
and animated runtime are maintained and tested separately by integration.

Reconstruction needs Blender 4.3.2 with no additional assets or plug-ins.
Its editable mesh and independently named armature Actions are in the
`.blend`. The full raster baker samples actual equipped/stowed material
visibility and each directional camera from the same articulated rig.
When viewing a detached `climb` Action in the Blender editor, turn off
`Original blade blank outline` to see the stowed sword, or run the frame
baker, which sets visibility automatically.

Strict source checks from this folder:
```sh
blender -b -t 1 --python-exit-code 1 --python check_officers_bounds.py -- "$out/camera-bounds.json"
blender -b -t 1 --python-exit-code 1 --python check_officers_kinematics.py -- "$out/kinematics.json"
python3 review_officers_exact.py "$out/factions/sarven" "$out/review"
```

The second attack fits the existing separate 1152×144 RGBA/semantic-mask
strip in each view. The main side/front/back atlases are 1152×1008 each,
including standard side-only death, frontline/backline climb and hit.
Only designed wool and textile trim contribute to the team mask. The
game does not load the 3D models; renderer residency and actual game
capture have to be measured by the integration task.

## R8 revisions of exact swordmaster and war captain

The final source recipe for swordmaster now uses
`sword-r8/sword_r8_bake.py`; war captain uses
`war-r8/war_r8_bake.py`. Both import frozen common R7 source. For full
reconstruction of either corrected appearance, from this directory:

```sh
role=swordmaster # or war_captain
recipe=sword-r8/sword_r8_bake.py # or war-r8/war_r8_bake.py
out=${TMPDIR:-/tmp}/black-day-sarven-r8
blender -b -t 2 --python-exit-code 1 --python "$recipe" -- "$role" \
  --mode full --samples 24 --out "$out/raw"
python3 ../assemble_union.py "$out/raw/$role" "$out/factions/sarven" --variants
blender -b -t 2 --python-exit-code 1 --python "$recipe" -- "$role" \
  --mode source --out "$out/source"
```

R8 swordmaster: brighter, physically consistent steel materials and common
neutral / ready actual hilt roll and guard. The R7 source movement of walk,
attack1/attack2, hit, climb and death remains exact across those frames.
R8 war captain: independently weighted visible cloth lower skirt beneath
existing rear and side forged metal lames, all weapon/body motion unchanged.
Both revisions retain all standard geometry and no gameplay code changes.
Drill captain accepted R7 source and exact assets remain untouched.
