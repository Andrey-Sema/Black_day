extends RefCounted
## At most two ordinary player commands. Nothing here simulates a ladder or a shot.
## Observe the native owner every tick because an attacker can board between bot pulses.

const Plan = preload("res://tools/act1_pale_plan.gd")
const INGRESS: Array[Vector2] = [Vector2(1024, 736), Vector2(912, 649), Vector2(692, 554)]
const NORTH_DESCENT := Vector2(1040, 432)
const MAX_PUSHES: int = 2

var _source: Replay
var _plan: Plan
var _pushed: Dictionary[int, bool] = {}
var _machines: Dictionary[int, bool] = {}
var _pending_tick: int = -1
var _pending_engine: int = -1


func _init(source: Replay, plan: Plan) -> void:
	_source = source
	_plan = plan


func preflight(world: SimWorld, state: CampaignState) -> String:
	if (
		world.tick != 0
		or world.cpp_generation <= 0
		or world.cpp_failed
		or world.commander == null
		or world.commander.enemy_tactics != 0
		or world.siege.keep.hp != DataConvert.to_int(state.fort.get("keep_hp"), -1)
		or not world.validate().is_empty()
	):
		return "the native bridge owner did not project the paid morning"
	if _plan.shields.is_empty():
		return _check_general(world, state)
	if (
		_plan.shields.size() != MAX_PUSHES
		or _plan.screen.size() != Plan.COVER.size()
		or world.supplies.powder != 0
		or world.siege.powder_hp != 0
		or world.siege.incidents.gate_broken
	):
		return "the native bridge owner did not project the powder-free garrison"
	var fort := world.siege.fortress
	for site in Plan.TOWER_SITES:
		var tower := world.siege.tower_near(site)
		if tower == null or tower.site != site or tower.profile.id != &"crossbow" or tower.hp <= 0:
			return "the native bridge owner did not project crossbow tower %d" % site
	for roster_id in _plan.shields:
		var squad := Plan.deployed(world, roster_id)
		if not _check_wall(squad, fort, _plan.shields[roster_id]):
			return "no real living shield formation on the prescribed bridge modules"
	return _check_screen(world)


static func _check_general(world: SimWorld, state: CampaignState) -> String:
	for row in state.roster:
		if str(row.get("kind")) != "captain" or not row.has(CampaignDeployment.SPOT):
			continue
		var squad := Plan.deployed(world, DataConvert.to_int(row.get("id"), -1))
		if squad != null and squad.is_alive():
			var body: SimUnit = squad.members[0]
			if (
				body.hp > 0
				and body.z == 0
				and world.siege.fortress.courtyard_bounds().has_point(body.pos)
			):
				return ""
	return "the native owner did not project the ordinary protected General position"


static func _check_wall(squad: SimSquad, fort: SiegeFortress, modules: PackedInt32Array) -> bool:
	if squad == null or not squad.is_alive() or squad.def.id != &"rondashier":
		return false
	for index in modules:
		var part := fort.segment(index)
		if part == null or part.hp < part.max_hp or not _on_module(squad, fort, part):
			return false
	return true


func _check_screen(world: SimWorld) -> String:
	var fort := world.siege.fortress
	var overlaps := PackedInt32Array([0, 0, 0])
	var elite_lanes := PackedInt32Array([0, 0])
	var index := 0
	for roster_id in _plan.screen:
		var squad := Plan.deployed(world, roster_id)
		if (
			squad == null
			or not squad.is_alive()
			or squad.team != 0
			or not squad.def.is_ranged()
			or squad.def.has_tag(&"gunpowder")
			or squad.anchor.distance_to(_plan.screen[roster_id]) > 15.0
		):
			return "native formation did not occupy the quoted powder-free screen"
		var visible := PackedInt32Array([0, 0, 0])
		for body in squad.members:
			if not _on_ground(world, body):
				return "a screen soldier did not start on legal clear ground"
			for lane in INGRESS.size():
				if _sees(fort, body, INGRESS[lane]):
					visible[lane] = 1
			if squad.def.id == &"badh_rodakh":
				if index == 0 and _sees(fort, body, NORTH_DESCENT):
					elite_lanes[0] = 1
				if index == 4 and _sees(fort, body, INGRESS[0]):
					elite_lanes[1] = 1
		for lane in INGRESS.size():
			overlaps[lane] += visible[lane]
		index += 1
	var crossed := 0
	for count in overlaps:
		crossed += int(count >= 2)
	if crossed < 2 or elite_lanes != PackedInt32Array([1, 1]):
		return "native deployment does not cover the bridge's observed descent lanes"
	print("Act I paid bridge ground screen: native overlapping squads %s." % str(overlaps))
	return ""


