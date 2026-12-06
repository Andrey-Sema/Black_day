# Battlefield marker early exit (V05)

Baseline source: `ba160484513e3e995872859ee29ae6e3dbe8d3d5`; candidate changes only marker passage. No changes to quality options, AI, simulation or position interpolation for a drawn marker.

A/B on Windows with Ryzen 5 7500F, RX 9070 XT, Godot 4.7.2 debug, 2560×1440, hardware OpenGL Compatibility, uncapped, equal camera, effects, inputs and seed within each pair. Scenario labels are fixed: 300 distributed, 600 dense, 1200 dense with camera pan. Three samples per arm and load, sequential; the independent holdout used AB/BA/AB order with seed 137.

| Fighters | 10 s FPS (seed 71) A → B | 30 s FPS (seed 137) A → B | 30 s p95 frame time A → B |
|---:|---:|---:|---:|
| 300 | 794.9 → 801.5 | 768.6 → 779.3 (+1.4%) | 1.702 → 1.669 ms |
| 600 | 523.2 → 532.0 | 567.1 → 577.9 (+1.9%) | 2.421 → 2.364 ms |
| 1200 | 239.7 → 249.5 | 278.1 → 282.6 (+1.6%) | 6.981 → 6.815 ms |

Values are medians across repeats. Warm-ups 3 s and 5 s respectively. The 30 s group is independent of the 10 s group: compare within each group, not across seeds. These are scenario-specific uncapped development-build timings, not release performance or an extrapolation to other machines.
The marker-only fixture included selected, healthy, wounded, horse, flying and hero cases; 9 pairs compared identical saved pixel hashes. Its median marker drawing cost at 1200 was 737 → 541 µs (−26.6% in that code path, not overall frame time). In the battle fixture at 1200, median 1% low was 102.4 → 103.1 FPS on the 30 s holdout, so do not claim a large stutter gain. Early culling still uses the same expanded area; all visible mark rendering and ordering are unchanged.

See performance backlog #95.
