extends RefCounted
## Tool-only reinforcement for tools/act1_play.gd (author's decision 20.12.2026: balance comes
## later; the bot must reach the end of Act 1). Never used by the game.

const DefenseBot = preload("res://tools/act1_defense_bot.gd")
## Ledger reason of the reinforcement gold (CampaignLedger bounds it); a reinforced tool
## campaign is marked unverified.
const ASSIST: String = "bot_assist"
const ASSIST_TOWER: StringName = &"crossbow"
const ASSIST_ATTEMPTS: int = 24


## Hires shooters and infantry for the configured gold (data/rules.json act1_bot.assist_*),
## builds the configured towers nearest the threatened lane and posts the shooters. Missing
## gold is an explicit ASSIST ledger entry. Combat rules are unchanged.
static func reinforce(db: GameDB, state: CampaignState) -> Dictionary:
	# Barracks give the yard more buildings, which the owner does not admit on every day yet.
	# Try them on a copy first and keep them only when the day's battle is still admitted.
	var copy := CampaignCodec.decode(CampaignCodec.encode(state), db)
	var barracks := false
	if copy != null:
		_reinforce(db, copy, true)
		barracks = _admitted(db, copy)
	return _reinforce(db, state, barracks)


static func _reinforce(db: GameDB, state: CampaignState, barracks: bool) -> Dictionary:
	var rules := db.rules.act1_bot
	var report := {
		"granted": 0,
		"ranged": 0,
		"melee": 0,
		"towers": 0,
		"barracks": barracks,
		"fed": false,
		"castle": 0
	}
	# A hungry garrison fights with less damage, guard and resolve (TownDrill): buy the
	# day's food again with visible gold when the market still works.
	if state.hungry and state.working("market"):
		_grant(state, TownLife.food_cost(state), report)
		TownLife.feed(state)
		report["fed"] = not state.hungry
	var hired := _assist_hire(
		db, state, [rules.assist_ranged_gold, rules.assist_melee_gold], barracks, report
	)
	report["ranged"] = hired.x
	report["melee"] = hired.y
	report["towers"] = _assist_towers(db, state, rules.assist_towers, report)
	report["castle"] = _assist_keep(db, state, report)
	StoryBot.post_unassigned_shooters(db, state)
	return report


## Whether the owner admits the reinforced copy's battle (one tick, as the bot's forecast).
static func _admitted(db: GameDB, copy: CampaignState) -> bool:
	if not CampaignBattle.begin(copy, false):
		return false
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(copy, db))
	return SimRunner.new(world, false).begin_defense(copy, 1)


## Tops the treasury up to [param amount], adding the grant to the report.
static func _grant(state: CampaignState, amount: int, report: Dictionary) -> void:
	if state.gold < amount:
		state.verified = false
		report["granted"] = (
			DataConvert.to_int(report["granted"]) + state.earn(ASSIST, amount - state.gold)
		)


## Shooters and infantry hired in turn, each for at least its budget, adding barracks when the
## keep is full. Returns the squads hired: x shooters, y infantry.
static func _assist_hire(
	db: GameDB, state: CampaignState, budgets: Array[int], barracks: bool, report: Dictionary
) -> Vector2i:
	var kinds: Array = [DefenseBot.CampaignDay.SHOOTERS, DefenseBot.CampaignDay.MELEE]
	var spent: Array[int] = [0, 0]
	var hired: Array[int] = [0, 0]
	for attempt in ASSIST_ATTEMPTS:
		var progressed := false
		for k in kinds.size():
			if spent[k] >= budgets[k]:
				continue
			var choices: Array[StringName] = kinds[k]
			var price := _assist_squad(db, state, choices, report)
			if price < 0 and barracks and _assist_room(db, state, report):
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


## One more barracks for the hire.
static func _assist_room(db: GameDB, state: CampaignState, report: Dictionary) -> bool:
	if state.building_count("barracks") >= state.building_limit("barracks"):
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
		_grant(state, profile.cost + state.stock_price("metal"), report)
		if StoryBot.buy_tower(db, state, section.index, ASSIST_TOWER, 0).is_empty():
			built += 1
	return built


## A keep below half its base health falls to the first breach. The castle's first upgrade
## (keep_hp_rank_1, battlement shots and a gate guard) is the campaign's only bought keep
## health that the C++ owner runs; the second (CastleSiegeEvents) is not admitted yet.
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
