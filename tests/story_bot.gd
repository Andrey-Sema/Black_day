class_name StoryBot
extends RefCounted
## The scripted garrison used by the story content tests (tests/sim/test_story.gd) and by the
## difficulty survey (tools/difficulty_survey.gd). One copy, so the survey always measures the
## tested bot. It prepares the keep the same way every day and gives only scripted orders:
## no micro and no hero abilities, so its hold rate is a lower bound for players.
## The veteran (prepare and fight with veteran = true; difficulty_survey --bot=veteran) plays
## like a player who knows the game: it pays for food and repairs, keeps a melee reserve,
## uses heroes, intercepts breaches and fights engines without stripping the ramparts.

## Towers the bot adds with gold left after its basic preparation, nearest to the gate first.
const SPARE_TOWERS: Array[StringName] = [&"crossbow", &"crossbow", &"arquebus", &"arquebus"]
## Squads it hires after the towers and their upgrades, while gold and room allow.
const SPARE_SQUADS: Array[StringName] = [&"arquebusier", &"archer"]
## Spending the surplus (spend_surplus): gold kept back, the buildings it adds in order (the
## castle twice), and towers further from the gate (offsets from the gate's section).
const SURPLUS_RESERVE: int = 400
const SURPLUS_BUILDINGS: Array[String] = ["castle", "infirmary", "chapel", "castle", "armory"]
const SURPLUS_SECTIONS: Array[int] = [-3, 3, -4, 4]
const SURPLUS_TOWERS: Array[StringName] = [&"crossbow", &"crossbow", &"arrow", &"arrow"]
## Barracks the bot raises before the buildings that help in battle; the rest of
## economy.max_barracks come after them (big_garrison only: seven barracks of six squads took
## the gold the cathedral and the infirmary had before).
const SURPLUS_BARRACKS: int = 5
## The squad limits the bot fills by default, those before the big garrison (December 2026):
## base squads, the hard keep's, squads a barracks, barracks, keep places, and how many times
## a doctrine card's squad places grew. The story tests replay its mornings with these armies.
const LEGACY_SQUAD_CAP: int = 19
const LEGACY_HARD_CAP: int = 17
const LEGACY_BARRACKS_SQUADS: int = 4
const LEGACY_MAX_BARRACKS: int = 5
const LEGACY_KEEP_SLOTS: int = 2
const LEGACY_DOCTRINE_SHARE: int = 3
## The veteran's battle orders: how often it looks (ticks), how many enemies within a hero's
## reach are worth his ability, and how often the shooters retarget the worst engine.
const VETERAN_PERIOD: int = SimWorld.TICK_RATE
const HERO_CROWD: int = 4
const FOCUS_PERIOD: int = 5 * SimWorld.TICK_RATE

## Whether the bot fills the whole keep (tools/army_capacity.gd) instead of the old limits.
static var big_garrison: bool = false


## Morning preparation. The basic one (smithy, repairs, cannon towers, archers up to 22 fit
## soldiers, powder) left about half the gold unspent; unless [param thrifty], the bot then
## spends the rest the way a sensible player would: damage towers beside the gate, their
## power upgrades, then shooters. difficulty_survey --bot=thrifty measures the old bot.
static func prepare(
	db: GameDB, state: CampaignState, thrifty: bool = false, veteran: bool = false
) -> void:
	if veteran and not thrifty:
		VeteranCampaignBot.prepare(db, state)
		study(db, state)
		post_unassigned_shooters(db, state)
		return
	_basic(db, state)
	if not thrifty:
		spend_rest(db, state)

	post_unassigned_shooters(db, state)


## The scripted player posts shooters using the same preparation order as a human.
## The new well muster is for unassigned squads; it is not a free wall deployment.
static func post_unassigned_shooters(db: GameDB, state: CampaignState) -> void:
	if state.story_assault or not state.can_manage():
		return
	var wall := _fortress(db, state)
	var center := wall.segments.size() / 2
	var assigned := 0
	var offsets: Array[int] = [0, -1, 1, -2, 2]
	for row in state.roster:
		var def := db.get_unit(StringName(str(row["kind"])))
		if (
			not def.is_ranged()
			or not def.has_tag(&"infantry")
			or DataConvert.to_int(row["fit"]) <= 0
		):
			continue
		if row.has(CampaignDeployment.WALL) or row.has(CampaignDeployment.SPOT):
			assigned += 1
			continue
		var offset := offsets[assigned % offsets.size()] * wall.lane_stride
		var segment := wall.segments[clampi(center + offset, 0, wall.segments.size() - 1)]
		var point := Vector2(wall.x, segment.center())
		if wall.ring != null and wall.west_field and assigned % 3 == 1:
			# One squad in three watches the rear, beside its gates in turn.
			var flanks := west_gate_flanks(wall)
			if not flanks.is_empty():
				var west := wall.ring.segment(flanks[assigned / 3 % flanks.size()])
				if _post_whole(db, state, row, wall.ring.rect(west).get_center()):
					assigned += 1
					continue
		if _post_whole(db, state, row, point):
			assigned += 1


