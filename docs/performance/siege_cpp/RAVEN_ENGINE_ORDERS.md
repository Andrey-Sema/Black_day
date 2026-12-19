# Raven Keep: targeting siege ladders

This is a narrow live-input extension to the experimental town-day owner.
It does not change the default engine, admission of other battles, saves,
economy, or balance. The ordinary replay retains the original SiegeCommand
and the native packet appends an opcode without changing existing numbers.

The right-button action can now follow the two verified ladder states:

1. A ladder on its crew's shoulders cannot be damaged. A single ground
   defender is switched to a normal attack against the living enemy crew.
   The transition does not create another public order or another order
   announcement.
2. A wall archer already posted on the section under attack can fire at the
   landed ladder. The squad commits to working on the object instead of
   taking unrelated shots at soldiers. Normal firing cadence, ammunition,
   wall elevation, and existing global event ordering remain active. Moving
   the squad to another task replaces the old engine order.

Camp-target combat, marching to a different wall walk to engage a device,
multi-squad engine selections, artillery/ram targeting, and all other
unverified contexts remain outside admission. This is not coverage of
countermining or direct engine ignition buttons: the battle UI exposes a
right click on a machine, while those operation types are not emitted by
that gesture. Fortification work and the separate tar trap UI are not
part of this change.

The targeted scene both loads the campaign using the production entry
point and issues the command through the actual pointer conversion.
Reports must distinguish this headless correctness run from FPS or
rendered-pixel checks.
