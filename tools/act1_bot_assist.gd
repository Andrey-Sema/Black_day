extends RefCounted
## Tool-only reinforcement for tools/act1_play.gd (author's decision 20.12.2026: balance comes
## later; the bot must reach the end of Act 1). Never used by the game.

const DefenseBot = preload("res://tools/act1_defense_bot.gd")
const Positions = preload("res://tools/act1_bot_positions.gd")
const Garrison = preload("res://tools/act1_garrison.gd")
const HEAVY_TOWERS: Array[StringName] = [&"catapult", &"mortar"]
## Ledger reason of the reinforcement gold (CampaignLedger bounds it); a reinforced tool
## campaign is marked unverified.
const ASSIST: String = "bot_assist"
const ASSIST_TOWER: StringName = &"crossbow"
const ASSIST_ATTEMPTS: int = 64
## Rank-5 squads the reinforcement tries, best first; a locked or unknown one is skipped. They
## need the castle at rank 2, which the reinforcement buys for them.
const ELITE_MELEE: Array[StringName] = [&"swordmaster", &"guard_pike", &"faith_sword", &"gendarme"]
const ELITE_SHOOTERS: Array[StringName] = [&"musketeer", &"badh_rodakh"]


## Hires shooters and infantry for the configured gold (data/rules.json act1_bot.assist_*),
## builds the configured towers nearest the threatened lane and posts the shooters. Missing
## gold is an explicit ASSIST ledger entry. Combat rules are unchanged.
static func reinforce(db: GameDB, state: CampaignState) -> Dictionary:
	# Barracks give the yard more buildings and rank-5 squads bring their own rules, which the
	# owner does not admit on every day yet. Try them on a copy first, keep the first choice
	# whose day is still admitted: [barracks, elite].
	for choice: Array in [[true, true], [false, true], [true, false]]:
		var copy := CampaignCodec.decode(CampaignCodec.encode(state), db)
		if copy == null:
			break
		var barracks := DataConvert.to_bool(choice[0])
		var elite := DataConvert.to_bool(choice[1])
		_reinforce(db, copy, barracks, elite)
		if _admitted(db, copy):
			return _reinforce(db, state, barracks, elite)
	return _reinforce(db, state, false, false)


## Optional paid plan after the ordinary reinforced day still loses. Refuse without touching
## the morning when no plan is admitted on the same C++ owner.
static func reinforce_tactical(db: GameDB, state: CampaignState, grant_limit: int) -> Dictionary:
	if (
		grant_limit < 0
		or state.story_assault
		or state.day < 2
		or state.phase != CampaignState.Phase.MORNING
	):
		return {}
	for choice: Vector2i in [Vector2i(1, 1), Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, 0)]:
		var copy := CampaignCodec.decode(CampaignCodec.encode(state), db)
		if copy == null:
			break
		_reinforce(db, copy, choice.x != 0, choice.y != 0, grant_limit)
		if _admitted(db, copy, true):
			return _reinforce(db, state, choice.x != 0, choice.y != 0, grant_limit)
	return {}


