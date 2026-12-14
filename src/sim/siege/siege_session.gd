class_name SiegeSession
extends RefCounted
## Experimental owner ABI v7, not a mode switch on an existing SimWorld.
## A refused start may use a fresh reference battle. Never switch after tick one.
enum Command {
	OPEN = 1,
	CLOSE,
	RAISE,
	LOWER,
	FREE_FIRE,
	HOLD_FIRE,
	TOGGLE_REPAIR,
	MARCH_KEEP,
	MOVE,
	ATTACK,
	ATTACK_MOVE,
	RETREAT,
	VOLLEY
}

const MAX_UNITS: int = 2400
const VERSION: int = 7
const Care = preload("res://src/sim/siege/siege_session_morale.gd")
const Water = preload("res://src/sim/siege/siege_session_water.gd")
const Garrison = preload("res://src/sim/siege/siege_session_garrison.gd")
const Ring = preload("res://src/sim/siege/siege_session_ring.gd")
const Towers = preload("res://src/sim/siege/siege_session_towers.gd")
const ADMITTED: Array[StringName] = [
	&"harpy",
	&"militia",
	&"swordsman",
	&"pikeman",
	&"halberdier",
	&"archer",
	&"crossbowman",
	&"arquebusier",
	&"rondashier",
	&"greatsword",
	&"swordmaster",
	&"spearman",
	&"billman",
	&"guard_pike",
	&"slinger",
	&"musketeer"
]
# Bit layout is the prefix of BattleEvents::Tags. Cavalry and undead
# targets are outside this schema; bonuses against them are never applicable.
const TAGS: Array[StringName] = [
	&"shield",
	&"armored",
	&"cavalry",
	&"infantry",
	&"polearm",
	&"brace",
	&"gunpowder",
	&"elite",
	&"undead",
	&"flyer",
	&"ranged"
]

var _native: Object
var _generation: int
var _tick: int = 0


static func _parameters(world: SimWorld) -> PackedFloat64Array:
	var r := world.db.rules.combat
	var siege := world.siege
	var keep := siege.keep
	return PackedFloat64Array(
		[
			r.crit_aim_ticks,
			r.crit_aimed,
			r.crit_cap,
			r.crit_busy,
			r.crit_flank,
			r.crit_rear,
			r.crit_broken,
			r.crit_elite_guard,
			r.crit_shock,
			r.crit_shock_cap,
			r.crit_far_share,
			r.crit_armor_guard,
			r.crit_armor_ignore,
			r.shield_projectile_factor,
			r.miss_percent,
			r.moving_miss_percent,
			r.miss_scatter,
			world.max_radius,
			world.siege.catalog.number("wall_strike_damage"),
			r.guard_damage_factor,
			r.arrow_ward_factor,
			keep.point.x,
			keep.point.y,
			keep.radius,
			keep.line_x,
			SiegeKeep.ZONE,
			keep.hp,
			keep.hold_ticks,
			roundi(siege.catalog.number("repair")),
			siege.powder_position.x,
			siege.powder_position.y,
			SiegeBuilding.SIZE.x * 0.5,
			SimWorld.TICK_RATE,
			siege.powder_hp,
			roundi(siege.catalog.number("powder_damage")),
			siege.catalog.number("powder_reach"),
			siege.catalog.number("fire_reach"),
			world.db.rules.misfortune.spark_reach,
			world.db.rules.misfortune.spark_chance,
			roundi(siege.catalog.number("fire_damage")),
			roundi(siege.catalog.number("fire_seconds") * SimWorld.TICK_RATE),
			SimWorld.GRID_CELL
		]
	)


static func _definition(squad: SimSquad) -> PackedFloat64Array:
	var d := squad.def
	var tags := 0
	for tag: StringName in d.tags:
		if (
			d.id in [&"standard", &"medic", &"drummer"]
			and tag in [&"healer", &"banner", &"drum", &"specialist"]
		):
			continue
		if d.id == &"captain" and tag in [&"hero", &"hero_rally", &"champion"]:
			continue
		if d.id == &"harpy" and tag in [&"fast", &"wild", &"enemy_only"]:
			continue
		var index := TAGS.find(tag)
		if index == -1:
			return PackedFloat64Array()
		tags |= 1 << index
	for tag: StringName in d.bonus_vs:
		if tag not in [&"armored", &"polearm", &"cavalry", &"specialist", &"flyer"]:
			return PackedFloat64Array()
	if (d.flyer and d.id != &"harpy") or d.charge_bonus != 0:
		return PackedFloat64Array()
	return PackedFloat64Array(
		[
			squad.team,
			squad.members[0].max_hp,
			d.armor,
			d.radius,
			d.sight_range,
			d.attack_interval_ticks,
			d.damage,
			d.melee_damage,
			d.projectile,
			d.crit_chance,
			d.armor_pierce,
			d.crit_mult,
			d.spread,
			d.projectile_speed,
			d.attack_range,
			tags,
			squad.projectile_damage_factor,
			squad.drill.guard_percent if squad.drill else 0,
			d.bonus_vs.get(&"armored", 1.0),
			d.bonus_vs.get(&"polearm", 1.0),
			d.speed,
			squad.pace(),
			squad.spacing(),
			maxi(1, d.ranks),
			d.squad_size,
			d.bonus_vs.get(&"flyer", 1.0)
		]
	)


