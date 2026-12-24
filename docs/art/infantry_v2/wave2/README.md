# Infantry v2 — second faction pack

Stacked on first pack #386 (exact b585a0cae4a065135497b175e0c8ca7399cc6c0d).
Ten additional troop types: swordmaster, drill_captain, war_captain, arquebusier,
slinger, billman, standard, drummer, medic, sapper. Both cultures each.
20 new editable Blender scenes, 240 new PNGs with matching mask alpha and
240 import sidecars; 2880 new body frames plus matching mask frames.
First 240 PNGs verified byte-exact unchanged. Combined 40 appearances
and 5760 body cells; no troop statistics, canon, data, ABI or simulation edits.

All 20 new looks passed the same strict 14-criterion independent review,
scores 120–123/140. See REVIEW.md, scores.csv and gate.json for exact visual
receipt binding, runtime.sha256 and runtime-audit.json for exact stacked
payload checks, source-receipts.json and portable-source-match.json for
editable Blender source identity. See lineup-close.png and lineup-game-scale.png.
These are actual offline Blender-derived sprite sheets, not gameplay captures.

Visual corrections were deliberately targeted: physically turned sword faces
and polished edge steel without emission, genuine visible wool around the
Union war captain plate, distinct hook on the billman, separate banner staff
clear of the face, two actual drum-head contacts with opposite cradles,
recognizable pale medic kits and real separate treatment dressing, longer
mattock/pick shafts and physical grips. The weakest accepted views (E medic,
both sappers, E slinger) have 120/140, primarily subtle role props or poses
at .49. No fictional new gameplay action or functionality was invented.

Sources under tools/art/infantry_v2/wave2/ use the same rig and offline
contract as packet 1; self-contained capsules and their exact source manifests
are retained. Original procedural materials, no external asset downloads.
Runtime uses the existing two-culture batch/pivot implementation from #386,
with no new renderer, per-unit node, shader, state or native ABI changes.
The first ten remain untouched. Crop manifests are derived from original
192×144 source alpha with 2-pixel sampling safety and unchanged foot shadow.
New 20 appearances raw hypothetical total 607.50→312.87 MiB; combined
40 appearances 1215→636.70 MiB (−47.60%). This is geometric decoded
RGBA8 capacity, not measured VRAM/FPS.

Godot 4.7.2 official Linux headless import: zero engine/script errors,
480 imported sidecars across both packets. Exact combined native-required
focused tests 46/46 (faction 5, sprites 11, views 11, native views 1, captain
attacks 5, rendering 10, credits 3), lint 1094 clean. Faction test now covers
all 20 troop types and every imported cropped body/mask cell, proving no
pixel/pivot loss plus side routing/native-vs-GD/corpse/attack alternate.
Full CI to run after opening this PR; no real GL/FPS test available in cloud.
Do not merge without the owner/Claude's review.
