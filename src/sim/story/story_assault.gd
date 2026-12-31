class_name StoryAssault
extends RefCounted
## Expedition state belongs to a single battle/replay. The army progresses normally, but
## the garrison, fort, treasury and hardening cannot travel back into the defense branch.

const Realized = preload("res://src/sim/story/realized_expedition_spec.gd")
const KEEP_ORDERS_V1 := "expedition_keep_orders_v1"
const REACH_MARGIN := 180.0
const CAMP_X := 1160.0
const STEP := 105.0
const MAX_ENGINE_PURCHASES := 12
const KIT: Array[StringName] = [&"ram", &"ladder", &"bombard", &"catapult"]
const GARRISON_TEMPLATES: Array[String] = ["line", "special", "brace", "screen"]

var starting_gold: int
var enemy_budget: int
var offers: Dictionary[StringName, int] = {}
var engine_offers: Dictionary[StringName, int] = {}
var engine_purchases: int
var defender_powder: int
var field_camp: StoryFieldCamp
var director: ExpeditionDirector
var garrison_response: StoryGarrisonResponse
var prioritize_keep: bool
var hired: Array[SimSquad] = []
var room: int
var spent: int
var vigor: int
var escalation: int
var staged_engines := PackedVector2Array()


## The player can hold, withdraw or manoeuvre in the courtyard. Only an order across a
## closed wall reserves a ladder; an existing usable passage has priority.
static func access_goal(world: SimWorld, squad: SimSquad) -> Vector2:
	var wall := world.siege.fortress
	var target := world.get_squad(squad.order_target_id)
	var goal := squad.order_point
	if squad.order == SimSquad.Order.ATTACK and target != null:
		goal = target.anchor
	if not goal.is_finite():
		return Vector2.INF
	var court := wall.courtyard_bounds()
	if not court.has_point(goal) or court.has_point(squad.anchor):
		return Vector2.INF
	if wall.nearest_passage(squad.anchor, goal, squad.def.radius) != null:
		return Vector2.INF
	return goal


## The command's shared destination, before its squads spread into formation.
static func keep_order_at(world: SimWorld, point: Vector2) -> bool:
	if (
		world.assault_player == null
		or not world.assault_player.prioritize_keep
		or world.siege == null
		or world.siege.keep == null
	):
		return false
	var keep := world.siege.keep
	return point.distance_squared_to(keep.point) <= keep.radius * keep.radius


static func eligible(def: UnitDef, legacy: bool = false) -> bool:
	var hireable := def.is_hireable() if legacy else def.is_player_offer()
	return hireable and not def.flyer and not def.has_tag(&"mercenary")


static func bind_state(state: CampaignState, db: GameDB) -> void:
	state.story_assault = db.story != null and db.story.is_assault(state.story_id)
	if state.story_assault:
		var parameters := db.rules.director
		var max_bonus := 0
		for bonus in parameters.story_assault_bonus:
			max_bonus = maxi(max_bonus, bonus)
		state.expedition_limit = _funded_budget(
			db.rules.economy, parameters.story_daily_enemy_cap, max_bonus
		)
	else:
		state.expedition_limit = 0


static func _funded_budget(economy: RulesCatalog.Economy, enemy_gold: int, bonus: int) -> int:
	var purse := enemy_gold * economy.expedition_gold_percent / 100
	return purse * (100 + bonus) / 100 + economy.story_expedition_opening_bonus


static func fund(state: CampaignState, db: GameDB) -> void:
	var enemy := StoryEnemyBudget.expedition(state, db)
	state.open_balance("expedition", enemy * state.economy.expedition_gold_percent / 100)


