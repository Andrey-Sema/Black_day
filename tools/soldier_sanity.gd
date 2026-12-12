extends SceneTree
## Dev: does every soldier move and fight the way he is meant to? Plays battles of every kind
## the soldier code meets (open field: the C++ squad kernel; water, siege, fronts: GDScript)
## and checks each soldier on every tick:
##   water    - nobody on foot stands in water (FrontWater.wet at his centre)
##   wall     - nobody on the ground crosses the fortress wall outside an open passage
##   jump     - nobody moves farther in one tick than his pace and a shove allow
##   bounds   - nobody leaves the field; no position is NaN or infinite
##   target   - an attacking soldier's target exists, lives, is an enemy and is in reach
##   nearest  - a freshly picked melee target is the nearest enemy (brute force over all of
##              them, saboteur priority as UnitAI; open field only, with a few px of slack for
##              the soldiers who moved after the pick)
##   idle     - a melee soldier does not stand beside an enemy for a second and a half without
##              fighting him (open field)
##   stuck    - a soldier who means to walk is not frozen for three seconds out of contact
##   overlap  - two bodies at the same height do not sit inside each other for a second
## Prints, per battle, how often each check failed and the first few cases.
##   godot --headless --path . -s res://tools/soldier_sanity.gd -- [--seeds=3] [--ticks=1800]
##       [--only=field,water,siege,ford,port,river]
## A battle with problems makes the tool exit with status 1.

const KINDS: Array[String] = ["field", "water", "siege", "ford", "port", "river"]
const ARMY := {
	&"militia": 2,
	&"swordsman": 1,
	&"pikeman": 2,
	&"halberdier": 1,
	&"archer": 2,
	&"crossbowman": 1,
	&"gendarme": 1,
	&"scout_rider": 1,
	&"saboteur": 1,
}
## Slack for things that move after a check's moment (px).
const SLACK: float = 6.0
const IDLE_TICKS: int = 30
const STUCK_TICKS: int = 60
const OVERLAP_TICKS: int = 20
const EXAMPLES: int = 3

var db: GameDB
var ticks := 1800
var problems_found := 0

# Per battle.
var _counts: Dictionary[String, int] = {}
var _examples: Dictionary[String, PackedStringArray] = {}
var _last_pos: Dictionary[int, Vector2] = {}
var _last_z: Dictionary[int, float] = {}
var _last_target: Dictionary[int, int] = {}
var _idle: Dictionary[int, int] = {}
var _frozen: Dictionary[int, int] = {}
var _frozen_at: Dictionary[int, Vector2] = {}
var _overlap: Dictionary[String, int] = {}
var _near: Array[SimUnit] = []


func _initialize() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid():
		quit(1)
		return
	var seeds := 3
	var kinds: Array[String] = KINDS.duplicate()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seeds="):
			seeds = maxi(1, arg.trim_prefix("--seeds=").to_int())
		elif arg.begins_with("--ticks="):
			ticks = maxi(1, arg.trim_prefix("--ticks=").to_int())
		elif arg.begins_with("--only="):
			kinds.clear()
			for kind in arg.trim_prefix("--only=").split(","):
				kinds.append(kind)
	for kind: String in kinds:
		for seed_value in range(1, seeds + 1):
			var world := _world(kind, seed_value)
			if world == null:
				print("%-6s seed %d: cannot be built" % [kind, seed_value])
				continue
			_play(world, kind, seed_value)
	quit(1 if problems_found > 0 else 0)


func _world(kind: String, seed_value: int) -> SimWorld:
	match kind:
		"field", "water":
			var world := BattleSetup.open_field(db, seed_value, ARMY, ARMY, 1100.0)
			world.morale = BattleMorale.new()
			if kind == "water":
				# A river with a ford across the middle and a lake in a corner.
				var water := FrontWater.new(world.bounds)
				var middle := world.bounds.get_center()
				water.add_band(middle.x - 40.0, middle.x + 40.0, middle.y, 70.0)
				water.add_area(
					Rect2(world.bounds.position, Vector2(220.0, world.bounds.size.y * 0.3))
				)
				water.install(world)
			return world
		"siege":
			var replay := BattleSetup.commander_replay(
				seed_value, AssaultDirector.Difficulty.VETERAN, 0
			)
			return BattleSetup.from_replay(db, replay)
		"ford", "port", "river":
			if db.factions == null:
				return null
			var replay := BattleSetup.commander_replay(
				seed_value, AssaultDirector.Difficulty.VETERAN, 0
			)
			var world := BattleSetup.from_replay(db, replay)
			var rules := {
				"faction": "barons",
				"weather": "clear",
				"terrain": "plain" if kind == "river" else kind,
				"objective": "hold",
				"layout": "river" if kind == "river" else "plain",
			}
			world.front = Battlefront.new(db, rules, false)
			world.front.install(world)
			return world
	return null


