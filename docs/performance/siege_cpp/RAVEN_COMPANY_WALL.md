# Raven Keep: two posted squads, one rampart click

The ordinary right-click on the parapet journals one unchanged MOUNT
command with both selected squad IDs. The experimental Raven owner plans
short transfers on the straight east wall for two already-posted infantry
squads. It keeps the original formation offsets, wall height and site
quota. It does not accept a new group climb, a gate/corner crossing, an
active-walk retarget, a descent or a nonadjacent transfer.

The intake preview considers the squads in simulation order. A later
squad sees all modules reserved by the earlier squad's walk, while the
verified original selection order still determines acknowledgments.
An invalid path cannot partially install a group order. A requested
neighbor which the reference resolves to the current reservation is
instead a valid stay: no movement, overlap, or scheduled retry.

Normal seed 1026 morning, two smiths and six usual buildings:
- Initial archer squads 5 and 6 on [2,3] and [7,8]; the reverse selection
  [6,5] right-clicks section 4. Their disjoint corridors are [2,3,4,5] and
  [6,7,8]. Both remain at z=80. All eight soldiers in squad 6 move 64 px
  north and arrive on [6,7] at t48. All eight of squad 5 move 128 px south
  and arrive on [4,5] at t96. Full checked state through t104.
- Both already occupy [4,5] and [6,7]; the same group clicks section 6.
  The actual reference accepts the click and keeps both original posts
  and every soldier's slot. Exact through t30.
- A live t24 signed Replay reopens both in-flight corridors at their
  precise anchors, without changing the file or duplicating effects.

This is a functional Linux A/B, not performance measurement. No change
to balance, authored layouts, game defaults, other campaigns, or the
existing single-squad MOUNT packet.
