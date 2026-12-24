# Star R5 outer-wall repair source

Scope: Salt Road (castle 2) only. Original registration, untouched gameplay
data and existing R4 gate/corner actors. The outputs from this recipe are
**source texture layers, not rendered game screenshots**. The parent PR has
a separate gate recipe and real game capture fixture.

## Dependencies and inputs

Use the project's own original castle renderer and the existing
`tools/art/castles/outer_damage_star_walls` recipes. Install their declared
Python dependencies and run the documented R2/R3 steps first in a separate
scratch folder. Keep the published R4 light, heavy, even, odd and all
inputs (the heavy input is the physically repaired R4 gate deck source,
not the earlier R3 heavy). The R4 gate-owner L8, original raw corner and
low-bank PNG, original three cutaway masks, canonical `keeps.json` and intact
WebP all remain unchanged. See the committed R4 source README/checksums for
their exact provenance. R5 does not need or duplicate a whole castle render.

In these examples, `REPO` points to checkout, `CANON` to
`$REPO/tools/art/castles`, `R4`/ `R3`/ `R2` to folders created by the
original R4/R3/R2 source recipes, `W` is a writable scratch working
directory, `SRC` is the original canonical `assets/art/fortress/keeps`,
`OWN` is the original packed gate owner L8, and `GATES` is the four
published gate world-rect JSON. No hardcoded scratch path is used by the
production scripts.

```sh
R="$CANON/outer_damage_star_r5_walls"
export PYTHONPATH="$CANON/outer_damage_star_walls:$CANON:$PYTHONPATH"
mkdir -p "$W"
python3 "$R/star_r5_endcap_plan.py" --recipes "$CANON" --out "$W/star-r5-endcaps-plan.json"
blender -b -t 3 --python-exit-code 1 -P "$R/bake_star_r5_endcaps.py" -- \
  "--source=$CANON/bake.py" "--plan=$R2/ruin_all.json" --density=1.5 --samples=12 \
  "--endcaps=$W/star-r5-endcaps-plan.json" "--out=$W"
blender -b -t 3 --python-exit-code 1 -P "$R/bake_star_r5_west_cavity.py" -- \
  "--source=$CANON/bake.py" "--plan=$R3/star_2.json" \
  "--plan1=$R3/star_1.json" "--plan2=$R3/star_2.json" \
  --density=1.5 --samples=12 "--out=$W"
blender -b -t 3 --python-exit-code 1 -P "$R/bake_star_r5_bottom.py" -- \
  "--source=$CANON/bake.py" "--plan=$R2/ruin_all.json" --density=1.5 --samples=12 \
  "--endcaps=$W/star-r5-endcaps-plan.json" "--out=$W"
```

The first command bakes both sparse low and isolated end faces: the isolated
sheet has genuine 3D broken faces adjacent to the known-standing earlier
module. All/adjacent breaches contain only grounded lateral teeth and rubble.
Each lower edge has independent low chipped stone meshes, never a high
floating sill. Particles and smoke are not baked. The W cavity renders have
203 and 286 small physical mesh shapes actually anchored to the R3 core; the
pack only touches already physically dark changed R4 wound pixels and keeps
every R4 live alpha and accepted E/N/S live sprite byte value.

For the grounded western bastion flank run the companion
`star_west_footing.py` and exact registration correction from its documented
source:
```sh
SUPPORT="$CANON/outer_damage_star_r5_support"
SUPWORK="$W/support"
blender -b -t 3 --python-exit-code 1 -P "$SUPPORT/star_west_footing.py" -- \
  "--source=$CANON/bake.py" "--plan=$R2/ruin_all.json" --density=1.5 \
  --samples=12 "--out=$SUPWORK"
```
For the tiny grounded west garden fringe use the separate garden source:

```sh
GD="$CANON/outer_damage_star_r5_garden"
GDWORK="$W/garden"
blender -b -t 3 --python-exit-code 1 -P "$GD/star_west_garden_rim.py" -- \
  "--source=$CANON/bake.py" "--plan=$R2/ruin_all.json" --density=1.5 \
  --samples=14 "--out=$GDWORK"
```

