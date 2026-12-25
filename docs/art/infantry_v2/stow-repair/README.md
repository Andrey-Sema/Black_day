# Corrective packet: actual support of carried equipment
The 30 existing infantry types have not changed in number. A second 3D source audit revealed
eleven appearances with a visible prop separated from every body and carried gear surface during
ladder climbing. The corrected assets replace only the affected versions. Prior packet reports
describe their original immutable review snapshots; current-source-map.json provides the
replacement exact proofs. No simulation, balance, actor definitions, or ABI changes.

## Result
- 11 corrected looks across 6 existing types, 1,584 reviewed body frames (and paired masks).
- All six ladder phases per model have independently verified triangle intersections from the
  visible carried prop through the retaining piece to actual clothing/armour.
- Nine appearances have zero decoded pixel changes outside the climb row. Two Sarven melee
  appearances have permanent keeper details: at most 24/27 visible (>8 levels) changed pixels
  in a ground colour cell; no non-stow pose matrix changes. Three melee stowed prop transforms
  change only on the six ladder phases.
- 51 PNG changed, 669 unchanged; all crop metadata unchanged. Two earlier cloth advisories are
  unchanged; no new technical error. All 11 retain their exact visual rubric scores.
- 60 current looks, 720 PNG, 8,640 body frames continue to pass the full atlas geometry audit.
- Godot 4.7.2 clean import, 47/47 affected native-required tests, lint 1094/1094.
  Crop/RGBA8 calculation remains 1822.50 → 954.69 MiB. No FPS or GPU measurements.
- The source-only manifests preserve original audit receipt hashes. The published proof JSON
  hashes additionally record the same reports with machine-local path prefixes removed.
