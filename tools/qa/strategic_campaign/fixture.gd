extends RefCounted
## Small authored QA campaign; not canon, balance, or an entry point in release exports.

const Tx = preload("res://src/core/story_strategic_transactions.gd")
const Assault = preload("res://tools/qa/story_operation_assault/fixture.gd")
const Funded = preload("res://tools/qa/story_operation_funded/fixture.gd")
const DEFENSE := "story_demo_hold"
const FOLLOW := "qa_operation_followup"
const GUARDS := "qa_guards"
const SCOUTS := "qa_scouts"
const KEEP := "qa_keep"
const CAMP := "qa_camp"
const ROAD := "qa_road"
const REFUGE := "qa_refuge"
const RUN := "qa_strategic_estate"
const SLOT := "campaign"
const BASE_DAY := 1440
const MARCH_MINUTES := 120
const INITIAL_GOLD := 20000
const FIRST_GOLD := 8000
const NEXT_GOLD := 900
const POWDER := Funded.DEFENSE_POWDER
const DEFENSE_STOCK := 50
const OCCUPIED_STOCK := 7


static func map() -> StrategicRoadMap:
	return (
		StrategicRoadMap
		. read(
			{
				"nodes": [CAMP, KEEP, ROAD, REFUGE],
				"roads":
				[
					{"a": CAMP, "b": KEEP, "minutes": MARCH_MINUTES},
					{"a": ROAD, "b": REFUGE, "minutes": 1800},
					{"a": REFUGE, "b": CAMP, "minutes": 900},
				],
			}
		)
	)


static func load_db(assault: bool) -> GameDB:
	if assault:
		var db := Assault.load_db()
		var row: Dictionary = db.story.nodes[Assault.ID].duplicate(true)
		row["id"] = FOLLOW
		row["name"] = "QA only: second day operation"
		row["next"] = []
		db.story.nodes[FOLLOW] = row
		# Both fixtures use the same admitted expedition topology and budget stage.
		# This alias lives only in the local QA catalogue, never in campaign data.
		db.story.stages[FOLLOW] = db.story.stages[Assault.ID]
		db.story.prologue.append(FOLLOW)
		return db
	return Funded.defense_db()


static func prepared(db: GameDB, mission: String) -> CampaignState:
	if mission == Assault.ID:
		return Assault.prepare(db)
	var story := StoryProfile.new()
	for id: String in db.story.prologue:
		if id == mission:
			break
		story.prologue_done.append(id)
	return story.prepare(db, mission)


static func initial(
	roads: StrategicRoadMap, db: GameDB, assault: bool, run: String = RUN, slot: String = SLOT
) -> StoryStrategicSnapshot:
	var mission := Assault.ID if assault else DEFENSE
	var state := prepared(db, mission)
	if state == null:
		return null
	var roster := StrategicArmyRoster.capture(GUARDS, state, 1)
	if roster == null:
		return null
	var turn := StrategicTurn.start(roads, {GUARDS: CAMP, SCOUTS: ROAD})
	if (
		turn == null
		or not turn.plan(GUARDS, PackedStringArray([CAMP, KEEP]), mission)
		or not turn.plan(SCOUTS, PackedStringArray([ROAD, REFUGE]))
		or not turn.schedule_order(
			"qa_supply_order", 2000, SCOUTS, PackedStringArray([REFUGE, CAMP])
		)
	):
		return null
	var state_copy := StoryStrategicSnapshot.capture(run, StoryCampaignState.new(), turn, slot)
	return Tx.open(state_copy, _estate(roads, roster, mission, assault))


static func _estate(
	roads: StrategicRoadMap, roster: StrategicArmyRoster, mission: String, assault: bool
) -> Dictionary:
	var catalog := StrategicHoldingCatalog.read(roads, _holdings(assault))
	if catalog == null:
		return {}
	var lands := StrategicHoldings.start(catalog)
	var treasury := (
		StrategicTreasury
		. start(
			{
				"camp_stock": {"powder": 20},
				"keep_stock": {"powder": OCCUPIED_STOCK if assault else DEFENSE_STOCK},
				"scout_house": {"powder": 0},
				"qa_player": {"gold": INITIAL_GOLD},
				"qa_enemy": {"gold": 0},
			},
			catalog.income_rules(),
			1,
			["assault", "raid"]
		)
	)
	if lands == null or treasury == null:
		return {}
	var permits := {
		mission: _permit(FIRST_GOLD, 0 if assault else POWDER, BASE_DAY, {}, []),
	}
	if assault:
		permits[mission]["following"] = [FOLLOW]
		permits[mission]["control"] = {"won": "qa_occupy_keep"}
		permits[FOLLOW] = _permit(NEXT_GOLD, 0, BASE_DAY, {}, [])
	return {
		"version": StoryStrategicEstate.VERSION,
		"catalog": catalog.write(),
		"holdings": lands.write(),
		"treasury": treasury.write(),
		"rosters": {GUARDS: roster.write()},
		"permits": permits,
		"recovery_days": 2,
		"chain_stop": {},
	}


static func _permit(
	gold: int, powder: int, minutes: int, control: Dictionary, following: Array
) -> Dictionary:
	return {
		"army": GUARDS,
		"node": KEEP,
		"site": "keep_site",
		"funder": "qa_player",
		"amounts": {"gold": gold, "powder": powder},
		"minutes": minutes,
		"control": control,
		"following": following,
	}


static func _holdings(assault: bool) -> Dictionary:
	var keep_owner := "qa_enemy" if assault else "qa_player"
	return {
		"version": 1,
		"actors": {"qa_player": "qa_player", "qa_enemy": "qa_enemy"},
		"sites":
		[
			{
				"id": "camp_site",
				"node": CAMP,
				"title": "qa_player",
				"controller": "qa_player",
				"stock": "camp_stock",
				"yields":
				[
					{
						"source": "qa_camp_work",
						"beneficiary": "controller",
						"access": "controlled",
						"amounts": {"gold": 40},
					},
				],
			},
			{
				"id": "keep_site",
				"node": KEEP,
				"title": keep_owner,
				"controller": keep_owner,
				"stock": "keep_stock",
				"yields":
				[
					{
						"source": "qa_keep_tax",
						"beneficiary": "controller",
						"access": "aligned",
						"amounts": {"gold": 60},
					},
				],
			},
			{
				"id": "scout_site",
				"node": REFUGE,
				"title": "qa_enemy",
				"controller": "qa_enemy",
				"stock": "scout_house",
				"yields": [],
			},
		],
		"policies":
		[
			{
				"id": "qa_occupy_keep",
				"site": "keep_site",
				"from_title": "qa_enemy",
				"from_controller": "qa_enemy",
				"to_title": "qa_enemy",
				"to_controller": "qa_player",
				"trigger": {"mission": Assault.ID, "mode": "assault", "ending": "won"},
			},
			{
				"id": "qa_legal_grant",
				"site": "scout_site",
				"from_title": "qa_enemy",
				"from_controller": "qa_enemy",
				"to_title": "qa_player",
				"to_controller": "qa_player",
				"trigger": {"occurrence": "qa_land_offer", "option": "qa_accept_grant"},
			},
			{
				"id": "qa_alternate_grant",
				"site": "scout_site",
				"from_title": "qa_enemy",
				"from_controller": "qa_player",
				"to_title": "qa_player",
				"to_controller": "qa_player",
				"trigger": {"occurrence": "qa_land_offer", "option": "qa_accept_grant"},
			},
		],
	}