static func configure(state: CampaignState, db: GameDB, replay: Replay) -> void:
	replay.setup_id = "story_assault"
	replay.setup["story_assault"] = true
	replay.setup["expedition_field_v1"] = true
	replay.setup[KEEP_ORDERS_V1] = true
	if state.phase == CampaignState.Phase.MORNING:
		replay.setup["expedition_preparing"] = true
	replay.setup.erase("commander")
	replay.setup["raid"] = false
	var configuration: Dictionary = replay.setup["campaign"]
	configuration["story_budget"] = StoryEnemyBudget.expedition(state, db)
	var test_gold := state.ledger.test_daily_amount(state.day)
	if test_gold >= 0 and not state.verified:
		configuration[CampaignLedger.TEST_DAILY_REASON] = test_gold
	configuration["fortress_director_v1"] = ExpeditionDirector.select(state, db)
	var row := db.story.nodes[state.story_id]
	if StoryCatalog.authored_expedition(row):
		configuration[StoryCatalog.EXPEDITION_CONTRACT] = true
	var geometry := StoryCatalog.WorldGeometry.KEY
	if row.has(geometry):
		configuration[geometry] = row.duplicate(true)[geometry]
		if StoryCatalog.WorldGeometry.valid(configuration[geometry], db.siege, true):
			configuration[geometry] = {
				"field": StoryCatalog.WorldGeometry.ASSAULT_FIELD, "shape": 0
			}
	var garrison_key := ExpeditionDirector.GARRISON_KEY
	if row.has(garrison_key):
		var draft: Variant = row[garrison_key]
		configuration[garrison_key] = (draft as Array).duplicate() if draft is Array else draft
	if not state.expedition_front.is_empty():
		configuration["expedition_front"] = state.expedition_front.duplicate(true)
	var quotes: Dictionary = {}
	for kind: StringName in db.units:
		var def := db.get_unit(kind)
		if eligible(def) and CampaignBattle.raid_refusal(state, def).is_empty():
			quotes[String(kind)] = state.hire_price(def, false)
	if not state.expedition_works.is_empty():
		configuration["expedition_works"] = ExpeditionPlan.write(state.expedition_works)
	if not state.expedition_stage.is_empty():
		configuration[ExpeditionEngineStage.KEY] = ExpeditionEngineStage.write(
			state.expedition_stage
		)
	configuration["expedition_offers"] = quotes
	configuration["expedition_room"] = maxi(0, state.squad_cap() - state.roster.size())