## Posts the squad on a whole free frontage near [param point]. Squeezing every shooter into the
## gaps leaves the courtyard without a reserve: Raven Keep then falls on its third day.
static func _post_whole(db: GameDB, state: CampaignState, row: Dictionary, point: Vector2) -> bool:
	var ids := PackedInt32Array([DataConvert.to_int(row["id"])])
	var wall := _fortress(db, state)
	if wall.ring == null:
		return CampaignDeployment.post(state, db, ids, point).is_empty()
	var siege := SiegeBattle.new(db.siege, wall.field)
	CampaignFort.restore(siege, CampaignBuildings.ready_fort(state, db))
	wall = siege.fortress  # with today's breaches, gates and towers
	var taken: Dictionary[int, bool] = {}
	for modules: PackedInt32Array in CampaignDeployment.assigned_modules(state, db, wall).values():
		for id in modules:
			taken[id] = true
	var fit := DataConvert.to_int(row["fit"])
	var section := CampaignDeployment._post_section(wall, point)
	var free := WallPlaces.plan_modules(wall, section, fit, taken)
	return (
		not free.is_empty() and CampaignDeployment.post(state, db, ids, point, free[0]).is_empty()
	)


## Spends the gold left after the basic preparation: towers first, then troops, keeping
## [param reserve] gold for the next morning.
static func spend_rest(db: GameDB, state: CampaignState, reserve: int = SURPLUS_RESERVE) -> void:
	var wall := _fortress(db, state)
	var gate := wall.segments.size() / 2
	var stride := wall.lane_stride
	var sections: Array[int] = [gate - stride, gate + stride, gate - 2 * stride, gate + 2 * stride]
	if wall.ring != null and wall.west_field:
		# A third of the enemy comes from the west (70/30): a sensible player covers the
		# western gates with half of the spare towers.
		var west := west_gate_flanks(wall)
		for i in mini(2, west.size()):
			sections[2 + i] = west[i]
	var built: Array[int] = []
	for i in sections.size():
		var section := sections[i]
		if buy_tower(db, state, section, SPARE_TOWERS[i], reserve).is_empty():
			built.append(section)
	for section in built:
		CampaignFort.change(state, db, SiegeCommand.Action.UPGRADE_POWER, section, &"")
	if state.building_count("war_school") == 0:
		state.build(db, "war_school")  # arquebusiers are tier 4 (0.16.0)
	_hire_spares(db, state, _surplus_buildings_price(state) + reserve if big_garrison else 0)
	spend_surplus(db, state, reserve)


## Gold still left once the keep is full (0.17.0): the bot used to sit on thousands with no
## room for more squads. A sensible player raises barracks and hires into them, builds the
## castle up and the buildings that help in battle, then towers further from the gate and
## their upgrades, keeping [param reserve] for the next morning's food and repairs.
static func spend_surplus(db: GameDB, state: CampaignState, reserve: int = SURPLUS_RESERVE) -> void:
	_raise_barracks(db, state, reserve, mini(SURPLUS_BARRACKS, barracks_limit(state)))
	for kind: String in SURPLUS_BUILDINGS:
		if kind == "chapel" and state.working("cathedral"):
			continue
		if _affords(state, kind, reserve):
			if kind == "chapel":
				# Keep the former sanctuary's footprint in the scripted baseline. Player
				# chapel placement is independent of the regression bot's preparations.
				var fort := CampaignBuildings.ready_fort(state, db)
				var siege := SiegeBattle.new(db.siege, CampaignFort.field_for(db, fort))
				CampaignFort.restore(siege, fort)
				var spot := CampaignBuildings.default_site(siege, "cathedral", 0)
				state.build(db, kind, spot)
			else:
				state.build(db, kind)
	if big_garrison:
		_raise_barracks(db, state, reserve, state.economy.max_barracks)
	var wall := _fortress(db, state)
	var gate := wall.segments.size() / 2
	var stride := wall.lane_stride
	var walls := wall.segments.size()
	for i in SURPLUS_SECTIONS.size():
		var section := gate + SURPLUS_SECTIONS[i] * stride
		if section < 0 or section >= walls or state.gold < reserve * 2:
			continue
		if buy_tower(db, state, section, SURPLUS_TOWERS[i], reserve).is_empty():
			CampaignFort.change(state, db, SiegeCommand.Action.UPGRADE_POWER, section, &"")
	while state.gold >= reserve * 2 and state.stock("mana").is_empty():
		pass  # the market's crystal packs, a few a day
	study(db, state)


