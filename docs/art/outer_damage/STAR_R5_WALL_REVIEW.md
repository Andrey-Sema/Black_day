# Star R5 outer walls — restricted offline wall-source self-audit, including garden rim

Base: PR #384 published Star R4. Five resulting textures preserve native registration
2560×1824 at density 1.5. **No main merge. No C++/simulation/data or save changes.**
These are real Blender physical source renders and pixel-composited texture projections,
not live GPU/game screenshots. The local west garden rim has now been physically added. Gate integration, the independent field seam, and actual in-game visual acceptance remain pending.

## Physical changes

- E/W breach: 48 separate fracture requests from actual geometry, 146 common mesh
  objects (including corbel footing), 144 isolated fractured faces, 140 additional low
  lower-end meshes. Grounded debris at both ends and individual stones in the middle.
  Low pieces only in adjacent-destroyed state. No procedural black paint.
- W live: 203/286 genuine anchored brick/core meshes from actual R3 wounded footprints;
  3666/11620 RGB changes, including 2121/5942 actual physical fragment material pixels.
  Dark pixel median light 40.11→72.15 and heavy 36.83→67.02. Alpha exact, accepted E/N/S,
  live gate, corner and seam unchanged.
- W garden k13: one actual 84×75 crop at 14 samples, real torn earth/root, a little turf
  and low grounded clods. Only 847 odd / 105 all native RGB pixels changed, 102 each
  in nonactor gate background; even and all three cutaway masks exact previous pin.
  Zero actual gate/static/corner pixel changes. Original 96 wide passage measurements
  byte-identical. The small rim improves the soil edge; at .65 the difference is subtle.
- W original flank physically grounded. Separate real mesh, exact actor mask, 30113
  physical support pixels and 374 old trace pixels removed in all. Small corbel anchored
  to z0. True gate-owner pixels untouched.
- N breach beside gate/next tower: only genuine physically exposed changed material
  light-corrected. North median even 42.56→60.66, odd 37.25→57.46, all 57.09→69.30;
  unchanged south comparison. Old near-black north slit now visibly brown at .65.

## Preliminary projection self-review, not acceptance

| Art criterion | Provisional observation |
|---|---|
| Projection | 9: exact original camera, density and per-owner masks; both zooms. |
| Scale/structure | 8: original courses, grounded irregular ends; production swept path verified. |
| Materials | 8: genuine red brick/earth/pale torn stone, individually shaded fragments. |
| Lighting | 8: same geometry/materials; local north lift, no whole-atlas filter. |
| Cast/contact shadows | N/D live: no game GL capture; physical footing is at z0. |
| Ground contact | N/D final: supported tower and localized torn earth, E actual field seam pending. |
| Palette/sharpness | 8: original Star palette and exact live alpha. |
| Detail/hierarchy | 8: now two irregular breach ends at .65/1.05, W dark cavity readable. |
| Function/faction | 9: original Star architecture and verified logical open passage. |
| Cohesion/naturalness | N/D final: local W rim subtle, gate work/real mixed render await visual review. |

No final sum/acceptance from missing evidence. Gate specialist separately owns heavy and
underlay ghost work. Exact seven-item acceptance is incomplete.

## Technical proof

- Three genuine sparse Blender processes and one 84×75 garden crop: endcap low + isolated 3480×3360, W-cavity
  414×314 x2 (crop one transparent row offset accounted exactly), lower cap 3480×3360.
- Isolated Godot 4.7.2 headless import + resource load 5/5 exact 2560×1824. Both live
  import metadata byte-identical to R3.
- Final rim repeat 13/13 byte-identical (5 output textures, 3 cutaway masks, 2 W live masks, 3 native garden masks). Pre-rim 10/10 also verified.
- Zero relative R4 E/N/S, live gate, live seam or live alpha modifications; healthy
  parity is unchanged in all zero sheets.
- Original strict broad alpha threshold unchanged, 94/96. Retain two openly red rows:
  even W14 .446, all W14 .447. Initial R4 .676/.672; after physical wall and before new
  static support .672/.670. True static support adds 1516/1493 pixels in projected broad
  core. Another genuine neighboring gate roof also contributes. Removing either would
  manufacture a green number. Independent pre-static physical wall 96/96 old .48
  threshold, actual inner visible lane 12/12. Real physical W14 world y896..960 wall
  x-1568..-1504; flank centered x-1638/y832 (r40), support plinth r45.5, nearby rear16
  far gate actor y1006. Projection overlaps the old image ROI; their physical
  footprints do not block W14.
- Independent QA exercised actual production Godot wall.ground_step and FieldWorks.step
  in loaded Salt Road t=0 seed1337, 3 foot actor lanes y908/928/948 radius11, 22 swept
  microsteps <=8px. Twelve true crosses breach/mixed and 24 blocked full/light/heavy/repair
  across both zooms. Genuine ALL selected in double. This is Godot gameplay collision,
  not native combat tick or rendered pixel occlusion proof.
- Two 2560×1824 RGBA8 live textures total 35.625 MiB unchanged from R4. Replaced
  zero variants do not add textures. Gate layers reported by specialist.
- User feedback #7 actual light terrain seam remains unverified and unchanged. Local
  west garden rim is complete as a source candidate; do not claim #7 field seam fixed
  without the exact in-game screenshot.

Final local star-r5-garden-rim projections both .65 and 1.05 were personally opened; the original both-zoom wall/material sheets also inspected. Real GL game visual acceptance remains required.

## Follow-up, 24 December 18:15 Kyiv

The owner removed point 7: the light ground seam was the existing wall shadow,
not turf. Main 0.37.3 (a049a925) fixes it; merged into the draft (bd3e02a)
with both painted HP stage helpers preserved. Do not retouch background,
turf, long wall shadows or shift the existing WALK_LIFT projection of 60 screen
px. Physical debris keeps only its contact shading. The remaining points
require real game review.