func _play(world: SimWorld, kind: String, seed_value: int) -> void:
	_counts.clear()
	_examples.clear()
	_last_pos.clear()
	_last_z.clear()
	_last_target.clear()
	_idle.clear()
	_frozen.clear()
	_frozen_at.clear()
	_overlap.clear()
	for unit in world.units:
		_remember(unit)
	var soldier_ticks := 0
	var played := 0
	for i in ticks:
		world.step()
		played += 1
		for problem in world.validate():
			_report(world, "validate", problem)
		for unit in world.units:
			if unit.is_alive():
				soldier_ticks += 1
				_check(world, unit)
			_remember(unit)
		if world.tick % 5 == 0:
			_check_overlaps(world)
		if world.get_winner() != SimWorld.NO_WINNER:
			break
	var line := (
		"%-6s seed %d | %4d ticks | %7d soldier-ticks | kernel %s"
		% [
			kind,
			seed_value,
			played,
			soldier_ticks,
			"yes" if world.soldier_batch != null else "no",
		]
	)
	if _counts.is_empty():
		print(line, " | ok")
		return
	problems_found += 1
	print(line)
	for check: String in _counts:
		print("    %-8s %6d  e.g. %s" % [check, _counts[check], " / ".join(_examples[check])])


func _remember(unit: SimUnit) -> void:
	_last_pos[unit.id] = unit.pos
	_last_z[unit.id] = unit.z
	_last_target[unit.id] = unit.target_id


func _report(world: SimWorld, check: String, detail: String) -> void:
	_counts[check] = _counts.get(check, 0) + 1
	if not _examples.has(check):
		_examples[check] = PackedStringArray()
	if _examples[check].size() < EXAMPLES:
		_examples[check].append("t%d %s" % [world.tick, detail])


func _check(world: SimWorld, unit: SimUnit) -> void:
	var def := unit.def
	var pos := unit.pos
	var who := "%s#%d" % [def.id, unit.id]
	if not pos.is_finite():
		_report(world, "bounds", "%s at %s" % [who, pos])
		return
	if not world.bounds.grow(1.0).has_point(pos):
		_report(world, "bounds", "%s at %s" % [who, pos])
	var seen := _last_pos.has(unit.id)
	var before: Vector2 = _last_pos.get(unit.id, pos)
	var was_z: float = _last_z.get(unit.id, unit.z)
	var on_foot := not def.flyer and unit.z <= 0.0 and was_z <= 0.0
	var tunnel := false
	if def.burrower:
		var squad := world.get_squad(unit.squad_id)
		tunnel = squad != null and squad.tunnel_open
	# A step at the fastest pace a soldier can get (charge, catch-up) plus a full shove.
	var limit := def.speed * 2.0 / float(SimWorld.TICK_RATE) + def.radius + SLACK
	if seen and was_z == unit.z and before.distance_to(pos) > limit:
		_report(world, "jump", "%s moved %.1f px" % [who, before.distance_to(pos)])
	if world.water != null and on_foot and world.water.wet(pos, 0.0):
		_report(world, "water", "%s at %s" % [who, pos])
	if (
		world.siege != null
		and seen
		and on_foot
		and not tunnel
		and not unit.rampart_slot.is_finite()
	):
		var wall := world.siege.fortress
		if wall.side(before) != wall.side(pos):
			var y := wall.crossing_y(before, pos)
			if not wall.passage_contains(wall.section_at(y), y):
				_report(world, "wall", "%s %s -> %s" % [who, before, pos])
	_check_target(world, unit, who)
	_check_contact(world, unit, who)


func _check_target(world: SimWorld, unit: SimUnit, who: String) -> void:
	if unit.state != SimUnit.State.ATTACKING:
		return
	var target := world.get_unit(unit.target_id)
	if target == null:
		# A blow at a man who fell this tick: the target leaves the world at the tick's end.
		return
	if target.team == unit.team:
		_report(world, "target", "%s attacks his own side #%d" % [who, target.id])
		return
	var gap := CombatRules.gap_between(unit.pos, unit.def.radius, target.pos, target.def.radius)
	var squad := world.get_squad(unit.squad_id)
	var reach := unit.def.attack_range + UnitAI.STICKY_REACH
	if unit.def.is_ranged() and squad != null:
		reach = maxf(squad.attack_range(), UnitAI.BACKUP_REACH + UnitAI.STICKY_REACH)
	# Targets shift a step or two after the blow was decided; a dead one is fine (he fell
	# to this blow).
	# A shooter keeps ATTACKING for the tick or two his target needs to walk out of range; he
	# no longer fires (Combat checks the range when he decides), so allow him 5 %.
	var allowed := reach * (1.05 if unit.def.is_ranged() else 1.0) + SLACK * 2.0
	if target.is_alive() and gap > allowed:
		_report(world, "target", "%s %.0f px from #%d, reach %.0f" % [who, gap, target.id, reach])
	if (
		world.siege == null
		and not unit.def.is_ranged()
		and unit.target_id != _last_target.get(unit.id, unit.target_id)
	):
		_check_nearest(world, unit, target, who)