## Barracks while the keep is full, up to [param limit], each filled with spare squads.
static func _raise_barracks(db: GameDB, state: CampaignState, reserve: int, limit: int) -> void:
	while (
		state.roster.size() >= room(state)
		and state.building_count("barracks") < limit
		and _affords(state, "barracks", reserve)
	):
		if not state.build(db, "barracks").is_empty():
			break
		_hire_spares(db, state)


## Rear (western) sections beside the western gates, nearest the keep's road first.
static func west_gate_flanks(wall: SiegeFortress) -> Array[int]:
	var rear := wall.ring.rear_sections()
	var flanks: Array[int] = []
	for i in rear.size():
		if not rear[i].gate:
			continue
		for j: int in [i - 1, i + 1]:
			if j >= 0 and j < rear.size() and not rear[j].gate and rear[j].index not in flanks:
				flanks.append(rear[j].index)
	var middle := wall.center(wall.segments[wall.gate_index]).y
	flanks.sort_custom(
		func(a: int, b: int) -> bool:
			return (
				absf(wall.ring.center(wall.ring.segment(a)).y - middle)
				< absf(wall.ring.center(wall.ring.segment(b)).y - middle)
			)
	)
	return flanks


static func _fortress(db: GameDB, state: CampaignState) -> SiegeFortress:
	return SiegeFortress.new(db.siege, CampaignFort.field_for(db, state.fort))


## Spare squads while there is room and [param keep] gold stays after each hire.
static func _hire_spares(db: GameDB, state: CampaignState, keep: int = 0) -> void:
	for kind in SPARE_SQUADS:
		var price := state.hire_price(db.get_unit(kind))
		while (
			state.roster.size() < room(state)
			and state.gold - price >= keep
			and state.hire(db, kind).is_empty()
		):
			pass


## The barracks the bot raises at most: the keep's own limit with big_garrison, else the old.
static func barracks_limit(state: CampaignState) -> int:
	var limit := state.building_limit("barracks")
	return limit if big_garrison else mini(limit, LEGACY_MAX_BARRACKS)


## The squads the bot fills the keep up to: the keep's own limit with big_garrison, else that
## limit less what the big garrison added (LEGACY_*).
static func room(state: CampaignState) -> int:
	var cap := state.squad_cap()
	if big_garrison:
		return cap
	var economy := state.economy
	var keep := (
		KeepWorks.squad_slots(state.keep_rules, state.keep) if state.keep_rules != null else 0
	)
	var doctrine := Doctrine.value(state, "squad_slots")
	var cut := keep - mini(keep, LEGACY_KEEP_SLOTS) + doctrine - doctrine / LEGACY_DOCTRINE_SHARE
	if state.story_assault:
		var barracks := economy.barracks_squads + economy.barracks_upgrade_squads
		cut += economy.squad_cap - LEGACY_SQUAD_CAP
		cut += barracks * economy.max_barracks
		cut -= (LEGACY_BARRACKS_SQUADS + economy.barracks_upgrade_squads) * LEGACY_MAX_BARRACKS
	elif CampaignEvents.hard(state):
		cut += state.event_rules.hard_squad_cap - LEGACY_HARD_CAP
	else:
		cut += economy.squad_cap - LEGACY_SQUAD_CAP
	if not state.story_assault:
		var extra := economy.barracks_squads - LEGACY_BARRACKS_SQUADS
		cut += extra * state.building_count("barracks")
	return cap - cut


## Gold the surplus buildings still to raise would cost. A big keep (0.30: room for 80
## squads) has room for spares worth all the morning's gold, and the bot hired them instead
## of the cathedral and the infirmary a player raises first.
static func _surplus_buildings_price(state: CampaignState) -> int:
	var total := 0
	var planned: Dictionary[String, int] = {}
	for kind: String in SURPLUS_BUILDINGS:
		planned[kind] = planned.get(kind, 0) + 1
	for kind: String in planned:
		var missing := mini(planned[kind], state.building_limit(kind) - state.building_count(kind))
		if missing > 0 and state.can_build(kind):
			total += state.building_price(kind) * missing
	return total


