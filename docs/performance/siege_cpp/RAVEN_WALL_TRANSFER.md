# Raven Keep: move an already posted squad along the wall

This is the ordinary wall-point MOUNT gesture in the experimental day-one
town owner. Initial placement uses the existing morning order and the
existing two-module quota for these squads. It does not edit any level,
unit statistic, deployment slot, command code, save schema, or default.

- Free corridor: archer squad no. 5 starts at sections [4,5]. A real
  right click on section 6 creates the standard MOUNT command. All eight
  defenders move 128 px along the reserved [4,5,6,7] corridor and arrive
  at [6,7] on t96, remaining z=80 throughout. Exact GDS/native state
  through t108, including normal cadence after arrival.
- Occupied target: squad no. 6 already holds [6,7]. The original resolver
  chooses a module the ordered squad already holds. The command remains
  in the journal, creates no new walking reservation, and neither squad
  leaves or overlaps its positions. Exact through t30. This is staying
  at the existing post, not a standing retry or a fabricated HUD refusal.
- Actual native t37 Replay restores the active reservation, precise
  destination and frame display data, without writing back to the
  signed file or re-emitting effects. The scene audit remains valid
  while the walk is in flight. Frames without a walk keep the old
  shape; optional checked data covers the newly admitted walk only.

Tested one straight neighboring stretch and its occupied
variant. Corners, breaches, fallback dismount/re-climb, general distant
orders, multi-squad mounting and retargeting an active walk remain out
of scope. This is functional headless Linux evidence, not pixel/FPS
validation or a release claim.
