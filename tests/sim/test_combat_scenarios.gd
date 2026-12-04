extends TestCase
## Small, scripted battles that pin down core combat behaviour.

const FIELD: Rect2 = Rect2(0, 0, 2000, 640)
const ROWS: String = (
	"t_line,swords,1,melee,60,0,42,11,7,blade,0,26,1.0,300,none,0,0,0,0,4,2,100,40,infantry,\n"
	+ "t_dummy,swords,1,melee,100000,0,42,11,1,blade,0,26,1.0,300,none,0,0,0,0,1,1,10,40,a,\n"
	+ "t_archer,shooters,1,ranged,50,0,40,11,1,pierce,0,420,1.0,460,arrow,300,0,1,0,1,1,10,40,a,\n"
	+ "t_shooters,shooters,1,ranged,50,0,40,11,9,pierce,0,420,2.5,460,arrow,500,20,3,0,"
	+ "3,1,10,40,a,\n"
	+ "t_knight,cavalry,5,melee,400,10,110,17,30,pierce,0,34,1.4,500,none,0,0,0,1.5,"
	+ "1,1,220,90,cavalry,\n"
	+ "t_pike,polearms,3,melee,110,4,36,12,11,pierce,0,46,1.2,300,none,0,0,0,0,"
	+ "4,2,280,65,polearm|brace,cavalry:2.5\n"
)

var db: GameDB


func before_each() -> void:
	db = make_db(ROWS)


func _count(world: SimWorld, type: SimEvent.Type, team: int) -> int:
	var count := 0
	for event in world.events:
		if event.type == type and event.source_team == team:
			count += 1
	return count


func test_squad_spawns_in_ranks() -> void:
	var world := SimWorld.new(db, 1, FIELD)
	var squad := world.spawn_squad(&"t_line", 0, Vector2(500, 300), Vector2.RIGHT)
	assert_eq(squad.members.size(), 4, "four soldiers")
	var xs: Dictionary[int, bool] = {}
	var ys: Dictionary[int, bool] = {}
	for member in squad.members:
		xs[roundi(member.pos.x)] = true
		ys[roundi(member.pos.y)] = true
	assert_eq(xs.size(), 2, "two ranks")
	assert_eq(ys.size(), 2, "two files")


func test_ranks_close_when_a_soldier_falls() -> void:
	var world := SimWorld.new(db, 1, FIELD)
	var squad := world.spawn_squad(&"t_line", 0, Vector2(500, 300), Vector2.RIGHT)
	Combat.apply_damage(world, squad.members[0], 9999, Vector2.ZERO)
	world.step()
	assert_eq(squad.members.size(), 3, "three left")
	for i in squad.members.size():
		assert_eq(squad.members[i].slot_index, i, "slot re-assigned")
	assert_empty(world.validate())


func test_arrow_flies_then_hits() -> void:
	var world := SimWorld.new(db, 1, FIELD)
	world.spawn_squad(&"t_archer", 0, Vector2(500, 300), Vector2.RIGHT)
	var dummy := world.spawn_squad(&"t_dummy", 1, Vector2(800, 300), Vector2.LEFT)
	var fired_at := -1
	var hit_at := -1
	for i in 60:
		world.step()
		if fired_at < 0 and _count(world, SimEvent.Type.FIRE, 0) > 0:
			fired_at = world.tick
		if hit_at < 0 and _count(world, SimEvent.Type.HIT, 0) > 0:
			hit_at = world.tick
	assert_true(
		fired_at > 0 and hit_at > fired_at, "hit after flight (%d, %d)" % [fired_at, hit_at]
	)
	var expected := ceili(300.0 / 300.0 * SimWorld.TICK_RATE)
	assert_true(absi(hit_at - fired_at - expected) <= 2, "flight ~1s, got %d" % (hit_at - fired_at))
	assert_true(dummy.members[0].hp < dummy.members[0].max_hp, "dummy hurt")


func test_lead_beats_no_lead_on_moving_target() -> void:
	var with_lead := _moving_target_hits(true)
	var without := _moving_target_hits(false)
	assert_true(with_lead >= 3, "lead hits (%d)" % with_lead)
	assert_true(with_lead > without * 2, "lead %d vs no lead %d" % [with_lead, without])


