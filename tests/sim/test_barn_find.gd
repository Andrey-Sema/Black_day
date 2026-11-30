extends TestCase
## The purse at the old barn (rules events.barn_*): rolled each day until found, found once.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_the_purse_is_rolled_daily_until_found() -> void:
	var rules := db.rules.events
	var days := 0
	var with_purse := 0
	for seed_value in 200:
		var state := CampaignState.start(db, seed_value, 1, 0)
		var today := CampaignBattle.barn_today(state)
		assert_eq(today, CampaignBattle.barn_today(state), "the same luck on a retry")
		days += 1
		if not today.is_empty():
			with_purse += 1
			var gold := DataConvert.to_int(today["gold"])
			assert_true(gold >= rules.barn_gold_min and gold <= rules.barn_gold_max, str(gold))
			state.barn_found = true
			assert_true(CampaignBattle.barn_today(state).is_empty(), "found once, never again")
	var share := float(with_purse) / days * 10000.0
	assert_near(share, float(rules.barn_chance), 900.0, "about 45%% of days: %.0f" % share)


func test_a_squad_at_the_barn_takes_the_purse_and_may_meet_bandits() -> void:
	for bandits: bool in [false, true]:
		var state := CampaignState.start(db, 77, 1, 0)
		assert_true(CampaignBattle.begin(state, false))
		var replay := CampaignBattle.scenario(state, db)
		(replay.setup["campaign"] as Dictionary)["barn"] = {"gold": 1000, "bandits": bandits}
		var world := BattleSetup.from_replay(db, replay)
		var incidents := world.siege.incidents
		assert_true(incidents.barn_spot.is_finite(), "the purse lies by the barn")
		while world.siege.phase != SiegeBattle.Phase.ASSAULT:
			world.step()
		world.spawn_squad(&"swordsman", 0, incidents.barn_spot + Vector2(-20, 0), Vector2.RIGHT)
		for i in 10:
			world.step()
		assert_true(incidents.barn_taken, "taken")
		assert_eq(world.supplies.found_gold, 1000)
		assert_eq(_bandits(world) > 0, bandits, "bandits only when they wait there")
		var before := state.gold
		CampaignBattle._carry_incidents(state, incidents)
		assert_true(state.barn_found)
		assert_eq(state.gold, before, "the gold comes with the battle's reward")


## Enemy squads of the bandits' kind by the barn.
static func _bandits(world: SimWorld) -> int:
	var count := 0
	var spot := world.siege.incidents.barn_spot
	for squad in world.squads:
		var near := squad.anchor.distance_to(spot) < 300.0
		count += int(squad.team == 1 and squad.def.id == SiegeIncidents.BANDITS and near)
	return count
