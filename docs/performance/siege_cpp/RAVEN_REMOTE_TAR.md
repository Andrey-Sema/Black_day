# Raven Keep: Light tar after a short approach

The existing **Light tar** button uses the usual single-squad siege order
and the usual 195 px ignition threshold. The Raven C++ owner can now
start the verified approach when the mounted captain is already on
clear ground outside the east curtain. It does not add a route from
behind/atop the wall, a long detour, any group orders, or a new tar effect.
The existing local order, fire timing, damage and public Replay format
are unchanged.

On Raven Keep day one (seed 1026), the normal morning posts the captain
behind gate 16. The gate is opened normally and a field click places him
outside at (1349.25, 1056). The actual button targets tar at section 13:

- t110: first click at a distance of 224.97 px. The captain advances nine
  steps without lighting the tar; t113 repeat maintains the task.
- t112: the unoccupied section 12 disables the HUD button. A direct
  invalid order against it is also rejected and leaves the existing task
  and checked state intact.
- t115: the signed read-only checkpoint restores the captain in transit.
  It continues identically and publishes only the future ignition.
- t119: at 193.47 px, tar ignites once and is set to expire at t319.
  The t126 repeat adds no notice or changes to the timer. HP 65 → 45
  at t120 and → 25 at t140 under the original rules.

The functional comparison covers the 140-tick path. It is not an FPS
measurement, a default change, or a new campaign admission.
