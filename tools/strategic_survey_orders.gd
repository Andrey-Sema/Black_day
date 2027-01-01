# gdlint: disable=max-returns
extends RefCounted
## Developer-only scripted public-order policy. Not a player balance verdict.

const ASSAULT_HIRES: Array[StringName] = [
	&"swordsman", &"pikeman", &"crossbowman", &"archer", &"medic"
]
const FIELD_RESERVE := 400


## Sparse public orders at most once every five or fifteen seconds. Targets are coarse present-world
## observations, no enemy schedule, RNG oracle, future positions, injected gold.
static func apply(
	campaign: StrategicCampaign, role: String, sent: Dictionary[int, bool], stats: Dictionary
) -> void:
	var world := campaign.battle.world()
	var team := 1 if role == "assault" else 0
	var ids := PackedInt32Array()
	var center := Vector2.ZERO
	for squad: SimSquad in world.allied_squads(team):
		if (
			squad.is_alive()
			and not squad.routed
			and not squad.autonomous_guard
			and not squad.def.civilian
		):
			ids.append(squad.id)
			center += squad.anchor
	if ids.is_empty():
		return
	center /= float(ids.size())
	var tick := world.tick + 1
	if role == "assault":
		_assault_order(campaign, world, ids, sent, stats)
		return
	if role == "convoy" and world.opening != null and not world.opening.complete:
		_escort_order(campaign, world, ids, sent, stats)
		return
	if role == "rout" and _post_shooter(campaign, world, ids, sent, stats):
		return
	var enemy: SimSquad
	var best := INF
	for squad: SimSquad in world.allied_squads(1 - team):
		if (
			squad.is_alive()
			and not squad.routed
			and not squad.autonomous_guard
			and not squad.def.civilian
		):
			var distance := center.distance_squared_to(squad.anchor)
			if distance < best:
				best = distance
				enemy = squad
	if enemy != null and world.siege.fortress.courtyard_bounds().has_point(enemy.anchor):
		# Keep the ranged posts and never send the entire retinue through a closed
		# gate into a mob. A nearby threat is met by a single melee squad.
		var nearest: SimSquad
		var reach := 220.0 * 220.0
		for id: int in ids:
			var squad := world.get_squad(id)
			if squad.def.is_ranged() or squad.wall_section >= 0:
				continue
			var distance := squad.anchor.distance_squared_to(enemy.anchor)
			if distance < reach:
				reach = distance
				nearest = squad
		if nearest != null:
			_queue(
				campaign,
				AttackCommand.create(tick, PackedInt32Array([nearest.id]), enemy.id),
				stats
			)


static func _assault_order(
	campaign: StrategicCampaign,
	world: SimWorld,
	ids: PackedInt32Array,
	sent: Dictionary[int, bool],
	stats: Dictionary
) -> void:
	var wall := world.siege.fortress
	var gate := wall.segments[wall.gate_index]
	var tick := world.tick + 1
	# The gate receives the ram/guns. Ladders get an intact neighboring
	# section, never a gate or tower. This is the ordinary visible UI command.
	for machine in world.siege.machines:
		if (
			sent.has(machine.id)
			or not machine.active()
			or machine.profile.mode == &"camp"
			or machine.state == SiegeMachine.State.ACCESS
		):
			continue
		sent[machine.id] = true
		var ladder: bool = machine.profile.mode == &"access"
		var target := -1
		var near := INF
		var aim := world.siege.keep.point.y if ladder else wall.center(gate).y
		for segment in wall.segments:
			if (
				segment.hp <= 0
				or (
					ladder
					and (
						segment.gate
						or segment.tower_profile != &""
						or segment.closed
						or segment.bare
					)
				)
			):
				continue
			var distance := absf(wall.center(segment).y - aim)
			if distance < near:
				near = distance
				target = segment.index
		if target >= 0:
			_queue(campaign, AssaultPlayerCommand.order_engine(tick, machine.id, target), stats)
			return
	# One round of ordinary temporary field hires, no free gold or infinite buys.
	var assault := world.assault_player
	if world.tick > 0:
		for index: int in ASSAULT_HIRES.size():
			var key := -100 - index
			if sent.has(key):
				continue
			sent[key] = true
			var kind := ASSAULT_HIRES[index]
			var price := DataConvert.to_int(assault.offers.get(kind, -1))
			if price > 0 and assault.gold_left() - price >= FIELD_RESERVE:
				if _queue(campaign, AssaultPlayerCommand.hire(tick, kind), stats):
					return
	# A replacement ram is bought at most once if the original has failed
	# and there is still a closed wall, with the same real purse.
	var ready := gate.passable()
	var ram_alive := false
	for machine in world.siege.machines:
		ready = ready or (machine.active() and machine.state == SiegeMachine.State.ACCESS)
		ram_alive = ram_alive or (machine.active() and machine.profile.id == &"ram")
	if not ready and not ram_alive and not sent.has(-90):
		sent[-90] = true
		var price := DataConvert.to_int(assault.engine_offers.get(&"ram", -1))
		if price > 0 and assault.gold_left() - price >= FIELD_RESERVE:
			if _queue(campaign, AssaultPlayerCommand.hire_engine(tick, &"ram"), stats):
				return
	# No early unsupported suicide into closed masonry. After the first breach
	# or ladder, the player makes the same keep-directed box selection as UI.
	# After two minutes attempt the attack regardless: no infinite stationary
	# test manufactured to avoid a bad outcome.
	if ready or world.tick >= 120 * SimWorld.TICK_RATE:
		sent[-50] = true
		_queue(campaign, AttackMoveCommand.create(tick, ids, world.siege.keep.point), stats)


