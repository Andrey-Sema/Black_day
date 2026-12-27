extends TestCase
## A live corner turret beside an actual ruined front module must not trap
## a lone defender in the aperture. The usable passage is only three px wide.
const Play = preload("res://tools/act1_play.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const GEN := 301620
const SCENE := "salt_road"
const SEED := 500008
const PIECE := 15
const PLANE := 1100.0
const BAND := Vector2(960, 1024)
const RADIUS := 16.0
const SPEED := 72.0
const TURRET := Rect2(1138, 995, 28, 28)


class Trial:
	var state: CampaignState
	var replay: Replay
	var run: SimRunner
	var squad: SimSquad
	var unit: SimUnit
	var generation: int


func test_full_body_escapes_real_front_breach_beside_turret() -> void:
	_exit_case(999.0, GEN)


func test_already_clear_radius_lane_still_passes_the_same_turret() -> void:
	_exit_case(977.0, GEN + 2)


func test_intact_continuation_is_not_a_breach() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var trial := _setup(999.0, GEN + 4, false)
	if trial == null:
		return
	var order := MoveCommand.create(1, PackedInt32Array([trial.squad.id]), Vector2(1480, 999))
	assert_false(trial.run.queue_command(order), "intact walls cannot grant the crossing")
	for tick in 100:
		if not _tick(trial):
			return
		assert_eq(trial.unit.engaged_ticks, 0, "movement fixture must not be decided by melee")
		assert_true(trial.unit.pos.x < PLANE - RADIUS)
		assert_true(trial.squad.anchor.x < PLANE - RADIUS)
	_proof(trial)


# gdlint: disable=max-returns
func _setup(y: float, generation: int, ruined: bool = true) -> Trial:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var def := db.units[&"captain"]
	def.radius = RADIUS
	def.speed = SPEED
	def.march_speed = SPEED
	def.max_hp = 1130
	db.rules.combat.player_speed_percent = 54
	db.rules.combat.tuned_player_foot_speed_percent = 105
	db.rules.director.challenge_budget_percent = [100, 100, 100]
	db.story.nodes[SCENE]["seed"] = SEED
	var state := Play.new(db)._story_from_predecessor(SCENE).prepare(db, SCENE)
	if state == null or not state.verified:
		fail("test morning not verified")
		return null
	# Delay the first march past all route checks without an empty battle ending.
	state.calendar = [
		{
			"day": 1,
			"clock": 240,
			"vanguard": 0,
			"crowd": 1000,
			"marches": [{"at": 150, "from": "east", "kind": "militia", "men": 1}]
		}
	]
	if ruined:
		state.fort["walls"][PIECE] = 0
	var post := Vector2(920, y)
	assert_eq(CampaignDeployment.post(state, db, PackedInt32Array([10]), post), "")
	assert_empty(state.audit())
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	if state == null or not state.verified or not CampaignBattle.begin(state, false):
		fail("signed test morning could not begin")
		return null
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, generation):
		fail(SiegeRefusal.text())
		return null
	var wall := world.siege.fortress
	var piece := wall.segment(PIECE)
	assert_eq(wall.center(piece), Vector2(PLANE, 992))
	assert_eq(piece.band, BAND)
	assert_eq(piece.hp == 0, ruined)
	assert_false(piece.gate)
	assert_true(
		TURRET in world.siege.works.solids(), "actual turret must be standing beside the ruin"
	)
	for gate: SiegeSegment in wall.all_gates:
		assert_false(gate.passable())
	assert_eq(replay.rng_seed, SEED + 137)
	var squad := world.get_squad(DataConvert.to_int(world.supplies.deployment[10]))
	if squad == null or squad.members.size() != 1:
		fail("fixture needs one living commander")
		return null
	assert_eq(squad.anchor, post)
	assert_eq(squad.def.radius, RADIUS)
	assert_eq(squad.def.speed, SPEED)
	var trial := Trial.new()
	trial.state = state
	trial.replay = replay
	trial.run = runner
	trial.squad = squad
	trial.unit = squad.members[0]
	trial.generation = generation
	return trial


func _exit_case(y: float, generation: int) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var trial := _setup(y, generation)
	if trial == null:
		return
	var goal := Vector2(1480, y)
	var hp := trial.unit.hp
	var order := MoveCommand.create(1, PackedInt32Array([trial.squad.id]), goal)
	if not trial.run.queue_command(order):
		fail(trial.run.refusal)
		return
	trial.replay.record(order)
	var crossed := false
	for tick in 500:
		var previous := trial.unit.pos
		var anchor_before := trial.squad.anchor
		if not _tick(trial):
			return
		assert_eq(trial.unit.engaged_ticks, 0, "movement fixture must not be decided by melee")
		if (
			not _physical_step(previous, trial.unit.pos)
			or not _physical_step(anchor_before, trial.squad.anchor)
		):
			return
		crossed = crossed or (previous.x < PLANE and trial.unit.pos.x >= PLANE)
		if trial.squad.anchor.distance_to(goal) <= 3.0 and trial.unit.pos.distance_to(goal) <= 5.0:
			break
	assert_true(crossed, "commander must actually cross the open module")
	assert_true(
		trial.squad.anchor.distance_to(goal) <= 3.0, "anchor stopped at %s" % trial.squad.anchor
	)
	assert_true(
		trial.unit.pos.distance_to(goal) <= 5.0, "living body stopped at %s" % trial.unit.pos
	)
	assert_eq(trial.unit.hp, hp)
	_proof(trial)


func _physical_step(before: Vector2, after: Vector2) -> bool:
	if TURRET.grow(RADIUS - 0.01).has_point(after) or before.distance_to(after) > 7.0:
		fail("body or anchor penetrated the turret or skipped a step at %s" % after)
		return false
	if before.x < PLANE and after.x >= PLANE:
		var y := lerpf(before.y, after.y, (PLANE - before.x) / (after.x - before.x))
		if y < BAND.x + RADIUS or y > BAND.y - RADIUS:
			fail("center crossed outside the full radius at y=%f" % y)
			return false
	return true


func _tick(trial: Trial) -> bool:
	trial.run.start(1)
	trial.run.collect()
	if trial.run.world.cpp_failed or trial.run.last_tick_count != 1:
		fail("native owner did not advance one tick")
		return false
	return true


func _proof(trial: Trial) -> void:
	var world := trial.run.world
	assert_eq(world.cpp_ticks, world.tick)
	assert_eq(trial.run.live.dropped, 0)
	assert_eq(trial.run.live.stopped, "")
	assert_empty(world.validate())
	assert_eq(Verify.verify(trial.state, trial.replay, world, trial.generation + 1), "")
