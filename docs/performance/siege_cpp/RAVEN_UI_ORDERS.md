# Raven Keep defense: real input parity

Base: #233, Raven Keep day 1, fixed seed 1026, default challenge. Build the
market, smithy, house, tenement, barracks and infirmary in the regular morning
UI; two smiths give armor level 2. Compare with the same journal and geometry
under GDScript and opt-in C++. This is not approval for other defenses, old
in-flight saves, a default change, later days, or a performance result.

## Command inventory and boundaries

| Player surface | GDScript replay command / prerequisite | #233 status |
| --- | --- | --- |
| Right-click living enemy | Attack; selected squads, valid enemy | Denied |
| Attack-move cursor | AttackMove; finite final coordinate, selected squads | Denied |
| Retreat to rally | Retreat; finite coordinate, selected squads | Denied |
| Right-click terrain | Move; finite coordinate, selected squads | Integer, one squad, unqueued LINE and a guarded route only |
| Rally marker, select, camera, pause, speed | Input-side state; affects subsequent commands or timer | Must not invent any replay command |
| Shift-queued and grouped commands | Movement variants or Attack; duplicate/missing IDs and order retention | Denied |
| Setup arrangement (line, column, wedge, square) | Move in formation; wedge needs cavalry | LINE subset, otherwise denied |
| Squad formation and stance | SetFormation (turtle needs shields), SetStance | Denied |
| Fire at will, volley, hold fire | SetFireMode; living ranged squad | One squad |
| Rally sortie | Sortie; mode/rally eligibility | Denied; separately verify correct availability in campaign vs skirmish |
| Wall placement/mount/dismount | SiegeCommand MOUNT, eligible infantry, intact uncaptured section; leaving wall requires normal travel | One squad mount only; movement off wall unsupported |
| Open/close leaves, raise/lower grate | SiegeCommand gate operations; valid intact site | State supported; occupied denial notice missing |
| Attack siege engine, push, ignite, countermine | SiegeCommand engine operations; engine, selected force, geometry and timing | Denied |
| Repair fortification, tower and ring turret, repair at night | SiegeCommand REPAIR/REPAIR_TOWER/REPAIR_RING_TURRET/NIGHT_REPAIR; phase, resource, geometry | Denied in battle |
| Place tower/trap/wall and wall tower, aim towers, power and range upgrades, ignite trap | SiegeCommand site/profile validation and cost | Denied in battle |
| Build economic building, demolish, upgrade wall, repair field wall | Campaign preparation and validator, not a combat command | Not applicable during battle; test morning UI independently |
| Hero ability | HeroCommand; one owner, living, availability and cooldown | Denied |
| Assault specialist/camp actions, attack objectives, endless, raid hire | AssaultPlayerCommand, EndlessCommand, RaidHireCommand; different scenario/phase | Not general Raven morning commands; don't grant on this route |
| Save, reload, end turn / night / next day | Flow transition, not a replacement combat order | Identified C++ replay only; old GDS in-flight and later-day unsupported states must not be relabelled native |

Fix order: direct, attack-move and retreat first; then coordinate/formation
and queue semantics, wall travel, gated siege and hero actions. Keep rejected
packets out of the replay journal. Validate under the UI, before the commit
point, and again on native restore. Compare meaningful motion/target/result,
not just the absence of an error. Gate notice is a separate presentation
contract: denied closure must not create a geometry change or a duplicate
notice on restoring an already replayed tick.

## Verified development increments

The first candidate adds one unqueued ground attack and single LINE attack-move
or retreat to an integral point in the courtyard. An occupied gate closure
now reports its denial once while leaving the gate and its route unchanged.

The next candidate reuses the existing typed coordinate and formation packets
for Raven: a fractional single move, line/column/square selections, direct
group focus, and Shift movement or focus queued on a subsequent tick. The
queue remains an ordered battlefield command journal; save at t6 restores the
same pending plan. Wedge still requires cavalry (not covered by this roster).
Same-tick multiple defense orders, outdoor relocation, wall departure,
formations that fail to fit inside the keep, and grouped fire modes are
separate cases and not claimed by this increment.

The two-click packet uses ordered validation against a private copy of the
order ledger. It accepts up to 16 same-tick squad commands (movement and
focus) in the tested Raven morning, including the old compact order combined
with a Shift order. Warning, gate, ability, fire and other mixed commands are
not included in this packet. The replay uses the old commands and timestamps,
not the packet layout; no presentation, timer, position or journal mutation
occurs during preflight.

## Remaining live UI work, in packages

1. **Maneuver.** The right-drag drawn line (FormLine), the compound rally then
   engage (Sortie), and mixed/Shift sequencing for the verified routes. Finish
   testing exterior engagement and retreat, not just the movement inside
   already open east and west gates. The east AttackMove can now wait for
   a closed aperture instead of losing that intent.
2. **Siege jobs.** Real engine clicks and the available squad-specific orders
   (attack, shove, ignite, countermine and masonry repair), with a viable
   selected squad and a contact event, not merely packet acceptance.
3. **Siege works.** Placement/aim/upgrade/repair for legal wall, tower and trap
   sites, using the actual inventory, command timing and costs.

Night repair is hidden in the campaign siege panel when supplies exist. Other
hero abilities, upper days and migration from old in-flight GDScript saves
are separate scenario contracts, not waived guards in this admission.

**Maneuver package proof.** A real Sortie remains one journal entry while it
moves the captain to the rally point, queues the advance, waits for the
eastern gate and then crosses it (339 exact ticks; Replay6 keeps both legs).
Two actual drags in one tick resize a selected group's files, initially to
two files and then to one at t327; 420 exact ticks and Replay6 with both the
active and queued frontage. The reference layout is solved natively, not
by copying placements from a shadow battle. The conditional frontage
metadata is absent from old unchanged save proofs. This does not grant
arbitrary outdoor group routes, or new drawn layouts on ramparts.
