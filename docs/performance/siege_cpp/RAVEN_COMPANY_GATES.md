# Raven Keep: ground squads through an open gate

This Raven day-one opt-in slice adds ordinary grounded Move and Shift Move
through open east/west apertures. The same gate check applies to the old
single-squad packet and to the resolved slots of a queued formation.
A queued leg starts at that squad's preceding planned endpoint. Do not
accept a route just because its destination is outside or its point is
legal terrain. Closed or misaligned apertures, arbitrary outside marches,
and additional exterior combat orders are deliberately not admitted.

Legal morning posts and the normal battle pointer establish two controls:

- East gate 9: seven pikemen in a normal squad, a fractional move out
  and Shift move in, 345 checked ticks. The squad exits at t166 and
  the return reaches the inner witness at t345.
- West gate 52: column of seven pikemen and eight swordsmen. Two real
  clicks in the same tick create a departure and queued return. Squad
  anchors and physical fighters pass on each side, with outward
  contacts at t169/t244 and return through t447.

At least one specific living soldier from each selected squad really
crosses in both directions. This is not a claim that every member clears
both apertures simultaneously. Reopen the ongoing native checkpoint
outside: checked state and the prior planned point/queue must match,
and no old display event may be published twice.

The west case exposed an actual follower mismatch at t328. Militia
body 122 selected the same player and had the same squad anchor in A/B,
but its native pursuit omitted the still-active wave march multiplier
of the reference squad's pace. Raven now shares that multiplier between
slot-following and direct pursuit. No balance constants, saves, defaults,
or other missions change.

These are bounded headless correctness trials, not Windows or FPS
measurements, or admission of every group formation and outside route.
