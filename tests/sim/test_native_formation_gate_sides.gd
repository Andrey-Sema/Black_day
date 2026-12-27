extends TestCase
## A clicked gate field or courtyard applies to the entire selected line,
## including peripheral ranks next to swollen curtain modules.

const Play = preload("res://tools/act1_play.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const A := SiegeCommand.Action
const GEN := 145200
const SETTLE_TICKS := 1700
const ARMS: Array[int] = [10, 1, 3, 5, 7]
const SUPPORT: Array[int] = [10, 1, 5, 11, 12, 9]
# Test-owned movement and formation inputs: radius, speed, march speed,
# soldiers, ranks, health. No purchases, boost or live price assertions.
const MOTION := {
	&"captain": [13.0, 31.0, 70.0, 1, 1, 900],
	&"pikeman": [12.0, 23.2, 20.0, 7, 2, 220],
	&"archer": [11.0, 30.7, 25.5, 8, 1, 100],
	&"swordsman": [12.0, 27.5, 22.5, 8, 2, 180],
	&"arquebusier": [11.0, 27.9, 22.0, 5, 1, 150],
	&"sapper": [11.0, 30.6, 24.0, 7, 1, 150],
	&"medic": [11.0, 27.9, 24.0, 4, 1, 120],
	&"standard": [11.0, 27.0, 22.0, 4, 1, 160],
}
const ROSTER: Array[StringName] = [
	&"pikeman",
	&"pikeman",
	&"swordsman",
	&"swordsman",
	&"archer",
	&"archer",
	&"arquebusier",
	&"arquebusier",
	&"sapper",
	&"captain",
	&"medic",
	&"standard"
]


class Trial:
	var r: SimRunner
	var state: CampaignState
	var replay: Replay
	var gate: SiegeSegment
	var picked: PackedInt32Array
	var home: Vector2
	var out: Vector2
	var generation: int


func test_white_mill_sortie_keeps_wide_line_outside_south_wall() -> void:
	_check("white_mill", 1822, 0, PackedInt32Array(ARMS), 29, true)


func test_pale_bridge_retreat_brings_support_line_all_the_way_inside() -> void:
	_check("pale_bridge", 3688, 1, PackedInt32Array(SUPPORT), 31, false)


func test_formation_fit_does_not_bypass_a_lowered_grate() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var trial := _setup("white_mill", 1822, 0, PackedInt32Array(ARMS))
	if trial == null:
		return
	var world := trial.r.world
	for action: SiegeCommand.Action in [A.LOWER_GRATE, A.OPEN_GATE]:
		if not _order(trial, SiegeCommand.create(world.tick + 1, action, trial.gate.index)):
			return
		trial.r.start(1)
		trial.r.collect()
	assert_true(trial.gate.leaves_open)
	assert_false(trial.gate.grate_raised)
	assert_false(trial.gate.passable())
	# It may refuse the advance or keep it waiting. Neither is a right
	# to cross the stone or the occupied aperture with the grate down.
	var attack := AttackMoveCommand.create(world.tick + 1, trial.picked, trial.out)
	if trial.r.queue_command(attack):
		trial.replay.record(attack)
	for i in 60:
		trial.r.start(5)
		trial.r.collect()
		for unit: SimUnit in _living_bodies(trial):
			assert_false(_clear_side(world.siege.fortress.ring, unit, true))
	assert_eq(_living_bodies(trial).size(), 29)
	assert_eq(world.cpp_ticks, world.tick)
	assert_false(world.cpp_failed)
	assert_eq(Verify.verify(trial.state, trial.replay, world, trial.generation + 1), "")


static func _fixture() -> GameDB:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for kind: StringName in MOTION:
		var d := db.get_unit(kind)
		var values: Array = MOTION[kind]
		d.radius = DataConvert.to_float(values[0])
		d.speed = DataConvert.to_float(values[1])
		d.march_speed = DataConvert.to_float(values[2])
		d.squad_size = DataConvert.to_int(values[3])
		d.ranks = DataConvert.to_int(values[4])
		d.max_hp = DataConvert.to_int(values[5])
	db.rules.combat.player_speed_percent = 90
	db.rules.combat.tuned_player_foot_speed_percent = 105
	return db


# gdlint: disable=max-returns
func _setup(scenario: String, seed_value: int, difficulty: int, ids: PackedInt32Array) -> Trial:
	var db := _fixture()
	var mission: Dictionary = db.story.nodes[scenario]
	mission["seed"] = seed_value
	mission["difficulty"] = difficulty
	mission["oaths"] = 0
	var state := Play.new(db)._story_from_predecessor(scenario).prepare(db, scenario)
	assert_true(state != null and state.verified, "signed test morning")
	if state == null:
		return null
	state.roster.clear()
	state.next_id = 1
	for kind: StringName in ROSTER:
		state.reinforce(db.get_unit(kind))
	var fort := CampaignFort.saved_battle(db, state.fort).fortress
	var gate := _south(fort)
	if gate == null:
		fail("authored castle is missing its southern gate")
		return null
	var center := fort.center(gate)
	var home := center - Vector2(0, 220)
	assert_eq(CampaignDeployment.post(state, db, ids, home), "")
	assert_empty(state.audit())
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	if state == null or not state.verified or not CampaignBattle.begin(state, false):
		fail("signed test fixture cannot enter battle")
		return null
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	assert_eq(replay.rng_seed, seed_value + 137)
	var runner := SimRunner.new(world, false)
	var generation := GEN + seed_value
	if not runner.begin_defense(state, generation):
		fail(SiegeRefusal.text())
		return null
	var trial := Trial.new()
	trial.r = runner
	trial.state = state
	trial.replay = replay
	trial.gate = _south(world.siege.fortress)
	for id: int in ids:
		trial.picked.append(DataConvert.to_int(world.supplies.deployment[id]))
	trial.home = home
	trial.out = center + Vector2(0, 240)
	trial.generation = generation
	return trial


static func _south(fort: SiegeFortress) -> SiegeSegment:
	for gate: SiegeSegment in fort.side_gates:
		if fort.outward(gate) == Vector2.DOWN:
			return gate
	return null


func _check(
	scenario: String,
	seed_value: int,
	difficulty: int,
	ids: PackedInt32Array,
	count: int,
	sortie: bool
) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var trial := _setup(scenario, seed_value, difficulty, ids)
	if trial == null:
		return
	var world := trial.r.world
	assert_eq(_living_bodies(trial).size(), count)
	assert_false(trial.gate.passable())
	if not _order(trial, SiegeCommand.create(world.tick + 1, A.OPEN_GATE, trial.gate.index)):
		return
	trial.r.start(1)
	trial.r.collect()
	assert_true(trial.gate.passable(), "the only passage is the selected southern gate")
	for gate: SiegeSegment in world.siege.fortress.all_gates:
		if gate != trial.gate:
			assert_false(gate.passable(), "another gate must not be used")
	var cmd: SimCommand = AttackMoveCommand.create(world.tick + 1, trial.picked, trial.out)
	if sortie:
		cmd = SortieCommand.from_rally(
			world.tick + 1,
			trial.picked,
			trial.home + Vector2(0, 30),
			trial.out,
			FormationPlan.Arrangement.LINE,
			false
		)
	if not _order(trial, cmd) or not _cross(trial, count, true):
		return
	var retreat := RetreatCommand.create(world.tick + 1, trial.picked, trial.home)
	if not _order(trial, retreat) or not _cross(trial, count, false):
		return
	assert_eq(world.cpp_ticks, world.tick)
	assert_false(world.cpp_failed)
	assert_eq(trial.r.live.dropped, 0)
	assert_eq(trial.r.live.stopped, "")
	assert_empty(world.validate())
	assert_eq(Verify.verify(trial.state, trial.replay, world, trial.generation + 1), "")


static func _living_bodies(trial: Trial) -> Array[SimUnit]:
	var bodies: Array[SimUnit] = []
	for id: int in trial.picked:
		var squad := trial.r.world.get_squad(id)
		if squad != null:
			for unit: SimUnit in squad.members:
				if unit.hp > 0:
					bodies.append(unit)
	return bodies


func _order(trial: Trial, cmd: SimCommand) -> bool:
	if not trial.r.queue_command(cmd):
		fail("order refused: " + trial.r.refusal)
		return false
	trial.replay.record(cmd)
	# Track the first movement tick as well as all following ones.
	return true


# Every selected living body must have passed the real, radius-shrunk
# aperture. Being on the selected side of the gate's infinite plane is
# not enough: a swollen wall's adjacent modules can be hundreds of px away.
func _cross(trial: Trial, count: int, outward: bool) -> bool:
	var fort := trial.r.world.siege.fortress
	var middle := fort.center(trial.gate)
	var gap := minf(fort.gate_half_opening, trial.gate.band.y - middle.x)
	var sign_y := 1.0 if outward else -1.0
	var crossed: Dictionary[int, bool] = {}
	var bodies := _living_bodies(trial)
	var previous: Dictionary[int, Vector2] = {}
	for unit: SimUnit in bodies:
		previous[unit.id] = unit.pos
	var reached := 0
	for i in SETTLE_TICKS:
		trial.r.start(1)
		trial.r.collect()
		if trial.r.world.cpp_failed or trial.r.last_tick_count != 1:
			break
		reached = 0
		for unit: SimUnit in bodies:
			if unit.hp <= 0:
				continue
			var before := previous[unit.id]
			var a := (before.y - middle.y) * sign_y
			var b := (unit.pos.y - middle.y) * sign_y
			if a <= 0 and b > 0 and trial.gate.passable():
				var x := lerpf(before.x, unit.pos.x, a / (a - b))
				if absf(x - middle.x) + unit.def.radius <= gap + 1.0:
					crossed[unit.id] = true
			previous[unit.id] = unit.pos
			if crossed.has(unit.id) and _clear_side(fort.ring, unit, outward):
				reached += 1
		if reached == count:
			return true
	fail(
		(
			"%s: %d/%d living bodies reached the requested side via the real gate"
			% ["exit" if outward else "retreat", reached, count]
		)
	)
	return false


static func _clear_side(ring: SiegeRing, unit: SimUnit, outward: bool) -> bool:
	var radius := unit.def.radius
	for x: float in [unit.pos.x - radius, unit.pos.x, unit.pos.x + radius]:
		var face := ring.rect(ring.side_section_at(x, false))
		if outward:
			if unit.pos.y - radius <= face.end.y:
				return false
		elif unit.pos.y + radius >= face.position.y:
			return false
	return ring.outside(unit.pos) == outward
