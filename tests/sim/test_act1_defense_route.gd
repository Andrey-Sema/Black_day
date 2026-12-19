extends TestCase
## Act 1 defenses measured on the campaign route a player takes to them (tools/act1_play.gd,
## docs/ACT1_CPP.md). The route's length is the enemy's escalation; the native pilots of
## White Mill, Pale Bridge and Bellfoundry are proved at that escalation. With a single won
## scene before them the owner refused day 1 at tick 0.
const Play = preload("res://tools/act1_play.gd")


func test_route_progress_matches_the_campaign() -> void:
	var db := GameDB.load_default(20)
	var player := Play.new(db)
	var expected := {"raven_keep": 0, "white_mill": 2, "pale_bridge": 5, "bellfoundry": 6}
	for id: String in expected:
		var story := StoryProfile.new()
		story.completed = player._predecessor(id)
		var state := story.prepare(db, id)
		assert_true(state != null, "%s prepares after its route" % id)
		if state != null:
			assert_eq(state.days_before, expected[id], "%s escalation" % id)


func _first_day(id: String) -> void:
	var db := GameDB.load_default(20)
	var player := Play.new(db)
	player.prep = false
	player.max_days = 1
	var scene: Play.Scene = player.play(id)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_eq(scene.battles, 0)
		return
	assert_eq(scene.battles, 1, "%s day 1 ran on C++ to an outcome: %s" % [id, scene.result])
	assert_false(scene.result.contains("refused"), scene.result)


func test_white_mill_first_day_on_cpp() -> void:
	_first_day("white_mill")


func test_pale_bridge_first_day_on_cpp() -> void:
	_first_day("pale_bridge")


func test_bellfoundry_first_day_on_cpp() -> void:
	_first_day("bellfoundry")