static func _escort_order(
	campaign: StrategicCampaign,
	world: SimWorld,
	ids: PackedInt32Array,
	sent: Dictionary[int, bool],
	stats: Dictionary
) -> void:
	var wall := world.siege.fortress
	var gate := wall.segments[wall.gate_index]
	var tick := world.tick + 1
	# The actual convoy crosses this gate only when its leaves and grate are open.
	if gate.hp > 0 and not gate.leaves_open:
		_queue(
			campaign, SiegeCommand.create(tick, SiegeCommand.Action.OPEN_GATE, gate.index), stats
		)
		return
	if gate.hp > 0 and not gate.grate_raised:
		_queue(
			campaign, SiegeCommand.create(tick, SiegeCommand.Action.RAISE_GRATE, gate.index), stats
		)
		return
	# Two ground squads alternate escort and cover. Send separately through
	# the open gate, not one formation across the masonry.
	var active: Array[SimSquad] = []
	var reserve: SimSquad
	var reserve_distance := INF
	for id: int in ids:
		var squad := world.get_squad(id)
		if squad.wall_section >= 0:
			continue
		if sent.has(id):
			active.append(squad)
		else:
			var distance := squad.anchor.distance_squared_to(world.opening.point)
			if distance < reserve_distance:
				reserve_distance = distance
				reserve = squad
	var target := world.clamp_to_field(world.opening.point)
	if active.size() < 2 and reserve != null:
		if _queue(
			campaign, AttackMoveCommand.create(tick, PackedInt32Array([reserve.id]), target), stats
		):
			sent[reserve.id] = true
		return
	var escort: SimSquad
	var score := pow(world.opening.radius * 0.6, 2.0)
	for squad: SimSquad in active:
		var distance := squad.anchor.distance_squared_to(world.opening.point)
		if distance > score:
			score = distance
			escort = squad
	if escort != null:
		_queue(
			campaign, AttackMoveCommand.create(tick, PackedInt32Array([escort.id]), target), stats
		)
		return
	# If the convoy is actually blocked, the escort near it engages the
	# nearest visible blocking squad rather than standing next to the cart.
	if not world.opening.blocked:
		return
	var blocker: SimSquad
	var best := world.opening.radius * world.opening.radius
	for enemy: SimSquad in world.allied_squads(1):
		if enemy.is_alive() and not enemy.routed:
			var distance := enemy.anchor.distance_squared_to(world.opening.point)
			if distance < best:
				best = distance
				blocker = enemy
	if blocker != null and not active.is_empty():
		_queue(
			campaign,
			AttackCommand.create(tick, PackedInt32Array([active[0].id]), blocker.id),
			stats
		)


static func _post_shooter(
	campaign: StrategicCampaign,
	world: SimWorld,
	ids: PackedInt32Array,
	sent: Dictionary[int, bool],
	stats: Dictionary
) -> bool:
	var wall := world.siege.fortress
	for id: int in ids:
		var squad := world.get_squad(id)
		if not squad.def.is_ranged() or squad.wall_section >= 0 or sent.has(id):
			continue
		sent[id] = true
		var target := -1
		var best := INF
		for segment in wall.segments:
			if segment.hp <= 0 or segment.gate or segment.bare or segment.closed:
				continue
			var distance := squad.anchor.distance_squared_to(wall.center(segment))
			if distance < best:
				best = distance
				target = segment.index
		if target < 0:
			continue
		var order := SiegeCommand.create(
			world.tick + 1, SiegeCommand.Action.MOUNT, target, PackedInt32Array([id])
		)
		if _queue(campaign, order, stats):
			return true
	return false


static func _queue(campaign: StrategicCampaign, command: SimCommand, stats: Dictionary) -> bool:
	var problem := command.validate(campaign.battle.world())
	if not problem.is_empty():
		return false
	if campaign.queue_order(command):
		stats["accepted"] += 1
		return true
	stats["refused"] += 1
	stats["last_refusal"] = campaign.battle.presentation_runner().refusal
	return false