static func _reinforce(
	db: GameDB, state: CampaignState, barracks: bool, elite: bool, grant_limit: int = -1
) -> Dictionary:
	var rules := db.rules.act1_bot
	var tactical := grant_limit >= 0
	var report := {
		"granted": 0,
		"ranged": 0,
		"melee": 0,
		"elite": 0,
		"raised": 0,
		"towers": 0,
		"barracks": barracks,
		"fed": false,
		"castle": 0,
		"dismissed": 0,
		"metal": 0,
		"upgrades": 0,
		"breaches": 0,
		"walls": 0
	}
	if tactical:
		report["grant_limit"] = grant_limit
	# A hungry garrison fights with less damage, guard and resolve (TownDrill): buy the
	# day's food again with visible gold when the market still works.
	if state.hungry and state.working("market"):
		_grant(state, TownLife.food_cost(state), report)
		TownLife.feed(state)
		report["fed"] = not state.hungry
	# A squad with nobody fit today does not deploy, but holds a place under the cap.
	report["dismissed"] = _dismiss_empty(state)
	if state.gate_broken and state.event_rules != null:
		_grant(state, state.event_rules.gate_repair_cost, report)
		CampaignEvents.repair_gate(state)
	if not tactical and state.building_count("warehouse") == 0:
		_grant(state, state.building_price("warehouse"), report)
		Garrison.rebuild(db, state, 0)
	if tactical:
		_refill_owned_magazine(db, state, rules.assist_elite_gold, report)
	_assist_smithy(db, state, report)
	if tactical:
		report["walls"] = _assist_walls(db, state, report, true)
	var kinds: Array = [DefenseBot.CampaignDay.SHOOTERS, DefenseBot.CampaignDay.MELEE]
	var budgets: Array[int] = [rules.assist_ranged_gold, rules.assist_melee_gold]
	var hired := Vector2i.ZERO
	if not tactical:
		hired = _assist_hire(db, state, kinds, budgets, barracks, report)
	report["ranged"] = hired.x
	report["melee"] = hired.y
	if elite:
		report["castle"] = _assist_castle(db, state, 2, report)
		var half := rules.assist_elite_gold / 2
		var best := _assist_hire(
			db, state, [ELITE_MELEE, ELITE_SHOOTERS], [half, half], barracks, report
		)
		report["elite"] = best.x + best.y
		if best.x + best.y == 0:
			# No castle to open rank-5 squads here: the elite gold hires regulars instead.
			var more := _assist_hire(db, state, kinds, [half, half], barracks, report)
			report["ranged"] = DataConvert.to_int(report["ranged"]) + more.x
			report["melee"] = DataConvert.to_int(report["melee"]) + more.y
	if tactical:
		hired = _assist_hire(db, state, kinds, budgets, barracks, report)
		report["ranged"] = DataConvert.to_int(report["ranged"]) + hired.x
		report["melee"] = DataConvert.to_int(report["melee"]) + hired.y
	report["metal"] = _assist_metal(state, rules.assist_towers, report)
	report["towers"] = _assist_towers(db, state, rules.assist_towers, report, tactical)
	if not tactical:
		report["walls"] = _assist_walls(db, state, report)
	report["castle"] = maxi(DataConvert.to_int(report["castle"]), _assist_keep(db, state, report))
	if not tactical:
		report["powder"] = Garrison.fill(
			state, 0, func(price: int) -> void: _grant(state, price, report)
		)
	StoryBot.post_unassigned_shooters(db, state)
	if not tactical:
		Positions.fill_wall_posts(db, state)
	if tactical:
		report["wall_posts"] = Positions.fill_wall_posts(db, state)
		report["protected_general"] = Positions.protect_general(db, state)
	return report


## Whether the owner admits the reinforced copy. The tactical variant also checks its first
## tick before spending on the original morning; the legacy preview remains open-only.
static func _admitted(db: GameDB, copy: CampaignState, check_tick := false) -> bool:
	if not CampaignBattle.begin(copy, false):
		return false
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(copy, db))
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(copy, 1):
		return false
	if not check_tick:
		return true
	runner.start(1)
	runner.collect()
	return world.cpp_ticks == 1 and runner.live.stopped.is_empty() and world.validate().is_empty()


## Squads without a soldier fit for today's battle (all wounded) are dismissed; the captain's
## squad stays. Returns how many went.
static func _dismiss_empty(state: CampaignState) -> int:
	var empty: Array[int] = []
	for row in state.roster:
		if DataConvert.to_int(row["fit"]) <= 0 and str(row["kind"]) != "captain":
			empty.append(DataConvert.to_int(row["id"]))
	var dismissed := 0
	for id in empty:
		dismissed += int(state.dismiss(id))
	return dismissed


## A fully staffed smithy arms the whole garrison (TownDrill armor) and forges metal at dawn.
static func _assist_smithy(db: GameDB, state: CampaignState, report: Dictionary) -> void:
	if CampaignSmithy.full(state) or not state.working("market"):
		return
	if not state.buildings.has("smithy"):
		_grant(state, state.building_price("smithy"), report)
		state.build(db, "smithy")
	while state.smithy_crew < state.town_rules.smithy_crew_cap:
		if state.reserve < 1:
			_grant(state, state.building_price("house"), report)
			if not state.build(db, "house").is_empty():
				break
		if not CampaignSmithy.crew(state, 1).is_empty():
			break


## Metal bought at the market for [param towers] new towers (each costs tower_metal), while
## the store has room for a full shipment. Returns the shipments bought.
static func _assist_metal(state: CampaignState, towers: int, report: Dictionary) -> int:
	var rules := state.town_rules
	if rules == null or not state.working("market"):
		return 0
	var bought := 0
	while state.metal < towers * rules.tower_metal:
		_grant(state, rules.metal_price, report)
		if not CampaignSmithy.buys_metal(state).is_empty():
			break
		bought += 1
	return bought


