extends TestCase
## Only a catapult or a ballista has a weapon on BattleFeedback's tower-weapon layer. A keep
## without them leaves the layer alone instead of placing every tower on every frame
## (docs/performance/FRAME_GAP.md).

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_only_standing_catapults_and_ballistas_have_a_weapon() -> void:
	var field := db.siege.march_field()
	var siege := SiegeBattle.new(db.siege, field)
	assert_false(BattleFeedback.has_tower_weapons(siege), "an empty keep")
	for kind: StringName in [&"arrow", &"cannon", &"mortar"]:
		assert_false(TowerArt.has_weapon(SiegeTower.new(1, db.siege.towers[kind], 17)), kind)
	var catapult := SiegeTower.new(1, db.siege.towers[&"catapult"], 17)
	catapult.set_ground(Vector2(700.0, 440.0), siege.fortress)
	siege.works.towers.append(catapult)
	assert_true(BattleFeedback.has_tower_weapons(siege), "a catapult on the field")
	catapult.hp = 0
	assert_false(BattleFeedback.has_tower_weapons(siege), "a ruined catapult has no weapon")
	assert_true(TowerArt.has_weapon(SiegeTower.new(1, db.siege.towers[&"ballista"], 17)))


func test_the_layer_redraws_only_while_a_weapon_stands_and_clears_once() -> void:
	var field := db.siege.march_field()
	var world := SimWorld.new(db, 41, field)
	world.siege = SiegeBattle.new(db.siege, field)
	var camera := BattleCamera.new()
	camera.field = Rect2(-4000, -4000, 8000, 8000)
	var art := SoldierArt.new()
	var feedback := BattleFeedback.new()
	feedback.soldiers = art
	tree.root.add_child(camera)
	tree.root.add_child(art)
	tree.root.add_child(feedback)
	camera.make_current()
	await frames(1)  # its first drawing, as any canvas entering the tree
	var draws: Array[int] = [0]
	feedback._tower_weapons.draw.connect(func() -> void: draws[0] += 1)
	var ticker := FixedTicker.new(SimWorld.TICK_RATE)
	var selection := Selection.new(0)
	for i in 3:
		feedback.update(world, selection, ticker, camera, 0.016)
		await frames(1)
	assert_eq(draws[0], 0, "no catapult or ballista: nothing to redraw")
	var catapult := SiegeTower.new(1, db.siege.towers[&"catapult"], 17)
	catapult.set_ground(Vector2(700.0, 440.0), world.siege.fortress)
	world.siege.works.towers.append(catapult)
	for i in 3:
		feedback.update(world, selection, ticker, camera, 0.016)
		await frames(1)
	assert_eq(draws[0], 3, "a catapult's arm moves on every frame")
	catapult.hp = 0
	for i in 3:
		feedback.update(world, selection, ticker, camera, 0.016)
		await frames(1)
	assert_eq(draws[0], 4, "its ruin clears the layer once")
	feedback.queue_free()
	art.queue_free()
	camera.queue_free()
	await frames(1)
