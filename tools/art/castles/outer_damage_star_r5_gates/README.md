# Salt Road / Star R5: physical gate deck and grounded mixed boundaries

This is a **source recipe**, not a second game asset set. Only castle 2 is
changed. It uses the original project's Blender scene, actual four-subray
depth, existing accepted 64 actor sprites and immutable wall registration.
The current game capture has not been rendered under GL in the cloud. The
PNG evidence under `docs/art/outer_damage/` is explicitly technical sprite
projection and must not be described as gameplay screenshots.

## Rebuild from the repository

Install Blender 4.3.2, Python 3 with Pillow/NumPy/SciPy and the DejaVu Sans
font used by the review scripts. `REPO` is the checkout containing this PR's
source recipes; `ORIGINAL` is the exact canonical 7812122 checkout from the
previous [Star wall source recipe](../outer_damage_star_walls/README.md).
Prepare original R2 and R3 work folders from that recipe, then the exact
R4 production with the [prior gate recipe](../outer_damage_star/README.md):

```sh
CANON="$REPO/tools/art/castles"
bash "$CANON/outer_damage_star/rebuild_star_gate_packet.sh" \
    "$ORIGINAL" "$R2" "$R3" "$R4_GATES"
```

The R4 gate work folder contains `initial-raw/` and `production/`; R5
keeps the exact actor/depth/intact/light caches. Build R5 walls, native cuts,
endcaps, grounded West support and garden rim using the separate
[R5 wall recipe](../outer_damage_star_r5_walls/README.md). Set `R5_WALLS` to
that final export (light and unpatched heavy PNG, three zero WebP and three
cutaway + three garden L8 masks). `SUPPORT_L8` is the genuine projected
`west_support_native_L8.png` from the R5 support recipe; `ENDCAP_PLAN` is the
generated `star-r5-endcaps-plan.json`. These generated inputs are pinned by
`rim-final-r5-wall-inputs.sha256.json`, `star-r5-actor-cache-proof.json`,
`preflight_star_r5.py` and the actual static source provenance JSON. A
mismatched input is an error, not permission to silently rebake previous
actors or reuse the wrong depth mask.

```sh
bash "$CANON/outer_damage_star_r5_gates/rebuild_star_r5_gate_packet.sh" \
  "$ORIGINAL" "$R2" "$R3" "$R4_GATES" "$R5_WALLS" \
  "$SUPPORT_L8" "$ENDCAP_PLAN" "$WORK/star-r5-gates"
```

The driver writes only the named work folder. It makes four serial actual
Blender heavy gate scenes (each complete depth comparison and full 150×171
deck crop) using unedited whole-object geometry; partial polygon culling
was rejected after a real depth mismatch. It then makes the three actual
even/odd/all scenes with new grounded bank/footing/endcap/garden mesh sets.
There are twelve actual zero-source layers, not repeated approximations.
The actual full front9 reference is the compact 16.5 KiB NPZ in `receipts/`;
the exact comparison had 25,650/25,650 texels and depth difference zero.
All other raw images and depth caches are reproducibly generated work,
not GitHub game assets. Do not run two large Blender scenes concurrently.

Once actual raw output exists, `PACK_ONLY=1` runs the same preflight and
full deterministic packing/verification without invoking Blender. The
driver preserves intermediate normal, golden and repeat assets and selects
`publish/` only after both the original and corrected regression tests.
`production.sha256` pins its four exact outputs. Repeating the pack on the
identical raw data yields identical bytes (verified); independent Blender
rerenders on different hardware are not promised byte-identical and the
preflight/receipts intentionally fail on disagreement.

## Technical result and boundary contract

* 13,825 physically proven native heavy RGB edits. Every changed pixel has
  actual positive ray coverage; original alpha and accepted owner pixels
  remain exact. Real gate deck cavity at all four paired-gate footprints.
* The previous arbitrary 4,500-pixel provisional cap was rejected for one
  physical footprint with 4,623 changed pixels; it was replaced by a proven
  projected-ray footprint bound, not a looser geometric/depth requirement.
* 9,985,248 actual actor visibility texels re-derived exactly; 23,589 old
  physically unsupported inherited pixels removed only when no selected ray
  or new bank/footing/garden occupies them. 18,659 real support and 58 garden
  pixels retained; no previously supported pixels lost. Four genuine AA
  texels at the mixed western boundary are **restored** from Cycles RGBA,
  not erased. Old exact known strip count 21 → normal R5 17 → source split
  4 → corrected final 0.
* 240 mixed cases across all four gate pairs, 160 true splits. No physically
  supported loss, unchanged isolated and upper slices. Generic 86 component
  screening flags in 120 west cases include actual low detached stones;
  the exact reproduced unsupported strip is separately verified as zero.
* All 64 actor source cells untouched (original atlas SHA pinned). Total
  Star additional upper VRAM bound 40.386 MiB (RGBA8 worst-case, not a GPU
  measurement), not additional actor colour variants. Three zero variants
  replace their existing resources.

The JSON metadata `zero_end_contract: previous_tall_next_low` opts this
explicitly validated layered art set into independent upper/lower wall
source selection. The code is confined to `src/view/art/castle_art.gd` and
`src/view/art/castle_gate_pair_art.gd`. Only a ruined E/W block with actual
standing previous module and ruined next module splits. Run boundary null
previous, isolated ruins, N/S and unmarked legacy castles preserve existing
behavior. The refactor keeps CastleArt below the lint line limit (593),
moves pure geometry and draw partition callbacks into GatePairArt, and
retains the public rectangle remainder helper's semantics. No simulation,
native, saves, version, shadow/terrain or `WALK_LIFT` changes are needed.

Final Godot 4.7.2 headless tests on the 0.37.3 stage: directional 2, outer
castle damage 5, structure 9, corner 11 = 27/27. Full `tools/lint.sh --jobs=2`
reports all 1,090 Godot files clean. `final-renderer.sha256` identifies the
exact two art files and new regression test.