## Tops the treasury up to [param amount], adding the grant to the report.
static func _grant(state: CampaignState, amount: int, report: Dictionary) -> void:
	var granted := DataConvert.to_int(report["granted"])
	var gap := amount - state.gold
	if report.has("grant_limit"):
		gap = mini(gap, DataConvert.to_int(report["grant_limit"]) - granted)
	if gap > 0:
		state.verified = false
		report["granted"] = granted + state.earn(ASSIST, gap)


## Squads of [param kinds] hired in turn, each list for at least its budget, raising barracks
## to level 2 (and building barracks when allowed) when the keep is full. Returns the squads
## hired of the first and the second list.
static func _assist_hire(
	db: GameDB,
	state: CampaignState,
	kinds: Array,
	budgets: Array[int],
	barracks: bool,
	report: Dictionary
) -> Vector2i:
	var spent: Array[int] = [0, 0]
	var hired: Array[int] = [0, 0]
	for attempt in ASSIST_ATTEMPTS:
		var progressed := false
		for k in kinds.size():
			if spent[k] >= budgets[k]:
				continue
			var choices: Array[StringName] = kinds[k]
			if choices == DefenseBot.CampaignDay.SHOOTERS:
				choices = Garrison.shooters(db, state)
			var price := _assist_squad(db, state, choices, report)
			if price < 0 and _assist_room(db, state, barracks, report):
				price = _assist_squad(db, state, choices, report)
			if price > 0:
				spent[k] += price
				hired[k] += 1
				progressed = true
		if not progressed:
			break
	return Vector2i(hired[0], hired[1])


## The price of the first of [param choices] hired, 0 when none fits now (the keep may be
## full), -1 when no squad has room.
static func _assist_squad(
	db: GameDB, state: CampaignState, choices: Array[StringName], report: Dictionary
) -> int:
	# The ordinary morning fills the keep to its real limit (Garrison.muster): held to the
	# scripted bot's smaller one, the reinforcement hired nobody. The tactical plans keep it.
	var tactical := report.has("grant_limit")
	if state.roster.size() >= (StoryBot.room(state) if tactical else state.squad_cap()):
		return -1
	for kind: StringName in choices:
		if not db.has_unit(kind):
			continue
		var price := state.hire_price(db.get_unit(kind))
		_grant(state, price, report)
		if state.hire(db, kind).is_empty():
			return price
	return -1


## Every standing, uncaptured wall section, nearest the threat first.
static func _assist_posts(wall: SiegeFortress, threat: SiegeSegment) -> Array[SiegeSegment]:
	var at := wall.center(threat)
	var choices: Array[SiegeSegment] = []
	for section in DefenseBot.CampaignDay._sections(wall):
		if section.hp > 0 and not section.captured and not section.gate:
			choices.append(section)
	choices.sort_custom(
		func(a: SiegeSegment, b: SiegeSegment) -> bool:
			var da := wall.center(a).distance_squared_to(at)
			var dbb := wall.center(b).distance_squared_to(at)
			return a.index < b.index if is_equal_approx(da, dbb) else da < dbb
	)
	return choices


## More room for the hire: a barracks raised to level 2 (no new yard building), else one more
## barracks when [param barracks] allows it.
static func _assist_room(
	db: GameDB, state: CampaignState, barracks: bool, report: Dictionary
) -> bool:
	if BarracksUpgrade.can_raise(state):
		_grant(state, BarracksUpgrade.price(state), report)
		if BarracksUpgrade.raise(state).is_empty():
			report["raised"] = DataConvert.to_int(report["raised"]) + 1
			return true
	if not barracks or state.building_count("barracks") >= StoryBot.barracks_limit(state):
		return false
	_grant(state, state.building_price("barracks"), report)
	return state.build(db, "barracks").is_empty()


## Buy at most one magazine level and fill its ordinary powder stock from the existing
## campaign treasury. The optional test-dawn grant is not awarded by this policy.
static func _refill_owned_magazine(
	db: GameDB, state: CampaignState, budget: int, report: Dictionary
) -> void:
	var left := mini(budget, state.gold)
	var old := state.powder
	var level := state.building_count("warehouse")
	report["magazine"] = 0
	# The current owner accepts one live store; upgrade only after its rank-2
	# campaign effects are native. Rebuilding a missing store reaches rank 1.
	if level == 0 and state.can_build("warehouse"):
		var quote := state.building_price("warehouse")
		if quote > 0 and quote <= left:
			if state.build(db, "warehouse").is_empty():
				left -= quote
				report["magazine"] = state.building_count("warehouse") - level
	var price := state.stock_price("powder")
	while price > 0 and left >= price and state.powder < state.powder_cap():
		if not state.stock("powder").is_empty():
			break
		left -= price
	report["powder_bought"] = state.powder - old


