# Defense portals on water

This is a dependency map of the 20 water starts from [the pre-port audit](FRONT_REFUSALS.md).
It is not a 20-map allowlist. Map counts overlap across headings; each heading partitions
the same 20 first-day StoryCodec profiles. Other profile histories and in-battle changes
remain subject to the full owner checks.

| Terrain / layout | Plain | River | Double | Total |
|---|---:|---:|---:|---:|
| Ford | 4 | 7 | 2 | 13 |
| Port | 1 | 3 | 3 | 7 |
| Total | 5 | 10 | 5 | 20 |

* **Terrain.** A ford adds two banks around its existing opening. A port clips the lower
  shore to the battlefield. A river adds a second crossing after the terrain rectangles.
  Maintain their insertion order: a point can be inside two banks at once. A double line
  has its own palisade slowdown. Neither a formation marker nor a unit may be left on
  a wet point. The existing ring gate identifies the crossing; do not add a legacy gate.
* **Weather.** Five wind starts require arrow drift *after* spread and miss scatter but
  before clamping or friendly-courtyard handling. Six rain starts require misfire RNG
  and correct payment order. Five fog and three night starts have reduced visibility
  and a different omen chance. One starts clear. A sortie by itself says nothing about
  frozen moats.
* **Doctrine.** Eleven imperial, five undead, three beasts and one horde. Sixteen starts
  are oathbound. A shared water solver proves neither officer selection nor purchase
  order, attack geometry, raising, morale or casualty accounting.
* **Victory.** Evacuate 5, gates 5, sortie 3, commander 3, hold 2, boss 1 and well 1.
  Each needs its own terminal rule and save conversion. Destroying a field camp
  instead of checking the authored objective is not a valid fallback.

## First isolated route: Chalk Port

Only the opt-in day-one imperial sortie (act 4, escalation 18, port / river / wind)
adds this route. Require all three canonical wet rectangles, an intact objective
camp at the designated open gate, two eastern and two western gates and the unmodified
imperial roster. The extension's coastal suffix is separate from Iron Pass's winter
input; neither consumes the other's payload.

For seed 12736 the opening echelon holds back part of the eastern purse. At t361 two
imperial guards reinforce section 9, not the initial section 7. On t615 rider 91
enters the active moat (factor 0.52 until t655). Previously reusing the sortie
flag as the winter flag skipped that slowdown, changing the rest of the battle.
The next two waves use a diamond and then a turning wedge. The regression test
compares hero, unit and gate records, live reserve, order and event state through
the outcome and checks the saved settlement and duplicate rejection. The scene
test restores at t360 before the release.
