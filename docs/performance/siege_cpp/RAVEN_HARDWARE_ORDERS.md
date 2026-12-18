# Raven Keep: targeting rams and catapults from the field

Two additional uses of the existing right-click AttackEngine order in the
experimental Raven day-one town owner. No changes to old enum values,
replay/save formats, or default simulation selection.

- Both devices are spawned by the normal Raven purchases, not fabricated
  in a fixture: west catapult no. 8 and east ram no. 5. The archer squad
  is legally posted in the morning, leaves through the real open gate
  and identifies the hardware through the same projected pointer as the
  battle UI. This slice accepts a single grounded defender already on
  the machine's exterior front, not a new wall-crossing route.
- Catapult: actual click t135, anchor travels 54 px, seven outgoing
  shots beginning at t196 and a real hit reducing HP 450→416 at t215.
- Ram: actual click t430, sixteen outgoing shots beginning at t519.
  The normal Hold Fire action at t567 leaves the same engine job active
  and changes the approach from bow reach to sidearm range. No new
  arrows after Hold Fire; two attacks t614 lower the ram from 176→170.
- Neither device has mobile bearers in these cases. Existing living-bearer
  priority for carried machines is retained: the job targets the crew
  rather than manufacturing a hit on the frame.

Both checkpoints reopen to exact native checked state using the original
journal; delayed display events do not replay and the saved bytes are
unchanged. This is a bounded Linux functional check, not an FPS result.
Other device classes, grouped targeting, targeting across a closed
passage, wall auto-posting and arbitrary exterior movement are not covered.
