# Black Day infantry overhaul — visual acceptance, 24 Dec 2026
Base: main 0a66375b (0.37.7); first 10 troop types: militia, swordsman, spearman, pikeman, rondashier, archer, crossbowman, pavise, halberdier, greatsword. Each type has Erenwald + Sarven Union appearance. Never count two faction variants as two troop types. Agent work is separate until production acceptance.

## Gate: each variant individually ≥120/140; both variants and technical tests before type accepted
1. Torso, pelvis, hips and natural leg origins (critical ≥9).
2. Consistent, anatomical limb lengths and body proportions (critical ≥9).
3. Anatomical knees, elbows, wrists, motion and no duplicated limbs (critical ≥9).
4. Real hands gripping separate equipment, no welding/stubs or hand-blade merges (critical ≥9).
5. Volume, silhouette, layered construction, natural light (not flat or obvious primitives).
6. Material realism and differentiation: chainmail, armor, leather, textile, aged wood.
7. High zoom details (1x/3x; stitching, rivets, believable face, garment edges).
8. Role/weapon identity readable at game 0.49×.
9. Faction identity readable by silhouette and gear, even in grayscale, not simply hue.
10. Fit to established narrative, era and visual style; distinguish inference from canon.
11. Meaningful individuality across types and within roles, no clone/recolor look.
12. Side/front/back consistency, physically credible six-frame animations, strike frame 0,
    recoil crouches on grounded feet, no camera jump, actual reload/ladder as appropriate.
13. Gameplay readability and honest team mask, no color bleed, coherent pivot.
14. Technical quality: source .blend and reproducible scripts/materials, exact image geometry/
    alpha, no cropped pixels, no GPU memory or CPU overhead surprise, renderer contract.
All remaining scores >=7. Severe anatomical defects, unsupported weapon/hand, duplicate limbs,
or broken atlas are hard reject regardless of sum. Missing renders/animations = not assessed.
Compare existing art where meaningful, full-res and 3x nose-to-toes, 0.49x with game background;
inspect every frame (standing/walk/ready/attack/reload/climb/hit/death as applicable).
Document scores with evidence and weaknesses; send rejected variants back for corrections.

## Output
Editable Blender sources and reproducible bake, origin/license for all materials (procedural
original materials preferable), assets and exact import metadata. No code changes by artists.
Root: batch 10 complete troop types per PR, review both variants. No blind main merge.
Renderer: new variants must reuse existing atlas/paired mask batching; no per-soldier scene
nodes or runtime rig/3D. Keep original fallbacks, simulation/replay/ABI unchanged. Only
correctly identified faction chooses art, not blanket red side = Sarven in all modes.

### Parent visual review R1 (first actual renders; no acceptance)
Inspected rig/proof/erenwald-proof.png, erenwald-melee/preview/swordsman-idle-large.png,
sarven-melee/preview/union-lineup.png. Actual 3D geometry now, separate sword visible;
still reject prototype: sticklike long legs/narrow ankles, constricted pelvis/groin armor,
straight rigid stance, hip skirt edge, speckled material especially steel, face/grip and
hit pose need polish; first images not complete animation sets. Root requested fuller hips,
thighs/calf, grounded feet and knees, layered waist transition, smoother painterly material
lighting and clear cultural silhouette without relying on color. All five artists told not to
mass bake before shared fixes. No numeric acceptance score yet; 0/10 types accepted.

### Parent R3/R4 review
Inspected rig/proof-r3/{dyed-comparison,close-review}.png, erenwald-melee/preview-r3/idle-review.png,
ranged/review-r3/lineup.png, sarven-melee/preview/union-lineup-r4.png. R3 shared anatomical
direction substantially improved (wider hips, convincing articulated knee, steady pivot), approved
as base after R4 skirt/climb/hand corrections only, not finished assets. R3 generic short
trouser flaps/bright colors/toy uniform and parts intersections remain rejected. Erenwald team
role kit too noisy and thin in earlier R3; ranged role/pavise silhouettes promising but darken
palette, extend coats, larger readable bow, avoid hoodie silhouette. Sarven R4 has clear
weapons/grounding but over-uniform torso/back, spearman/pikeman nearly identical; requested
role-specific coat/armor and material seam detailing. R4 shared rig locked; teams may now
self-review and bake after targeted corrections without further parent wait. Count still 0/10
fully accepted; no final atlas inspected.
