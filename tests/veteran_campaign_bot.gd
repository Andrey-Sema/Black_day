class_name VeteranCampaignBot
extends RefCounted
## Tactical player for opt-in campaign surveys. Uses campaign purchases and queued commands,
## not game-balance overrides. The baseline StoryBot remains available for comparison.

const HEROES: Array[StringName] = [&"warden", &"marshal", &"captain"]
const RESERVES: Array[StringName] = [&"pikeman", &"spearman", &"swordsman", &"militia"]
const SHOOTERS: Array[StringName] = [&"archer", &"crossbowman", &"slinger"]
const RAMPART_TOWERS: Array[StringName] = [
	&"crossbow", &"arrow", &"crossbow", &"arrow", &"arrow", &"crossbow"
]
const TOWER_OFFSETS: Array[int] = [-1, 1, -2, 2, -3, 3]
const RESERVE_FIT := 8
const MAX_GARRISON_FIT := 38
## Conservative planning budget; a longer route can be reassessed on the next command cycle.
const INTERCEPT_LEGS: int = 8


static func prepare(db: GameDB, state: CampaignState) -> void:
	if not state.can_manage():
		return
	# Spending on new works must not leave tomorrow's feeding and a basic repair unfunded.
	var protected_gold := TownLife.food_cost(state) + state.economy.repair_cost
	if not state.working("market") and _can_build(state, "market", protected_gold):
		state.build(db, "market")
	var saved: Dictionary = state.fort
	var siege := SiegeBattle.new(db.siege, CampaignFort.field_for(db, saved))
	CampaignFort.restore(siege, saved)
	var wall := siege.fortress
	_repair(db, state, wall, protected_gold)
	# Make room for soldiers' next-day food before each optional hire, too.
	var reserve_fit := _reserve_fit(db, state)
	if reserve_fit < RESERVE_FIT:
		_hire(db, state, RESERVES, protected_gold)
	if not state.working("smithy") and _can_build(state, "smithy", protected_gold):
		state.build(db, "smithy")
	_hire(db, state, SHOOTERS, protected_gold)
	if not _has_hero(db, state):
		_hire(db, state, HEROES, protected_gold)
	if state.roster.size() >= state.squad_cap() and state.fit_count() < MAX_GARRISON_FIT:
		if _can_build(state, "barracks", protected_gold):
			state.build(db, "barracks")
	while state.fit_count() < MAX_GARRISON_FIT:
		if not _hire(db, state, SHOOTERS, protected_gold):
			break
	_towers(db, state, wall, protected_gold)
	var reserve := TownLife.food_cost(state) + state.economy.repair_cost
	for building: String in ["infirmary", "castle"]:
		if _can_build(state, building, reserve):
			state.build(db, building)


static func _can_build(state: CampaignState, kind: String, reserve: int) -> bool:
	return state.can_build(kind) and state.gold >= reserve + state.building_price(kind)


static func _reserve_fit(db: GameDB, state: CampaignState) -> int:
	var count := 0
	for row in state.roster:
		var kind := StringName(str(row.get("kind")))
		if db.has_unit(kind):
			var def := db.get_unit(kind)
			if not def.is_ranged() and not def.has_tag(&"hero"):
				count += DataConvert.to_int(row.get("fit"))
	return count


static func _has_hero(db: GameDB, state: CampaignState) -> bool:
	for row in state.roster:
		var kind := StringName(str(row.get("kind")))
		if db.has_unit(kind) and db.get_unit(kind).has_tag(&"hero"):
			return true
	return false


static func _hire(
	db: GameDB, state: CampaignState, choices: Array[StringName], reserve: int
) -> bool:
	var rules := TownLife.rules_of(state)
	for kind in choices:
		if not db.has_unit(kind):
			continue
		var def := db.get_unit(kind)
		var additional_food := 0
		if rules != null:
			additional_food = ceili(rules.food_tenths * def.squad_size / 10.0)
		var budget := maxi(reserve, TownLife.food_cost(state) + state.economy.repair_cost)
		if state.hire_price(def) + budget + additional_food <= state.gold:
			if state.hire(db, kind).is_empty():
				return true
	return false