static func from_replay(db: GameDB, replay: Replay) -> SimWorld:
	var world := SimWorld.new(db, replay.rng_seed, db.siege.march_field())
	world.attacker_controlled = true
	world.army_balance = DataConvert.to_bool(replay.setup.get(SideStats.ARMY_BALANCE))
	world.siege_tuning = DataConvert.to_bool(replay.setup.get(SideStats.TUNING_V2))
	world.castle_balance = DataConvert.to_bool(replay.setup.get(BattleSetup.CASTLE_BALANCE))
	var raw: Variant = replay.setup.get("campaign")
	if not raw is Dictionary or not CampaignCodec.valid_battle(raw as Dictionary, db):
		world.report("invalid story assault configuration")
		return world
	var configuration := raw as Dictionary
	var mission := str(configuration.get("mission", ""))
	if db.story == null or not db.story.is_assault(mission):
		world.report("invalid story assault mission")
		return world
	var row := db.story.nodes[mission]
	var contract := StoryCatalog.EXPEDITION_CONTRACT
	if (
		configuration.has(contract)
		and (
			not configuration[contract] is bool
			or not DataConvert.to_bool(configuration[contract])
			or not StoryCatalog.expedition_geometry_supported(row)
			# The replay's castle field is the player's home building count, not its enemy shape.
			or not StoryCatalog.expedition_front_supported(configuration)
		)
	):
		world.report("unsupported authored expedition geometry")
		return world
	var geometry := StoryCatalog.WorldGeometry.KEY
	if not Realized.accepts_map(db, replay):
		world.report("unsupported expedition map descriptor")
		return world
	var garrison_key := ExpeditionDirector.GARRISON_KEY
	if (
		configuration.has(garrison_key)
		and (
			not configuration.has("fortress_director_v1")
			or not ExpeditionDirector.garrison_valid(configuration[garrison_key], db, row)
		)
	):
		world.report("invalid expedition garrison")
		return world
	var assault := StoryAssault.new()
	world.assault_player = assault
	assault.prioritize_keep = DataConvert.to_bool(replay.setup.get(KEEP_ORDERS_V1))
	var field_support := DataConvert.to_bool(replay.setup.get("expedition_field_v1"))
	assault.field_camp = StoryFieldCamp.new(db, field_support)
	if field_support:
		assault.garrison_response = StoryGarrisonResponse.new()
	world.morale = BattleMorale.new(
		DataConvert.to_bool(replay.setup.get(BattleMorale.WOUNDED_ROUTES))
	)
	var rules := db.rules.director
	assault.enemy_budget = clampi(
		DataConvert.to_int(configuration.get("story_budget")), 0, rules.story_daily_enemy_cap
	)
	var act := DataConvert.to_int(row["act"], 1)
	var limit := _funded_budget(
		db.rules.economy, assault.enemy_budget, rules.story_assault_bonus[act - 1]
	)
	if configuration.has("fortress_director_v1"):
		var policy := DataConvert.to_int(configuration["fortress_director_v1"], -1)
		if (
			policy < 0
			or policy >= ExpeditionDirector.COUNT
			or (
				configuration.has("expedition_front")
				and not ExpeditionFront.valid(configuration["expedition_front"], db, mission)
			)
		):
			world.report("invalid expedition defense")
			return world
		assault.director = ExpeditionDirector.new(policy, assault.enemy_budget)
		limit = assault.enemy_budget * db.rules.economy.expedition_gold_percent / 100
	# Only the explicit replay of a funded test dawn receives this allowance.
	var test_gold := DataConvert.to_int(configuration.get(CampaignLedger.TEST_DAILY_REASON))
	limit += clampi(test_gold, 0, CampaignLedger.TEST_DAILY_GOLD)
	if DataConvert.to_bool(replay.setup.get(BattleSetup.TRIAL)):
		limit = maxi(limit, db.rules.economy.gold_limit)
	assault.starting_gold = clampi(DataConvert.to_int(configuration.get("gold")), 0, limit)
	assault.room = clampi(DataConvert.to_int(configuration.get("expedition_room")), 0, 100)
	assault.vigor = clampi(DataConvert.to_int(configuration.get("challenge")), -1, 1) + 1
	assault.escalation = clampi(DataConvert.to_int(configuration.get("escalation")), 0, 100)
	assault._read_offers(db, configuration.get("expedition_offers"), not world.castle_balance)
	var supplies := configuration.duplicate()
	# Only field stocks and equipment. Defensive works, school and doctrines do not buff
	# the enemy castle or draw from the player's supply.
	for key: String in ["armor", "hungry", "buildings", "books", "doctrine"]:
		supplies.erase(key)
	world.supplies = BattleSupplies.new(supplies, db.rules.economy, world.siege_tuning)
	ArmyGear.install(world, configuration)
	assault.defender_powder = db.rules.economy.defender_powder
	for kind in KIT:
		var price: int = rules.engine_cost.get(String(kind), 0)
		if price > 0:
			assault.engine_offers[kind] = price
	if assault.director == null:
		SiegeSetup.install(world, false)
	else:
		world.siege = SiegeBattle.new(db.siege, world.bounds)
	var siege := world.siege
	if (
		world.castle_balance
		and (assault.director == null or not configuration.has("expedition_front"))
	):
		siege.fortress.reshape(db.siege, act)
		RingTurrets.install(siege, act)
		if siege.ring_turrets != null:
			siege.ring_turrets.arm(world)
	if (
		configuration.has(geometry)
		and not StoryCatalog.WorldGeometry.matches(siege.fortress, db.siege, 0, true)
	):
		world.siege = null
		world.report("expedition map topology does not match its descriptor")
		return world
	var term := DataConvert.to_int(configuration.get("deadline"))
	term = clampi(term, CampaignBattle.MIN_DEADLINE, CampaignBattle.MAX_DEADLINE)
	term = maxi(rules.story_assault_min_seconds, term) * SimWorld.TICK_RATE
	siege.assault_end = term * rules.story_assault_time_percent / 100
	var clock := StoryCatalog.term(configuration, "clock")
	if clock > 0:
		siege.assault_end = clock * SimWorld.TICK_RATE
	StoryOpening.install(world, configuration)
	if assault.director != null:
		assault.director.install(world, row, configuration)
	else:
		assault._garrison(world, row)
	if not assault._stage(world, configuration):
		world.report("invalid expedition engine staging")
		return world
	assault._engines(world)
	if assault.director != null:
		ExpeditionFront.restore_camp(world, configuration.get("expedition_front", {}) as Dictionary)
	ExpeditionPlan.install(world, configuration.get("expedition_works"))
	assault._army(world, configuration)
	PlayerCaptainDeployment.install(world, configuration)
	BattleSetup.install_talk(world, replay)
	if not DataConvert.to_bool(replay.setup.get("expedition_preparing")):
		siege.message("Order your siege engines, then breach the wall and take the keep.")
	return Realized.publish(world, replay)


