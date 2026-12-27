class_name SideForecast
extends RefCounted
## Which walls the waves of a story defense march on, and with what share of the wave's gold.
## It repeats the schedule the C++ owner keeps (battle_defense_plan.cpp: Sides.due and
## send_west, the numbers are rules.json director.side_front_* and west_front_*) and says no
## more than the owner has decided: it chooses between the northern and the southern wall only
## on the tick the column enters the field, so until then the answer is "one of the two".
## Reads the world, changes nothing.

## Where a wave's second front goes: nowhere, the western wall, the northern or southern one,
## or both of these at once.
enum Second { NONE, WEST, NORTH_OR_SOUTH, NORTH_AND_SOUTH }

const Rules = preload("res://src/sim/siege/siege_session_sides.gd")
## Shares are estimates: whole squads never spend a purse exactly.
const ROUND_TO: int = 5
## CastleSides by the order of the sides in ScriptedBattle.SIDES.
const OWNER_SIDES: Array[int] = [
	CastleSides.EAST, CastleSides.NORTH, CastleSides.WEST, CastleSides.SOUTH
]


## A column on the field north, south or west of the castle.
class Column:
	var side: int
	var section: SiegeSegment  ## the module it goes for
	var men: int


## The defense has a plan to speak of: a day's assault on a castle with four sides.
static func known(world: SimWorld) -> bool:
	return (
		CastleSides.known(world)
		and world.commander != null
		and not world.attacker_controlled
		and not world.commander.raid
		and not world.commander.endless
	)


## The second column of wave [param index] (0 is the opening one).
static func second(world: SimWorld, index: int) -> Second:
	if not world.commander.west_front:
		return Second.NONE
	if not _sides_due(world):
		return Second.WEST
	var rule := world.db.rules.director
	var since := index - (rule.side_front_wave - 1)
	if since < 0 or since % rule.side_front_every != 0:
		return Second.WEST
	# Every wave left takes an equal part of the purse, so a later one has about as much.
	var d := world.commander
	var part := maxi(0, d.west_budget - d.west_spent) / maxi(1, d.wave_count - d.waves)
	return Second.NORTH_AND_SOUTH if Rules.pays_both(world, part) else Second.NORTH_OR_SOUTH


## The GDScript simulator has no such columns: a battle that already runs on it expects none.
static func _sides_due(world: SimWorld) -> bool:
	return Rules.due(world) and (world.tick == 0 or world.cpp_generation != 0)


## The second column's share of a coming wave's gold, in percent. Every wave left takes an equal
## part of what its purse still holds. The camp the attackers buy from the eastern purse and the
## gold their market adds to it about cancel out, and its tents send men to the east as well.
static func share(world: SimWorld) -> int:
	var d := world.commander
	var other := maxi(0, d.west_budget - d.west_spent)
	var whole := maxi(0, d.budget - d.spent) + other
	return roundi(100.0 * other / maxi(1, whole) / ROUND_TO) * ROUND_TO


## The sides besides the east that the author's columns still come from: all of them before the
## battle, then those of the next minute.
static func _written(world: SimWorld) -> PackedInt32Array:
	var sides := PackedInt32Array()
	for march in world.siege.scripted.marches:
		var at: int = march[0]
		var soon := at >= world.tick and at < world.tick + 60 * SimWorld.TICK_RATE
		var side: int = OWNER_SIDES[march[1] as int]
		if (world.tick == 0 or soon) and side != CastleSides.EAST and side not in sides:
			sides.append(side)
	return sides


## The walls where the next wave's second column may come (CastleSides); before the battle those
## of all its waves. Empty when none will come.
static func expected(world: SimWorld) -> PackedInt32Array:
	var sides := PackedInt32Array()
	if not known(world):
		return sides
	if world.siege.scripted != null:
		return _written(world)
	var d := world.commander
	var last := d.wave_count if world.tick == 0 else mini(d.waves + 1, d.wave_count)
	for index in range(d.waves, last):
		var where := second(world, index)
		if where == Second.WEST and CastleSides.WEST not in sides:
			sides.append(CastleSides.WEST)
		elif (
			where in [Second.NORTH_OR_SOUTH, Second.NORTH_AND_SOUTH]
			and CastleSides.NORTH not in sides
		):
			sides.append_array([CastleSides.NORTH, CastleSides.SOUTH])
	return sides


## Both walls are named for certain, not as "one of the two" (Minimap).
static func both_walls(world: SimWorld) -> bool:
	if not known(world) or world.siege.scripted != null:
		return false
	var d := world.commander
	var last := d.wave_count if world.tick == 0 else mini(d.waves + 1, d.wave_count)
	for index in range(d.waves, last):
		if second(world, index) == Second.NORTH_AND_SOUTH:
			return true
	return false


## The enemy columns that stand on the other three fields now: what a lookout sees, so it is
## true for a loaded battle and for a column that went round the castle too.
static func columns(world: SimWorld) -> Array[Column]:
	var found: Array[Column] = []
	if not CastleSides.known(world) or world.attacker_controlled:
		return found
	var wall := world.siege.fortress
	var men := PackedInt32Array([0, 0, 0, 0])
	var places := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	for squad in world.squads:
		if squad.team == 0 or squad.routed or squad.members.is_empty():
			continue
		var side := CastleSides.of_field(wall, squad.anchor)
		if side >= 0:
			men[side] += squad.members.size()
			places[side] += squad.anchor * squad.members.size()
	for side: int in [CastleSides.NORTH, CastleSides.SOUTH, CastleSides.WEST]:
		if men[side] == 0:
			continue
		var column := Column.new()
		column.side = side
		column.men = men[side]
		column.section = _goal(world, side)
		if column.section == null:
			column.section = CastleSides.section_near(wall, side, places[side] / men[side])
		found.append(column)
	return found


## Where that side's ladder or ram goes.
static func _goal(world: SimWorld, side: int) -> SiegeSegment:
	var wall := world.siege.fortress
	for machine in world.siege.machines:
		if machine.active() and CastleSides.of_section(wall, machine.target_section) == side:
			return wall.segment(machine.target_section)
	return null
