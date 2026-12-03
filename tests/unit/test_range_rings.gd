extends TestCase
## Range rings (0.18.0): selected shooters and towers show how far they reach.

const ACTION := SiegeCommand.Action


func test_selected_shooters_and_towers_near_the_pointer_show_their_reach() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 3, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, BattleSetup.FIELD)
	var siege := world.siege
	var archers := world.spawn_squad(&"archer", 0, Vector2(700, 300), Vector2.RIGHT)
	var pikes := world.spawn_squad(&"pikeman", 0, Vector2(700, 400), Vector2.RIGHT)
	var selection := Selection.new(0)
	selection.select_ids(PackedInt32Array([archers.id, pikes.id]))
	var far := Vector2(-5000, -5000)
	var rings := RangeRings.rings(world, selection, far, false, &"")
	assert_eq(rings.size(), 1, "the archers only: pikes shoot nothing")
	assert_eq(rings[0][1], archers.def.attack_range + archers.def.radius)
	var section := siege.fortress.segments[1]
	var site := roundi(section.center())
	var command := SiegeCommand.create(1, ACTION.BUILD_TOWER, 1, PackedInt32Array(), &"arrow")
	command.spot = site
	assert_eq(command.validate(world), "")
	command.apply(world)
	var tower := siege.towers[site]
	assert_eq(RangeRings.rings(world, Selection.new(0), far, false, &"").size(), 0, "hidden")
	var near := RangeRings.rings(world, Selection.new(0), tower.point(siege.fortress), false, &"")
	assert_eq(near.size(), 1, "the tower under the pointer")
	assert_eq(near[0][1], TowerLines.reach(siege, tower))
	assert_eq(RangeRings.rings(world, Selection.new(0), far, true, &"").size(), 1, "building")
	var placing := RangeRings.rings(world, Selection.new(0), far, false, &"cannon")
	assert_eq(placing.size(), 1, "the tower about to be placed")
	assert_eq(placing[0][0], far)