func _read_offers(db: GameDB, raw: Variant, legacy: bool) -> void:
	if not raw is Dictionary:
		return
	var quotes := raw as Dictionary
	for kind: StringName in db.units:
		var def := db.get_unit(kind)
		var quote := DataConvert.to_int(quotes.get(String(kind)), -1)
		if eligible(def, legacy) and quote >= 1:
			offers[kind] = quote


func _garrison(world: SimWorld, row: Dictionary) -> void:
	var faction: Dictionary = world.db.factions.factions.get(str(row.get("faction")), {})
	var purse := enemy_budget * world.db.rules.director.story_garrison_percent / 100
	var act := DataConvert.to_int(row["act"], 1)
	var cap := world.db.rules.director.story_garrison_squads[act - 1]
	for i in cap:
		var fallback := "archer" if i % 4 == 1 else "swordsman"
		var kind := StringName(str(faction.get(GARRISON_TEMPLATES[i % 4], fallback)))
		var def := world.db.get_unit(kind)
		var price := maxi(1, def.cost_gold)
		if price > purse:
			continue
		purse -= price
		if world.opening == null or not world.opening.defer_garrison(i, cap, kind):
			deploy_garrison(world, i, kind)


func deploy_garrison(world: SimWorld, i: int, kind: StringName) -> void:
	if director != null:
		director.place(world, i, kind)
		return
	var wall := world.siege.fortress
	var gate := wall.gate_index
	var stride := maxi(2, wall.lane_stride)
	var def := world.db.get_unit(kind)
	var sign_y := -1 if i % 2 == 0 else 1
	var lane := posmod(gate + sign_y * (1 + (i / 2) % 5) * stride, wall.segments.size())
	var section := wall.segments[lane]
	var at := wall.face(section, 0, 132.0 + (i / 10) * STEP)
	if i == 0:
		at = world.siege.keep.point + Vector2.RIGHT * 95.0
	var squad := world.spawn_squad(kind, 0, at, Vector2.RIGHT)
	squad.stance = SimSquad.Stance.HOLD_GROUND
	var plan := WallPlaces.plan(world, squad, lane)
	if def.is_ranged() and not plan.is_empty():
		if world.siege.mount(world, squad, wall.segments[plan[0]], 0, plan):
			return
	DefenderGround.place(world, squad, at)


func _army(world: SimWorld, configuration: Dictionary) -> void:
	var roster: Array = configuration["roster"]
	var camp := camp_area(world.siege.fortress)
	for entry: Dictionary in roster:
		var fit := DataConvert.to_int(entry["fit"])
		if fit <= 0:
			continue
		var kind := StringName(str(entry["kind"]))
		var def := world.db.get_unit(kind)
		if not eligible(def, true) and not def.has_tag(&"mercenary"):
			continue  # existing human mercenaries may follow; none are sold outside their camp
		var desired := _post(entry, camp)
		var at := _muster(world, def, desired, fit)
		if not at.is_finite():
			world.report("no room for assault roster squad: %s" % kind)
			continue
		var squad := _spawn(world, kind, at, fit)
		world.supplies.deployment[DataConvert.to_int(entry["id"])] = squad.id
		HeroProgress.configure(squad, entry, world.db.rules.progress)
		Settlement.equip(world, squad, entry)
		squad.awareness = clampi(DataConvert.to_int(entry.get("aware")), 0, 3)


func _stage(world: SimWorld, config: Dictionary) -> bool:
	if not config.has(ExpeditionEngineStage.KEY):
		return true
	if director == null:
		return false
	var front: Dictionary = config.get("expedition_front", {})
	var works: Variant = config.get("expedition_works", {})
	var inherited: Dictionary = front.get("camp", {})
	if not works is Dictionary:
		return false
	staged_engines = ExpeditionEngineStage.read(
		config[ExpeditionEngineStage.KEY], world.siege.fortress, works as Dictionary, inherited
	)
	return (
		not staged_engines.is_empty() and ExpeditionEngineStage.ground_clear(world, staged_engines)
	)