static func _repair(db: GameDB, state: CampaignState, wall: SiegeFortress, reserve: int) -> void:
	var damaged: Array[SiegeSegment] = []
	for section in wall.segments:
		if section.hp < section.max_hp:
			damaged.append(section)
	if wall.ring != null:
		for section in wall.ring.pieces:
			if section.hp < section.max_hp:
				damaged.append(section)
	# Close holes before filling HP, then put gold where attackers did most damage.
	damaged.sort_custom(
		func(a: SiegeSegment, b: SiegeSegment) -> bool:
			return a.hp < b.hp if a.hp != b.hp else a.index < b.index
	)
	for section in damaged:
		var cost := CampaignFort.repair_price(state.economy, section)
		cost = Doctrine.discount(state, "repair_percent", cost)
		if state.gold - cost >= reserve:
			CampaignFort.change(state, db, SiegeCommand.Action.REPAIR, section.index, &"")


static func _towers(db: GameDB, state: CampaignState, wall: SiegeFortress, reserve: int) -> void:
	var budget := maxi(reserve, TownLife.food_cost(state) + state.economy.repair_cost)
	for i in TOWER_OFFSETS.size():
		var index := wall.gate_index + TOWER_OFFSETS[i]
		if index < 0 or index >= wall.segments.size():
			continue
		var kind := RAMPART_TOWERS[i]
		var tower: SiegeProfile = db.siege.towers.get(kind)
		if tower == null:
			continue
		var cost := Doctrine.discount(state, "fort_percent", tower.cost)
		if state.gold - cost >= budget:
			CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, index, kind)
	var upgrade := SiegeCommand.Action.UPGRADE_POWER
	var price := CampaignFort.cost_of(state.economy, upgrade)
	var upgrade_cost := Doctrine.discount(state, "fort_percent", price)
	for offset in TOWER_OFFSETS:
		var index := wall.gate_index + offset
		if index >= 0 and index < wall.segments.size() and state.gold - upgrade_cost >= budget:
			CampaignFort.change(state, db, upgrade, index, &"")
	# Replenish existing gunpowder units/towers, not a purely bow-based garrison.
	if state.powder < state.powder_cap() / 2 and _uses_powder(db, state):
		if state.gold - state.stock_price("powder") >= budget:
			state.stock("powder")


static func _uses_powder(db: GameDB, state: CampaignState) -> bool:
	var works: Dictionary = state.fort.get("works", {})
	var wall_towers: Dictionary = state.fort.get("towers", {})
	var towers := wall_towers.values()
	towers.append_array(works.get("towers", []) as Array)
	for row: Dictionary in towers:
		var tower: SiegeProfile = db.siege.towers.get(StringName(str(row.get("kind"))))
		if tower != null and (tower.mode == &"ball" or tower.id in [&"mortar", &"arquebus"]):
			return true
	for row in state.roster:
		var kind := StringName(str(row.get("kind")))
		if db.has_unit(kind) and db.get_unit(kind).has_tag(&"gunpowder"):
			return true
	return false


## Assign just enough local ground infantry to the breach. Do not peel every reserve off
## a second lane or order melee squads to attack flying attackers.
static func intercept(world: SimWorld, commit_general: bool = true) -> void:
	if world.siege == null:
		return
	var wall := world.siege.fortress
	var demand: Dictionary[int, int] = {}
	var intruders: Array[SimSquad] = []
	for enemy in world.squads:
		if enemy.team == 0 or enemy.routed or not enemy.is_alive() or enemy.def.flyer:
			continue
		if enemy.wall_section < 0 and wall.courtyard_bounds().has_point(enemy.anchor):
			intruders.append(enemy)
			demand[enemy.id] = maxi(1, enemy.members.size())
	if intruders.is_empty():
		return
	for squad in world.squads:
		if squad.team == 0 and not squad.routed and squad.order == SimSquad.Order.ATTACK:
			if demand.has(squad.order_target_id) and squad.wall_section < 0:
				var target := world.get_squad(squad.order_target_id)
				if target != null and is_finite(_response_time(world.siege, squad, target)):
					demand[target.id] -= squad.members.size()
	var reserves: Array[SimSquad] = []
	for squad in world.squads:
		if squad.team != 0 or squad.routed or not squad.is_alive() or squad.def.is_ranged():
			continue
		if not commit_general and squad.def.id == &"captain":
			continue
		var idle := squad.order == SimSquad.Order.NONE and squad.order_queue.is_empty()
		if idle and squad.wall_section < 0 and not world.siege.tasks.has(squad.id):
			reserves.append(squad)
	while not reserves.is_empty():
		var chosen: SimSquad
		var defender: SimSquad
		var cost := INF
		for enemy in intruders:
			if demand[enemy.id] <= 0:
				continue
			for squad in reserves:
				var eta := _response_time(world.siege, squad, enemy)
				if eta < cost:
					defender = squad
					chosen = enemy
					cost = eta
		if chosen == null:
			return
		reserves.erase(defender)
		var ids := PackedInt32Array([defender.id])
		if world.queue_command(AttackCommand.create(world.tick + 1, ids, chosen.id)):
			demand[chosen.id] -= defender.members.size()