static func _affords(state: CampaignState, kind: String, reserve: int) -> bool:
	return state.can_build(kind) and state.gold - state.building_price(kind) >= reserve


static func _basic(db: GameDB, state: CampaignState) -> void:
	if not state.buildings.has("market"):
		state.build(db, "market")  # food for the garrison (0.17.0): hungry, it fights at -20%
	staff_smithy(db, state, 140)
	var wall := _fortress(db, state)
	var gate := wall.segments.size() / 2
	var stride := wall.lane_stride
	for section: int in [gate, gate - stride, gate + stride, gate - 2 * stride, gate + 2 * stride]:
		for i in 3:
			CampaignFort.change(state, db, SiegeCommand.Action.REPAIR, section, &"")
	var node: Dictionary = db.story.nodes.get(state.story_id, {})
	if node.get("objective") == "gates":
		buy_tower(db, state, wall.gate_index - stride, &"cannon", 140)
	buy_tower(db, state, gate, &"cannon", 140)
	CampaignFort.change(state, db, SiegeCommand.Action.UPGRADE_POWER, gate, &"")
	while state.fit_count() < 22 and state.hire(db, &"archer").is_empty():
		pass
	state.stock("powder")


## The survey bot uses the same market and staffed smithy as a human player.
static func staff_smithy(db: GameDB, state: CampaignState, reserve: int) -> void:
	if not state.working("market"):
		return
	if not state.buildings.has("smithy") and _affords(state, "smithy", reserve):
		state.build(db, "smithy")
	if state.reserve < 2 and not state.buildings.has("house") and _affords(state, "house", reserve):
		state.build(db, "house")
	for i in range(state.smithy_crew, 2):
		if not CampaignSmithy.crew(state, 1).is_empty():
			break


static func buy_tower(
	db: GameDB, state: CampaignState, section: int, kind: StringName, reserve: int
) -> String:
	var profile: SiegeProfile = db.siege.towers.get(kind)
	if profile == null:
		return "Choose a tower."
	if CampaignSmithy.requires_forge(kind) and not CampaignSmithy.staffed(state):
		return CampaignSmithy.HEAVY_LOCK
	var ruin := _ruin_on(db, state, section)
	if ruin >= 0:
		return _rebuild_tower(db, state, section, ruin, reserve)
	var price := Doctrine.discount(state, "fort_percent", profile.cost)
	if state.metal < state.town_rules.tower_metal:
		if state.gold >= reserve + price + state.stock_price("metal"):
			state.stock("metal")
	if state.gold < reserve + price:
		return "Not enough gold for optional work."
	return CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, section, kind)


## Site of a ruined tower on wall [param section], or -1: no new tower fits beside it.
static func _ruin_on(db: GameDB, state: CampaignState, section: int) -> int:
	var siege := SiegeBattle.new(db.siege, _fortress(db, state).field)
	CampaignFort.restore(siege, CampaignBuildings.ready_fort(state, db))
	for tower in siege.towers_on(section):
		if tower.hp == 0:
			return tower.site
	return -1


## Raises the ruin at [param site] again and mends it while gold above [param reserve] lasts.
static func _rebuild_tower(
	db: GameDB, state: CampaignState, section: int, site: int, reserve: int
) -> String:
	var price := CampaignTowerRepair.price(state) + state.economy.tower_rebuild_surcharge
	var notice := "Not enough gold for optional work."
	for i in ceili(100.0 / state.economy.tower_repair_percent):
		if state.gold < reserve + price:
			break
		var done := CampaignFort.change(
			state, db, SiegeCommand.Action.REPAIR_TOWER, section, &"", site
		)
		if not done.is_empty():
			return done if i == 0 else ""
		notice = ""
		price = CampaignTowerRepair.price(state)
	return notice


## Keep works bought with [param renown] the way the bot spends it: one rank at a time in
## turn, artillery first, then masonry, then the garrison.
static func buy_keep(rules: KeepRules, renown: int) -> Dictionary:
	var ranks := {}
	var left := renown
	var bought := true
	while bought:
		bought = false
		for branch: String in ["artillery", "masonry", "garrison"]:
			var cost := KeepWorks.next_cost(rules, ranks, branch)
			if cost > 0 and cost <= left:
				ranks[branch] = KeepWorks.rank(ranks, branch) + 1
				left -= cost
				bought = true
	return ranks