func _engines(world: SimWorld) -> void:
	var siege := world.siege
	var wall := siege.fortress
	var gate := wall.segments[wall.gate_index]
	for i in KIT.size():
		var pos := wall.face(gate, 1, CAMP_X + (i / 2) * STEP)
		pos.y += (-1 if i % 2 == 0 else 1) * (60.0 + 85.0 * i)
		if not staged_engines.is_empty():
			pos = staged_engines[i]
		siege.add_machine(KIT[i], gate.index, world.clamp_to_field(pos))


func _spawn(world: SimWorld, kind: StringName, at: Vector2, fit: int = -1) -> SimSquad:
	var squad := world.spawn_squad(kind, 1, at, Vector2.LEFT, fit)
	squad.stance = SimSquad.Stance.HOLD_GROUND
	CampWorks.harden(world, squad, vigor, escalation)
	return squad


func gold_left() -> int:
	return starting_gold - spent


func room_left() -> int:
	return room - hired.size()


func buy(world: SimWorld, kind: StringName) -> void:
	var camp := camp_area(world.siege.fortress)
	var rally := field_camp.at(&"barracks")
	var spawn_at := rally + Vector2.RIGHT * STEP if rally.is_finite() else camp.get_center()
	var at := _muster(world, world.db.get_unit(kind), spawn_at)
	if not at.is_finite():
		world.siege.message("No free ground for another squad.")
		return
	var squad := _spawn(world, kind, at)
	hired.append(squad)
	spent += offers[kind]


func engine_room(world: SimWorld) -> int:
	return maxi(
		0,
		mini(
			KIT.size() - world.siege.active_engine_count(), MAX_ENGINE_PURCHASES - engine_purchases
		)
	)


func buy_engine(world: SimWorld, kind: StringName) -> void:
	var siege := world.siege
	var wall := siege.fortress
	var point := wall.face(wall.segments[wall.gate_index], 1, CAMP_X)
	for offset in 8:
		var at := point + Vector2(0.0, (offset - 4) * STEP)
		if not world.bounds.grow(-REACH_MARGIN).has_point(at):
			continue
		var occupied := false
		for engine in siege.machines:
			if engine.active() and engine.pos.distance_squared_to(at) < STEP ** 2 * 0.5:
				occupied = true
				break
		if occupied:
			continue
		siege.add_machine(kind, wall.gate_index, at)
		engine_purchases += 1
		spent += engine_offers[kind]
		return
	siege.message("No room for another siege engine.")


static func camp_area(wall: SiegeFortress) -> Rect2:
	var edge := wall.bounds.end - Vector2.ONE * REACH_MARGIN
	var start := Vector2(
		minf(wall.x + CAMP_X, edge.x - STEP), wall.bounds.position.y + REACH_MARGIN
	)
	return Rect2(start, edge - start)


static func _post(entry: Dictionary, camp: Rect2) -> Vector2:
	var pos := SquadCommand.read_point(entry.get(CampaignDeployment.SPOT))
	return pos.clamp(camp.position, camp.end) if pos.is_finite() else Vector2.INF


static func post(wall: SiegeFortress, rows: Array[Dictionary], point: Vector2) -> String:
	var camp := camp_area(wall)
	if not camp.grow(REACH_MARGIN * 0.5).has_point(point):
		return "Post your squads in the assault camp."
	var files := maxi(1, floori(camp.size.y / STEP))
	for i in rows.size():
		var pos := (
			point
			+ Vector2(
				(i / files) * STEP, ((i % files) - mini(files, rows.size()) * 0.5 + 0.5) * STEP
			)
		)
		pos = pos.clamp(camp.position, camp.end)
		rows[i].erase(CampaignDeployment.WALL)
		rows[i].erase(CampaignDeployment.MODULES)
		rows[i].erase(CampaignDeployment.SEATS)
		rows[i][CampaignDeployment.SPOT] = [pos.x, pos.y]
	return ""


