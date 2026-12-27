extends TestCase
## A local detour must complete its last few pixels before choosing the next
## corner. The signed Raven morning has two staggered walls in one courtyard.

const Verify = preload("res://tools/act1_defense_replay.gd")
const SEED := 500070
const GENERATION := 146200
const SCENE := "raven_keep"
const LIMIT := 2100
const BODY_RADIUS := 11.0
const COMPANY := 4
const FIRST_WALL := Rect2(630, 448, 120, 64)
const DESTINATION := Vector2(671, 1459)


func test_standard_rounds_the_corner_instead_of_oscillating() -> void:
	_travel(Vector2(735, 408), GENERATION)


func test_clear_approach_still_rounds_the_same_wall() -> void:
	_travel(Vector2(766, 408), GENERATION + 2)


static func _fixture() -> GameDB:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var mission: Dictionary = db.story.nodes[SCENE]
	mission["seed"] = SEED
	mission["difficulty"] = 0
	mission["oaths"] = 0
	# Fixture numbers, not expectations about the shipping balance.
	var standard := db.get_unit(&"standard")
	standard.radius = BODY_RADIUS
	standard.speed = 27.0
	standard.march_speed = 13.2
	standard.max_hp = 178
	standard.squad_size = COMPANY
	standard.ranks = 1
	db.rules.combat.player_speed_percent = 54
	db.rules.combat.tuned_player_foot_speed_percent = 105
	return db


# gdlint: disable=max-returns
func _travel(from: Vector2, generation: int) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := _fixture()
	var state := StoryProfile.new().prepare(db, SCENE)
	if state == null or not state.verified:
		fail("test morning is not signed")
		return
	var standard := 0
	for row: Dictionary in state.roster:
		if str(row["kind"]) == "standard":
			standard = DataConvert.to_int(row["id"])
			break
	if standard <= 0:
		fail("test garrison must contain a standard")
		return
	assert_eq(CampaignDeployment.post(state, db, PackedInt32Array([standard]), from), "")
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	if state == null or not state.verified or not CampaignBattle.begin(state, false):
		fail("test morning cannot enter battle")
		return
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, generation):
		fail(SiegeRefusal.text())
		return
	var squad_id := DataConvert.to_int(world.supplies.deployment[standard])
	var squad := world.get_squad(squad_id)
	var fort := world.siege.fortress
	var works := world.siege.works
	assert_true(FIRST_WALL in works.solids(), "use the authored horizontal wall, not an open yard")
	assert_false(fort.ring.outside(squad.anchor))
	assert_false(fort.ring.outside(DESTINATION))
	assert_eq(squad.members.size(), COMPANY)
	assert_eq(replay.rng_seed, SEED + 137)
	var cmd := MoveCommand.create(1, PackedInt32Array([squad_id]), DESTINATION)
	if not runner.queue_command(cmd):
		fail("ordinary move refused: " + runner.refusal)
		return
	replay.record(cmd)
	var solid := FIRST_WALL.grow(BODY_RADIUS - 1.0)
	var selves: Array[SimUnit] = squad.members.duplicate()
	var previous: Dictionary[int, Vector2] = {}
	for unit: SimUnit in selves:
		previous[unit.id] = unit.pos
	var reached := false
	var crossed_open := false
	var before := squad.anchor
	for step in LIMIT:
		runner.start(1)
		runner.collect()
		if world.cpp_failed or runner.last_tick_count != 1:
			break
		if before.y < FIRST_WALL.get_center().y and squad.anchor.y >= FIRST_WALL.get_center().y:
			crossed_open = squad.anchor.x > solid.end.x
		if not _step_clear(squad, before, selves, previous, solid):
			return
		before = squad.anchor
		reached = squad.anchor.distance_to(DESTINATION) < 3.0 and squad.order == SimSquad.Order.NONE
		if reached and _bodies_at_goal(selves):
			break
	assert_true(
		reached, "same-yard order stalled at %s after %d ticks" % [squad.anchor, world.tick]
	)
	assert_true(crossed_open, "anchor went round the wall's open end")
	assert_true(
		_bodies_at_goal(selves), "all four living bodies finished the route with the anchor"
	)
	assert_eq(squad.members.size(), COMPANY)
	assert_eq(world.cpp_ticks, world.tick)
	assert_false(world.cpp_failed)
	assert_eq(runner.live.dropped, 0)
	assert_eq(runner.live.stopped, "")
	assert_empty(world.validate())
	assert_eq(Verify.verify(state, replay, world, generation + 1), "")


func _step_clear(
	squad: SimSquad,
	before: Vector2,
	selves: Array[SimUnit],
	previous: Dictionary[int, Vector2],
	solid: Rect2
) -> bool:
	if solid.has_point(squad.anchor) or before.distance_to(squad.anchor) > 7.0:
		fail("anchor crossed solid masonry or skipped a step: %s -> %s" % [before, squad.anchor])
		return false
	for unit: SimUnit in selves:
		if solid.has_point(unit.pos) or previous[unit.id].distance_to(unit.pos) > 7.0:
			fail("body %d crossed solid masonry or skipped a step at %s" % [unit.id, unit.pos])
			return false
		previous[unit.id] = unit.pos
	return true


static func _bodies_at_goal(bodies: Array[SimUnit]) -> bool:
	for unit: SimUnit in bodies:
		if unit.hp <= 0 or unit.pos.distance_to(DESTINATION) > 50.0:
			return false
	return true