static func _sees(fort: SiegeFortress, body: SimUnit, point: Vector2) -> bool:
	return (
		body.pos.distance_to(point) <= body.def.attack_range
		and not fort.blocks_line(body.pos, point, 0)
	)


static func _on_ground(world: SimWorld, body: SimUnit) -> bool:
	var radius := body.def.radius
	var field := world.siege.fortress.courtyard_bounds().grow(-radius)
	if body.z != 0 or body.hp <= 0 or not field.has_point(body.pos):
		return false
	if CampaignDeployment.well_footprint(world).grow(radius).has_point(body.pos):
		return false
	for solid in world.siege.works.solids():
		if solid.grow(radius).has_point(body.pos):
			return false
	return world.water == null or not world.water.wet(body.pos, radius)


func queue(runner: SimRunner) -> String:
	if _pushed.size() >= MAX_PUSHES:
		return ""
	var world := runner.world
	var fort := world.siege.fortress
	for engine in world.siege.machines:
		if (
			engine.hp <= 0
			or engine.profile.mode != &"access"
			or engine.state != SiegeMachine.State.ACCESS
			or _machines.has(engine.id)
		):
			continue
		var part := fort.segment(engine.target_section)
		if part == null or part.hp <= 0 or part.captured:
			continue
		var squad := _defender(world, part)
		if squad == null:
			continue
		var command := SiegeCommand.create(
			world.tick + 1, SiegeCommand.Action.PUSH, engine.id, [squad.id]
		)
		if not command.validate(world).is_empty():
			continue
		if not runner.queue_command(command):
			return "the native bridge owner rejected a normally valid ladder push"
		_source.record(command)
		_pushed[squad.id] = true
		_machines[engine.id] = true
		_pending_tick = command.tick
		_pending_engine = engine.id
		return ""
	return ""


func confirmed(runner: SimRunner) -> bool:
	if _pending_tick < 0:
		return true
	var world := runner.world
	var count := DataConvert.to_int(runner.live.owner.frame().get("commands"), -1)
	var engine := world.siege.get_machine(_pending_engine)
	if (
		world.tick != _pending_tick
		or world.cpp_ticks != world.tick
		or world.cpp_failed
		or count != _pushed.size()
		or engine == null
		or engine.hp != 0
		or not runner.live.stopped.is_empty()
	):
		return false
	print("Act I paid bridge: native ladder %d pushed at t%d." % [_pending_engine, _pending_tick])
	_pending_tick = -1
	_pending_engine = -1
	return true


func _defender(world: SimWorld, part: SiegeSegment) -> SimSquad:
	var fort := world.siege.fortress
	if not _plan.shields.is_empty():
		for roster_id in _plan.shields:
			if part.index not in _plan.shields[roster_id]:
				continue
			var squad := Plan.deployed(world, roster_id)
			if squad != null and not _pushed.has(squad.id) and _on_module(squad, fort, part):
				return squad
		return null
	for squad in world.squads:
		if (
			squad.team == 0
			and not _pushed.has(squad.id)
			and not squad.def.has_tag(&"hero")
			and _on_module(squad, fort, part)
		):
			return squad
	return null


static func _on_module(squad: SimSquad, fort: SiegeFortress, part: SiegeSegment) -> bool:
	if not squad.is_alive() or squad.routed or not squad.occupies_wall(part.index):
		return false
	for body in squad.members:
		if (
			body.hp > 0
			and body.z > 0
			and body.player_selectable
			and not body.withdrawing
			and WallPlaces.within_module(fort, part, body.pos)
		):
			return true
	return false