static func _muster(world: SimWorld, def: UnitDef, origin: Vector2, fit: int = -1) -> Vector2:
	var camp := camp_area(world.siege.fortress)
	var center := origin if origin.is_finite() else camp.get_center()
	var shape := SimSquad.new(-1, 1, def, center, Vector2.LEFT)
	for i in def.squad_size if fit < 0 else fit:
		var unit := SimUnit.new(-1, def, 1, center)
		unit.slot_index = i
		shape.members.append(unit)
	shape.set_formation(FormationDef.Kind.TIGHT, world.db.formations[FormationDef.Kind.TIGHT])
	var near: Array[SimUnit] = []
	if origin.is_finite() and _fits(world, shape, center, near):
		return center
	if origin.is_finite() and world.assault_player.field_camp.at(&"barracks").is_finite():
		for offset: Vector2 in [
			Vector2(0, -STEP), Vector2(0, STEP), Vector2(STEP, 0), Vector2(-STEP, 0)
		]:
			var at := (center + offset).clamp(camp.position, camp.end)
			if _fits(world, shape, at, near):
				return at
	var rows := maxi(1, ceili(camp.size.y / STEP))
	var columns := maxi(1, ceili(camp.size.x / STEP))
	for x in columns:
		for y in rows:
			var at := camp.position + Vector2(x + 0.5, y + 0.5) * STEP
			if camp.has_point(at) and _fits(world, shape, at, near):
				return at
	return Vector2.INF


static func _fits(world: SimWorld, shape: SimSquad, at: Vector2, near: Array[SimUnit]) -> bool:
	var radius := shape.def.radius
	var safe := world.bounds.grow(-radius)
	for unit in shape.members:
		var point := at + shape.slot_position(unit.slot_index) - shape.anchor
		if not safe.has_point(point) or world.assault_player.field_camp.covers(point, radius):
			return false
		if world.tick == 0:
			for site in world.assault_player.staged_engines:
				if ExpeditionEngineStage.pad(site).grow(radius).has_point(point):
					return false
		near.clear()
		world.grid.query_radius(point, radius + world.max_body_radius, near)
		for other in near:
			if other.pos.distance_squared_to(point) < (radius + other.def.radius) ** 2:
				return false
	return true


func checksum(world: SimWorld) -> int:
	var orders := PackedInt32Array()
	for engine in world.siege.machines:
		orders.append(engine.id if engine.player_ordered else -engine.id)
	var result := hash(
		[
			starting_gold,
			enemy_budget,
			spent,
			orders,
			hired.size(),
			defender_powder,
			engine_purchases
		]
	)
	if director == null:
		return result
	return hash([result, director.policy, director.purse, director.spent, director.patrols])


static func settle(state: CampaignState, world: SimWorld) -> bool:
	var assault := world.assault_player
	if assault == null:
		return false
	# Campaign stores the paid hires, not the battle's enemy walls or work bonuses.
	var troop_spent := 0
	for squad in assault.hired:
		var kind := squad.def.id
		var price := assault.offers[kind]
		if price > state.gold:
			continue
		state.pay("hire", price)
		troop_spent += price
		world.supplies.deployment[state.next_id] = squad.id
		state.reinforce(world.db.get_unit(kind))
	if assault.field_camp.spent > 0:
		state.pay("build", assault.field_camp.spent)
	if assault.spent > troop_spent + assault.field_camp.spent:
		state.pay("engines", assault.spent - troop_spent - assault.field_camp.spent)
	if assault.director != null and world.get_winner() != 1:
		return ExpeditionFront.withdraw(state, world)
	if world.get_winner() != 1:
		state.phase = CampaignState.Phase.DEFEAT
		state.summary = "The assault failed. Load a checkpoint to retry."
		return true
	state.phase = CampaignState.Phase.NIGHT
	state.powder = mini(state.powder_cap(), world.supplies.powder)
	state.mana = world.supplies.mana
	var before := state.roster.size()
	CampaignCasualties.update_after_battle(state, world)
	state.last_rating = CampaignBattle.rating(state.economy, before - state.roster.size())
	if assault.director != null:
		state.phase = CampaignState.Phase.VICTORY
		state.expedition_front.clear()
		state.expedition_works.clear()
		state.expedition_stage.clear()
	state.summary = "The keep is taken."
	var grade_gold := CampaignRating.gold(state.last_rating) if world.castle_balance else 0
	var bonus := world.supplies.kill_bonus() + grade_gold
	if bonus > 0:
		var earned := state.earn("assault", bonus)
		if earned > 0:
			state.summary += "\nBattle reward: +%d gold" % earned
	state.check_integrity()
	return true
