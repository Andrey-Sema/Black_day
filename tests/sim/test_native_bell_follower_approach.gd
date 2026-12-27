extends TestCase
## A pikeman at the inside jamb reaches the open south gate without walking through it.

const Play = preload("res://tools/act1_play.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const GateOracle = preload("res://tools/qa/side_gate_oracle.gd")
const A := SiegeCommand.Action
const SCENE := "bellfoundry"
const MISSION_SEED := 3999
const GEN := 146400
const COUNT := 15
const LIMIT := 1500
const MOTION := {
	&"captain": [13.0, 31.0, 45.5, 924, 1, 1],
	&"pikeman": [12.0, 23.2, 12.0, 241, 7, 2],
	&"dragoon": [16.0, 54.3, 49.4, 248, 7, 1],
	&"archer": [11.0, 30.7, 15.3, 103, 8, 1],
	&"medic": [11.0, 27.9, 14.4, 133, 4, 1],
	&"standard": [11.0, 27.0, 13.2, 178, 4, 1],
	&"sapper": [11.0, 30.6, 14.4, 159, 7, 1],
}
const PICKED: Array[StringName] = [&"captain", &"pikeman", &"dragoon"]
const SUPPORT: Array[StringName] = [
	&"captain", &"pikeman", &"archer", &"medic", &"standard", &"sapper"
]


class Trial:
	var state: CampaignState
	var replay: Replay
	var run: SimRunner
	var gate: SiegeSegment
	var home: Vector2
	var field: Vector2
	var ids: PackedInt32Array
	var generation: int
	var count: int
	var move_only: bool


func test_last_pike_reaches_the_south_field_and_returns() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var trial := _prepare(GEN)
	if trial == null or not _latch(trial, A.OPEN_GATE):
		return
	assert_true(trial.gate.passable())
	if not _travel(trial, true) or not _travel(trial, false):
		return
	_proof(trial)


func test_support_formation_moves_out_and_back_without_abandoning_the_left_pike() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var trial := _prepare(GEN + 4, true)
	if trial == null or not _latch(trial, A.OPEN_GATE):
		return
	assert_true(trial.gate.passable())
	if not _travel(trial, true) or not _travel(trial, false):
		return
	_proof(trial)


func test_lowered_grate_does_not_grant_a_follower_passage() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var trial := _prepare(GEN + 2)
	if trial == null or not _latch(trial, A.LOWER_GRATE) or not _latch(trial, A.OPEN_GATE):
		return
	assert_true(trial.gate.leaves_open)
	assert_false(trial.gate.grate_raised)
	assert_false(trial.gate.passable())
	var w := trial.run.world
	var cmd := AttackMoveCommand.create(w.tick + 1, trial.ids, trial.field)
	if trial.run.queue_command(cmd):
		trial.replay.record(cmd)
	var wall := w.siege.fortress
	var oracle := GateOracle.new(wall, trial.gate, true)
	oracle.observe(w, trial.ids)
	for tick in 400:
		if not _tick(trial):
			return
		oracle.observe(w, trial.ids)
		for body: SimUnit in _bodies(trial):
			assert_false(wall.ring.outside(body.pos), "closed grate must keep the body inside")
	assert_empty(oracle.rejected)
	assert_eq(oracle.crossed.size(), 0)
	assert_eq(oracle.live_count, COUNT)
	_proof(trial)


static func _fixture() -> GameDB:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var spec: Dictionary = db.story.nodes[SCENE]
	spec["seed"] = MISSION_SEED
	spec["difficulty"] = 1
	spec["oaths"] = 0
	db.rules.combat.player_speed_percent = 54
	db.rules.combat.tuned_player_foot_speed_percent = 105
	db.formations[FormationDef.Kind.TIGHT].spacing = 1.0
	db.formations[FormationDef.Kind.TIGHT].speed = 1.0
	db.siege.rules["gate_half_opening"] = 25.0
	# Movement fixture: radius, base speed, march speed, health, bodies, ranks.
	for kind: StringName in MOTION:
		var def := db.get_unit(kind)
		var stats: Array = MOTION[kind]
		def.radius = DataConvert.to_float(stats[0])
		def.speed = DataConvert.to_float(stats[1])
		def.march_speed = DataConvert.to_float(stats[2])
		def.max_hp = DataConvert.to_int(stats[3])
		def.squad_size = DataConvert.to_int(stats[4])
		def.ranks = DataConvert.to_int(stats[5])
	return db


# gdlint: disable=max-returns
func _prepare(generation: int, support: bool = false) -> Trial:
	var db := _fixture()
	var state := Play.new(db)._story_from_predecessor(SCENE).prepare(db, SCENE)
	if state == null or not state.verified:
		fail("fixture morning is not signed")
		return null
	for shop: String in ["house", "market", "smithy", "barracks"]:
		if not state.working(shop):
			assert_eq(state.build(db, shop), "")
	assert_eq(HeroProgress.equip(state, 10, HeroProgress.Gear.VEST, db), "")
	if not support:
		assert_eq(state.hire(db, &"dragoon"), "")
	var kinds: Array[StringName] = SUPPORT if support else PICKED
	var ordered := PackedInt32Array()
	for kind: StringName in kinds:
		for recruit: Dictionary in state.roster:
			if StringName(str(recruit["kind"])) == kind:
				ordered.append(DataConvert.to_int(recruit["id"]))
				break
	var initial := CampaignFort.saved_battle(db, state.fort).fortress
	var gate := _south_gate(initial)
	if ordered.size() != kinds.size() or gate == null:
		fail("fixture needs the selected roles and the authored south gate")
		return null
	var center := initial.center(gate)
	var home := center - Vector2(0, 220)
	assert_eq(CampaignDeployment.post(state, db, ordered, home), "")
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	if state == null or not state.verified or not CampaignBattle.begin(state, false):
		fail("signed test morning cannot enter battle")
		return null
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, generation):
		fail(SiegeRefusal.text())
		return null
	assert_eq(replay.rng_seed, MISSION_SEED + 137)
	var trial := Trial.new()
	trial.state = state
	trial.replay = replay
	trial.run = runner
	trial.gate = _south_gate(world.siege.fortress)
	trial.home = home
	trial.field = center + Vector2(0, 240)
	trial.generation = generation
	trial.count = 31 if support else COUNT
	trial.move_only = support
	for id: int in ordered:
		trial.ids.append(DataConvert.to_int(world.supplies.deployment[id]))
	for each: SiegeSegment in world.siege.fortress.all_gates:
		assert_false(each.passable())
	assert_eq(_bodies(trial).size(), trial.count)
	return trial


