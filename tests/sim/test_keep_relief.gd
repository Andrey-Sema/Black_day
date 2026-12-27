extends TestCase
## The idle reserve by the keep defends it (KeepRelief): it used to stand and watch a handful
## of enemies tear the castle down a few steps away.

var _db: GameDB
var _world: SimWorld


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_world = SimWorld.new(_db, 7, _db.siege.march_field(true, true))
	_world.siege = SiegeBattle.new(_db.siege, _world.bounds)
	_world.siege.keep.relief = KeepRelief.new()


func _reserve(kind: StringName, offset: Vector2) -> SimSquad:
	var squad := _world.spawn_squad(kind, 0, _world.siege.keep.point + offset, Vector2.LEFT)
	squad.stance = SimSquad.Stance.HOLD_GROUND
	squad.mode = SimSquad.Mode.HOLD
	return squad


func _run(ticks: int) -> void:
	for i in ticks:
		_world.step()


func test_the_reserve_clears_the_keep_and_returns_to_its_post() -> void:
	var squad := _reserve(&"swordsman", Vector2(330.0, 60.0))
	var archers := _reserve(&"archer", Vector2(380.0, -120.0))
	var post := squad.anchor
	var shooters := archers.anchor
	var foe := _world.spawn_squad(
		&"militia", 1, _world.siege.keep.point + Vector2(-150.0, 0.0), Vector2.RIGHT, 3
	)
	assert_true(foe != null)
	# One more far away, so that the battle goes on.
	var wall := _world.siege.fortress
	_world.spawn_squad(
		&"militia",
		1,
		Vector2(wall.field.end.x - 60.0, wall.center(wall.segments[0]).y),
		Vector2.LEFT,
		1
	)
	_run(100)
	assert_true(squad.anchor.distance_to(post) > 60.0, "it goes to the keep")
	assert_eq(archers.anchor, shooters, "shooters keep their post")
	_run(1170)
	assert_false(foe.is_alive(), "the keep is clear")
	assert_true(squad.anchor.distance_to(post) < 20.0, "back at the post: %s" % squad.anchor)
	assert_eq(squad.stance, SimSquad.Stance.HOLD_GROUND, "and holds it again")


func test_orders_and_distance_keep_a_squad_out_of_it() -> void:
	var far := _reserve(&"swordsman", Vector2(_db.siege.number("keep_relief_range") + 60.0, 0.0))
	var sent := _reserve(&"swordsman", Vector2(200.0, 200.0))
	var post := far.anchor
	var goal := sent.anchor + Vector2(0.0, 220.0)
	_world.spawn_squad(
		&"militia", 1, _world.siege.keep.point + Vector2(-150.0, 0.0), Vector2.RIGHT, 1
	)
	_run(30)
	_world.queue_command(MoveCommand.create(_world.tick + 1, [sent.id], goal))
	_run(335)
	assert_eq(far.anchor, post, "too far from the keep")
	assert_true(sent.anchor.distance_to(goal) < 90.0, "the player's order comes first")
