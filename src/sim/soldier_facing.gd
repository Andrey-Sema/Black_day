class_name SoldierFacing
extends RefCounted
## Which way a soldier is drawn (left or right). Shared by SoldierArt and MotionProbe so the
## meter counts exactly the backward steps the player sees. Pure rule over simulated state.
##
## Sprites used to follow the squad's facing only, so a soldier walking away from it (a wounded
## man leaving the line, attackers falling back to wait, a squad shuffling into its slots)
## walked backwards. Now a soldier faces, in this order: the foe it strikes or shoots at, the
## way it walks (mostly sideways and at a real pace), else its squad's front.
## The drawn side is packed with a streak: a soldier turns only after it wanted the other side
## for [constant TURN_TICKS] ticks in a row, so a nudge does not mirror the sprite.

## Ticks in a row a soldier must want the other side before it turns round.
const TURN_TICKS: int = 4
## Walking counts when the soldier moves at least this share of its speed...
const WALK_SHARE: float = 0.4
## ...and then it faces the way it goes when the step leans sideways at least this much
## (sideways speed / total speed). 0.18.0: soldiers falling back at a slant (0.5 before, and the
## pace counted sideways only) were drawn facing their squad's front, the keep: a moonwalk.
const SIDEWAYS: float = 0.3
## A squad moving almost straight up or down gives no side: its soldiers keep theirs.
const SQUAD_DEADZONE: float = 0.3
## A target this close to straight above or below gives no side either (px along the field).
const TARGET_DEADZONE: float = 2.0


## The side (-1 left, 1 right, 0 no preference) [param unit] wants to face this tick.
static func wanted(world: SimWorld, unit: SimUnit, squad: SimSquad) -> int:
	if unit.state == SimUnit.State.ATTACKING and unit.target_id >= 0:
		var target := world.get_unit(unit.target_id)
		if target != null:
			var along := target.pos.x - unit.pos.x
			if absf(along) > TARGET_DEADZONE:
				return 1 if along > 0.0 else -1
	var pace := unit.velocity.length()
	if pace > unit.def.speed * WALK_SHARE:
		if absf(unit.velocity.x) >= pace * SIDEWAYS:
			return 1 if unit.velocity.x > 0.0 else -1
		return 0  # walking almost straight up or down the field: keep the side
	if squad != null and absf(squad.facing.x) > SQUAD_DEADZONE:
		return 1 if squad.facing.x > 0.0 else -1
	return 0


## The packed state of a soldier seen for the first time: its wanted side (right if none).
static func start(wanted_side: int) -> int:
	return -1 if wanted_side < 0 else 1


## The packed state after a tick in which the soldier wanted [param wanted_side].
## Sign: the drawn side; magnitude - 1: ticks it has wanted the other side, with no tick
## wanting its own side between them (ticks with no preference keep the count).
static func next(state: int, wanted_side: int) -> int:
	var drawn := side(state)
	if wanted_side == 0:
		return state
	if wanted_side == drawn:
		return drawn
	var streak := absi(state)
	if streak >= TURN_TICKS:
		return wanted_side
	return drawn * (streak + 1)


## The drawn side of a packed state: -1 left, 1 right.
static func side(state: int) -> int:
	return -1 if state < 0 else 1
