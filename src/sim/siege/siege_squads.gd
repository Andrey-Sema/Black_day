class_name SiegeSquads
extends RefCounted
## Opt-in stage 3, sharing the stage-2 context. SimWorld still commits the final state.
## A failed or stale proposal disables just this experimental path for the whole battle.

static var enabled := false

var decisions := 0
var schedules := 0
var skipped := 0
var anchors := 0
var narrow := 0
var queues := 0
var landings := 0
var ladders := 0
var unsupported := 0
var rejected := 0
var _kernel: Object
var _generation: int
var _sequence := 0
var _last_squad := 0
var _last_tick := -1
var _last_pass := -1
var _last_decision := PackedInt64Array()
var _anchor := PackedFloat64Array()


static func attach(world: SimWorld) -> SiegeSquads:
	var mirror := world.grid.target_mirror
	if mirror == null or world.soldier_batch == null or world.front != null or world.water != null:
		return null
	var kernel := mirror.siege_kernel()
	if kernel == null:
		return null
	for method: StringName in [
		&"battle_version", &"open_battle", &"squad_schedule", &"squad_anchor", &"squad_placement"
	]:
		if not kernel.has_method(method):
			return null
	var rules := PackedFloat64Array(
		[
			SquadAI.COHESION_EASE,
			SquadAI.COHESION_SLOW,
			SquadAI.COHESION_STOP,
			SquadAI.ENGAGED_SPEED,
			SquadAI.STRAGGLER_PATIENCE,
			SimWorld.TICK_RATE
		]
	)
	var generation := world.get_instance_id()
	if kernel.call(&"battle_version") != 1 or not kernel.call(&"open_battle", generation, rules):
		return null
	SoldierBatch.retire(world)
	if world.siege_soldiers == null:
		return null
	var result := SiegeSquads.new()
	result._kernel = kernel
	result._generation = generation
	return result


func _fail() -> void:
	rejected += 1
	_kernel = null
	_last_squad = 0


func _key(world: SimWorld, squad: SimSquad) -> PackedInt64Array:
	return PackedInt64Array(
		[_generation, world.tick, _sequence + 1, squad.id, squad.get_instance_id()]
	)


func _schedule(world: SimWorld, squad: SimSquad, phase: int, flags: int) -> PackedInt64Array:
	if _kernel == null:
		return PackedInt64Array()
	var request := _key(world, squad)
	request.append_array(
		PackedInt64Array(
			[
				phase,
				SimSchedule.squad_think if phase == 0 else SimSchedule.doze,
				world.squad_passes if phase == 0 else world.unit_passes,
				squad.thought_pass if phase == 0 else squad.updated_pass,
				flags,
				squad.thought_tick,
				squad.retarget_phase,
				SquadAI.RETARGET_PERIOD,
				1
			]
		)
	)
	var answer: PackedInt64Array = _kernel.call(&"squad_schedule", request)
	if (
		answer.size() != 4
		or answer[0] != _sequence + 1
		or answer[1] not in [0, 1]
		or answer[2] < 0
		or answer[3] not in [0, 1]
	):
		_fail()
		return PackedInt64Array()
	_sequence += 1
	return answer


func thinks(world: SimWorld, squad: SimSquad) -> int:
	var urgent := squad.think_now or squad.thinks_every_tick or world.wake_all
	if not urgent and squad.target_squad_id != -1:
		var target := world.get_squad(squad.target_squad_id)
		urgent = (
			target == null
			or not target.is_alive()
			or target.routed
			or (squad.def.can_brace() and target.def.has_tag(&"cavalry"))
		)
	var answer := _schedule(world, squad, 0, int(urgent))
	if answer.is_empty():
		return -1
	decisions += 1
	_last_tick = world.tick
	_last_squad = squad.get_instance_id()
	_last_pass = world.squad_passes
	_last_decision = answer
	return answer[1]


func has_decision(world: SimWorld, squad: SimSquad) -> bool:
	return (
		squad.deciding
		and _last_tick == world.tick
		and _last_pass == world.squad_passes
		and _last_squad == squad.get_instance_id()
	)


func elapsed() -> int:
	return _last_decision[2]


func retarget_due() -> bool:
	return _last_decision[3] != 0


