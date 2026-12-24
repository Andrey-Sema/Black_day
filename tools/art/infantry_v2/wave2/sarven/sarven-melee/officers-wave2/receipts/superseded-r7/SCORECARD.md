# Sarven Union senior infantry — R7 offline QA, exact packed assets

Rubric from the task, 14 × 10 and 120/140 minimum with each of criteria
1–4 ≥9. Root and counterpart review remain separate from author scoring.

| Role | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 | 13 | 14 | Total | Author status |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| swordmaster | 9 | 10 | 9 | 9 | 9 | 8 | 8 | 9 | 8 | 9 | 9 | 8 | 9 | 9 | 123 | Offline pass |
| drill_captain | 9 | 10 | 9 | 9 | 8 | 8 | 8 | 9 | 8 | 9 | 9 | 8 | 9 | 9 | 122 | Offline pass |
| war_captain | 9 | 10 | 9 | 9 | 9 | 9 | 8 | 9 | 8 | 9 | 9 | 8 | 8 | 9 | 123 | Offline pass, cloth advisory |

The three distinct role shapes, with faction logic preserved in grayscale:
swordmaster wrapped half-cloak and long narrow point; drill captain softer
wide plume cap, chest-to-back sash and curved sabre; war captain broad
forged backplate over rear lames, enclosed steel visor and bearded axe.
No game-side team palette, combat damage, active abilities, unit type, or game code was changed.
It is a proposed look until independent visual gates and matched
Erenwald alternatives pass. No FPS or real game screenshot claim.

Revisions: R1–R4 proof separated equipment geometry and tuned grounded
arm/leg silhouettes; R5/R6 redid swordmaster rear cloth and independent
war waist/rear kit. R7 kept all **18 main PNGs** exactly as R6, and rebuilt
the 54 true alternate frames/masks only. Contact now reads as lower thrust
vs raised draw-cut (swordmaster), low sabre cut vs wider waist-height
slash (drill), lower axe chop vs raised hook (war). Role differences rely
on silhouette beyond warm dyed cloth. The side drill alternate is less
pronounced than the heavier axe; the sword still looks thin at 0.49×
because the blade is narrow and not digitally thickened in individual
views. The war captain's genuine dyed-cloth coverage is 21.3% front,
23.7% side against a 25% advisory; outer armor and visor are deliberately
uncolored. The climb axe can overlap a boot in the back projection,
but it is held on a separated back/hip mount, not via a third hand.

Opened the actual packed lineup in color and grayscale at 0.49×, all
three direction rows, and 3× arm/leg/mount focal panels. Rule exclusions:
no body is painted per frame, no mirroring, active torso/arms never
duplicate, feet remain in place at hit, weapon visually seats at held
hilt, only ladder sheath/stow separates it from two hand grips.
Rack feet contact source data: first two hit frames lower pelvis by
165.0/121.8 mm with at most 2.34 µm world foot movement, final returns
toward the initial stance. Body bounds 378/378, grip and limb poses 144/144,
raster 432/432, 0 blocking technical errors. Atlas masks copy exact alpha,
B=0, and source extras are editable Blender scenes and procedural scripts.
Check `strict-audit.json`, `camera-bounds.json`, `kinematics.json`,
`*-pose.json`, `runtime.sha256`, and `source.sha256`.
