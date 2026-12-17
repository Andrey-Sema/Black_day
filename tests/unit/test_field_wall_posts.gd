extends TestCase
## A right click on a field wall the defenders built posts the selected squad on its parapet.

var _world: SimWorld
var _siege: SiegeBattle
var _built: FieldWall


func before_each() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var field := db.siege.march_field()
	_world = SimWorld.new(db, 5, field)
	_siege = SiegeBattle.new(db.siege, field)
	_world.siege = _siege
	_built = _siege.works.build_wall(Vector2(850.0, 600.0), false)


func test_the_drawn_wall_is_as_high_as_its_wall_walk() -> void:
	assert_eq(_siege.catalog.number("field_wall_height"), FieldWorksArt.WALL_HEIGHT)


func test_a_click_on_a_field_wall_orders_a_post_on_its_nearer_half() -> void:
	var squad := _world.spawn_squad(&"archer", 0, Vector2(700.0, 600.0), Vector2.RIGHT)
	var first := FieldRamparts.first_module(_built)
	var height := FieldWorksArt.WALL_HEIGHT
	for k in FieldRamparts.MODULES:
		var along := _built.center.y + (float(k) - 0.5) * 40.0
		var deck := BattleSpace.project(Vector2(_built.center.x, along), height)
		var order := OrderGesture.siege_order_at(_world, deck, [squad.id])
		assert_true(order != null, "module %d" % k)
		if order != null:
			assert_eq(order.operation, SiegeCommand.Action.MOUNT)
			assert_eq(order.target, first + k)
			assert_eq(order.validate(_world), "")
	var beside := BattleSpace.project(_built.center + Vector2(120.0, 0.0), height)
	assert_eq(SiegePicking.pick_garrison_wall(_siege, beside), -1)
