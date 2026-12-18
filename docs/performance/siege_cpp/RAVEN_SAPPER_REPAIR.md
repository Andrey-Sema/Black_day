# Raven Keep: battle repair with the starting sapper

An ordinary day-one Raven profile already fields sapper squad 9; no
purchase, paid preparation repair or different roster is necessary.
The native owner accepts the original single-squad REPAIR command for a
standing, damaged, unburnt western stone section without a tower or
gate, when the sapper is on nearby unobstructed courtyard ground.

The crew approaches the usual inner wall face, works within the
original 45 px radius, repairs by the existing catalogue amount
(34 HP, capped by maximum health) no more than once per 20 ticks,
and completes the order when the wall is full. This is a battle job:
it spends no campaign gold. Gate smithy/market requirements, towers,
night upkeep, paid repairs and new rebuild orders are not extended.

Tested through the actual wall popup in the seed 1026 campaign:
- Attackers reduce section 58 from 850 to 847 HP on t322. The popup's
  button is disabled with an ordinary archer selected, and a forged
  non-sapper order is refused without a state change.
- Sapper 9 (ground post at x125) starts the real order at t325 and
  walks to x103.58. At t342 the wall returns to 850; the later hit at
  t343 brings it back to 847 and does not trigger an automatic repair.
- Signed Replay at t333 restores the ongoing approach and reproduces
  the repair and following hit without rewriting the save or replaying
  old effects. State is identical on t321–350 with exactly one accepted
  command. Gold stays 1715.

No old save or packet format changes, new defaults, Windows release or
performance claim.