## -2 = unsupported, -1 = doze, otherwise the number of missed passes to compensate.
func slept(world: SimWorld, squad: SimSquad, marching: bool) -> int:
	var awake := (
		not squad.settled
		or marching
		or squad.think_now
		or squad.routed
		or squad.mode != SimSquad.Mode.HOLD
		or squad.target_squad_id != -1
		or squad.anchor != squad.prev_anchor
	)
	var answer := _schedule(world, squad, 1, int(awake))
	if answer.is_empty():
		return -2
	schedules += 1
	if answer[1] != 0:
		skipped += 1
		return -1
	return answer[2]


## The waypoint is resolved once by the current order (including engine queues,
## field danger and detours). The native command owns slot scatter, gate checks,
## wait, pace, facing and the swept map step. Never write an unvalidated result.
func move_anchor(
	world: SimWorld,
	squad: SimSquad,
	waypoint: Vector2,
	stop: float,
	factor: float,
	face: bool,
	routed: bool
) -> int:
	if (
		_kernel == null
		or world.siege == null
		or world.water != null
		or world.front != null
		or squad.wall_section >= 0
		or world.grid.target_mirror == null
	):
		unsupported += 1
		return -1
	if not world.siege_soldiers._refresh(world.siege):
		world.siege_soldiers._retire(world)
		_fail()
		return -1
	var wild := 0.0
	if squad.def.has_tag(&"wild") and world.morale != null:
		wild = world.db.rules.tactics.wild_pace
		if wild <= 0.0:
			unsupported += 1
			return -1
	var right := squad.slot_right()
	var bounds := world.bounds
	_anchor.clear()
	_anchor.append_array(
		PackedFloat64Array(
			[
				squad.anchor.x,
				squad.anchor.y,
				squad.facing.x,
				squad.facing.y,
				waypoint.x,
				waypoint.y,
				stop,
				factor,
				squad.pace(),
				squad.def.speed,
				squad.def.radius,
				squad.slot_files(),
				right.x,
				right.y,
				squad.spacing(),
				squad.straggler_wait,
				int(face),
				int(routed),
				wild,
				int(squad.def.flyer or squad.tunnel_open),
				bounds.position.x,
				bounds.position.y,
				bounds.end.x,
				bounds.end.y
			]
		)
	)
	var at := _anchor.size()
	_anchor.resize(at + squad.members.size() * 5)
	for member in squad.members:
		_anchor[at] = member.pos.x
		_anchor[at + 1] = member.pos.y
		_anchor[at + 2] = member.slot_index
		_anchor[at + 3] = int(member.withdrawing)
		_anchor[at + 4] = member.engaged_ticks
		at += 5
	var reply: PackedFloat64Array = _kernel.call(&"squad_anchor", _key(world, squad), _anchor)
	if (
		reply.size() != 8
		or reply[0] != _sequence + 1
		or not Vector2(reply[1], reply[2]).is_finite()
		or not Vector2(reply[3], reply[4]).is_finite()
		or not is_finite(reply[5])
		or reply[5] < 0
		or reply[6] not in [0.0, 1.0]
		or reply[7] not in [0.0, 1.0]
	):
		_fail()
		return -1
	_sequence += 1
	anchors += 1
	narrow += int(reply[7])
	squad.anchor = Vector2(reply[1], reply[2])
	squad.facing = Vector2(reply[3], reply[4])
	squad.straggler_wait = int(reply[5])
	return int(reply[6])


func _place(
	world: SimWorld, squad: SimSquad, packet: PackedFloat64Array, limit: int
) -> PackedFloat64Array:
	if _kernel == null or world.siege == null or world.grid.target_mirror == null or squad.id <= 0:
		return PackedFloat64Array()
	if not world.siege_soldiers._refresh(world.siege):
		world.siege_soldiers._retire(world)
		_fail()
		return PackedFloat64Array()
	var reply: PackedFloat64Array = _kernel.call(&"squad_placement", _key(world, squad), packet)
	if (
		reply.size() != 5
		or reply[0] != _sequence + 1
		or not is_finite(reply[1])
		or reply[1] < 0
		or reply[1] > limit
		or floorf(reply[1]) != reply[1]
		or not Vector2(reply[2], reply[3]).is_finite()
		or not is_finite(reply[4])
		or reply[4] < 0
	):
		_fail()
		return PackedFloat64Array()
	_sequence += 1
	return reply