Its real 84×75 RGBA crop and registration JSON must exist. The pack introduces
only the odd/all owner k13 fringe before composing the grounded actor. No turf
is restored across the center lane; no actual gate/corner/flank pixel is
changed. The resulting west_garden_rim_{even,odd,all}_native_L8.png planes are exported
for the specialist's actual bank-depth pass. This is a local authored garden damage edge;
it does not diagnose or change a global field/terrain seam.

The actual Blender float border yields the documented 222×356 source, offset
−1,+1 in intended 222×357 crop; the same alignment is validated by native
actor pixel data, not resized. The isolated West-cavity crop likewise lacks
only one transparent upper row (314 instead of 315). The pack uses exact
actual registration and never scales these layers.

```sh
python3 "$R/pack_star_r5_walls.py" --source "$SRC" --work "$W" \
  --old-light "$R4/castle_2_light.png" --old-heavy "$R4/castle_2_heavy.png" \
  --old-ruins "$R4" --old-masks "$R2" --gate-owner "$OWN" --gate-meta "$GATES" \
  --corner "$R2/corner_only.png" --r3-plans "$R3" --lowbank "$R2/low_banks.png" \
  --support-dir "$SUPPORT" --support-work "$SUPWORK" \
  --rim-dir "$GD" --rim-work "$GDWORK" --pre-support "$W/pre-support" \
  --out "$W/export"
python3 "$R/audit_star_r5_walls.py" --source "$SRC" --old "$R4" \
  --old-heavy "$R4/castle_2_heavy.png" --final "$W/export" \
  --pre-support "$W/pre-support" --gate-mask "$OWN" \
  --support-mask "$SUPWORK/west_support_native_L8.png" --output "$W/wall-qa.json"
python3 "$R/review_star_r5_walls.py" --source "$SRC" --old "$R4" \
  --old-heavy "$R4/castle_2_heavy.png" --new "$W/export" --out "$W/review"
```

For the local garden delta audit, retain the pre-rim export from the same above
packer without the two rim options (or use the pinned, documented pre-rim
R5 baseline). It contains its own wall-qa.json. Then run the real delta
audit with the same R4 original gate owner and support alpha:

    python3 "$R/audit_star_r5_garden_delta.py" --source "$SRC" \
      --before "$W/pre_rim_export" --after "$W/export" \
      --gate-mask "$OWN" --support-mask "$SUPWORK/west_support_native_L8.png" \
      --gates "$GATES" --out "$W/export"

The prior full-image 96 width ratios must remain byte-identical in JSON.
Both live and even ruin/mask must retain their exact input hashes; odd/all
changes must be strictly inside the real selected native garden alpha.
Only actual non-actor pair background may acquire a few new low stones.

The gate specialist's separate **new R5 heavy physical deck patch** is
applied only after the above, using disjoint exact per-pixel change masks.
It also takes the three pinned assembled cutaway masks and rebuilt physical
bank mesh helpers. `add_endcaps(...,include_bottom=True)` by default includes
the new lower edge geometry. Inside a replaced wall, cutaway remains 255; its
true depth comes from real bank objects (original low banks, new end cap
meshes, grounded flank and footing and exact garden fringe for selected parity), never the invisible virgin wall.

The old all-E/W broad alpha threshold is **not** changed despite two
reported W14 failures from valid projected static geometry. Its preserved
prior metric includes physically neighboring roofs and the large grounded
cylinder. The standalone audit independently checks source before the new
support overlay, restored opacity solely within true support, and visible
inner lane, plus zero changes in accepted E/N/S live and exact gate and
module seam pixels. The true engine wall passage is independently verified
by `wall.passage_contains()`, not inferred from a source image.

The two R5 live 2560×1824 RGBA assets preserve the prior live-stage memory
cost: 35.625 MiB uncompressed RGBA8 total; the three reauthored zero variants
replace, not add, existing textures. The gate underlay/actor memory is
documented by its specialist separately. No claims about actual GPU runtime,
in-engine occlusion or solved terrain seam are made here without a real GL
capture.
