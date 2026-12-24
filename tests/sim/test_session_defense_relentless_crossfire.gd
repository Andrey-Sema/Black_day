extends TestCase
## Relentless reroutes actual waves, not only its plan preview. All defenses and turns are paid
## through the campaign or issued as ordinary battle commands.

const Lean = preload("res://tests/sim/lean_enemy.gd")
const Play = preload("res://tools/act1_play.gd")
const DefenseReplay = preload("res://tools/act1_defense_replay.gd")
const GENERATION: int = 98213
const CLASSIC: int = 0
const ADAPTIVE: int = 1
const RELENTLESS: int = 2


class Battle:
	var state: CampaignState
	var replay: Replay
	var world: SimWorld
	var runner: SimRunner
	var gate: int
	var tower_section: int


func _battle(scene: String, mode: int, position: int, turn: int, armed: bool = true) -> Battle:
	var db := Lean.load_db()
	var story := Play.new(db)._story_from_predecessor(scene)
	var state := story.prepare(db, scene)
	if state == null:
		fail("The authored campaign morning did not load")
		return null
	state.enemy_tactics = mode
	if armed:
		StoryBot.prepare(db, state, true)
	var fort := CampaignFort.saved_battle(db, state.fort).fortress
	var section := fort.gate_index + position
	if armed and not _equip(db, state, fort, section, turn):
		return null
	state = CampaignCodec.decode(CampaignCodec.encode(state), db)
	if state == null or not state.verified or not CampaignBattle.begin(state, false):
		fail("The signed morning with no test aid did not begin")
		return null
	var play := Battle.new()
	play.state = state
	play.replay = CampaignBattle.scenario(state, db)
	play.world = BattleSetup.from_replay(db, play.replay)
	play.runner = SimRunner.new(play.world, false)
	play.gate = fort.gate_index
	play.tower_section = section
	if not play.runner.begin_defense(state, GENERATION):
		fail("The defense needs a real C++ owner: %s" % SimRoute.refusal(play.world, true))
		return null
	return play


func _equip(db: GameDB, state: CampaignState, fort: SiegeFortress, section: int, turn: int) -> bool:
	var site := WallTowerWorks.platform_site(fort, section)
	var paid := StoryBot.buy_tower(db, state, section, &"catapult", 0)
	if not paid.is_empty():
		fail("Could not buy the campaign catapult: %s" % paid)
		return false
	var direction := SiegeCommand.AIM_LEFT if turn < 0 else SiegeCommand.AIM_RIGHT
	for _click in absi(turn):
		if not CampaignTowerAim.turn(state, db, direction, site, Vector2.INF).is_empty():
			fail("The paid catapult could not face its prescribed approach")
			return false
	for _level in 2:
		if not (
			CampaignFort
			. change(state, db, SiegeCommand.Action.UPGRADE_RANGE, section, &"", site)
			. is_empty()
		):
			fail("The catapult could not buy its range upgrade")
			return false
	return true


func _run(play: Battle, ticks: int) -> bool:
	play.runner.start(ticks)
	play.runner.collect()
	if play.world.cpp_failed or play.runner.last_tick_count <= 0:
		fail("The C++ owner did not advance: %s" % play.runner.live.stopped)
		return false
	return true


## Runs to the tick before wave [param wave] is committed.
func _approach(play: Battle, wave: int = 3) -> bool:
	var world := play.world
	while (
		world.commander.waves < wave
		and world.get_winner() == SimWorld.NO_WINNER
		and world.tick < world.siege.assault_end
	):
		var next := world.commander.next_wave
		if world.commander.waves == wave - 1 and world.tick == next - 1:
			return true
		if not _run(play, maxi(1, mini(160, next - 1 - world.tick))):
			return false
	fail("Assault %d did not arrive" % wave)
	return false