## Towers built nearest the threatened lane: the last wave's worst damage, else the
## commander's main lane.
static func _assist_towers(
	db: GameDB, state: CampaignState, count: int, report: Dictionary, tactical := false
) -> int:
	var wall := DefenseBot.CampaignDay._morning(db, state).fortress
	var damage := DefenseBot.CampaignDay.exposed_sections(
		DefenseBot.CampaignDay._morning(db, state)
	)
	var lane := damage[0].index if not damage.is_empty() else wall.gate_index
	var threat := wall.segment(lane)
	if threat == null:
		return 0
	var standard: SiegeProfile = db.siege.towers.get(ASSIST_TOWER)
	if standard == null:
		return 0
	var built := 0
	var heavy := 0
	# A catapult may use the price of more than one ordinary tower. Reallocate the
	# existing package instead of increasing the artillery grant.
	var tower_budget := count * Doctrine.discount(state, "fort_percent", standard.cost)
	for section: SiegeSegment in _assist_posts(wall, threat):
		if built >= count:
			break
		var kind := ASSIST_TOWER
		if tactical and CampaignSmithy.staffed(state) and heavy < HEAVY_TOWERS.size():
			kind = HEAVY_TOWERS[heavy]
		var profile: SiegeProfile = db.siege.towers.get(kind)
		if profile == null:
			continue
		var price := (
			Doctrine.discount(state, "fort_percent", profile.cost) if tactical else profile.cost
		)
		if tactical and price > tower_budget:
			break
		# The store holds a few shipments: buy each tower's metal just before it.
		if state.town_rules != null and state.metal < state.town_rules.tower_metal:
			_grant(state, state.town_rules.metal_price, report)
			var notice := CampaignSmithy.buys_metal(state)
			if tactical and notice.is_empty():
				report["metal"] = DataConvert.to_int(report["metal"]) + 1
		_grant(state, price, report)
		if StoryBot.buy_tower(db, state, section.index, kind, 0).is_empty():
			built += 1
			heavy += int(kind in HEAVY_TOWERS)
			tower_budget -= price
	if tactical:
		report["artillery"] = heavy
	report["upgrades"] = _assist_upgrades(db, state, report, tactical)
	return built


## Respect an existing upgrade branch. New long-reach artillery may specialize in range;
## the old policy remains exactly power-only on its first attempt.
static func _assist_upgrades(
	db: GameDB, state: CampaignState, report: Dictionary, tactical := false
) -> int:
	var bought := 0
	var siege := DefenseBot.CampaignDay._morning(db, state)
	var towers: Array[SiegeTower] = []
	towers.append_array(siege.towers.values())
	if tactical:
		towers.append_array(siege.works.towers)
		report["range_upgrades"] = 0
	for tower: SiegeTower in towers:
		var range_branch := (
			tactical
			and (
				tower.branch == SiegeTower.Branch.RANGE
				or (tower.branch == SiegeTower.Branch.NONE and tower.profile.id in HEAVY_TOWERS)
			)
		)
		var action := (
			SiegeCommand.Action.UPGRADE_RANGE if range_branch else SiegeCommand.Action.UPGRADE_POWER
		)
		var cost := CampaignFort.cost_of(db.rules.economy, action)
		if tactical:
			cost = Doctrine.discount(state, "fort_percent", cost)
		var point := Vector2.INF if tower.section >= 0 else tower.point(siege.fortress)
		while tower.level < 3:
			_grant(state, cost, report)
			var notice := CampaignFort.change(
				state, db, action, tower.section, &"", tower.site, point
			)
			if not notice.is_empty():
				break
			bought += 1
			if range_branch:
				report["range_upgrades"] = DataConvert.to_int(report["range_upgrades"]) + 1
			tower.level += 1
	return bought


