extends TestCase
## Mornings after the third (the act 1 bot's real campaigns, tools/act1_play.gd): the owner
## used to admit only the second and third mornings, and refused the doctrines a long
## campaign buys (tower_reach, hero_morale). Each fourth morning below was refused at tick 0.
const DefenseBot = preload("res://tools/act1_defense_bot.gd")
const Player = preload("res://tools/act1_play.gd")
const LINDEN := "res://tests/sim/fixtures/linden_gate_d4_morning.json"
const WHITE := "res://tests/sim/fixtures/white_mill_d4_morning.json"
const SALT := "res://tests/sim/fixtures/salt_road_d4_morning.json"
const CATHEDRAL := "res://tests/sim/fixtures/white_mill_d3_cathedral_morning.json"


## Linden Gate's fourth morning: a courtyard on day 4 and heroes with the Heraldry doctrine.
func test_linden_fourth_morning_with_hero_morale_is_admitted() -> void:
	var w := _admitted(LINDEN)
	if w != null:
		assert_eq(w.commander.camp_day, 4)
		assert_true(Doctrine.amount(w.supplies.doctrine, "hero_morale") > 0)


## White Mill's fourth morning: the doctrine's longer tower reach travels in every tower row.
func test_white_fourth_morning_with_tower_reach_is_admitted() -> void:
	var w := _admitted(WHITE)
	if w != null:
		assert_eq(w.commander.camp_day, 4)
		assert_true(w.siege.tower_reach > 0, "the towers shoot farther")


## Salt Road's fourth morning: the barn's officer still waits to be armed after the third
## morning, and the owner used to admit his typed squad only on the third.
func test_salt_fourth_morning_with_the_barn_officer_is_admitted() -> void:
	var w := _admitted(SALT)
	if w != null:
		assert_eq(w.commander.camp_day, 4)


## White Mill's old third-morning fixture: the same affordable blessing is now a chapel.
func test_white_third_morning_with_a_chapel_is_admitted() -> void:
	var w := _admitted(CATHEDRAL, true)
	if w != null:
		assert_eq(w.commander.camp_day, 3)
		assert_true(w.supplies.buildings.has("chapel"), "the courtyard has its chapel")


## [param stock]: StoryBot's own morning, which raises a chapel, instead of the tool
## defender's campaign day (it mends breaches first on White Mill since 22.12.2026).
func _admitted(path: String, stock: bool = false) -> SimWorld:
	if not NativeBridge.enabled or not NativeBridge.available():
		return null
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(path), db, false, true)
	if state == null:
		fail("%s must load" % path)
		return null
	if stock:
		StoryBot.prepare(db, state)
		if not state.buildings.has("chapel"):  # the full keep took the gold: add its price
			state.earn("bounty", state.building_price("chapel"))
			assert_eq(state.build(db, "chapel"), "")
	else:
		DefenseBot.CampaignDay.prepare(db, state)
	if not CampaignBattle.begin(state, false):
		fail("the campaign begins the battle")
		return null
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, 1):
		fail("the owner admits it: %s" % SimRoute.refusal(w, true))
		return null
	runner.start(1)
	runner.collect()
	assert_true(runner.live.stopped.is_empty(), "the owner runs its first tick")
	assert_eq(w.cpp_ticks, 1)
	assert_empty(w.validate())
	return w


## Spend the crystals already earned by the actual White Mill campaign, not an injected bonus.
func _durable_white(db: GameDB) -> CampaignState:
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(WHITE), db, false, true)
	if state == null or state.day != 4 or Doctrine.rank(state.doctrine, "castle") != 1:
		fail("The original signed White Mill fourth morning must load with rank one")
		return null
	var mana := state.mana
	var cost := 0
	for _step in 2:
		cost += Doctrine.next_cost(db.rules.doctrine, state.doctrine, "castle")
		if not Doctrine.buy(state, db, "castle").is_empty():
			fail("The signed morning can afford Seasoned timber")
			return null
	assert_eq(state.mana, mana - cost)
	assert_eq(Doctrine.rank(state.doctrine, "castle"), 3)
	StoryBot.prepare(db, state, true)
	assert_empty(state.audit())
	return state


