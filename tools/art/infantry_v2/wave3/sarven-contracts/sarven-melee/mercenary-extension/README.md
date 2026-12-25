# Sarven mercenary R5 actual ladder retention

Independent source inspection of the submitted R3/R4 .blend found actual floating long props above rear sling despite correct palms and rendered poses: Landsknecht 197.64–198.95 mm, Gallowglass 141.23–154.87 mm (fixtures retained). R5 solves only these two proposed appearances, not combat or simulation.

New original modeled permanent leather retaining keeper with actual contiguous tabs and bearing patch connected to existing diagonal rear harness; no invisible attachment or sprite paint. Actual prop is carried in the spine's local frame. Lands long-sword hilt upward and blade down along the body harness (guard visibly retained); Gallowglass pole crosses the sleeve at center with a visibly drawn leather keeper. Both arms keep previous ladder hand poses. All 54 action frames/other bone matrices remain bit-unchanged in each source. Because keeper is permanent visible geometry, all cells of these two roles are regenerated for honest source fidelity. Prior source/runtime remain unmodified. No other role is rewritten.

## Reproduce

Blender 4.3.2 and Python3 Pillow/NumPy, from mercenary-extension folder:
```
out=${TMPDIR:-/tmp}/black-day-sarven-stow-r5
for role in gallowglass landsknecht; do
  blender -b -t 2 --python-exit-code 1 --python stow-r5/stow_r5_bake.py -- "$role" --mode full --out "$out/raw"
  python3 ../assemble_union.py "$out/raw/$role" "$out/factions/sarven" --variants
  blender -b -t 2 --python-exit-code 1 --python stow-r5/stow_r5_bake.py -- "$role" --mode source --out "$out/source"
done
blender -b -t 1 --python-exit-code 1 --python stow-r5/check_bounds_r5.py -- bounds "$out/bounds.json"
blender -b -t 1 --python-exit-code 1 --python stow-r5/check_bounds_r5.py -- kinematics "$out/kinematics.json"
```
Keep the relative `g-r4` recipe, base `bake_mercenaries.py`, `mercenary_kits.py`, `../union_kit.py` and `../../rig` modules. Proof receipts include actual frozen source SHA, old-to-new pose comparison, exact geometric sleeve/tabs/old sling contact, six-phase physical reach, bounds, raster differences and independent strict atlas audit. All modeled mesh/materials are original; no downloaded textures. These are art proofs, not simulation FPS.