func waiting(
	world: SimWorld, squad: SimSquad, desired: Vector2, outward: float, along: bool
) -> Vector2:
	var packet := PackedFloat64Array(
		[
			2 if along else 1,
			desired.x,
			desired.y,
			outward,
			WaitingLine.WAIT_GAP,
			WaitingLine.WALL_SLOTS,
			WaitingLine.WAIT_LINE,
			squad.anchor.x,
			squad.anchor.y,
			squad.def.radius,
			squad.width(),
			squad.back_extent()
		]
	)
	for other in world.allied_squads(squad.team):
		if (
			other == squad
			or other.team != squad.team
			or other.mode != SimSquad.Mode.HOLD
			or other.routed
			or other.wall_section >= 0
			or not other.is_alive()
		):
			continue
		packet.append_array(
			PackedFloat64Array(
				[
					other.id,
					other.anchor.x,
					other.anchor.y,
					other.def.radius,
					other.width(),
					other.back_extent()
				]
			)
		)
	var answer := _place(world, squad, packet, 1)
	if answer.is_empty():
		return Vector2.INF
	queues += 1
	return Vector2(answer[2], answer[3])


func landing(
	world: SimWorld, squad: SimSquad, desired: Vector2, keep_clear: Rect2
) -> PackedFloat64Array:
	if squad.id <= 0 or squad.members.is_empty() or squad.wall_section >= 0:
		return PackedFloat64Array()
	var area := world.siege.fortress.courtyard_bounds()
	var packet := PackedFloat64Array(
		[
			3,
			area.position.x,
			area.position.y,
			area.size.x,
			area.size.y,
			keep_clear.position.x,
			keep_clear.position.y,
			keep_clear.size.x,
			keep_clear.size.y,
			desired.x,
			desired.y,
			squad.anchor.x,
			squad.anchor.y,
			DefenderGround.STEP,
			DefenderGround.LOCAL_RINGS,
			squad.def.radius,
			squad.members.size(),
			0,
			0
		]
	)
	for member in squad.members:
		var slot := squad.slot_position(member.slot_index)
		packet.append(slot.x)
		packet.append(slot.y)
	for building in world.siege.works.buildings:
		if building.hp > 0:
			var rect := SiegeBuilding.footprint(building.point)
			packet.append_array(
				PackedFloat64Array([rect.position.x, rect.position.y, rect.size.x, rect.size.y])
			)
			packet[17] += 1
	for body in world.units:
		if body.squad_id != squad.id and body.z <= 0.0 and body.is_alive() and body.in_grid:
			packet.append(body.pos.x)
			packet.append(body.pos.y)
			packet.append(body.def.radius)
			packet[18] += 1
	var answer := _place(world, squad, packet, 1)
	if not answer.is_empty():
		landings += 1
	return answer


func ladder(
	world: SimWorld,
	squad: SimSquad,
	machine: SiegeMachine,
	entry: Vector2,
	outward: Vector2,
	nearby: bool
) -> PackedFloat64Array:
	var delay := roundi(world.siege.catalog.number("climb_seconds") * SimWorld.TICK_RATE)
	var packet := PackedFloat64Array(
		[
			4,
			squad.anchor.x,
			squad.anchor.y,
			entry.x,
			entry.y,
			outward.x,
			outward.y,
			squad.def.radius,
			SiegeBattle.MOUNT_DISTANCE,
			int(nearby),
			int(squad.climb_machine == machine.id),
			squad.climb_at,
			delay
		]
	)
	if nearby:
		for other in world.allied_squads(squad.team):
			if (
				other != squad
				and other.climb_machine == machine.id
				and other.wall_section < 0
				and not other.routed
				and other.is_alive()
			):
				packet.append(other.anchor.x)
				packet.append(other.anchor.y)
				packet.append(other.def.radius)
	var answer := _place(world, squad, packet, 4)
	if not answer.is_empty():
		ladders += 1
	return answer


func apply_ladder(
	world: SimWorld,
	squad: SimSquad,
	machine: SiegeMachine,
	entry: Vector2,
	outward: Vector2,
	nearby: bool,
	modules: PackedInt32Array
) -> int:
	var answer := ladder(world, squad, machine, entry, outward, nearby)
	if answer.is_empty():
		return -1
	match int(answer[1]):
		0, 1:
			squad.climb_machine = -1
			if answer[1] == 1:
				SquadAI.move_for_siege(world, squad, entry, 12.0)
			return int(answer[1])
		2:
			return int(SiegeOrders._queue_for_ladder(world, squad, entry, outward))
		3, 4:
			squad.climb_machine = machine.id
			squad.climb_at = int(answer[4])
			if answer[1] == 4:
				var section := world.siege.fortress.segment(machine.target_section)
				world.siege.mount(world, squad, section, -1, modules)
				squad.climb_machine = -1
				return 0
			squad.mode = SimSquad.Mode.HOLD
			return 1
	return -1
