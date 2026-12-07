extends TestCase
## Fortress collision, elevated combat, engines and the siege lifecycle in fixed ticks.

const FIELD := BattleSetup.FIELD
const ACTION := SiegeCommand.Action

var _db: GameDB
var _world: SimWorld
var _siege: SiegeBattle
var _wall: SiegeFortress


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_reset()


func _reset() -> void:
	_world = SimWorld.new(_db, 77, FIELD)
	_siege = SiegeBattle.new(_db.siege, FIELD)
	_world.siege = _siege
	_wall = _siege.fortress


func test_new_ground_archers_do_not_shoot_through_fortifications() -> void:
	_world.army_balance = true
	var gate := _wall.segment(_wall.gate_index)
	var archer := _spawn(&"archer", _wall.face(gate, 0, 132)).members[0]
	var target := _spawn(&"militia", _wall.face(gate, 1, 132), 1).members[0]
	# Center both bodies on the opening, independently of formation slots.
	_siege._relocate(_world, archer, Vector2(archer.pos.x, gate.center()))
	_siege._relocate(_world, target, Vector2(target.pos.x, gate.center()))
	var hp := target.hp
	assert_false(Combat.fire(_world, archer, target), "not even a ground bow clears a shut gate")
	_launch_direct(archer, target, 5)
	_resolve_arrows(5)
	assert_eq(target.hp, hp, "a high arc is not a loophole")
	_siege.set_gate(_world, ACTION.OPEN_GATE, gate.index)
	assert_true(Combat.shot_clear(_world, archer, target), "the actual opening is clear")
	_launch_direct(archer, target, 5)
	_resolve_arrows(5)
	assert_true(target.hp < hp, "the opening lets the projectile reach the target")
	_siege.set_gate(_world, ACTION.LOWER_GRATE, gate.index)
	assert_false(Combat.shot_clear(_world, archer, target), "the grate still blocks shots")
	_siege.damage_wall(_world, gate, gate.hp)
	assert_true(Combat.shot_clear(_world, archer, target), "a breach is still open")


func test_field_wall_blocks_aim_and_stray_projectile_on_ground() -> void:
	_world.army_balance = true
	var at := Vector2(_wall.x - 300.0, 320.0)
	var archer := _spawn(&"archer", at - Vector2(105.0, 0.0)).members[0]
	var target := _spawn(&"militia", at + Vector2(105.0, 0.0), 1).members[0]
	_siege._relocate(_world, archer, Vector2(archer.pos.x, at.y))
	_siege._relocate(_world, target, Vector2(target.pos.x, at.y))
	var built := _siege.works.build_wall(at, false)
	assert_true(built != null)
	if built == null:
		return
	assert_false(Combat.shot_clear(_world, archer, target))
	var hp := target.hp
	_launch_direct(archer, target, 5)
	_resolve_arrows(5)
	assert_eq(target.hp, hp, "scattered shots do not cross player-built walls")
	built.hp = 0
	assert_true(Combat.shot_clear(_world, archer, target))


func test_rampart_range_is_added_only_to_mounted_ranged_squads() -> void:
	_world.army_balance = true
	var section := _wall.segments[1]
	var bow := _spawn(&"archer", _wall.face(section, 0, 80))
	var sword := _spawn(&"militia", _wall.face(section, 0, 200))
	var archer := bow.members[0]
	assert_eq(bow.attack_range(), bow.def.attack_range)
	assert_true(_siege.mount(_world, bow, section))
	assert_eq(bow.attack_range(), bow.def.attack_range + 45.0)
	var distance := bow.def.attack_range + bow.def.radius + 25.0 + 11.0
	var foe := _spawn(&"militia", archer.pos + Vector2(distance, 0.0), 1)
	var target := foe.members[0]
	_siege._relocate(_world, target, archer.pos + Vector2(distance, 0.0))
	bow.target_squad_id = foe.id
	_world.tick = UnitAI.RETARGET_PERIOD - archer.retarget_phase
	UnitAI.update(_world, archer, bow, [], false)
	assert_eq(_world.projectiles.active.size(), 1, "archer fires beyond his ground reach")
	assert_true(Combat.shot_clear(_world, archer, target), "rampart fire is legal")
	_siege.dismount(_world, bow, 0)
	assert_eq(bow.attack_range(), bow.def.attack_range)
	assert_true(_siege.mount(_world, sword, section))
	assert_eq(sword.attack_range(), sword.def.attack_range)


func test_west_gate_changes_ground_fire_between_open_and_closed() -> void:
	var field := _db.siege.march_field(true)
	var world := SimWorld.new(_db, 77, field)
	var siege := SiegeBattle.new(_db.siege, field)
	world.siege = siege
	world.army_balance = true
	var wall := siege.fortress
	var gate: SiegeSegment
	for section in wall.gates:
		if wall.west_section(section.index):
			gate = section
			break
	assert_true(gate != null)
	if gate == null:
		return
	var inside := wall.face(gate, 0, 90.0)
	var outside := wall.face(gate, 1, 90.0)
	assert_false(Combat.ground_line_clear(world, inside, outside))
	siege.set_gate(world, ACTION.OPEN_GATE, gate.index)
	assert_true(Combat.ground_line_clear(world, inside, outside))
	world.army_balance = false
	siege.set_gate(world, ACTION.CLOSE_GATE, gate.index)
	assert_true(
		Combat.ground_line_clear(world, inside, outside), "old replay behavior stays unchanged"
	)


func test_wall_shot_index_agrees_with_exact_rectangles_as_walls_change() -> void:
	var works := _siege.works
	var wall := Vector2(700.0, 320.0)
	var from := Vector2(495.0, 170.0)
	var to := Vector2(950.0, 475.0)
	assert_eq(works.shot_index.crossing(works, from, to), 1.0)
	var placed := works.build_wall(wall, false)
	assert_true(placed != null)
	if placed == null:
		return
	var contact := FieldWorks._entry(works.wall_rect(placed), from, to)
	assert_true(contact >= 0.0 and contact < 1.0)
	assert_eq(works.shot_index.crossing(works, from, to), contact)
	placed.hp = 0
	assert_eq(works.shot_index.crossing(works, from, to), 1.0)


func _spawn(kind: StringName, point: Vector2, team: int = 0) -> SimSquad:
	var squad := _world.spawn_squad(kind, team, point, Vector2.RIGHT if team == 0 else Vector2.LEFT)
	squad.stance = SimSquad.Stance.HOLD_GROUND
	return squad


func _launch_direct(shooter: SimUnit, target: SimUnit, duration: int) -> void:
	var projectile := _world.projectiles.acquire()
	projectile.setup(_world.next_projectile_id(), shooter, target.pos, _world.tick, duration)
	projectile.target_height = target.z


func _resolve_arrows(ticks: int) -> void:
	var query: Array[SimUnit] = []
	for tick in ticks:
		_world.tick += 1
		Combat.resolve_impacts(_world, query)
