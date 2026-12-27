extends TestCase
## Tool-only diagnostics: selecting zero real trials is not evidence about the owner.
const Admission = preload("res://tools/defense_admission.gd")
const Refusal = preload("res://tools/defense_refusal.gd")
const NIGHT := "res://tests/sim/fixtures/salt_road_d2_night.json"


func test_does_not_consider_bad_options_an_empty_selection() -> void:
	for arg: String in [
		"--act=one", "--act=-1", "--scenes=", "--scenes=raven_keep,,salt_road", "--unknown"
	]:
		assert_true(Admission.parse_options(PackedStringArray([arg])).has("error"), arg)


func test_rejects_partial_and_non_defense_scene_selection() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for only: PackedStringArray in [
		PackedStringArray(["ravne_keep"]),
		PackedStringArray(["raven_keep", "ravne_keep"]),
		PackedStringArray(["ridge_pass"]),
	]:
		assert_true(Admission.select_scenes(db, 1, only).has("error"), str(only))
	assert_true(Admission.select_scenes(db, 99, PackedStringArray()).has("error"))


func test_valid_selection_keeps_campaign_order() -> void:
	var args := PackedStringArray(["--scenes=salt_road, raven_keep", "--challenge=1", "--act=1"])
	var options := Admission.parse_options(args)
	assert_false(options.has("error"))
	assert_eq(options["challenge"], 1)
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var selected := Admission.select_scenes(db, 1, options["scenes"] as PackedStringArray)
	assert_eq(selected.get("ids"), PackedStringArray(["raven_keep", "salt_road"]))


func test_hard_night_terms_match_the_real_guard() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(NIGHT), db, false, true)
	if state == null:
		fail("the signed Salt Road night must load")
		return
	ChallengeLevel.choose(state, 1)
	if not CampaignBattle.begin(state, true):
		fail("the campaign must prepare the night raid")
		return
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_true(world.commander.hard)
	assert_true(Refusal.Town.Hard.night(world))
	assert_true(Refusal.Defense._night(world))
	assert_true(Refusal._hard_trial(world))
	assert_eq(Refusal.night(world), "")
	# The diagnostic must still find the actual next failure.
	world.camp.asleep = false
	assert_false(Refusal.Defense._night(world))
	assert_eq(Refusal.night(world), "not camp.asleep")
