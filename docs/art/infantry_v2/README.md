# Infantry v2 — first faction pack

Base: 0.37.7, 0a66375b92968a176e61ae65e3874b61fa92aa1e. Ten troop identities,
twenty authored appearances (Erenwald and Sarven Union), 2,880 color cells and
2,880 matching mask cells in 240 PNGs. All 20 appearance scores are 120–123/140,
each passed the independent 14-criterion visual and technical gate. See REVIEW.md,
scores.csv (exact revision receipts), gate.json, runtime.sha256 and runtime-audit.json.
This is the first packet; other troop types still use their previous art.

## Art direction and source

Narrative Bible v0.53 (BD-C15, BD-C154, BD-C453, BD-C503–505, BD-C559), the
existing painted side and faction camp assets, and the Black Day environment
and visual-production skills guided the work. Erenwald uses forged steel,
layered coats, heavier hem/brigandine, muted linen and leather; Sarven uses
contrasting segmented armor, different helm/hat profiles, compact stocks,
different shield forms and practical paid-company livery. These are artistic
interpretations, not new canonical facts or published balance rules. Low tiers
are visibly simpler; polearms, bows, crossbows and shields remain actual
role-recognition features rather than just changes of tint.

Art was built in Blender 4.3.2 as editable meshes, articulated pelvis/legs/arms,
true hands and separate socketed weapons. The single offline world pose is
rendered at three camera azimuths. No per-frame freehand limb attachment,
no runtime 3D. Source recipes/materials are original, no borrowed texture
library. All 20 editable .blend and repeatable source capsules live in
tools/art/infantry_v2/source; see its README. Lossless runtime PNGs retain
the existing dimensions and pivot. Art review was done on actual offline
Blender raster frames at 3× and 0.49× with color and gray; these files are
**not in-engine screenshots**. See lineup-close.png and lineup-game-scale.png.
The weakest accepted appearance is the Erenwald greatsword at 120/140
because its side ready blade is softer than the old art.

## Runtime contract

- One visual key culture/unit, one batch per visible appearance, same combat
  actors/commands/rules/saves/replays. Side row order remains idle, march,
  readiness, strike, reload, hit, death; front/back retain idle, march,
  readiness, strike, reload, climb, hit; each attack2 has six distinct cells.
  The exact original attack selector advances only on game attack events.
- In the currently shipped 12-node Act I campaign the narrative player is
  Erenwald; placeholder human opposition is Sarven. Offensive scenes flip
  the player to team 1. Explicit unrelated foes (and standalone battles)
  retain their old art. Non-converted troops, nonhuman and special officer
  appearances retain old fallbacks; an incomplete 12-file set never activates.
  No blanket color-to-culture assumption. No C++ ABI or simulation change.
- Native sampler/stream/corpses and GDScript renderer use the same view
  identity, mask, pivot and two separate team caches. No new per-actor draw
  node; already-existing batching is retained.
- Offline per-appearance crop pads all 144 RGBA and matching mask frames,
  preserves the logical pivot and both mirror signs of the procedural foot
  shadow, then packs each reduced cell without resampling. Across all 20
  hypothetical simultaneously resident joined textures, raw decoded RGBA8
  payload 607.50 MiB → 323.83 MiB (46.70% smaller). This is a geometric
  calculation, **not measured peak VRAM or FPS**. Textures are created on
  demand; no automatic preload of all 20 packs. Additional variants do
  use more memory than one shared old appearance when both teams are onscreen.
  Cropped textures have the same world-space footprint and foot point.

## Verified before opening the PR

Godot 4.7.2 official Linux headless import: zero engine/script errors; 240
texture import sidecars. Focused native-required tests on the exact first
packet: 46/46 (faction 5, old sprite catalog 11, soldier views 11, native
views 1, captain attacks 5, renderer 10, credits 3); lint 1094 clean.
The new test compares every imported color/mask crop byte-for-byte to the
corresponding source cell and checks the original pivot, scene player side,
native vs GDScript batch/frame routing and corpses plus axial alternate
attacks. Independent source and runtime payload checks verify all 240
frozen SHA256s and all 20 crop manifests. No new native binary is required.
Full CI runs after this PR; no full real GPU, visual gameplay or FPS claim
without a real rendered game capture. No merge into main by this work.
