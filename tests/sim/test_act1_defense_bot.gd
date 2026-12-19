extends TestCase
## The one-day report is independent of the normal Act 1 readiness counter. The tool uses
## the real campaign preparation and the native daylight owner; unsupported battles do not tick.
const Play = preload("res://tools/act1_play.gd")
const DefenseBot = preload("res://tools/act1_defense_bot.gd")


func test_prepared_defense_reports_native_admission_and_tick() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var player := Play.new(db)
	var report: Play.DayReport = player.prepared_defense_day("raven_keep")
	assert_true(report.prepared, "apply the real StoryBot morning before checking admission")
	if report.admitted:
		assert_true(report.tick > 0)
		assert_eq(report.native_ticks, report.tick, "an admitted result must not quietly fall back")
	else:
		assert_eq(report.tick, 0)
		assert_eq(report.native_ticks, 0)
		assert_true(report.result.begins_with("refused at tick 0:"))


func test_prepared_defense_probe_never_plays_an_assault() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var player := Play.new(db)
	var report: Play.DayReport = player.prepared_defense_day("ridge_pass")
	assert_false(report.prepared)
	assert_false(report.admitted)
	assert_eq(report.tick, -1)
	assert_eq(report.native_ticks, 0)
	assert_eq(report.result, "not an Act 1 defense")


## Prove the command path on a real authored starting roster, independently of whether the
## prepared verdict currently admits any scene. This is not a normal-mode change.
func test_defense_bot_queues_native_orders_and_records_them() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var story := StoryProfile.new()
	for id: String in db.story.order:
		if "salt_road" in db.story.next_after(id):
			story.completed = PackedStringArray([id])
			break
	var state := story.prepare(db, "salt_road")
	assert_true(state != null)
	if state == null:
		return
	assert_true(CampaignBattle.begin(state, false))
	var source := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, source)
	var runner := SimRunner.new(world, false)
	var admitted := runner.begin_defense(state, 41320)
	assert_true(admitted, "use the real C++ owner in the authored defense")
	if not admitted:
		return
	var bot := DefenseBot.new(source)
	for step in 8:
		bot.act(runner)
		runner.start(1)
		runner.collect()
	assert_true(bot.accepted > 0)
	assert_eq(source.commands.size(), bot.accepted)
	assert_eq(world.cpp_ticks, 8)
	assert_false(world.cpp_failed)


## Do not let a missing native extension pass this acceptance check. Deliberate reference
## runs (--no-native) cover other tests; this tool has no script substitute.
func _holds_the_second_day(id: String) -> void:
	if OS.get_cmdline_user_args().has("--no-native"):
		return
	if not NativeBridge.enabled or not NativeBridge.available():
		fail("%s day two requires the native extension" % id)
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var player := Play.new(db)
	var story := player._story_from_predecessor(id)
	var state := story.prepare(db, id)
	assert_true(state != null, "%s could not start its real campaign" % id)
	if state == null:
		return
	var scene := Play.Scene.new()
	var first := player._day(state, scene)
	assert_eq(first, "", "%s did not complete day one: %s" % [id, first])
	if not first.is_empty():
		return
	assert_eq(state.day, 2, "%s did not reach the second morning" % id)
	assert_eq(state.phase, CampaignState.Phase.MORNING, id)
	if state.day != 2 or state.phase != CampaignState.Phase.MORNING:
		return

	# Same preparation and daylight battle as the public full-route tool. Stop before a
	# potential night raid: defeat, refusal and replay failure must each fail this test.
	player._prepare_daylight(state)
	var completed := scene.battles
	var second := player._battle(state, false, scene)
	assert_eq(second, "", "%s day two: %s" % [id, second])
	if not second.is_empty():
		return
	assert_eq(scene.battles, completed + 1, "%s day two did not settle" % id)
	assert_eq(state.phase, CampaignState.Phase.NIGHT, "%s day two did not hold" % id)


func test_linden_gate_holds_the_second_day_on_cpp() -> void:
	_holds_the_second_day("linden_gate")


func test_cinder_yard_holds_the_second_day_on_cpp() -> void:
	_holds_the_second_day("cinder_yard")
