# Sarven Union first five — offline artist QA
Rubric: `../QA_RUBRIC.md` of integration task. Scores only apply to the
exact revised pack, not to the original technically valid R5 images.
Root verifies Godot selection, imports, code and performance separately.

| Role | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 | 13 | 14 | Sum | Treatment |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| swordsman, corrected R6 | 9 | 10 | 9 | 9 | 9 | 9 | 8 | 9 | 8 | 9 | 8 | 8 | 9 | 9 | 123 | offline passed; independent game acceptance pending |
| spearman, corrected R6 | 9 | 10 | 9 | 9 | 8 | 8 | 8 | 9 | 8 | 9 | 9 | 8 | 9 | 9 | 122 | offline passed; independent game acceptance pending |
| pikeman, corrected R6 | 9 | 10 | 9 | 9 | 9 | 9 | 9 | 10 | 8 | 9 | 9 | 8 | 8 | 9 | 125 | offline passed; back dyed wool 52.3% (deliberate garment) |
| rondashier, shield yaw corrected R7 | 9 | 10 | 9 | 9 | 9 | 9 | 9 | 10 | 8 | 9 | 8 | 8 | 9 | 9 | 125 | offline passed; side guard clearly readable |
| militia, final felt and cudgel R7 | 9 | 10 | 9 | 9 | 8 | 8 | 8 | 9 | 9 | 9 | 9 | 8 | 9 | 9 | 123 | offline passed; undyed cap and full alternate strike |

Swordsman evidence: all six frames inspected in motion rows/frame 0/every
view at 3× in `swordsman-*-motion-*.png`; 0.49 proof in the generated GIFs.
Both arms remain independently jointed when bracing; thumb/hand hold the
separate hilt. At idle, ~27.3%, ~27.8%, ~49.4% actual dyed surface,
respectively front, side, back. Closest weakness is the short
foreshortened rear strike without a camera angle change; enough to see the
blade clear shoulder and hand, stronger front and side.
Waist corrected by actual rear coat surface and two leg-following vents,
not by material masking (`waist-before-after.png`). Knees bend on hit with
same planted feet; side walk has a short stance and observable weight
transfer rather than long marching stride. Helm still shares Union type,
distinguished from Erenwald by tail/brim, chest construction and short
diagonal skirt/strap, more noticeable close than in 0.49 grayscale.

Root independently accepted the exact corrected swordsman pack at 121/140
(23:24–23:25 Kyiv) for visual QA. Frozen; no further revision absent new
specific evidence. Root's independent technical/import/selection gate
continues.


Spearman: all 144 frames passed raster checks and movement-row inspection;
both grips stay on the wood shaft while arms remain separately shaped.
Actual dyed area by view 35.4%, 35.6%, 47.1%. At larger scale the coif,
simple garment, narrow boot bindings and individual pike-free profile
differentiate from the armor of the pikeman. Weakness: foreshortened front
strike and small sash hardware are less obvious at 0.49, with visible tip
still clearing the opposite hip. Rear facing holds across attack,
walking and ladder. Side inspection crop can cut the far tip; actual
atlas edge verification is separate and passed. No game perf claim.


Pikeman: overall contrast and weapon reach read at 0.49 after isolating
larger breast/back edges, short steel gauntlet details and vertically
paned actual wool. Long pike is held at two physically registered grips;
rear/side alternate recovery angles are constrained by frame safety, not
downsizing the weapon. All 144 packed frames raster-safe. Slightly tense
vertical recovery at the end of the two alternate strikes at 0.49. Back
garment dyed-area guide exception, 52.3%, because the real longer coat
asserts rank and faction. It never includes metal or leg skin.

Rondashier: independent old edge-on shield fault also seen by the rig
reviewer. Final guard yaw is part of the shield grip animation (not a
view-specific scale fake); front/back/stowing preserve the same shield.
Game-scale side read improved (`ronda-shield-yaw.png`), real fabric
26.9 / 25.2 / 32.6% across views. 144 packed raster-safe frames, visibly
articulated rear fauld and shield held at actual hand or parked on back
through climb. Slightly similar front stance and silhouetted hilt to
swordsman, but clay/wood ronde, broader armor and motion solve role.


Militia: natural felt cap/non-team leather binding (not recoloring pixels by
guess), quilt and naturally paler canvas repairs. Prior oversized tinted
area 54.6% on back fell to 49.50%; front/side 38.95/31.39%. Alternate
cudgel contact now outside the back arm contour, with separate shaft and
clear brace. Continuous rear garment preserved across hit/climb. Basic
sleeve and short weapon remain plainer than the fully armored types on
purpose. All 144 frames packed/raster-safe.
