extends RefCounted
## Tool-only reinforcement for tools/act1_play.gd (author's decision 20.12.2026: balance comes
## later; the bot must reach the end of Act 1). Never used by the game.

const DefenseBot = preload("res://tools/act1_defense_bot.gd")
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


static func _reinforce(db: GameDB, state: CampaignState, barracks: bool, elite: bool) -> Dictionary:
	var rules := db.rules.act1_bot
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
		"walls": 0
	}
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
	_assist_smithy(db, state, report)
	var kinds: Array = [DefenseBot.CampaignDay.SHOOTERS, DefenseBot.CampaignDay.MELEE]
	var budgets: Array[int] = [rules.assist_ranged_gold, rules.assist_melee_gold]
	var hired := _assist_hire(db, state, kinds, budgets, barracks, report)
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
	report["metal"] = _assist_metal(state, rules.assist_towers, report)
	report["towers"] = _assist_towers(db, state, rules.assist_towers, report)
	report["walls"] = _assist_walls(db, state, report)
	report["castle"] = maxi(DataConvert.to_int(report["castle"]), _assist_keep(db, state, report))
	StoryBot.post_unassigned_shooters(db, state)
	return report


## Whether the owner admits the reinforced copy's battle (one tick, as the bot's forecast).
static func _admitted(db: GameDB, copy: CampaignState) -> bool:
	if not CampaignBattle.begin(copy, false):
		return false
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(copy, db))
	return SimRunner.new(world, false).begin_defense(copy, 1)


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
	if state.gold < amount:
		state.verified = false
		report["granted"] = (
			DataConvert.to_int(report["granted"]) + state.earn(ASSIST, amount - state.gold)
		)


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
	if state.roster.size() >= state.squad_cap():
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
	if not barracks or state.building_count("barracks") >= state.building_limit("barracks"):
		return false
	_grant(state, state.building_price("barracks"), report)
	return state.build(db, "barracks").is_empty()


## Towers built nearest the threatened lane: the last wave's worst damage, else the
## commander's main lane.
static func _assist_towers(db: GameDB, state: CampaignState, count: int, report: Dictionary) -> int:
	var wall := DefenseBot.CampaignDay._morning(db, state).fortress
	var damage := DefenseBot.CampaignDay.exposed_sections(
		DefenseBot.CampaignDay._morning(db, state)
	)
	var lane := damage[0].index if not damage.is_empty() else wall.gate_index
	var threat := wall.segment(lane)
	if threat == null:
		return 0
	var profile: SiegeProfile = db.siege.towers.get(ASSIST_TOWER)
	if profile == null:
		return 0
	var built := 0
	for section in _assist_posts(wall, threat):
		if built >= count:
			break
		# The store holds a few shipments: buy each tower's metal just before it.
		if state.town_rules != null and state.metal < state.town_rules.tower_metal:
			_grant(state, state.town_rules.metal_price, report)
			CampaignSmithy.buys_metal(state)
		_grant(state, profile.cost, report)
		if StoryBot.buy_tower(db, state, section.index, ASSIST_TOWER, 0).is_empty():
			built += 1
	report["upgrades"] = _assist_upgrades(db, state, report)
	return built


## Power upgrades for every standing tower up to level 3 (the wall has room for only so many
## towers, so strength goes into the ones that stand).
static func _assist_upgrades(db: GameDB, state: CampaignState, report: Dictionary) -> int:
	var bought := 0
	var cost := db.rules.economy.upgrade_cost
	for tower: SiegeTower in DefenseBot.CampaignDay._morning(db, state).towers.values():
		while tower.level < 3:
			_grant(state, cost, report)
			var notice := CampaignFort.change(
				state, db, SiegeCommand.Action.UPGRADE_POWER, tower.section, &"", tower.site
			)
			if not notice.is_empty():
				break
			bought += 1
			tower.level += 1
	return bought


## Reinforces every standing wall section (not the gates) to level 2. Returns the sections.
static func _assist_walls(db: GameDB, state: CampaignState, report: Dictionary) -> int:
	var done := 0
	var cost := db.rules.economy.wall_upgrade_cost
	for wall in DefenseBot.CampaignDay._morning(db, state).fortress.segments:
		if wall.gate or wall.hp <= 0 or wall.level >= 2:
			continue
		_grant(state, cost, report)
		var notice := CampaignFort.change(
			state, db, SiegeCommand.Action.UPGRADE_WALL, wall.index, &""
		)
		done += int(notice.is_empty())
	return done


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
