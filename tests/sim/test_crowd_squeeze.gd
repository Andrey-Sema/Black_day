extends TestCase
## A squad whose way runs through a friendly crowd it cannot walk round squeezes through it
## (CrowdSqueeze), but never through an enemy's line (playtest 0.26.0: medics stuck behind a
## pike column for a minute).


func _wall_of_pikes(world: SimWorld) -> Array[SimSquad]:
	var wall: Array[SimSquad] = []
	for x: int in [535, 565, 595]:
		for y: int in [160, 240, 320, 400, 480]:
			var pikes := world.spawn_squad(&"pikeman", 0, Vector2(x, y), Vector2.RIGHT)
			pikes.stance = SimSquad.Stance.HOLD_GROUND
			wall.append(pikes)
	return wall


func _rearmost(squad: SimSquad) -> float:
	var x := INF
	for member in squad.members:
		x = minf(x, member.pos.x)
	return x


func test_medics_get_through_a_pike_wall_too_long_to_walk_round() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 13, BattleSetup.FIELD)
	var medics := world.spawn_squad(&"medic", 0, Vector2(460.0, 320.0), Vector2.RIGHT)
	var wall := _wall_of_pikes(world)
	var anchors: Array[Vector2] = []
	for pikes in wall:
		anchors.append(pikes.anchor)
	var goal := Vector2(715.0, 320.0)
	world.queue_command(MoveCommand.create(1, PackedInt32Array([medics.id]), goal))
	var squeezed := false
	for tick in 600:
		world.step()
		squeezed = squeezed or medics.squeezing
	assert_true(squeezed, "the medics squeezed through")
	assert_true(_rearmost(medics) > 680.0, "every medic is through: %.0f" % _rearmost(medics))
	assert_false(medics.squeezing, "gathered again, the squeeze is over")
	for i in wall.size():
		assert_eq(wall[i].anchor, anchors[i], "the pikes keep their places")
		assert_false(wall[i].squeezing)
	assert_empty(world.validate())


func test_nobody_squeezes_with_a_foe_at_hand() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 13, BattleSetup.FIELD)
	var medics := world.spawn_squad(&"medic", 0, Vector2(460.0, 320.0), Vector2.RIGHT)
	_wall_of_pikes(world)
	var foe := world.spawn_squad(&"militia", 1, Vector2(460.0, 120.0), Vector2.DOWN)
	foe.stance = SimSquad.Stance.HOLD_GROUND
	assert_true(CrowdSqueeze._foe_near(world, medics))
	medics.squeeze_ticks = CrowdSqueeze.JAM_TICKS
	world.tick = CrowdSqueeze.CHECK_TICKS - medics.id % CrowdSqueeze.CHECK_TICKS
	CrowdSqueeze.update(world, medics)
	assert_false(medics.squeezing)
	assert_eq(medics.squeeze_ticks, 0)


func test_a_squad_squeezes_only_after_being_held_up_for_a_while() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 13, BattleSetup.FIELD)
	var squad := world.spawn_squad(&"swordsman", 0, Vector2(400.0, 320.0), Vector2.RIGHT)
	var straggler := squad.members[0]
	straggler.pos = squad.slot_position(straggler.slot_index) + Vector2(-90.0, 0.0)
	assert_near(CrowdSqueeze.straggle(squad), 90.0, 0.01)
	var checks := CrowdSqueeze.JAM_TICKS / CrowdSqueeze.CHECK_TICKS
	world.tick = CrowdSqueeze.CHECK_TICKS - squad.id % CrowdSqueeze.CHECK_TICKS
	for i in checks - 1:
		CrowdSqueeze.update(world, squad)
		world.tick += CrowdSqueeze.CHECK_TICKS
	assert_false(squad.squeezing, "not yet")
	assert_false(Movement.slips(world, straggler))
	CrowdSqueeze.update(world, squad)
	assert_true(squad.squeezing)
	assert_true(Movement.slips(world, straggler), "his soldiers slip through the crowd")
	straggler.pos = squad.slot_position(straggler.slot_index)
	world.tick += CrowdSqueeze.CHECK_TICKS
	CrowdSqueeze.update(world, squad)
	assert_false(squad.squeezing, "back in his slot: the squeeze is over")
