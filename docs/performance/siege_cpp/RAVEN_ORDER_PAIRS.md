# Raven Keep: a gate or Hold Fire plus movement in one tick

The experimental Raven morning retains two separate original Replay
commands and their existing intake order. The native packet is a bounded
two-entry envelope: one single-squad Move/Shift Move and one Open Gate,
Close Gate or Hold Fire. A gate's real HUD selection goes into the new
envelope so that the same order count reaches the battle chatter. Legacy
stand-alone and movement-only packets are unchanged.

Native preflight checks the pair without changing world state. An opening
click before a move previews the latch and passable geometry; an opening
or closing click in either position is reflected in same-tick enemy
purchases. Only an accepted pair is applied, sequenced before the tick's
simulation. A refused extra click retains the previous accepted packet.
The unchanged public Replay recreates the private envelope, including
with two commands already pending in a signed tick-zero save.

Using the normal Raven day-one campaign and authored six-building yard
(seed 1026, two smiths), the production controls verified:

- West gate 52 opened by the HUD, then right-click move on that same tick.
  The captain crosses the real opening at t41. A move through adjacent
  stone is rejected after the opening is queued, and a third order
  cannot overwrite the two accepted inputs.
- East gate 9 with movement first and HUD open second, then Shift Move
  first and HUD close second on the next tick. The second waypoint
  remains queued, retains its exact UI coordinates and is reached. Both
  first-wave selection and the full checked state match through t70.
- Hold Fire through the selection panel and ordinary right-click on the
  same tick. The archer switches mode and moves; checked state matches
  through t30.

Tests compare against GDScript with exact checked state tick by tick,
verify the command order and count, and reopen signed checkpoints
without changing the save or replaying already consumed effects.
This is functional Linux evidence, not a performance result. No new
combination involving larger groups, other fire modes/stances, grate
switches, three-way batches, new maps or old-save migration is claimed.
