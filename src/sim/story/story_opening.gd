class_name StoryOpening
extends RefCounted
## A versioned replay payload for the first campaign fork. Old replays have no operation.

const RAVEN := "raven_keep"
const SALT := "salt_road"
const RIDGE := "ridge_pass"
const SUPPLY := 1
const PASS := 2
const ALL := SUPPLY | PASS
## Where the reserve gathers from the keep's foot when the well musters the garrison (field px).
## How far before the gate the convoy waits unless the scene says otherwise (field px).
const ROAD: float = 245.0
const COMMAND_POST := Vector2(-270.0, 140.0)

var kind: String
var point := Vector2.ZERO
var goal := Vector2.ZERO
var radius: float
var speed: float
var distance: float = ROAD
var deadline: int
var needed: int
var held: int
var reserve_count: int
var complete: bool
var blocked: bool
var escorted: bool
var _near: Array[SimUnit] = []
var _relief: Dictionary[int, StringName] = {}


static func entry_valid(id: String, value: Variant) -> bool:
	if not value is Dictionary:
		return false
	var row := value as Dictionary
	match id:
		RAVEN:
			return (
				str(row.get("kind")) == "reserve"
				and _number(row, "radius", 64, 160)
				and _number(row, "seconds", 2, 20)
				and _number(row, "reward", 0, 80)
			)
		SALT:
			return (
				str(row.get("kind")) == "escort"
				and _number(row, "radius", 96, 192)
				and _number(row, "speed", 25, 140)
				and _number(row, "reward", 0, 180)
			)
		RIDGE:
			return (
				str(row.get("kind")) == "relief"
				and _number(row, "seconds", 20, 90)
				and _number(row, "squads", 1, 3)
				and _number(row, "reward", 0, 25)
			)
	return false


