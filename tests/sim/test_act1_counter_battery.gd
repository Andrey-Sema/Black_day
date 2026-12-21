extends TestCase
## A real, signed first morning with a paid manual ballista aimed obliquely.
## Test the command through the native queue and a fresh owner's save/replay path.

const CounterBattery = preload("res://tools/act1_counter_battery.gd")
const DefenseBot = preload("res://tools/act1_defense_bot.gd")
const ReplayProof = preload("res://tools/act1_defense_replay.gd")
const GEN := 71910


func _morning(db: GameDB, section: int) -> CampaignState:
	var story := StoryProfile.new()
	var state := story.prepare(db, "raven_keep")
	StoryBot.prepare(db, state, true)
	var before := state.gold
	var price: SiegeProfile = db.siege.towers[&"ballista"]
	assert_eq(StoryBot.buy_tower(db, state, section, &"ballista", 0), "")
	assert_eq(state.gold, before - price.cost)
	var wall := CampaignFort.saved_battle(db, state.fort).fortress
	var site := WallTowerWorks.platform_site(wall, section)
	for _turn in 2:
		assert_eq(CampaignTowerAim.turn(state, db, SiegeCommand.AIM_LEFT, site, Vector2.INF), "")
	return CampaignCodec.decode(CampaignCodec.encode(state), db)


func _covers_engine(world: SimWorld, tower: SiegeTower) -> bool:
	var from := tower.point(world.siege.fortress)
	var reach := TowerLines.reach(world.siege, tower)
	for engine in world.siege.machines:
		if (
			CounterBattery.artillery(engine)
			and from.distance_squared_to(engine.pos) <= reach * reach
			and tower.covers(from, engine.pos)
		):
			return true
	return false


func test_paid_manual_ballista_turns_once_toward_live_artillery_and_replays() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var authored := StoryProfile.new().prepare(db, "raven_keep")
	var place := CampaignFort.saved_battle(db, authored.fort).fortress.gate_index - 3
	var state := _morning(db, place)
	if state == null or not state.verified or not CampaignBattle.begin(state, false):
		fail("the paid morning must decode and start as a verified campaign")
		return
	var source := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, source)
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, GEN):
		fail("the paid morning was refused by the native owner")
		return
	var tower := world.siege.tower_on(place)
	if tower == null:
		fail("the manual battery did not appear")
		return
	assert_false(tower.automatic_gun(world.siege))
	assert_true(CounterBattery.order(world) == null, "no artillery yet")
	var bot := DefenseBot.new(source)
	while world.commander.waves < 3 and world.tick < world.siege.assault_end:
		var previous := source.commands.size()
		var old_aim := tower.aim
		var busy := bot.act(runner)
		var aimed := (
			source.commands[-1] as SiegeCommand if source.commands.size() > previous else null
		)
		if aimed != null and aimed.operation == SiegeCommand.Action.AIM_TOWER:
			_check_turn(runner, tower, aimed, old_aim)
			assert_eq(ReplayProof.verify(state, source, world, GEN + 1), "")
			return
		runner.start(1 if busy else DefenseBot.PULSE_TICKS)
		runner.collect()
		if runner.last_tick_count <= 0 or world.cpp_failed:
			break
	fail("the bot never turned a native battery toward the approaching artillery")


func _check_turn(runner: SimRunner, tower: SiegeTower, aimed: SiegeCommand, old: int) -> void:
	var w := runner.world
	assert_eq(aimed.spot, tower.site)
	assert_eq(aimed.target, tower.section)
	assert_false(_covers_engine(w, tower), "no current artillery shot to give up")
	var commands := DataConvert.to_int(runner.live.owner.frame()["commands"])
	var angle := aimed.aim_degrees(w.siege.catalog)
	runner.start(1)
	runner.collect()
	assert_eq(DataConvert.to_int(runner.live.owner.frame()["commands"]), commands + 1)
	assert_eq(tower.aim, old + angle)
	assert_true(_covers_engine(w, tower), "the acknowledged turn gives a firing angle")
	assert_true(tower.ready_at > w.tick)
	assert_true(CounterBattery.order(w) == null, "do not reset the aiming hold")
	assert_eq(w.cpp_ticks, w.tick)
	assert_false(w.cpp_failed)
	assert_empty(w.validate())
