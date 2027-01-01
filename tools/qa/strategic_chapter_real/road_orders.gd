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
	var gate_y := wall.center(gate).y
	var tick := world.tick + 1
	var danger := -1
	var best := INF
	for tower: SiegeTower in EngineAim.towers(world.siege):
		if tower.section < 0 or tower.section >= wall.segments.size():
			continue
		var section := wall.segment(tower.section)
		if section == null or section.hp <= 0 or tower.profile.damage <= 0:
			continue
		var distance := absf(tower.point(wall).y - gate_y)
		if distance <= 420.0 and distance < best:
			best = distance
			danger = section.index
	var ranged_alive := false
	var ram_alive := false
	for machine in world.siege.machines:
		if not machine.active() or machine.profile.mode == &"camp":
			continue
		ram_alive = ram_alive or machine.profile.id == &"ram"
		if EngineAim.shoots(machine):
			ranged_alive = true
			if danger >= 0 and (not sent.has(machine.id) or machine.target_section != danger):
				sent[machine.id] = true
				_queue(campaign, AssaultPlayerCommand.order_engine(tick, machine.id, danger), stats)
				return
			if danger < 0 and not sent.has(machine.id) and gate.hp > 0:
				sent[machine.id] = true
				_queue(
					campaign, AssaultPlayerCommand.order_engine(tick, machine.id, gate.index), stats
				)
				return
			continue
		if sent.has(machine.id) or machine.state == SiegeMachine.State.ACCESS:
			continue
		sent[machine.id] = true
		var target := -1
		if machine.profile.mode == &"access":
			var near := INF
			for section in wall.segments:
				if (
					section.hp <= 0
					or section.gate
					or section.bare
					or section.closed
					or section.tower_profile != &""
				):
					continue
				var distance := absf(wall.center(section).y - gate_y)
				if distance < near:
					near = distance
					target = section.index
		elif gate.hp > 0:
			target = gate.index
		if target >= 0:
			_queue(campaign, AssaultPlayerCommand.order_engine(tick, machine.id, target), stats)
			return
	var force := world.assault_player
	# Replace one destroyed ranged engine if nearby live towers still cover the gate.
	if not ranged_alive and danger >= 0 and not sent.has(-91):
		sent[-91] = true
		var price := DataConvert.to_int(force.engine_offers.get(&"bombard", -1))
		if price > 0 and force.gold_left() - price >= 300:
			if _queue(campaign, AssaultPlayerCommand.hire_engine(tick, &"bombard"), stats):
				return
	if gate.hp > 0 and not ram_alive and not sent.has(-90):
		sent[-90] = true
		var price := DataConvert.to_int(force.engine_offers.get(&"ram", -1))
		if price > 0 and force.gold_left() - price >= 300:
			if _queue(campaign, AssaultPlayerCommand.hire_engine(tick, &"ram"), stats):
				return
	# Fill with real owner-quoted offers only. No medic phantom offer, no
	# free bodies. At most twelve purchases, enough to spend the remaining purse.
	var roster: Array[StringName] = [
		&"swordsman",
		&"crossbowman",
		&"pikeman",
		&"archer",
		&"pavise",
		&"halberdier",
		&"swordsman",
		&"crossbowman",
		&"archer",
		&"swordsman",
		&"pikeman",
		&"archer"
	]
	var owner := campaign.battle.presentation_runner().live.owner
	if world.tick > 0:
		for index in roster.size():
			var key := -100 - index
			if sent.has(key):
				continue
			sent[key] = true
			var kind := roster[index]
			if not owner._quotes.has(kind):
				continue
			var price := DataConvert.to_int(force.offers.get(kind, -1))
			if price > 0 and force.gold_left() - price >= 100 and force.room_left() > 0:
				if _queue(campaign, AssaultPlayerCommand.hire(tick, kind), stats):
					return
	# Aiming at the keep before the vulnerable approach is cleared wastes men.
	# Hold the infantry while viable artillery clears the visible gate threats;
	# after six minutes try the actual assault even if a tower remains.
	var ready := gate.passable()
	for machine in world.siege.machines:
		ready = ready or (machine.active() and machine.state == SiegeMachine.State.ACCESS)
	if (ready and danger < 0) or world.tick >= 360 * SimWorld.TICK_RATE:
		sent[-50] = true
		var ranged_turn := DataConvert.to_bool(sent.get(-51, false))
		var group := PackedInt32Array()
		for id: int in ids:
			if world.get_squad(id).def.is_ranged() == ranged_turn:
				group.append(id)
		sent[-51] = not ranged_turn
		if group.is_empty():
			group = ids
		_queue(campaign, AttackMoveCommand.create(tick, group, world.siege.keep.point), stats)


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
		if campaign.battle.world().assault_player != null:
			print(
				"ASSAULT_ORDER ",
				JSON.stringify(
					{
						"tick": campaign.battle.world().tick,
						"accepted": true,
						"command": command.to_dict()
					}
				)
			)
		return true
	stats["refused"] += 1
	stats["last_refusal"] = campaign.battle.presentation_runner().refusal
	if campaign.battle.world().assault_player != null:
		print(
			"ASSAULT_ORDER ",
			JSON.stringify(
				{
					"tick": campaign.battle.world().tick,
					"accepted": false,
					"command": command.to_dict(),
					"reason": stats["last_refusal"]
				}
			)
		)
	return false
