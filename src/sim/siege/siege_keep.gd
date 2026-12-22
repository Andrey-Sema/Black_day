class_name SiegeKeep
extends RefCounted
## The castle at the heart of the fortress. It used to fall the moment one attacker reached
## the courtyard. Now it has health (siege.json keep_hp, more with each upgrade) and falls
## when the attackers destroy it or hold it: some of them stand at the castle and no defender
## does, for keep_hold_seconds in a row. Attackers with nobody to fight strike it with their
## own weapon (UnitAI, through WallAssault). Upgrades (the "castle" building of the campaign):
## rank 1 adds keep_hp_rank_1, arrow fire from both battlements and an autonomous guard;
## rank 2 adds keep_hp_rank_2 and its authored swordsmen. Old replays retain the archer squads.

## The castle's foot relative to the keep's court (objective_x on the gate's road), in world
## px: the painted keep (CitadelBuildings.KEEP_FOOT, projected) stands there.
const OFFSET := Vector2(0.0, 16.0)
## Its towers stand this far left and right of the middle (world px).
const TOWER_SPREAD: float = 80.0
## Defenders and attackers count as at the castle within this distance of its middle, or
## anywhere behind the castle line (objective_x, the keep's old capture line).
const ZONE: float = 230.0

var point := Vector2.ZERO
var line_x: float = 0.0
var radius: float = 85.0
var hp: int = 0
var max_hp: int = 0
var level: int = 0
var held_ticks: int = 0
var hold_ticks: int = 0
var destroyed: bool = false
var defense: KeepDefense
## The idle reserve beside the castle comes to its aid (null: nobody does, old replays).
var relief: KeepRelief
var _warned: bool = false


func _init(catalog: SiegeCatalog, court: Vector2) -> void:
	point = court + OFFSET
	line_x = court.x
	radius = catalog.number("keep_radius")
	max_hp = roundi(catalog.number("keep_hp"))
	hp = max_hp
	hold_ticks = roundi(catalog.number("keep_hold_seconds") * SimWorld.TICK_RATE)


## Raises the castle to upgrade [param rank] (0..2): more health, then its garrison.
func raise(world: SimWorld, rank: int, new_defense: bool = false) -> void:
	var catalog := world.siege.catalog
	level = clampi(rank, 0, 2)
	max_hp = capacity(catalog, level)
	hp = max_hp
	if level >= 1 and new_defense:
		defense = KeepDefense.new(world, point)
	elif level >= 1:
		for side: float in [-1.0, 1.0]:
			var tower := point + Vector2(side * TOWER_SPREAD, radius * 0.4)
			_garrison(world, &"archer", tower, 2)
	if level >= 2:
		var wall := world.siege.fortress
		var gate := wall.face(wall.segments[wall.gate_index], 0, 70.0)
		_garrison(world, &"swordsman", gate, -1)


static func capacity(catalog: SiegeCatalog, rank: int) -> int:
	var full := roundi(catalog.number("keep_hp"))
	if rank >= 1:
		full += roundi(catalog.number("keep_hp_rank_1"))
	if rank >= 2:
		full += roundi(catalog.number("keep_hp_rank_2"))
	return full


func _garrison(world: SimWorld, kind: StringName, at: Vector2, size: int) -> void:
	var squad := world.spawn_squad(kind, 0, at, Vector2.RIGHT, size)
	if squad == null:
		return
	squad.stance = SimSquad.Stance.HOLD_GROUND
	squad.mode = SimSquad.Mode.HOLD


## Whether [param position] is at the castle (its zone).
func around(position: Vector2) -> bool:
	return position.x <= line_x or position.distance_squared_to(point) <= ZONE * ZONE


## A blow at the castle; true once it is destroyed.
func damage(world: SimWorld, amount: int) -> bool:
	if destroyed:
		return true
	hp = maxi(0, hp - maxi(0, amount))
	if hp * 2 <= max_hp and not _warned:
		_warned = true
		world.siege.message("The castle is badly damaged")
	if hp == 0:
		destroyed = true
	return destroyed


## Counts the hold once a tick; true when the attackers have taken the castle.
func update(world: SimWorld) -> bool:
	if defense != null and not destroyed:
		defense.fire(world)
	var attackers := false
	var defenders := false
	var wall := world.siege.fortress
	var ring := wall.ring
	for unit in world.units:
		if unit.z != 0.0 or unit.def.has_tag(&"civilian"):
			continue
		# With enemies on both sides, the old x-only shortcut would count them as soon
		# as they entered a west gate, still well outside the keep's physical radius.
		var nearby := unit.pos.distance_squared_to(point) <= ZONE * ZONE
		if not nearby and (wall.west_field or unit.pos.x > line_x):
			continue
		# The legacy "behind the keep" line also covers the outside of a closed ring.
		if ring != null and ring.outside(unit.pos):
			continue
		var squad := world.get_squad(unit.squad_id)
		if squad == null or squad.routed:
			continue
		attackers = attackers or unit.team == 1
		defenders = defenders or unit.team == 0
	if attackers and not defenders:
		if held_ticks == 0 and world.assault_player != null:
			world.siege.message("Your troops are holding the keep")
		elif held_ticks == 0:
			world.siege.message(
				"The enemy is at the castle: drive him off within %d s",
				[hold_ticks / SimWorld.TICK_RATE]
			)
		held_ticks += 1
	else:
		held_ticks = 0
	return destroyed or held_ticks >= hold_ticks


## Seconds left before a hold takes the castle (0 when nobody holds it).
func hold_left() -> int:
	if held_ticks == 0:
		return 0
	return ceili(float(hold_ticks - held_ticks) / SimWorld.TICK_RATE)


func checksum() -> int:
	var fields: Array = [hp, max_hp, level, held_ticks, destroyed]
	if defense != null:
		fields.append(defense.checksum())
	return hash(fields)
