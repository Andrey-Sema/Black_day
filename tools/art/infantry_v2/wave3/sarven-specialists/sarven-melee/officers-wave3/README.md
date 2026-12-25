# Sarven Union — specialist infantry original art

Pinned roster and visual authority main `0a66375b92968a176e61ae65e3874b61fa92aa1e`.
Three appearances: shield captain, routier and saboteur. Asymmetrical
cloth, civic craft and worn military kit anchor variants to the shared
Sarven visual language of Black Day. No narrative canon, stats, gear
bonuses, simulation, native or renderer files are changed by this artist.

- `shield_captain`: elongated convex angular shield, physically modeled
  board, central forged rib, canvas facing and real left hand grip; separate
  sword. Segmented shoulder armor, peened brigandine and flared helmet.
- `routier`: visible mercenary's used curved broad sword, dented kettle
  helmet, worn patched gambeson and purse. Existing catalog stand-in
  `militia` was read, not used as sprite source. Brief
  `docs/tasks/ART_TOWN_AND_MERCENARIES.md` §3.
- `saboteur`: short symbolic hatchet with independent grip, sewn dark
  hood and lower-face veil, diagonal scarf over waxed cloak, nonfunctional
  decorative pockets and cloth ankle wrap.

Same shared human source contract as prior five and senior officers.
Body parts, pelvis, independent hands, elbows/forearms, footwear and
separate gear meshes share one rig; physically correct fore/side/rear
pose with two attacks, fixed foot line in hit, ladder stowing with both
hands available. Material semantics, not image color extraction, give
team mask channels. No third-party assets or models.

## Reproduction

From this folder, Blender 4.3.2 CPU and Python 3 + Pillow/NumPy:

```sh
role=shield_captain # or routier or saboteur
out=${TMPDIR:-/tmp}/black-day-sarven-specialists
blender -b -t 2 --python-exit-code 1 --python bake_specialists.py -- "$role" \
  --mode full --samples 24 --out "$out/raw"
python3 ../assemble_union.py "$out/raw/$role" "$out/factions/sarven" --variants
blender -b -t 2 --python-exit-code 1 --python bake_specialists.py -- "$role" \
  --mode source --out "$out/source"
blender -b -t 1 --python-exit-code 1 --python check_specialists_bounds.py -- "$out/bounds.json"
blender -b -t 1 --python-exit-code 1 --python check_specialists_kinematics.py -- "$out/kinematics.json"
```

Layout: `../union_kit.py`, `../assemble_union.py` and `../../rig/`.
All 6×7 standard atlases in 192×144 cells (1152×1008) and six-frame
separate alternate rows (1152×144), R/G semantic mask same alpha B=0.
Use the actual packed sheet and clip tools for QA:
```sh
python3 ../atlas_review.py "$out/factions/sarven" "$out/evidence" "$role"
python3 ../crop_frames_for_qa.py "$out/factions/sarven" "$out/evidence" "$role"
python3 review_specialists_exact.py "$out/factions/sarven" "$out/evidence"
```
The final two sheet commands expecting all roles should run only after
all role atlases are present. Editable `.blend` has standard independent
Actions. When manually selecting the ladder Action, toggle the blade
blank off for shield captain/routier to preview the housed blade; the
full scripted raster baker applies that real visibility automatically.
No assertion of game FPS or actual Godot screenshot in the artwork QA.

The final saboteur uses `sab-r4/sab_r4_bake.py` instead of
`bake_specialists.py` (other two unchanged). R4 only adjusts the real
haft/wrist roll of alternate strike frames; full recipe reproduces it,
and accepted standard six atlas/mask PNGs are byte-identical to R3.

## Corrected latest artist candidates

Shield Captain R4: `shield-r4/shield_r4_bake.py` uses frozen R3 rig and
actual helmet plume fan/shoulder/collar additions. Saboteur R5:
`sab-r5/sab_r5_bake.py` uses the frozen R4 attack/hand hook and genuine
dark hood/cape, visible decorative canvas utility bag and wider curved
independent axe head. These two recipes replace the earlier candidates
for full rebake with the same CLI. Routier exact R3
`bake_specialists.py` remains unchanged. To check corrected source:
`check_latest_specialists.py -- bounds <json>` or `-- kinematics <json>`.