## Doctrine ranks the bot studies with the crystals it holds (0.18.0): one rank at a time in
## turn, the army first, then the Science of Lies, the castle, the house and the ledger.
static func study(db: GameDB, state: CampaignState) -> void:
	var bought := true
	while bought:
		bought = false
		for branch: String in ["war", "lies", "castle", "house", "ledger"]:
			if Doctrine.buy(state, db, branch).is_empty():
				bought = true


## Crystals a player holds before scene [param id] after winning every scene before it in
## the story order with a good rating: the start, the victories, bosses, the story's mana
## rewards and one crystal a day from enemy mages and flyers (no market purchases).
static func crystals_before(db: GameDB, id: String) -> int:
	var rules := db.rules.doctrine
	var crystals := rules.start_crystals
	for earlier in db.story.order:
		if earlier == id:
			break
		var row: Dictionary = db.story.nodes[earlier]
		var days := DataConvert.to_int(row["days"])
		crystals += days * (rules.victory_crystals[1] + 1)
		crystals += rules.boss_crystals if DataConvert.to_bool(row.get("boss")) else 0
		crystals += rules.relic_crystals if str(row.get("reward")) == "mana" else 0
	return crystals


## Renown a player has before scene [param id] after winning every scene before it in the
## story order (one per scene, one more for a boss).
static func renown_before(db: GameDB, id: String) -> int:
	var renown := 0
	for earlier in db.story.order:
		if earlier == id:
			break
		var row: Dictionary = db.story.nodes[earlier]
		renown += 1 + int(DataConvert.to_bool(row.get("boss")))
	return renown


## Plays the battle [param state] has begun until it ends or its deadline passes and returns
## the finished world; the caller checks the winner and settles the campaign.
static func fight(db: GameDB, state: CampaignState, veteran: bool = false) -> SimWorld:
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	if world.front != null and world.front.objective == "sortie":
		order_sortie(world)
	while world.get_winner() == SimWorld.NO_WINNER and world.tick < world.siege.assault_end:
		world.step()
		if veteran and world.tick % VETERAN_PERIOD == 2:
			use_heroes(world)
			if world.siege.phase == SiegeBattle.Phase.ASSAULT:
				VeteranCampaignBot.intercept(world)
				VeteranCampaignBot.engines(world)
		elif not veteran and world.tick % FOCUS_PERIOD == 1:
			if world.front != null and world.front.objective in ["boss", "gates"]:
				focus_threat(world)
	return world


## The veteran's heroes use their ability (HeroCommand) as soon as it is ready with at least
## HERO_CROWD enemies in its reach.
static func use_heroes(world: SimWorld) -> void:
	var reach := world.db.rules.heroes.reach
	for squad in world.squads:
		if squad.team != 0 or squad.routed or not squad.def.has_tag(&"hero"):
			continue
		if squad.support_ready > world.tick or squad.members.is_empty():
			continue
		var crowd := 0
		for unit in world.units:
			if unit.team != 0 and unit.is_alive():
				if unit.pos.distance_squared_to(squad.anchor) <= reach * reach:
					crowd += 1
		if crowd >= HERO_CROWD:
			world.queue_command(HeroCommand.create(world.tick + 1, squad.id))


## Kept as the shared entry point for the focused veteran tests.
static func stop_breaches(world: SimWorld) -> void:
	VeteranCampaignBot.intercept(world)


static func order_sortie(world: SimWorld) -> void:
	var ids := PackedInt32Array()
	for squad in world.squads:
		# This objective does not require risking the captain: his death loses the
		# battle immediately, even after demolishing the camp.
		if squad.team == 0 and not squad.def.is_ranged() and squad.def.id != &"captain":
			ids.append(squad.id)
	if not ids.is_empty():
		world.queue_command(
			SiegeCommand.create(1, SiegeCommand.Action.ATTACK_ENGINE, world.front.camp_id, ids)
		)


## The shooters on the wall the most dangerous engine works against shoot at it: the boss's
## engine when there is one (world.front), else the first engine at work.
static func focus_threat(world: SimWorld) -> void:
	var boss := world.front.boss_engine if world.front != null else -1
	var threat: SiegeMachine
	for machine in world.siege.machines:
		if machine.active() and (threat == null or machine.id == boss):
			threat = machine
	if threat == null:
		return
	var ids := PackedInt32Array()
	for squad in world.squads:
		if (
			squad.team == 0
			and squad.def.is_ranged()
			and squad.wall_section == threat.target_section
		):
			ids.append(squad.id)
	if not ids.is_empty():
		world.queue_command(
			SiegeCommand.create(world.tick + 1, SiegeCommand.Action.ATTACK_ENGINE, threat.id, ids)
		)
