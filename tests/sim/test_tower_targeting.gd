extends TestCase
## Towers shoot the greatest threat in reach (TowerTargeting), not merely the nearest body.

const FIELD := BattleSetup.FIELD

var _db: GameDB
var _world: SimWorld
var _siege: SiegeBattle
var _wall: SiegeFortress
var _query: Array[SimUnit] = []


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_world = SimWorld.new(_db, 41, FIELD)
	_siege = SiegeBattle.new(_db.siege, FIELD)
	_world.siege = _siege
	_wall = _siege.fortress


func test_a_working_ram_outranks_a_closer_soldier_but_not_for_bow_towers() -> void:
	var section := _wall.segments[2]
	var tower := _wall.center(section)
	var ram := _engine(&"ram", section.index, 60.0)
	ram.state = SiegeMachine.State.WORK
	_squad(&"militia", tower + Vector2(140, 0))
	var cannon := _pick(tower, 520.0, &"ball", 0.0)
	assert_eq(cannon.machine, ram, "a cannon hits the ram battering the wall")
	var bow := _pick(tower, 365.0, &"rapid", 0.0)
	assert_true(bow.unit != null, "arrows barely scratch a covered ram: shoot the infantry")


func test_climbers_and_saboteurs_come_before_the_nearer_rank_and_file() -> void:
	var section := _wall.segments[3]
	var tower := _wall.center(section)
	var near := _squad(&"militia", tower + Vector2(170, 0))
	var saboteur := _squad(&"saboteur", tower + Vector2(320, 40))
	var picked := _pick(tower, 400.0, &"pierce", 0.0)
	assert_eq(picked.unit.squad_id, saboteur.id, "the saboteur is the threat to the wall")
	var climber := near.members[0]
	climber.z = _wall.height
	climber.pos = Vector2(_wall.x + 8.0, climber.pos.y)
	picked = _pick(tower, 400.0, &"pierce", 0.0)
	assert_eq(picked.unit, climber, "a soldier on the ladder goes first")


func test_splash_towers_aim_at_the_crowd_and_everyone_ignores_the_routed() -> void:
	var section := _wall.segments[4]
	var tower := _wall.center(section)
	var lone := _squad(&"militia", tower + Vector2(180, 0), 1)
	var crowd := _squad(&"militia", tower + Vector2(420, 60))
	var mortar := _pick(tower, 590.0, &"splash", 68.0)
	assert_eq(mortar.unit.squad_id, crowd.id, "the shell lands in the full squad")
	var crossbow := _pick(tower, 590.0, &"pierce", 0.0)
	assert_eq(crossbow.unit.squad_id, lone.id, "a single bolt takes the nearest")
	lone.routed = true
	crossbow = _pick(tower, 590.0, &"pierce", 0.0)
	assert_eq(crossbow.unit.squad_id, crowd.id, "the fleeing straggler is left alone")


func test_tower_fire_lands_on_the_chosen_threat_in_a_running_siege() -> void:
	var section := _wall.segments[3]
	_world.spawn_squad(&"pikeman", 0, _wall.face(section, 0, 60.0), Vector2.RIGHT)
	_squad(&"militia", _wall.face(section, 1, 150.0))
	var saboteur := _squad(&"saboteur", _wall.face(section, 1, 330.0))
	_siege.build_tower(section.index, &"crossbow")
	var before := saboteur.members.size() * saboteur.def.max_hp
	for tick in SimWorld.TICK_RATE * 3:
		_world.step()
	var after := 0
	for unit in saboteur.members:
		after += unit.hp
	assert_true(after < before, "the crossbow tower shot the saboteurs")
	assert_empty(_world.validate())


func _pick(point: Vector2, reach: float, mode: StringName, splash: float) -> TowerTargeting.Choice:
	return TowerTargeting.pick(_world, _siege, point, reach, mode, splash, _query)


func _squad(kind: StringName, point: Vector2, member_limit: int = -1) -> SimSquad:
	var squad := _world.spawn_squad(kind, 1, point, Vector2.LEFT, member_limit)
	squad.stance = SimSquad.Stance.HOLD_GROUND
	return squad


func _engine(kind: StringName, section: int, gap: float) -> SiegeMachine:
	return _siege.add_machine(kind, section, _wall.face(_wall.segments[section], 1, gap))
