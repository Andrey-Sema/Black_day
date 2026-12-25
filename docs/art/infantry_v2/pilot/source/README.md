# Black Day infantry: Stage 1 anatomy proof

**Not production art, no artistic score or acceptance.** This is a narrow, unmerged comparison of three Erenwald units from one parameterized editable Blender rig. No source game art/runtime/ABI/save or remote branch was changed. It addresses the rejected narrow anatomy/hand attachment rig, but the existing painted sprites still have stronger value/cloth/face shape language.

## Exact deliverables
- `src/stylized_pilot.py` common model and distinct role profiles; imports `src/infantry_rig.py` and `src/infantry_body.py`. Geometry, materials, poses and decorative fictional prop meshes original.
- `editable/<role>/<role>.blend`, Blender 4.3.2; 19-bone rig, actual editable separated limb/gear meshes, one 25-frame timeline, markers IDLE/WALK/READY/ATTACK/HIT. All 75 saved evaluated poses exactly match render receipts. Bow curve keys share timeline.
- `pilot-canonical/<role>/<view>-<action>-<frame>.png` and `_mask.png`; each 192×144 RGBA, side/front/back, 6 idle + 6 walk + 6 ready + 6 attack + first hit = 25 per view; 225 colors + 225 masks total. Standard pose selection only, not full production atlas. The nine body-only idle diagnostics exclude handheld props.
- `pilot-canonical/technical-gates.json`: all 225 pairs exact SHA, alpha and dimensions, edge ≥2, R/G masks with B=0, unique six walk/attack per view, deterministic sample proof. Symmetric idle and ready breathing cycles contain four unique sampled poses, not six new distinct drawings. No duplicate walk or attack.
- `pilot-canonical/idle-metrics.json`: actual old and new alpha counts; `actual-poses.png` representative real render sheet, `idle-old-new.png` raw old/new idle comparison.
- `pose-preflight/*/pose-proof.json` and exact final paired proof under canonical; actual evaluated hand mesh/handle triangles and alignment, fixed sole positions, string tips/hand contact. No assertion about real-world tools/weapons: these are fictional nonfunctional game-art models.
- `editable/*/projected-head.json`: projected bare cranium crown for 9 new idle/hit poses. Old flat sprites conceal actual bare cranium under helmet/hood, so no direct ±2px bare skull comparison is observable. Old/new visible outline bounds are separately in idle metrics.
- `STAGE1_RECEIPT.json`: exact script/source/ref/proof hashes.

## Objective results
Alpha >100, y=round(minY + q(maxY-minY)), **count** nontransparent pixels (not width of bounding span). Old/new full side mid/shin, old/new front mid, and new *prop-excluded* side mid/shin/front mid:

| role | old side | new side full | old/new front full | new body-only side / front |
|---|---:|---:|---:|---:|
| swordsman | 37 / 16 | 35 / 16 | 33 / 43 | 31 / 16 / 43 |
| archer | 37 / 23 | 36 / 16 | 41 / 37 | 31 / 16 / 35 |
| sapper | 32 / 18 | 32 / 16 | 42 / 36 | 32 / 16 / 31 |

All nine supporting sole outlines end at y=121 using a single fixed per-orientation camera; no per-pose resize/trim. Old visible head/prop and new head/body envelopes differ slightly, notably back sword point (new full top y27, old 45). All body-only thresholds met. Old swordsman side body reads smoother and old sapper face more expressive; new forms are more volumetric but still less painterly. The first hit fully lowers pelvis 0.165m, actual grounded sole Z deviation <0.003mm, bare crown projection descends 3.65–11.7px. All 100 actual hand/handle contacts intersect mesh triangles; min {555 sword,737 bow,726 two-hand pick}, max evaluated alignment <0.0014mm. Bow ready string center coincides with actual right draw hand; attack0 releases to straight tips. Final sword-only pass increases projected actual blade side idle 16.42→28.90px and front 17.28→27.51px; side attack0 21.29→35.08px. Attack0 forward dot .963 (~15.6° off direct forward); front/back deliberately foreshortened. Back idle blade extends higher than old painted reference because of real common projection; do not treat naked head height as sword-tip height. Sapper back attack is foreshortened. All 150 archer/sapper pairs and 2 editable source SHA stayed unchanged. See sword-silhouette-proof.json. These are visual review notes, not pass/acceptance.

## Reproduction, from this directory
```bash
for role in swordsman archer sapper; do
  blender -b -t 2 --factory-startup --disable-autoexec --python-exit-code 1 -P src/stylized_pilot.py -- "$role" --out idle-probes-r8 --mode idle --samples 20
  blender -b -t 2 --factory-startup --disable-autoexec --python-exit-code 1 -P src/stylized_pilot.py -- "$role" --out pose-preflight --mode pilot --samples 20 --skip-render
  blender -b -t 2 --factory-startup --disable-autoexec --python-exit-code 1 -P src/stylized_pilot.py -- "$role" --out pilot-raw --mode pilot --samples 20
  blender -b -t 2 --factory-startup --disable-autoexec --python-exit-code 1 -P src/stylized_pilot.py -- "$role" --out editable --mode source --samples 20
  blender -b -t 1 --factory-startup --disable-autoexec --python-exit-code 1 -P src/check_editable.py -- . "$role"
  blender -b -t 1 --factory-startup --disable-autoexec --python-exit-code 1 -P src/project_head.py -- "$role"
done
python src/pack_pilot.py idle-probes-r8 idle-canonical-r8
# For a clean rerun, copy its identical sword idle check to the final check directory.
cp -a idle-canonical-r8 sword-probe-canonical
python src/pack_pilot.py pilot-raw pilot-canonical
python src/audit_pilot.py
python src/pose_sheet.py
```
27/27 independently rerendered idle color/mask/body PNG bytes identical. Technical gate has no visual score and does not replace the owner's visual review. No further production roles are included.