func _moving_target_hits(lead: bool) -> int:
	var world := SimWorld.new(db, 3, FIELD)
	world.aim_lead = lead
	world.spawn_squad(&"t_archer", 0, Vector2(500, 330), Vector2.RIGHT)
	var runner := world.spawn_squad(&"t_dummy", 1, Vector2(800, 40), Vector2.LEFT)
	world.queue_command(MoveCommand.create(1, PackedInt32Array([runner.id]), Vector2(800, 630)))
	var hits := 0
	for i in SimWorld.TICK_RATE * 12:
		world.step()
		hits += _count(world, SimEvent.Type.HIT, 0)
	return hits


func test_cavalry_charge_hits_hard() -> void:
	var world := SimWorld.new(db, 1, FIELD)
	world.spawn_squad(&"t_knight", 0, Vector2(400, 320), Vector2.RIGHT)
	world.spawn_squad(&"t_line", 1, Vector2(900, 320), Vector2.LEFT)
	world.set_team_advance(0, 1.0)
	var charges := 0
	for i in SimWorld.TICK_RATE * 10:
		world.step()
		charges += _count(world, SimEvent.Type.CHARGE, 0)
	assert_true(charges >= 1, "charge connected")


func test_a_charge_shakes_the_struck_squad() -> void:
	var world := SimWorld.new(db, 1, FIELD)
	world.morale = BattleMorale.new()
	world.spawn_squad(&"t_knight", 0, Vector2(400, 320), Vector2.RIGHT)
	var line := world.spawn_squad(&"t_line", 1, Vector2(900, 320), Vector2.LEFT)
	world.set_team_advance(0, 1.0)
	for i in SimWorld.TICK_RATE * 10:
		world.step()
		if _count(world, SimEvent.Type.CHARGE, 0) > 0:
			assert_true(line.shock > 0, "a connecting charge adds shock")
			return
	assert_true(false, "the charge never connected")


func test_set_pikes_break_the_charge() -> void:
	var world := SimWorld.new(db, 1, FIELD)
	var knight := world.spawn_squad(&"t_knight", 0, Vector2(400, 320), Vector2.RIGHT)
	world.spawn_squad(&"t_pike", 1, Vector2(900, 320), Vector2.LEFT)
	world.set_team_advance(0, 1.0)
	var braced := 0
	var charges := 0
	for i in SimWorld.TICK_RATE * 10:
		world.step()
		braced += _count(world, SimEvent.Type.BRACED, 1)
		charges += _count(world, SimEvent.Type.CHARGE, 0)
	assert_true(braced >= 1, "charge met set pikes")
	assert_eq(charges, 0, "no successful charge into pikes")
	assert_true(not knight.is_alive() or knight.members[0].hp < 400, "rider paid for it")


func test_shooters_fall_back_while_reloading() -> void:
	var world := SimWorld.new(db, 2, FIELD)
	var shooters := world.spawn_squad(&"t_shooters", 0, Vector2(900, 320), Vector2.RIGHT)
	world.spawn_squad(&"t_line", 1, Vector2(1300, 320), Vector2.LEFT)
	world.set_team_advance(0, 1.0)
	world.set_team_advance(1, -1.0)
	var retreated := false
	for i in SimWorld.TICK_RATE * 20:
		world.step()
		if shooters.mode == SimSquad.Mode.RETREAT:
			retreated = true
			break
	assert_true(retreated, "shooters stepped back from melee")


func test_move_forms_a_line() -> void:
	var world := SimWorld.new(db, 1, FIELD)
	var a := world.spawn_squad(&"t_line", 0, Vector2(300, 200), Vector2.RIGHT)
	var b := world.spawn_squad(&"t_line", 0, Vector2(300, 400), Vector2.RIGHT)
	world.queue_command(MoveCommand.create(1, PackedInt32Array([a.id, b.id]), Vector2(900, 300)))
	world.step()
	assert_eq(a.order, SimSquad.Order.MOVE, "a ordered")
	assert_true(a.order_point.y < b.order_point.y, "left-right order kept")
	var gap := a.order_point.distance_to(b.order_point)
	assert_true(gap >= (a.width() + b.width()) * 0.5, "no overlap (%s)" % gap)
	for i in SimWorld.TICK_RATE * 25:
		world.step()
	assert_eq(a.mode, SimSquad.Mode.HOLD, "holds after arrival")
	assert_true(a.anchor.distance_to(a.order_point) < 1.0, "arrived")
