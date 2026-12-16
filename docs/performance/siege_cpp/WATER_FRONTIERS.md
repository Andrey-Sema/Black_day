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

## Separate ford route: Hushed Gates

Hushed Gates day one (seed 15044) is **not** a sortie. The clean campaign entry
has two banks, no open gate, an armed barn, rain but **no visibility penalty**,
and a paid imperial marshal. The commander is deployed once before formation
spending, supports his troops and can enrage when wounded. The general's death
has priority in a simultaneous loss. A living enemy commander denies a normal
hold victory; his death ends the objective before the next wave.

* A clear bullet attempt checks rain before powder. Blocked shots, bolts and
  dry weather consume no misfire draw. A wet lock consumes the combat draw,
  not powder or a projectile ID. A separate native negative control checks
  these cases. The route excludes weather wards.
* At t320 the western guard 115 receives one HP from the live field hospital.
  On t1971 the crew of ladder 19 stops at the bank and retains a signed-zero
  heading. Negating the wall normal as in LadderCrew.walk preserves the bits;
  comparing positions with a tolerance would have hidden this discrepancy.
* The uncommanded fixture reaches t2232 with the marshal alive. It proves
  the through-loss settlement path, **not** an early player victory, an enrage,
  every possible order history, or import of arbitrary saved layouts.

## Port well: Tidevault

This is one opt-in day-one profile (seed 46728), not permission for all well
missions. The two active fronts use the existing wet port and outer perimeter.
Only enemy squads inside the walls, alive, not routed or mounted on the wall
are eligible. Issue an attack-move only if idle and farther than half the well
radius. Count living ground-level bodies in range, not squad anchors. A dry
tick removes the configured amount; a poisoned well cannot recover.

* Without orders, squad 40 first redirects on the west at t778. At t1274 the
  east wing (squad 27) must **keep** its new destination. A later straight
  advance used to overwrite it, moving unit 155 to x=1010.948 instead of
  1012.575. This battle ends at t1284 without taint.
* To reach the counter in a real scene, open 9 at t1. On t2 through t13 send
  one squad per tick (id = tick - 1) to (250 + 50 * id, 1470). Taint rises
  to 1 at t1051, peaks at 48 and clears at t1122; the second exposure starts
  at t1195, peaks at 34 and clears at t1245. The replay checkpoint is t1051;
  the battle ends at t1312, **not** by poisoning.
* The terminal threshold and irreversible loss are exercised separately with a
  small synthetic limit in `well_controls` in `tests/native/battle_events.cpp`.
  Settlement rejects inconsistent receipts even when the phase is terminal.