static func _south_gate(wall: SiegeFortress) -> SiegeSegment:
	for gate: SiegeSegment in wall.side_gates:
		if wall.outward(gate) == Vector2.DOWN:
			return gate
	return null


func _travel(trial: Trial, outward: bool) -> bool:
	var world := trial.run.world
	var command: SimCommand = AttackMoveCommand.create(world.tick + 1, trial.ids, trial.field)
	if not outward:
		command = RetreatCommand.create(world.tick + 1, trial.ids, trial.home)
	if trial.move_only:
		command = MoveCommand.create(
			world.tick + 1, trial.ids, trial.field if outward else trial.home
		)
	if not _submit(trial, command):
		return false
	var wall := world.siege.fortress
	var oracle := GateOracle.new(wall, trial.gate, outward)
	var axis := 1.0 if outward else -1.0
	var middle := wall.center(trial.gate).y
	var prior: Dictionary[int, Vector2] = {}
	var bodies := _bodies(trial)
	for body: SimUnit in bodies:
		prior[body.id] = body.pos
	oracle.observe(world, trial.ids)
	for tick in LIMIT:
		if not _tick(trial):
			return false
		for body: SimUnit in bodies:
			var from := prior[body.id]
			var a := (from.y - middle) * axis
			var b := (body.pos.y - middle) * axis
			if a <= 0 and b > 0:
				var x := lerpf(from.x, body.pos.x, a / (a - b))
				if not wall.passage_contains(trial.gate, x, body.def.radius):
					fail("body %d crossed outside its full-width gate band at %.3f" % [body.id, x])
					return false
			prior[body.id] = body.pos
		oracle.observe(world, trial.ids)
		if oracle.live_count != trial.count or not oracle.rejected.is_empty():
			fail("bodies were lost or tried to cross solid masonry")
			return false
		if oracle.arrived == trial.count:
			return true
	fail(
		(
			"%s: %d/%d bodies cleared the actual passage; missing %s"
			% ["exit" if outward else "return", oracle.arrived, trial.count, str(oracle.missing)]
		)
	)
	return false


static func _bodies(trial: Trial) -> Array[SimUnit]:
	var bodies: Array[SimUnit] = []
	for id: int in trial.ids:
		var squad := trial.run.world.get_squad(id)
		if squad != null:
			bodies.append_array(squad.members)
	return bodies


func _latch(trial: Trial, action: SiegeCommand.Action) -> bool:
	var cmd := SiegeCommand.create(trial.run.world.tick + 1, action, trial.gate.index)
	return _submit(trial, cmd) and _tick(trial)


func _submit(trial: Trial, command: SimCommand) -> bool:
	if not trial.run.queue_command(command):
		fail(trial.run.refusal)
		return false
	trial.replay.record(command)
	return true


func _tick(trial: Trial) -> bool:
	trial.run.start(1)
	trial.run.collect()
	if trial.run.world.cpp_failed or trial.run.last_tick_count != 1:
		fail("signed native owner did not advance one tick")
		return false
	return true


func _proof(trial: Trial) -> void:
	var world := trial.run.world
	assert_eq(world.cpp_ticks, world.tick)
	assert_eq(trial.run.live.dropped, 0)
	assert_eq(trial.run.live.stopped, "")
	assert_empty(world.validate())
	assert_eq(Verify.verify(trial.state, trial.replay, world, trial.generation + 1), "")