## Closed input language; never serialize arbitrary running worlds as a fresh one.
## The temporary setup supplies side-adjusted GameDB stats and owns no running tick.
static func _deployment(world: SimWorld, spawns: Array) -> Array:
	if spawns.is_empty() or spawns.size() > MAX_UNITS:
		return []
	var definitions := PackedFloat64Array()
	var indexes := {}
	var actors := PackedFloat64Array()
	for raw: Variant in spawns:
		if not raw is Array or (raw as Array).size() not in [3, 4]:
			return []
		var row: Array = raw
		if (
			not row[0] is StringName
			or not row[1] is int
			or not row[2] is Vector2
			or (row[0] not in ADMITTED and row[0] not in Care.ROLES.slice(1))
			or row[1] not in [0, 1]
		):
			return []
		var count: Variant = row[3] if row.size() == 4 else 1
		if not count is int or count < 1 or count > 128:
			return []
		var pos: Vector2 = row[2]
		if not pos.is_finite() or not world.bounds.has_point(pos):
			return []
		var key := "%s:%d" % [row[0], row[1]]
		if not indexes.has(key):
			var facing := Vector2.RIGHT if row[1] == 0 else Vector2.LEFT
			var squad := world.spawn_squad(row[0] as StringName, row[1] as int, pos, facing, 1)
			if squad == null or squad.members.is_empty():
				return []
			var definition := _definition(squad)
			if definition.is_empty():
				return []
			indexes[key] = indexes.size()
			definitions.append_array(definition)
		actors.append_array(PackedFloat64Array([indexes[key], pos.x, pos.y, count]))
	return [definitions, actors]


static func start(
	db: GameDB,
	seed_value: int,
	generation: int,
	spawns: Array,
	duration: int,
	balanced := false,
	works: Dictionary = {}
) -> SiegeSession:
	if (
		not NativeBridge.enabled
		or not NativeBridge.available()
		or not ClassDB.class_exists(&"NativeSiegeSession")
	):
		return null
	var kernel: Object = ClassDB.instantiate(&"NativeSiegeSession")
	if (
		kernel == null
		or not kernel.has_method(&"owner_version")
		or kernel.call(&"owner_version") != VERSION
	):
		return null
	var world := Ring.fresh(db, seed_value, balanced, works)
	if world == null or not Water.install(world, works):
		return null
	var roster := _deployment(world, spawns)
	if roster.is_empty():
		return null
	var parameters := _parameters(world)
	if world.siege.fortress.ring != null:
		var archer := db.get_unit(CornerWatch.SHOOTER)
		var origin := SimSquad.new(-1, 0, archer, Vector2.ZERO, Vector2.RIGHT)
		origin.members.append(SimUnit.new(-1, archer, 0, Vector2.ZERO))
		origin.refresh_formation()
		var definitions: PackedFloat64Array = roster[0]
		var window := _definition(origin)
		if window.is_empty():
			return null
		definitions.append_array(window)
		roster[0] = definitions
		for key: String in ["corner_archers", "corner_archer_height", "corner_window_reach"]:
			parameters.append(db.siege.number(key))
	Water.append(world, parameters)
	var header := PackedInt64Array(
		[
			VERSION,
			generation,
			world.rng.state,
			duration,
			roundi(db.siege.number("night_seconds") * SimWorld.TICK_RATE),
			SimSchedule.squad_think,
			SimSchedule.doze,
			int(balanced)
		]
	)
	var sections := PackedInt64Array()
	for section in world.siege.fortress.segments:
		sections.append(section.hp)
	if world.siege.fortress.ring != null:
		for part in world.siege.fortress.ring.pieces:
			sections.append(part.hp)
	var layout := SiegeLayout.capture(world.siege)
	var care := Care.encode(world, spawns, works)
	var guards := Garrison.encode(world, spawns, works.get("garrison", []))
	var bare := world.siege.fortress.ring != null or world.water != null or world.front != null
	var batteries := works.duplicate()
	batteries.erase("morale")
	batteries.erase("wounds")
	var artillery := Towers.encode(world, {} if bare else batteries)
	if (
		guards.is_empty()
		or care.is_empty()
		or artillery.is_empty()
		or not kernel.call(
			&"bootstrap",
			header,
			parameters,
			layout,
			sections,
			roster[0],
			roster[1],
			artillery,
			guards,
			care
		)
	):
		return null
	var session := SiegeSession.new()
	session._native = kernel
	session._generation = generation
	return session


func step(commands := PackedInt64Array()) -> bool:
	if _native == null or not _native.call(&"step", _generation, _tick + 1, commands):
		return false
	_tick += 1
	return true


func snapshot() -> PackedInt64Array:
	if _native == null:
		return PackedInt64Array()
	return _native.call(&"snapshot")


## Do not poll during a running step. The result does not expose writable state.
func frame() -> Dictionary:
	if _native == null:
		return {}
	return _native.call(&"frame")
