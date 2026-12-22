extends TestCase
## The player's own field walls on the C++ battle owner: admission, posting, teardown, the
## Shield Break answer and what is left of them at dawn (native/src/battle_field_walls.cpp).

const Lean = preload("res://tests/sim/lean_enemy.gd")
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const BUILD := SiegeCommand.Action.BUILD_WALL
const FELL := "A field wall was torn down"
const SHIELD := "Pry the Shield! Enemy siege engines and sappers advance: %s"
const GEN := 5550

var db: GameDB


func before_each() -> void:
	db = Lean.load_db()


## The first Raven morning with [param count] walls in a row before the gate.
func _morning(count: int, gap: float = 0.0, health: int = -1) -> CampaignState:
	var state := StoryProfile.new().prepare(db, "raven_keep")
	state.earn("test", 2000)
	var wall := SiegeFortress.new(db.siege, CampaignFort.field_for(db, state.fort))
	var gate := wall.segments[wall.gate_index].center()
	var length := db.siege.number("field_wall_length") + gap
	for i in count:
		var at := Vector2(wall.x + 260.0, gate + (float(i) - float(count - 1) * 0.5) * length)
		var refusal := CampaignFort.change(state, db, BUILD, -1, SiegeCommand.WALL_ALONG, -1, at)
		assert_eq(refusal, "", "wall %d" % i)
	if health > 0:
		var works: Dictionary = state.fort["works"]
		for row: Dictionary in works["walls"]:
			if DataConvert.to_float(row["x"]) > wall.x:
				row["hp"] = health
	return state


## The player's walls: those of the castle's own court stand inside it.
func _raised(world: SimWorld) -> Array[FieldWall]:
	var out: Array[FieldWall] = []
	for wall in world.siege.works.walls:
		if wall.center.x > world.siege.fortress.x:
			out.append(wall)
	return out


func _open(state: CampaignState) -> SimRunner:
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(world)
	assert_true(runner.begin_defense(state, GEN), "the C++ owner takes a day with field walls")
	return runner if runner.live != null else null


func _run(runner: SimRunner, ticks: int) -> void:
	for i in ticks / 20:
		runner.start(20)
		runner.collect()
		if runner.live.winner != SimWorld.NO_WINNER:
			return


func _said(world: SimWorld, text: String) -> int:
	return Array(world.siege.warning_log).count(text)


func test_squad_mounts_a_field_wall_and_comes_down_for_another() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	Lean.thin(db)
	var state := _morning(2, 60.0)
	var runner := _open(state)
	if runner == null:
		return
	var world := runner.world
	var walls := _raised(world)
	assert_eq(walls.size(), 2)
	var squad: SimSquad = null
	for other in world.squads:
		if other.team == 0 and other.def.id == &"archer" and other.wall_section < 0:
			squad = other
	assert_true(squad != null, "a shooter squad on the ground")
	if squad == null:
		return
	# The way out to the walls leads through the gate.
	var gate := world.siege.fortress.gate_index
	for action: SiegeCommand.Action in [
		SiegeCommand.Action.OPEN_GATE, SiegeCommand.Action.RAISE_GRATE
	]:
		if world.siege.fortress.segments[gate].passable():
			break
		assert_true(runner.queue_command(SiegeCommand.create(world.tick + 1, action, gate, [])))
		_run(runner, 20)
	var first := FieldRamparts.first_module(walls[0])
	var id := squad.id
	_mount(runner, id, first)
	for i in 90:
		_run(runner, 20)
		squad = world.get_squad(id)
		if squad == null or squad.wall_section >= 0:
			break
	if squad == null:
		fail("the squad must live to its post")
		return
	assert_eq(runner.live.stopped, "")
	squad = world.get_squad(squad.id)
	assert_eq(squad.wall_section / 2 * 2, first)
	assert_true(squad.members.size() >= 6, "the garrison made it up")
	for unit in squad.members:
		assert_near(unit.z, db.siege.number("field_wall_height"), 0.001)
		assert_true(world.siege.works.wall_rect(walls[0]).grow(2.0).has_point(unit.pos))
	_mount(runner, squad.id, FieldRamparts.first_module(walls[1]))
	_run(runner, 60)
	assert_eq(runner.live.stopped, "")
	squad = world.get_squad(squad.id)
	assert_eq(squad.wall_section, -1, "no walk joins two walls: down first")
	for unit in squad.members:
		assert_eq(unit.z, 0.0)
		assert_false(world.siege.works.wall_rect(walls[0]).has_point(unit.pos))


func _mount(runner: SimRunner, id: int, module: int) -> void:
	var order := SiegeCommand.create(runner.world.tick + 1, SiegeCommand.Action.MOUNT, module, [id])
	assert_true(runner.queue_command(order))


func test_joined_walls_draw_the_shield_break_and_fallen_ones_stay_down_at_dawn() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var state := _morning(2, 0.0, 60)
	var runner := _open(state)
	if runner == null:
		return
	var world := runner.world
	var own := world.siege.works.walls.size() - 2
	var gate := world.siege.fortress.gate_index
	_run(runner, 20)
	assert_eq(_said(world, SHIELD % WallNames.of(world.siege.fortress, gate)), 1)
	var party: Array[StringName] = []
	for machine in world.siege.machines:
		party.append(machine.profile.id)
	assert_true(party.has(&"ram") and party.count(&"ballista") >= 2, str(party))
	var fell := false
	while runner.live.winner == SimWorld.NO_WINNER and world.tick < 20000:
		_run(runner, 200)
		if _said(world, FELL) > 0 and not fell:
			fell = true
			assert_true(_raised(world).size() < 2, "a fallen wall leaves the world")
	assert_eq(runner.live.stopped, "")
	assert_true(fell)
	# The receipt names every wall of the morning; the dawn drops the fallen ones.
	var day := runner.live.transaction.session
	var receipt: Dictionary = day._native.call(&"receipt", GEN, day._tick)
	assert_eq((receipt.get("field_walls") as PackedInt64Array).size(), 4 + own * 2)
	var morning := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_true(SiegeSession.Field.settle(morning.siege.works, receipt))
	assert_eq(morning.siege.works.walls.size(), world.siege.works.walls.size())
	assert_true(runner.live.transaction.settle(state, GEN), "the campaign takes the day")


## Two walls apart are no shield, and a night raid never answers one.
func test_shield_break_needs_joined_walls() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var runner := _open(_morning(2, 60.0))
	if runner == null:
		return
	_run(runner, 200)
	assert_eq(runner.live.stopped, "")
	var gate := runner.world.siege.fortress.gate_index
	assert_eq(_said(runner.world, SHIELD % WallNames.of(runner.world.siege.fortress, gate)), 0)
	assert_eq(_raised(runner.world).size(), 2)