static func _response_time(siege: SiegeBattle, defender: SimSquad, intruder: SimSquad) -> float:
	var destination := intruder.anchor
	var radius := defender.def.radius
	var pos := defender.anchor
	var distance := 0.0
	for i in INTERCEPT_LEGS:
		if pos.is_equal_approx(destination):
			var eta := distance / maxf(1.0, defender.def.speed)
			return (
				eta * 0.7 if intruder.def.has_tag(&"cavalry") and defender.def.can_brace() else eta
			)
		var way := siege.fortress.ground_goal(pos, destination, radius)
		if not siege.works.is_empty():
			way = siege.works.detour(pos, way, radius)
		# Use the same collision check as an actual order, never advance a virtual
		# defender through closed masonry or keep retrying a zero-length waypoint.
		if pos.distance_squared_to(way) < 0.01:
			return INF
		if not siege.fortress.ground_step(pos, way, radius).is_equal_approx(way):
			return INF
		distance += pos.distance_to(way)
		pos = way
	return INF


## Choose a reachable local threat instead of directing every archer to an arbitrary
## engine. Leave an existing assignment alone, and use the legal push order when an
## access engine lands on an already occupied section.
static func engines(world: SimWorld) -> void:
	var siege := world.siege
	var boss := world.front.boss_engine if world.front != null else -1
	for squad in world.squads:
		if squad.team != 0 or squad.routed or not squad.is_alive() or squad.wall_section < 0:
			continue
		if siege.tasks.has(squad.id) or squad.order != SimSquad.Order.NONE:
			continue
		var threat: SiegeMachine
		var best := -INF
		var action := SiegeCommand.Action.ATTACK_ENGINE
		for machine in siege.machines:
			if not machine.active() or machine.carried() or machine.profile.mode == &"camp":
				continue
			var post := EngineAim.wall_post(siege, machine)
			if post == null or not squad.occupies_wall(post.index):
				continue
			if machine.state == SiegeMachine.State.ACCESS and machine.profile.mode == &"access":
				threat = machine
				action = SiegeCommand.Action.PUSH
				break
			if not squad.def.is_ranged() or squad.fire_mode == SimSquad.FireMode.HOLD_FIRE:
				continue
			var reach := squad.def.attack_range + squad.def.radius + 12.0
			if not SiegeOrders.in_reach(world, squad, machine.pos, reach):
				continue
			var score := _engine_value(machine, post, boss, squad.anchor.distance_to(machine.pos))
			if score > best:
				threat = machine
				best = score
		if threat != null:
			var ids := PackedInt32Array([squad.id])
			world.queue_command(SiegeCommand.create(world.tick + 1, action, threat.id, ids))


static func _engine_value(engine: SiegeMachine, post: SiegeSegment, boss: int, gap: float) -> float:
	var danger := 10.0 if engine.state != SiegeMachine.State.APPROACH else 0.0
	if engine.profile.mode in [&"access", &"dig", &"ram"]:
		danger += 10.0
	if engine.id == boss:
		danger += 20.0
	var fragility := 1.0 - float(engine.hp) / maxi(1, engine.max_hp)
	var weak_wall := 1.0 - float(post.hp) / maxi(1, post.max_hp)
	var firepower := float(engine.profile.damage) / maxi(1, engine.profile.period)
	return danger + firepower + 4.0 * fragility + 3.0 * weak_wall - gap * 0.01
