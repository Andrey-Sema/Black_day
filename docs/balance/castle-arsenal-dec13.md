# Castle arsenal and opening balance

## Money

| Change | Before | After |
| --- | ---: | ---: |
| Fresh defense campaign / first story siege | 2,515 | 2,915 |
| Base for story chapter carry | 2,215 | 2,615 |
| Fixed part of expedition opening grant | 220 | 620 |
| Endless siege opening chest | 2,000 | 2,400 |
| Traitor-damaged gate mechanism | 600 | 450 |
| Paid wall / field wall job before doctrine discount | 24 | 17 |
| Paid individual tower job before doctrine discount | 24 | 24 |
| Battle victory premium, Excellent / Good / Normal | 0 / 0 / 0 | 350 / 250 / 175 |

The gate incident rolls at the same interval, with 70% of the previous final chance
after casualty pressure and the cap. For example, 1.10% becomes 0.77% and the prior
6.00% per-roll maximum becomes 4.20%. Sabotage odds are unchanged. Ordinary gate
masonry repairs and their working-smithy requirement are unchanged. Wall repairs
are 24 × 70% rounded to 17 before the buyer's doctrine discount.

The rating premium is credited inside the existing payout, after other percentage
modifiers. Campaign victory in assault or raid earns it; there is no payout for
defeat, and no new bonus for reloading or re-settling. The treasury ceiling still
applies to every payment. Story expedition money still cannot carry back into defense.
Signed old campaigns with 2,295 or 2,515 original gold remain valid.

## Doctrines and recruitment

- Accounting opens with **100 gold per dawn** rather than 15, Tax Farmers adds
  **150** rather than 25, and Royal Treasury pays **850 per won defense battle**,
  up from 600. Several ten-percent effects become twelve percent.
- Art of War starts with +2 damage, +20 health, +3 armor and +6 morale
  (previously +1, +15, +2 and +5); the later tiers are unchanged.
- Science of Lies' first four effects become −4 morale, −5% budget, −12%
  accuracy and −5% damage. Noble House's first four effects become +12
  morale, +10% damage, +4 armor and +12 XP for the General. Its final free
  unit is now a halberdier, not another General.
- Castle Architecture opens with −8% damage to walls and **+10% health per wall
  repair**. Its next levels reinforce tower reach, repair cost, tower/keep
  health and building costs. Repair gain stacks at stages 1, 4, 5 and 10,
  totaling +50%; these are already implemented whole repairs, not a new currency.
- The Heroes group is withheld from recruitment, not removed from the historical
  unit table. The appointed General, bosses, already hired units in saves, and
  valid actions recorded before the change still work.

## Ring turrets

This affects the authored round corner and narrow blue-roofed gatehouse turrets only. Camps,
player-built weapons and keep battlements keep their own rules. Every standing
turret gets two actual arrows per ground archer interval and that side's current
archer damage and reach. Fire is legal outward or to either side, and neither the
target nor the planned flight path is allowed through the courtyard. The target
uses distance, then unit ID to break ties. No virtual soldiers join the army roster.

Base HP is 420 for a corner and 300 for a gatehouse turret. An enemy engine can aim at and
destroy the turret without lowering neighboring wall or gate HP; blocked melee troops can
also hack it down. Its collision and art are removed when HP reaches zero. Turret
health remains separate from wall repairs and persists between the siege's days. Gate leaves and the open passage operate independently.
Tower platforms remain buildable. A player-built wall tower wins a footprint overlap,
which temporarily hides and silences the original turret without changing its HP. A newly loaded old save
receives the new tower layout for later battles, while an already-recorded battle
without the version marker runs the old corner behavior.

## Siege regression check

The engine-less assault regression now removes later replacement engines as well
as the first wave's. The previous fixture allowed reinforcement ladders to open
a route, confusing engine survival with the infantry's no-entry fallback.
The criterion is still four surviving squads storming the wall and none waiting
at a distance. With the premise enforced, seed 9 reaches that mark at 107 seconds
with the new fort and 94 with the legacy fort. The new turrets remain armed and solid.

In a separate unmodified siege on seed 9, both versions got three usable ladders
and the first squad entered the courtyard at tick 1,281. Twelve squads reached
the courtyard with the armed ring towers versus twenty in the legacy run; the
waves spent 5,830 of 5,840 gold in both, with no invariant failures. The turret
fire makes entry costlier without blocking the ladder route.

A second unmodified siege (seed 17) established three ladders and created a
masonry breach; twenty-five squads entered the courtyard, with no invariant
failures and 5,540 of 5,640 enemy gold spent. A separate automatic navigation
case verifies troops can approach each open gate obliquely, steer around its
intact turret and reach the courtyard without stepping inside the turret's footprint.