func _paid_tower(db: GameDB, state: CampaignState) -> int:
	var field := CampaignFort.saved_battle(db, CampaignBuildings.ready_fort(state, db))
	for section in field.fortress.segments:
		if section.gate or section.hp <= 0:
			continue
		var site := SiegeBattle.default_site(section)
		var gold := state.gold
		var order := SiegeCommand.Action.BUILD_TOWER
		if CampaignFort.change(state, db, order, section.index, &"arrow", site).is_empty():
			assert_true(state.gold < gold, "A new tower must be paid for as normal")
			assert_empty(state.audit())
			return site
	fail("White Mill must have space and funds to build one new wall tower")
	return -1


func test_white_durability_reaches_the_owner_and_continues() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _durable_white(db)
	if state == null:
		return
	var site := _paid_tower(db, state)
	if site < 0 or not CampaignBattle.begin(state, false):
		fail("White Mill must start after paying for its reinforced preparations")
		return
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var siege := world.siege
	var keep_extra := SiegeKeep.capacity(db.siege, siege.keep.level) * 10 / 100
	assert_eq(siege.keep.hp, DataConvert.to_int(state.fort["keep_hp"]) + keep_extra)
	assert_eq(siege.keep.max_hp, SiegeKeep.capacity(db.siege, siege.keep.level) + keep_extra)
	assert_eq(siege.tower_health, 15)
	var fresh: SiegeTower = siege.towers.get(site)
	if fresh == null or siege.ring_turrets == null:
		fail("The new paid tower and the fixed ring turrets must be in the actual battle")
		return
	assert_eq(fresh.health_percent, 15)
	assert_eq(fresh.hp, fresh.profile.hp + fresh.profile.hp * 15 / 100)
	for fixed in siege.ring_turrets.towers:
		assert_eq(fixed.health_percent, 15)
		assert_eq(fixed.max_hp(db.siege), fixed.profile.hp + fixed.profile.hp * 15 / 100)
	var runner := SimRunner.new(world, false)
	const GEN := 45341
	if not runner.begin_defense(state, GEN):
		fail("The real White Mill fourth morning with paid durability must admit on C++")
		return
	runner.start(80)
	runner.collect()
	assert_eq(world.cpp_ticks, 80)
	assert_true(runner.live.stopped.is_empty(), runner.live.stopped)
	assert_empty(world.validate())
	_resume_durable_white(db, state, replay, runner, site, GEN)
	_finish_durable_white(db, state, replay, runner, site)


func _resume_durable_white(
	db: GameDB, state: CampaignState, replay: Replay, runner: SimRunner, site: int, generation: int
) -> void:
	const SLOT := "fortification_doctrine"
	var path := BattleSave.story_path(SLOT)
	var err := BattleSave.write(
		runner.world, replay, 0, CampaignCodec.encode(state), "", path, SLOT
	)
	assert_eq(err, OK)
	if err != OK:
		return
	var saved := BattleSave.read(path)
	BattleSave.remove(path)
	if saved == null:
		fail("The native siege save must reopen")
		return
	var loaded := CampaignCodec.decode(saved.campaign, db, true)
	var restarted := BattleSetup.from_replay(db, saved.replay)
	var resumed := SimRunner.new(restarted, false)
	if (
		loaded == null
		or not resumed.begin_defense(loaded, generation + 1)
		or not resumed.live.restore(
			restarted, saved.tick, BattleWitness.taken_orders(saved.replay), saved.checksum
		)
	):
		fail("Continue must rebuild the same fortified native battle")
		return
	assert_eq(restarted.cpp_ticks, saved.tick)
	assert_eq(restarted.siege.keep.hp, runner.world.siege.keep.hp)
	assert_eq(restarted.siege.keep.max_hp, runner.world.siege.keep.max_hp)
	var tower: SiegeTower = restarted.siege.towers.get(site)
	var before: SiegeTower = runner.world.siege.towers.get(site)
	if tower == null or before == null:
		fail("Continue must retain the paid tower")
		return
	assert_eq(tower.hp, before.hp)
	assert_eq(tower.max_hp(db.siege), before.max_hp(db.siege))
	assert_empty(restarted.validate())


