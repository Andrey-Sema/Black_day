extends TestCase
## Fixed test-only numbers around two actual ruined rear apertures, without combat.
const Play = preload("res://tools/act1_play.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const GEN := 301500
const RADIUS := 16.0
const SPEED := 72.0


class Crossing:
	var state: CampaignState
	var replay: Replay
	var runner: SimRunner
	var squad: SimSquad
	var aperture_x: float
	var aperture_band: Vector2


func test_homeward_move_crosses_the_swollen_rear_breach() -> void:
	_case(
		"bellfoundry",
		PackedVector2Array([Vector2(-760, 800), Vector2(-100, 680)]),
		PackedInt32Array([63, 64, 65]),
		Vector2(-584, 800),
		240
	)


func test_homeward_move_does_not_flip_between_adjacent_ruins() -> void:
	_case(
		"linden_gate",
		PackedVector2Array([Vector2(332, 2332), Vector2(332, -208)]),
		PackedInt32Array([66, 67]),
		Vector2(-436, 992),
		1250
	)


# gdlint: disable=max-returns
func _fixture(scene: String, post: Vector2, broken: PackedInt32Array, plane: Vector2) -> Crossing:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var def := db.units[&"captain"]
	def.radius = RADIUS
	def.speed = SPEED
	def.march_speed = SPEED
	def.max_hp = 900
	db.rules.director.challenge_budget_percent = [100, 100, 100]
	var state := Play.new(db)._story_from_predecessor(scene).prepare(db, scene)
	if state == null:
		fail("Missing geometry fixture")
		return null
	# The first enemy march starts at t3000, long after both tests. An empty
	# script would immediately end the battle.
	state.calendar = [
		{
			"day": 1,
			"clock": 240,
			"vanguard": 0,
			"crowd": 1000,
			"marches": [{"at": 150, "from": "east", "kind": "militia", "men": 1}]
		}
	]
	var fort := CampaignFort.saved_battle(db, state.fort).fortress
	var gate := fort.segment(broken[0])
	if gate == null or fort.center(gate) != plane:
		fail("Rear aperture changed")
		return null
	var band := gate.band
	var hp: Array = state.fort["perimeter"]
	for index: int in broken:
		hp[index - fort.segments.size()] = 0
		var neighbor := fort.segment(index)
		if fort.center(neighbor).x == plane.x and neighbor.band.x == band.y:
			band.y = neighbor.band.y
	assert_eq(CampaignDeployment.post(state, db, PackedInt32Array([10]), post), "")
	assert_empty(state.audit())
	if not CampaignBattle.begin(state, false):
		fail("Fixture did not begin")
		return null
	var replay := CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, GEN):
		fail(SiegeRefusal.text())
		return null
	var fixture := Crossing.new()
	fixture.state = state
	fixture.replay = replay
	fixture.runner = runner
	fixture.squad = w.get_squad(DataConvert.to_int(w.supplies.deployment.get(10, -1)))
	fixture.aperture_x = plane.x
	fixture.aperture_band = band
	assert_true(fixture.squad != null)
	return fixture


func _case(
	scene: String, points: PackedVector2Array, broken: PackedInt32Array, plane: Vector2, limit: int
) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var fixture := _fixture(scene, points[0], broken, plane)
	if fixture == null or fixture.squad == null:
		return
	var r := fixture.runner
	var s := fixture.squad
	assert_eq(s.members.size(), 1)
	var unit := s.members[0]
	var start_hp := unit.hp
	assert_eq(s.anchor, points[0])
	assert_eq(unit.def.radius, RADIUS)
	assert_eq(s.def.speed, SPEED)
	for index: int in broken:
		var ruined := r.world.siege.fortress.segment(index)
		assert_eq(ruined.hp, 0)
		assert_true(ruined.passable())
	var move := MoveCommand.create(1, PackedInt32Array([s.id]), points[1])
	if not r.queue_command(move):
		fail(r.refusal)
		return
	fixture.replay.record(move)
	var crossed := _march(fixture, unit, points[1], limit)
	assert_true(crossed, "Captain did not cross the physical rear plane")
	assert_true(unit.pos.distance_to(points[1]) < 8.0, "Reached %s instead" % unit.pos)
	assert_eq(unit.hp, start_hp, "No combat may decide the navigation fixture")
	assert_eq(r.world.tick, r.world.cpp_ticks)
	assert_eq(r.live.stopped, "")
	assert_eq(r.world.opposing_squads(0).size(), 0)
	assert_eq(Verify.verify(fixture.state, fixture.replay, r.world, GEN + 1), "")


func _march(fixture: Crossing, unit: SimUnit, goal: Vector2, limit: int) -> bool:
	var r := fixture.runner
	var crossed := false
	for _step in limit:
		var before := unit.pos
		r.start(1)
		r.collect()
		if unit.pos.x >= fixture.aperture_x and before.x < fixture.aperture_x:
			var t := (fixture.aperture_x - before.x) / (unit.pos.x - before.x)
			var y := lerpf(before.y, unit.pos.y, t)
			assert_true(y >= fixture.aperture_band.x + RADIUS - 1.0)
			assert_true(y <= fixture.aperture_band.y - RADIUS + 1.0)
			crossed = true
		if unit.pos.distance_to(goal) < 8.0 or not r.live.stopped.is_empty():
			break
	return crossed