## A melee soldier who just picked [param target]: nobody alive on the other side may be
## clearly nearer (UnitAI._nearest_in_grid_reference: smallest gap, saboteurs 45 px nearer).
func _check_nearest(world: SimWorld, unit: SimUnit, target: SimUnit, who: String) -> void:
	var bonus := 45.0 if world.morale != null else 0.0
	var chosen := CombatRules.gap_between(unit.pos, unit.def.radius, target.pos, target.def.radius)
	if bonus > 0.0 and target.def.has_tag(&"saboteur"):
		chosen -= bonus
	for other in world.units:
		if other.team == unit.team or not other.is_alive() or not other.in_grid:
			continue
		var gap := CombatRules.gap_between(unit.pos, unit.def.radius, other.pos, other.def.radius)
		if bonus > 0.0 and other.def.has_tag(&"saboteur"):
			gap -= bonus
		if gap < chosen - SLACK * 2.0:
			_report(
				world,
				"nearest",
				"%s took #%d at %.0f, #%d is at %.0f" % [who, target.id, chosen, other.id, gap]
			)
			return


func _check_contact(world: SimWorld, unit: SimUnit, who: String) -> void:
	var squad := world.get_squad(unit.squad_id)
	if squad == null or unit.withdrawing or squad.routed:
		_idle.erase(unit.id)
		_frozen.erase(unit.id)
		return
	var contact := false
	_near.clear()  # the grid appends
	world.grid.query_opponents(
		unit.pos, unit.def.radius + unit.def.attack_range + world.max_body_radius, unit.team, _near
	)
	for other in _near:
		if (
			other.is_alive()
			and other.z == unit.z
			and (
				CombatRules.gap_between(unit.pos, unit.def.radius, other.pos, other.def.radius)
				<= unit.def.attack_range
			)
		):
			contact = true
			break
	# idle: beside an enemy and not fighting (field: no wall between them)
	if (
		world.siege == null
		and contact
		and not unit.def.is_ranged()
		and unit.state != SimUnit.State.ATTACKING
		and squad.order != SimSquad.Order.RETREAT
		and squad.mode != SimSquad.Mode.RETREAT
	):
		_idle[unit.id] = _idle.get(unit.id, 0) + 1
		if _idle[unit.id] == IDLE_TICKS:
			_report(
				world,
				"idle",
				"%s (%s, %s)" % [who, SimSquad.Mode.keys()[squad.mode], state_name(unit)]
			)
	else:
		_idle.erase(unit.id)
	# stuck: means to walk, out of contact, and has not moved
	if unit.state == SimUnit.State.MOVING and not contact:
		if not _frozen.has(unit.id) or _frozen_at[unit.id].distance_to(unit.pos) > 1.0:
			_frozen[unit.id] = 0
			_frozen_at[unit.id] = unit.pos
		_frozen[unit.id] += 1
		if _frozen[unit.id] == STUCK_TICKS:
			_report(
				world, "stuck", "%s at %s (%s)" % [who, unit.pos, SimSquad.Mode.keys()[squad.mode]]
			)
	else:
		_frozen.erase(unit.id)


func _check_overlaps(world: SimWorld) -> void:
	var still: Dictionary[String, int] = {}
	for unit in world.units:
		if not unit.is_alive() or not unit.in_grid:
			continue
		_near.clear()  # the grid appends
		world.grid.query_radius(unit.pos, unit.def.radius + world.max_body_radius, _near)
		for other in _near:
			if other.id <= unit.id or not other.is_alive() or other.z != unit.z:
				continue
			if other.def.has_tag(&"civilian") or unit.def.has_tag(&"civilian"):
				continue
			var depth := (unit.def.radius + other.def.radius) * 0.5
			if unit.pos.distance_to(other.pos) >= depth:
				continue
			var key := "%d-%d" % [unit.id, other.id]
			still[key] = _overlap.get(key, 0) + 5
			if still[key] == OVERLAP_TICKS:
				_report(world, "overlap", "#%d and #%d" % [unit.id, other.id])
	_overlap = still


static func state_name(unit: SimUnit) -> String:
	return SimUnit.State.keys()[unit.state]
