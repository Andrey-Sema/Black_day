extends RefCounted
## Shared small, fixed test estate for migrated strategic checkpoint fixtures.
## It adds no gameplay content; callers still provide real native preparations.

const Tx = preload("res://src/core/story_strategic_transactions.gd")
const PLAYER := "fixture_player"
const ACCOUNT := "fixture_treasury"
const STOCK := "fixture_stock"
const SITE := "fixture_site"
const GOLD := 1000
const RESERVE := 100
const POWDER := 0


static func open(
	turn: StrategicTurn,
	story: StoryCampaignState,
	run: String,
	slot: String,
	node: String,
	rosters: Dictionary = {},
	permits: Dictionary = {}
) -> StoryStrategicSnapshot:
	if turn == null:
		return null
	var map := turn.road_map()
	var catalog := StrategicHoldingCatalog.read(
		map,
		{
			"version": 1,
			"actors": {PLAYER: ACCOUNT},
			"sites":
			[
				{
					"id": SITE,
					"node": node,
					"title": PLAYER,
					"controller": PLAYER,
					"stock": STOCK,
					"yields": []
				}
			],
			"policies": []
		}
	)
	if catalog == null:
		return null
	var lands := StrategicHoldings.start(catalog)
	var ledger := StrategicTreasury.start(
		{ACCOUNT: {"gold": GOLD}, STOCK: {}},
		catalog.income_rules(),
		turn.day(),
		StrategicChapter.BATTLE_CREDITS
	)
	if lands == null or ledger == null:
		return null
	var bare := StoryStrategicSnapshot.capture(run, story, turn, slot)
	return Tx.open(
		bare,
		{
			"version": StoryStrategicEstate.VERSION,
			"catalog": catalog.write(),
			"holdings": lands.write(),
			"treasury": ledger.write(),
			"rosters": rosters,
			"permits": permits,
			"recovery_days": 3,
			"chain_stop": {}
		}
	)


static func permit(army: String, node: String, minutes: int, following: Array = []) -> Dictionary:
	return {
		"army": army,
		"node": node,
		"site": SITE,
		"funder": PLAYER,
		"amounts": {"gold": RESERVE, "powder": POWDER},
		"minutes": minutes,
		"control": {},
		"following": following
	}


static func checkpoint_db(mission_id: String) -> GameDB:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	# Synthetic authorized one-day defense fixture, not a new real mission.
	var mission := {
		"id": mission_id,
		"name": "Strategic checkpoint fixture",
		"act": 1,
		"castle": 6,
		"at": [0, 1],
		"next": [],
		"party": ["swordsman", "archer"],
		"seed": 76191,
		"difficulty": 0,
		"oaths": 0,
		"budget": 1000,
		"seconds": 120,
		"days": 1,
		"palette": 1,
		"reward": "powder",
		"relic": "",
		"scene": [{"speaker": "captain", "line": "Test fixture."}],
		"calendar":
		[
			{
				"day": 1,
				"clock": 60,
				"goal": "stand",
				"vanguard": 0,
				"crowd": 100,
				"marches": [{"at": 55, "from": "east", "kind": "militia", "men": 4}],
			},
		],
	}
	db.story = StoryCatalog.parse(
		FileAccess.get_file_as_string(StoryCatalog.PATH), db, JSON.stringify({"entries": [mission]})
	)
	return db


static func checkpoint_stages(
	db: GameDB,
	map: StrategicRoadMap,
	story: StoryCampaignState,
	run: String,
	slot: String,
	mission: String,
	window: int
) -> Array[StoryStrategicSnapshot]:
	var turn := StrategicTurn.start(map, {"lead_army": "home", "other_army": "orchard"})
	if (
		turn == null
		or not turn.plan("other_army", PackedStringArray(["orchard", "ridge"]))
		or not turn.plan("lead_army", PackedStringArray(["home", "fort"]), mission)
	):
		return []
	var roster := StrategicArmyRoster.capture(
		"lead_army", StoryProfile.new().prepare(db, mission), 1
	)
	if roster == null:
		return []
	var opening := open(
		turn,
		StoryCampaignState.new(),
		run,
		slot,
		"fort",
		{"lead_army": roster.write()},
		{mission: permit("lead_army", "fort", window)}
	)
	var at_dawn := Tx.advance(opening, 2880)
	var reported := Tx.apply_story(at_dawn, story)
	var pending := Tx.advance(reported, 1440)
	if pending == null or pending.pending_request() == null:
		return []
	return [opening, at_dawn, reported, pending]
