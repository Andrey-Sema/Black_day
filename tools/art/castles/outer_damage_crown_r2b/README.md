# Crown R2b N/S gate deck + west support bank contract

Separate source namespace: tools/art/castles/outer_damage_crown_r2b/.
Use the original Crown R2 package/recipes and original frozen canonical
Crown sources exactly as documented in outer_damage_crown_r2/README.md.
No changes to simulation, native, bin, data, save format, render background,
terrain, turf, long shadow, WALK_LIFT, other castles or independent E/W pairs.

The approved R2 files remain the independently generated reference. The
following changes are intentionally localized.

1. Physical Crown N/S gate-deck cavities: the old heavy deformation still
   left a solid grey rectangular mortar backing and flagstone bed behind
   the arch. Both genuine slabs now have an annular broken opening, deep
   recessed liner and individually anchored limestone fragments.
2. West physical support already exists in the R2 color atlas. Correct only
   the corresponding cutaway depth contract: support is provided by the
   true physical bank raycast instead of the obsolete transparent-free
   virgin wall. Do not paint or re-render the actor to "correct" the mask.
3. The original 96 E/W passage checks, 70,920 live seam samples, 120,725
   actual gate actor owner pixels and original two nested live losses
   must remain exact. The two independent E/W pairs on each side,
   including the specialist's complete gate deck envelopes, are byte
   untouched in N/S source output. Independent E/W gate specialist
   combines his patch later, not in the N/S pack.

## Reproduction

The pristine canonical renderer path is CANON. SRC points to its assets
art/fortress/keeps directory with original Crown intact and zero WebPs.
R2 is the original Crown R2 work folder (crown_1.json, crown_2.json,
west_support_native_L8.png, export/, proof). R1 contains original
corner_only_L8.png. OWN is the exact published 120,725-pixel packed
castle_1_gate_owned.png alpha. GATE_META is original four gate JSON.
The original Crown R2 recipe directory is CROWN2. The common pack/QA
helpers from outer_damage_star_walls and CANON must be on PYTHONPATH.
Set ROOT to checkout and W to empty writable scratch folder.

    T="$ROOT/tools/art/castles/outer_damage_crown_r2b"
    export PYTHONPATH="$ROOT/tools/art/castles/outer_damage_star_walls:$CANON:$PYTHONPATH"
    mkdir -p "$W/initial" "$W/north-refined"
    python3 "$T/fix_crown_support_cut.py" --source "$SRC" --r2 "$R2" \
      --support "$R2/west_support_native_L8.png" --out "$W/support-cut"

The support fix verifies the exact pinned prior three Crown R2 masks and
the actual native support alpha, independently regenerating the three
expected corrected PNGs. It does not modify the input and explicitly
proves only selected owner support 0→255. The one-line source patch
crown_r2_support_cut_contract.patch fixes the corresponding subsequent
production generation directly in the R2 pack's final support rule.
Do not apply it to a frozen input or mutate the prior review archive.

The initial genuine sparse scene includes only the original N/S gate
groups and their four near static towers with original canonical
indices, seed, material and camera. The original R2 authoring deformation
is shared; old/new are independently raycast with four rays per texel.
The original two high body/bed cap surfaces are actually cut and their
remaining support and dark liner are physical mesh volumes, never a
painted outline. The optional northern refinement keeps the same location
and depth and improves the irregular surface/anchored stone detail.

    blender -b -t 3 --python-exit-code 1 -P "$T/bake_crown_ns_r2b.py" -- \
      "--source=$CANON/bake.py" "--plan=$R2/crown_2.json" --density=1.5 --samples=12 \
      "--r2-recipes=$CROWN2" "--out=$W/initial"
    blender -b -t 3 --python-exit-code 1 -P "$T/bake_crown_ns_r2b.py" -- \
      "--source=$CANON/bake.py" "--plan=$R2/crown_2.json" --density=1.5 --samples=12 \
      "--r2-recipes=$CROWN2" --refine-north=1 --ns-target=north "--out=$W/north-refined"
    python3 "$T/merge_crown_ns_refinement.py" --initial "$W/initial" \
      --north "$W/north-refined" --out "$W/refined-input"

Pack the initial reference and final refined input separately to prove
that south is untouched by the northern refinement. Do not apply the
next artist's E/W heavy patch until the wall QA compares the five source
textures; changes from different isolated gate envelopes are disjoint.

    for S in initial refined-input; do
      python3 "$T/pack_crown_ns_r2b.py" --source "$SRC" --r2 "$R2/export" \
        --work "$W/$S" --gate-owner "$OWN" --corner "$R1/corner_only_L8.png" \
        --gate-meta "$GATE_META" --mask-dir "$W/support-cut" --out "$W/$S/export"
    done
    ln -s "$R2/crown_1.json" "$W/refined-input/crown_1.json"
    ln -s "$R2/crown_2.json" "$W/refined-input/crown_2.json"
    python3 "$CROWN2/outer_crown_r2_qa.py" "$SRC" "$W/refined-input" \
      "$W/refined-input/export" "$OWN" --castle 1 --recipes "$CANON"
    python3 "$T/audit_crown_ns_r2b.py" --source "$SRC" --r2 "$R2/export" \
      --final "$W/refined-input/export" --gate-owner "$OWN" \
      --corner "$R1/corner_only_L8.png" --gate-meta "$GATE_META" \
      --support-cut "$W/support-cut" --r2-qa "$R2/crown-qa.json" \
      --r2b-qa "$W/refined-input/crown-qa.json" \
      --first-candidate "$W/initial/export" --output "$W/NS_DELTA_QA.json"
    python3 "$T/review_crown_ns_r2b.py" --source "$SRC" --old "$R2/export" \
      --new "$W/refined-input/export" --out "$W/review"

All projection sheets clearly state they are source texture samples,
not actual screenshots. The real gameplay/GL acceptance remains a
separate production capture and user review.

## Integration

For zero gate banks use crown_west_bank.py alongside the original
Crown R2 physical footing source (CROWN2 import path). It adds the same
canonical isolated large flank, only its attached ivy, and the existing
physical footing. Resolve its owned corrected cutaway 255 via bank rays.
Never use the old expanded new wall plan instead of the original R1
zero bank plan; only add the specialist's independently proven new
physical support geometry. N/S cavity does not affect E/W ray envelope
or three corrected masks and needs no new pair actor state. Keep
castle_1_light.png byte-identical to reviewed R2. The other source
assets retain exact alpha; selection/repair remains old logic.