## A late, vulnerable keep needs its breaches closed before more masonry is added to
## intact walls. Repairs may replace part of the existing upgrade budget, never add to it.
static func _assist_walls(
	db: GameDB, state: CampaignState, report: Dictionary, force_breaches := false
) -> int:
	var siege := DefenseBot.CampaignDay._morning(db, state)
	var upgrades: Array[SiegeSegment] = []
	for wall in siege.fortress.segments:
		if not wall.gate and wall.hp > 0 and wall.level < 2:
			upgrades.append(wall)
	var price := db.rules.economy.wall_upgrade_cost
	var left := upgrades.size() * price
	var keep_capacity := SiegeKeep.capacity(db.siege, state.building_count("castle"))
	var keep_hp := DataConvert.to_int(state.fort.get("keep_hp"), keep_capacity)
	if force_breaches:
		var owned := maxi(0, state.gold - db.rules.act1_bot.reserve_gold)
		report["repair_spent"] = _assist_breaches(db, state, siege, owned, report, true)
	elif state.day >= 3 and keep_hp * 2 < keep_capacity:
		left -= _assist_breaches(db, state, siege, left, report)
	var done := 0
	for wall in upgrades:
		if left < price:
			break
		_grant(state, price, report)
		var notice := CampaignFort.change(
			state, db, SiegeCommand.Action.UPGRADE_WALL, wall.index, &""
		)
		if notice.is_empty():
			left -= price
			done += 1
	return done


## Buy one standard repair per eligible destroyed section, including the west curtain.
## The existing fortress query skips dismantled or captured work; gates still need a forge.
## Tactical work reuses the ordinary repair limit and reserve, paying from owned gold only.
static func _assist_breaches(
	db: GameDB,
	state: CampaignState,
	siege: SiegeBattle,
	budget: int,
	report: Dictionary,
	owned := false
) -> int:
	var spent := 0
	var closed := 0
	var repaired := PackedInt32Array()
	var damaged := DefenseBot.CampaignDay.exposed_sections(siege)
	if owned:
		_repair_priority(damaged, siege)
	for wall in damaged:
		if owned and closed >= db.rules.act1_bot.repair_limit:
			break
		if wall.hp != 0 or (wall.gate and not CampaignSmithy.gate_refusal(state).is_empty()):
			continue
		var price := CampaignTowerRepair.section_price(state, siege, wall)
		if price <= 0 or spent + price > budget:
			continue
		if not owned:
			_grant(state, price, report)
		if CampaignFort.change(state, db, SiegeCommand.Action.REPAIR, wall.index, &"").is_empty():
			spent += price
			closed += 1
			if owned:
				repaired.append(wall.index)
	report["breaches"] = closed
	if owned:
		report["repaired_sections"] = repaired
	return spent


## The eastern army already receives prepared posts. Close unguarded rear holes first, then
## the nearest masonry to the keep. Mechanism-only orders never enter the physical repair list.
static func _repair_priority(damaged: Array[SiegeSegment], siege: SiegeBattle) -> void:
	var fort := siege.fortress
	var keep := siege.keep.point
	damaged.sort_custom(
		func(a: SiegeSegment, b: SiegeSegment) -> bool:
			if a.gate != b.gate:
				return not a.gate
			if fort.west_section(a.index) != fort.west_section(b.index):
				return fort.west_section(a.index)
			var da := fort.center(a).distance_squared_to(keep)
			var dbb := fort.center(b).distance_squared_to(keep)
			return a.index < b.index if is_equal_approx(da, dbb) else da < dbb
	)


## A keep below half its base health falls to the first breach. The castle's first upgrade
## (keep_hp_rank_1, battlement shots and a gate guard) is the campaign's only bought keep
## health; the second adds the gate's swordsmen and CastleSiegeEvents. Both run on C++.
static func _assist_keep(db: GameDB, state: CampaignState, report: Dictionary) -> int:
	if (
		not state.fort.has("keep_hp")
		or DataConvert.to_int(state.fort["keep_hp"]) * 2 >= roundi(db.siege.number("keep_hp"))
		or state.building_count("castle") != 0
		or state.building_limit("castle") < 1
	):
		return 0
	_grant(state, state.building_price("castle"), report)
	return 1 if state.build(db, "castle").is_empty() else 0


## Castle upgrades bought up to [param rank] (rank 2 opens tier-5 hires). Returns the upgrades.
static func _assist_castle(db: GameDB, state: CampaignState, rank: int, report: Dictionary) -> int:
	var bought := 0
	while state.building_count("castle") < mini(rank, state.building_limit("castle")):
		_grant(state, state.building_price("castle"), report)
		if not state.build(db, "castle").is_empty():
			break
		bought += 1
	return bought
