extends RefCounted
## Tool-only reinforcement for tools/act1_play.gd (author's decision 20.12.2026: balance comes
## later; the bot must reach the end of Act 1). Never used by the game.

const DefenseBot = preload("res://tools/act1_defense_bot.gd")
## Ledger reason of the reinforcement gold, unknown to the audit on purpose: a reinforced tool
## campaign is marked unverified.
const ASSIST: String = "bot_assist"
const ASSIST_TOWER: StringName = &"crossbow"
const ASSIST_ATTEMPTS: int = 24


## Hires shooters and infantry for the configured gold (data/rules.json act1_bot.assist_*),
## builds the configured towers nearest the threatened lane and posts the shooters. Missing
## gold is an explicit ASSIST ledger entry. Combat rules are unchanged.
static func reinforce(db: GameDB, state: CampaignState) -> Dictionary:
	var rules := db.rules.act1_bot
	var report := {"granted": 0, "ranged": 0, "melee": 0, "towers": 0}
	report["ranged"] = _assist_hire(
		db, state, DefenseBot.CampaignDay.SHOOTERS, rules.assist_ranged_gold, report
	)
	report["melee"] = _assist_hire(
		db, state, DefenseBot.CampaignDay.MELEE, rules.assist_melee_gold, report
	)
	report["towers"] = _assist_towers(db, state, rules.assist_towers, report)
	StoryBot.post_unassigned_shooters(db, state)
	return report


## Tops the treasury up to [param amount], adding the grant to the report.
static func _grant(state: CampaignState, amount: int, report: Dictionary) -> void:
	if state.gold < amount:
		report["granted"] = (
			DataConvert.to_int(report["granted"]) + state.earn(ASSIST, amount - state.gold)
		)


## Squads hired for at least [param budget] gold, adding barracks when the keep is full.
static func _assist_hire(
	db: GameDB, state: CampaignState, choices: Array[StringName], budget: int, report: Dictionary
) -> int:
	var spent := 0
	var hired := 0
	var attempts := 0
	while spent < budget and attempts < ASSIST_ATTEMPTS:
		attempts += 1
		var price := _assist_squad(db, state, choices, report)
		if price < 0 and not _assist_room(db, state, report):
			break
		if price > 0:
			spent += price
			hired += 1
	return hired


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
