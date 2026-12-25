# Sarven shield and spear ladder retention — follow-up candidate

Original Black Day art; no new gameplay, canon or external assets.
The exact #386 Sarven Spearman and Rondashier Blender sources were found to have detached visible stowed props during climbing; their spear/round shield respectively were separated from the entire actor mesh by more than 26.6/157.5 mm in all six frames. This small visual follow-up corrects them only. No old PR/source/runtime bytes were changed.

Original rear diagonal leather harness remains. A modeled permanent padded retaining sleeve, two sewn connecting tabs and bearing patch are physically connected to that harness. Props carry only during climbing, in the existing torso pose space. Shield stows at its true modeled hand grip; sword and sheath retain their original poses. Spear stows at original local wrapped shaft piece. All 54 authored source frame matrices except the one stowed prop during climb are numerically identical to published originals. The added leather keeper is permanent visible equipment; slight changes to ground pixels are from that fixture, not pose edits.

## Rebuild: Blender 4.3.2 CPU/Cycles, Python Pillow/NumPy

```sh
out=${TMPDIR:-/tmp}/black-day-sarven-stow-followup
for role in spearman rondashier; do
  blender -b -t 2 --python-exit-code 1 --python correct_stow.py -- "$role" --mode full --out "$out/raw"
  python3 legacy/sarven-melee/assemble_union.py "$out/raw/$role" "$out/factions/sarven" --variants
  blender -b -t 2 --python-exit-code 1 --python correct_stow.py -- "$role" --mode source --out "$out/editable"
done
```

24 RGBA atlases/masks; nominal logical cell 192x144; original pivot (64,121). Masks retain original semantic channels, alpha equals source alpha and B=0. Receipts for actual source/packed files, evaluated Blender meshes, 54 action comparisons and all 288 cells included. No real screenshots: reviewed comparisons are composites, not gameplay; production coordinator owns visual approval and engine CI. Do not merge or edit old PRs.
