extends TestCase
## director.siege_seconds: how long a siege lasts, march included, the same on every level.
## A scene's own clock comes first, night raids keep theirs, and 0 brings back the older terms.

const SECONDS: int = 900


func _db(seconds: int = SECONDS) -> GameDB:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	db.rules.director.siege_seconds = seconds
	return db


func _state(db: GameDB, scene: String, challenge: int) -> CampaignState:
	var row := db.story.nodes[scene]
	var state := CampaignState.start(db, DataConvert.to_int(row["seed"]), 1, 0)
	state.story_id = scene
	state.duration = 5
	state.challenge = challenge
	return state


func test_the_shipped_siege_lasts_fifteen_minutes() -> void:
	assert_eq(GameDB.load_default(SimWorld.TICK_RATE).rules.director.siege_seconds, SECONDS)


func test_a_defense_lasts_as_long_on_every_level() -> void:
	var db := _db()
	for challenge: int in [-1, 0, 1]:
		var state := _state(db, "pale_bridge", challenge)
		assert_true(CampaignBattle.begin(state, false))
		var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
		assert_eq(world.siege.assault_end, SECONDS * SimWorld.TICK_RATE, "level %d" % challenge)


func test_a_night_raid_keeps_its_own_clock() -> void:
	var ends: Array[int] = []
	for seconds: int in [0, SECONDS]:
		var db := _db(seconds)
		var state := _state(db, "pale_bridge", 0)
		state.day = 2
		state.phase = CampaignState.Phase.NIGHT
		assert_true(CampaignBattle.begin(state, true))
		var replay := CampaignBattle.scenario(state, db)
		ends.append(BattleSetup.from_replay(db, replay).siege.assault_end)
	assert_eq(ends[1], ends[0])


func test_without_the_rule_the_older_term_holds() -> void:
	var db := _db(0)
	var state := _state(db, "pale_bridge", 0)
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_true(world.siege.assault_end < SECONDS * SimWorld.TICK_RATE)


## A battle is replayed as it was recorded: its clock is in the recording, not in the rules.
func test_a_recorded_siege_keeps_its_clock() -> void:
	var db := _db()
	var state := _state(db, "pale_bridge", 0)
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	db.rules.director.siege_seconds = 0
	var world := BattleSetup.from_replay(db, replay)
	assert_eq(world.siege.assault_end, SECONDS * SimWorld.TICK_RATE)