## A convoy the whole battle is about (data/prologue.json "convoy").
static func convoy_valid(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	var row := value as Dictionary
	return (
		str(row.get("kind")) == "escort"
		and _number(row, "radius", 96, 260)
		and _number(row, "speed", 10, 140)
		and _number(row, "distance", 245, 2400)
	)


static func _number(row: Dictionary, key: String, low: int, high: int) -> bool:
	var value: Variant = row.get(key)
	var number := DataConvert.to_float(value, -1.0)
	return (value is int or value is float) and number >= low and number <= high


static func configure(state: CampaignState, db: GameDB, replay: Replay) -> void:
	if state.phase not in [CampaignState.Phase.MORNING, CampaignState.Phase.ASSAULT]:
		return
	var today := SceneCalendar.terms(state, state.day)
	if today.has("convoy"):
		var own: Dictionary = replay.setup["campaign"]
		own["opening_v1"] = (today["convoy"] as Dictionary).duplicate()
		return
	var mission := db.story.nodes[state.story_id]
	if not mission.has("opening"):
		return
	match state.story_id:
		RAVEN:
			if state.day >= state.duration:
				return  # replenish powder for the next day of the same defense
		SALT:
			if state.day != state.duration:
				return
		RIDGE:
			if state.day != 1:
				return
	var setup: Dictionary = replay.setup["campaign"]
	setup["opening_v1"] = (mission["opening"] as Dictionary).duplicate()


static func install(world: SimWorld, settings: Dictionary) -> void:
	var mission := str(settings.get("mission", ""))
	var payload: Variant = settings.get("opening_v1")
	if not entry_valid(mission, payload) and not convoy_valid(payload):
		return
	var row := payload as Dictionary
	var task := StoryOpening.new()
	task.kind = str(row["kind"])
	if (task.kind == "relief") != (world.assault_player != null):
		return
	task.radius = DataConvert.to_float(row.get("radius"))
	task.speed = DataConvert.to_float(row.get("speed"))
	task.distance = DataConvert.to_float(row.get("distance"), ROAD)
	task.needed = DataConvert.to_int(row.get("seconds")) * SimWorld.TICK_RATE
	task.deadline = task.needed
	task.reserve_count = DataConvert.to_int(row.get("squads"))
	var wall := world.siege.fortress
	var gate := wall.segments[wall.gate_index]
	if task.kind == "reserve":
		task.point = world.siege.keep.point + Vector2(80.0, 90.0)
		if world.supplies != null and world.supplies.well_mustering and wall.ring != null:
			# The reserve is a deliberate order, not the well's default gathering point. It lies
			# on open ground in front of the keep: behind it, the keep's picture stood over the
			# circle and players could not tell what it was (playtest 0.26.0).
			var inside := wall.courtyard_bounds().grow(-task.radius - 16.0)
			var command_post := world.siege.keep.point + COMMAND_POST
			task.point = command_post.clamp(inside.position, inside.end)
	elif task.kind == "escort":
		task.point = wall.face(gate, 1, task.distance)
		task.goal = wall.face(gate, 0, 85.0)
	world.opening = task


func defer_garrison(index: int, cap: int, unit_kind: StringName) -> bool:
	if kind != "relief" or index not in range(2, mini(cap, 2 + reserve_count)):
		return false
	_relief[index] = unit_kind
	return true


func update(world: SimWorld) -> void:
	if complete:
		return
	if kind == "relief":
		if world.tick >= deadline:
			for index in _relief:
				world.assault_player.deploy_garrison(world, index, _relief[index])
			_relief.clear()
			complete = true
		return
	# The convoy is a mission actor, not a combat unit; it cannot open gates or
	# draw fire, and only advances when the local escort physically holds the road.
	if world.tick % 4 == 0:
		escorted = _escort_at(world, point, radius, kind == "reserve")
		_near.clear()
		world.grid.query_opponents(point, radius, 0, _near)
		blocked = false
		for enemy in _near:
			if (
				enemy.team != 0
				and enemy.is_alive()
				and enemy.pos.distance_squared_to(point) <= radius * radius
			):
				blocked = true
				break
	if not escorted or blocked:
		if kind == "reserve":
			held = 0
		return
	if kind == "reserve":
		held += 1
		complete = held >= needed
	else:
		var wall := world.siege.fortress
		var gate := wall.segments[wall.gate_index]
		var next := point.move_toward(goal, speed / SimWorld.TICK_RATE)
		var threshold := wall.center(gate).x + wall.half_width + 12.0
		if not gate.passable() and point.x >= threshold and next.x <= threshold:
			return
		point = next
		complete = point == goal


static func _escort_at(world: SimWorld, at: Vector2, reach: float, reserve: bool) -> bool:
	for squad in world.squads:
		if (
			squad.team != 0
			or squad.routed
			or squad.wall_section >= 0
			or squad.def.has_tag(&"civilian")
			or squad.def.flyer
			or at.distance_squared_to(squad.anchor) > reach * reach
		):
			continue
		var alive := 0
		for unit in squad.members:
			alive += int(unit.is_alive())
		if alive > 0 and (not reserve or alive * 2 >= squad.initial_members):
			return true
	return false


func checksum() -> int:
	return hash(
		[
			kind,
			point,
			goal,
			radius,
			speed,
			deadline,
			needed,
			held,
			complete,
			blocked,
			escorted,
			reserve_count,
			_relief
		]
	)


static func reward(db: GameDB, mission: String) -> int:
	var row: Dictionary = db.story.nodes.get(mission, {})
	var settings: Dictionary = row.get("opening", {})
	return DataConvert.to_int(settings.get("reward"))


static func finish(state: CampaignState, world: SimWorld) -> void:
	if world.opening == null or not world.opening.complete:
		return
	if world.opening.kind == "reserve" and state.story_id == RAVEN:
		state.powder = mini(state.powder_cap(), state.powder + reward(world.db, RAVEN))
	elif world.opening.kind == "escort" and state.story_id == SALT:
		state.opening_convoy_saved = true