func _covered(play: Battle, section: int) -> bool:
	var siege := play.world.siege
	var wall := siege.fortress
	var tower := siege.tower_on(play.tower_section)
	var point := wall.face(wall.segment(section), 1, AttackPlan.FORMATION_SCOUT_DEPTH)
	var from := tower.point(wall)
	return (
		tower.hp > 0
		and tower.covers(from, point)
		and from.distance_to(point) < tower.reach(siege.catalog)
	)


func _gate_losses(play: Battle) -> int:
	var world := play.world
	return AssaultIntel.recent_losses(world, world.commander.rules.wait_distance * 2.0)[play.gate]


func test_relentless_leaves_a_neighboring_catapult_sector() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var play := _battle("cinder_yard", RELENTLESS, -2, -3)
	if play == null or not _approach(play):
		return
	var world := play.world
	assert_eq(world.commander.main_section, play.gate, "the first two waves went to the gate")
	assert_false(world.siege.fortress.segment(play.gate).passable())
	assert_true(_gate_losses(play) >= 4, "the costly closed gate really triggered the flank")
	assert_true(_covered(play, play.gate - 3), "the old flank is in the neighboring firing arc")
	assert_false(_covered(play, play.gate + 3), "the opposite approach is outside this arc")
	if not _run(play, 1):
		return
	assert_eq(world.commander.waves, 3)
	assert_eq(world.commander.main_section, play.gate + 3, "do not redirect into exposed flanks")
	assert_eq(world.cpp_ticks, world.tick)
	assert_empty(world.validate())
	while world.get_winner() == SimWorld.NO_WINNER and world.tick < world.siege.assault_end:
		if not _run(play, 100):
			return
	assert_true(world.get_winner() in [0, 1])
	assert_eq(world.cpp_ticks, world.tick)
	assert_empty(world.validate())
	assert_eq(DefenseReplay.verify(play.state, play.replay, world, GENERATION + 1), "")


func test_low_losses_or_open_gate_do_not_trigger_a_flank() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	# The second approach is the quiet one: before the third the unarmed castle already kills
	# enough raiders at the gate to earn the flank. The reroute rule is live from wave two.
	var quiet := _battle("salt_road", RELENTLESS, -2, -3, false)
	if quiet == null or not _approach(quiet, 2):
		return
	assert_false(quiet.world.siege.fortress.segment(quiet.gate).passable())
	assert_true(_gate_losses(quiet) < 4, "losses %d" % _gate_losses(quiet))
	if _run(quiet, 1):
		assert_eq(quiet.world.commander.waves, 2)
		assert_eq(quiet.world.commander.main_section, quiet.gate)
	var offered := _battle("salt_road", RELENTLESS, -4, 2)
	if offered == null or not _run(offered, 1):
		return
	for action: SiegeCommand.Action in [
		SiegeCommand.Action.OPEN_GATE, SiegeCommand.Action.RAISE_GRATE
	]:
		var command := SiegeCommand.create(offered.world.tick + 1, action, offered.gate)
		if not offered.runner.queue_command(command):
			fail("The real owner refused the gate control")
			return
		offered.replay.record(command)
		if not _run(offered, 1):
			return
	if not _approach(offered):
		return
	assert_true(offered.world.siege.fortress.segment(offered.gate).passable())
	assert_true(_gate_losses(offered) >= 4)
	if _run(offered, 1):
		assert_eq(offered.world.commander.main_section, offered.gate)
		assert_eq(offered.runner.live.owner.frame().commands, 2)
		assert_empty(offered.world.validate())


func test_classic_and_adaptive_keep_the_gate_under_the_same_pressure() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	for mode: int in [CLASSIC, ADAPTIVE]:
		var play := _battle("salt_road", mode, -4, 2)
		if play == null or not _approach(play):
			return
		assert_false(play.world.siege.fortress.segment(play.gate).passable())
		assert_true(_gate_losses(play) >= 4)
		if not _run(play, 1):
			return
		assert_eq(play.world.commander.main_section, play.gate)
		assert_empty(play.world.validate())