## Consume the real C++ receipt, even if this historically weak fourth day is a defeat.
## A real hold also proves that the campaign stores plain HP and the next battle toughens it once.
func _finish_durable_white(
	db: GameDB, state: CampaignState, replay: Replay, runner: SimRunner, site: int
) -> void:
	var world := runner.world
	var player := Player.new(db)
	var failure := player._run(
		runner, world.siege.assault_end + Player.SLACK_TICKS, null, null, null
	)
	assert_true(failure.is_empty(), failure)
	if not failure.is_empty():
		return
	assert_true(world.get_winner() in [0, 1])
	assert_eq(world.cpp_ticks, world.tick)
	assert_empty(world.validate())
	var r: Dictionary = runner.live.owner._native.call(
		&"receipt", runner.live.owner._generation, world.tick
	)
	assert_eq(r.get("keep_max_hp"), world.siege.keep.max_hp)
	assert_eq(r.get("keep_hp"), world.siege.keep.hp)
	var restored := BattleSetup.from_replay(db, replay)
	if not runner.live.transaction._fort(restored, r):
		fail("The C++ receipt must retain the doctrine-adjusted fort values")
		return
	var tower: SiegeTower = restored.siege.towers.get(site)
	if tower == null:
		fail("The paid tower must have a terminal receipt entry, even if destroyed")
		return
	var plain := CampaignFort.snapshot(restored.siege)
	var towers: Dictionary = plain["towers"]
	if tower.hp == 0:
		assert_true(towers.has(str(site)))
		assert_eq((towers[str(site)] as Dictionary)["hp"], 0)
	else:
		var row: Dictionary = towers[str(site)]
		assert_eq(row["hp"], maxi(1, tower.hp * 100 / 115))
	assert_true(runner.live.settle(state, world))
	assert_empty(state.audit())
	if state.phase != CampaignState.Phase.NIGHT:
		return
	assert_eq(state.fort["towers"], plain["towers"])
	var base := SiegeKeep.capacity(db.siege, restored.siege.keep.level)
	var saved_hp := clampi(restored.siege.keep.hp * base / restored.siege.keep.max_hp, 1, base)
	assert_eq(state.fort["keep_hp"], saved_hp)
	if CampaignBattle.raid_due(state):
		if not CampaignBattle.begin(state, true):
			fail("The ordinary scheduled raid must begin")
			return
	elif not state.advance() or not CampaignBattle.begin(state, false):
		fail("The campaign must continue after a genuine native victory")
		return
	var next := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var next_hp := DataConvert.to_int(state.fort["keep_hp"])
	assert_eq(next.siege.keep.hp, next_hp + base * 10 / 100)
	var next_tower: SiegeTower = next.siege.towers.get(site)
	if tower.hp > 0 and next_tower != null:
		var next_row: Dictionary = (state.fort["towers"] as Dictionary)[str(site)]
		var base_tower := next_tower.profile.hp  # A paid level-one tower.
		var cap := next_tower.max_hp(db.siege)
		assert_eq(cap, base_tower + base_tower * 15 / 100)
		assert_eq(next_tower.hp, maxi(1, DataConvert.to_int(next_row["hp"]) * cap / base_tower))


func test_white_durability_rejects_unapplied_health_and_other_unported_rules() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _durable_white(db)
	if state == null or not CampaignBattle.begin(state, false):
		return
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.tower_health = 0
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.tower_health = Doctrine.amount(w.supplies.doctrine, "tower_health")
	w.siege.keep.max_hp -= 1
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.keep.max_hp += 1
	w.siege.tower_damage = 1  # The emplacements header carries paid tower damage.
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.engine_rate = 1  # This campaign modifier still has no admitted contract.
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
