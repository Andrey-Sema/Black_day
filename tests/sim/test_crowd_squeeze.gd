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
	for tick in 1400:
		world.step()
		squeezed = squeezed or medics.squeezing
	assert_true(squeezed, "the medics squeezed through")
	# Past the last rank; the slow march of 0.41.0 lets the order end short of the goal here.
	assert_true(_rearmost(medics) > 650.0, "every medic is through: %.0f" % _rearmost(medics))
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
	assert_false(CrowdSqueeze.held_up(world, squad), "far, but nothing holds him back")
	straggler.shoved = Vector2(-0.5, 0.2)  # the bodies before him push him back
	assert_true(CrowdSqueeze.held_up(world, squad))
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


func test_a_squeeze_is_short_and_followed_by_a_rest() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 13, BattleSetup.FIELD)
	var squad := world.spawn_squad(&"swordsman", 0, Vector2(400.0, 320.0), Vector2.RIGHT)
	var straggler := squad.members[0]
	var step := CrowdSqueeze.CHECK_TICKS
	world.tick = step - squad.id % step
	var started := -1
	var ended := -1
	var again := -1
	for check in 60:
		# Stuck for good: far from his slot and shoved back on every check.
		straggler.pos = squad.slot_position(straggler.slot_index) + Vector2(-90.0, 0.0)
		straggler.shoved = Vector2(-0.5, 0.0)
		CrowdSqueeze.update(world, squad)
		if squad.squeezing and started < 0:
			started = world.tick
		elif not squad.squeezing and started >= 0 and ended < 0:
			ended = world.tick
		elif squad.squeezing and ended >= 0 and again < 0:
			again = world.tick
		world.tick += step
	assert_true(started >= 0 and ended >= 0 and again >= 0)
	assert_eq(ended - started, CrowdSqueeze.SQUEEZE_TICKS, "the squeeze runs out")
	assert_true(again - ended >= CrowdSqueeze.REST_TICKS, "then the squad rests")


func test_a_crowd_held_by_the_wall_does_not_squeeze() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 29, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, world.bounds)
	var wall := world.siege.fortress
	var squad := world.spawn_squad(&"swordsman", 1, Vector2(wall.x + 140.0, 480.0), Vector2.LEFT)
	var straggler := squad.members[0]
	var slot := squad.slot_position(straggler.slot_index)
	# His slot lies past the wall (the anchor ran ahead through a shut gate).
	straggler.pos = Vector2(wall.x + wall.half_width + 20.0, slot.y)
	squad.anchor = Vector2(wall.x - 140.0, 480.0)
	slot = squad.slot_position(straggler.slot_index)
	straggler.shoved = (straggler.pos - slot).normalized()
	assert_true(wall.side(straggler.pos) != wall.side(slot))
	assert_false(CrowdSqueeze.held_up(world, squad))


## Two men side by side in an open gateway held each other there for good: the wall lay
## between them and their slots, so nobody took them for held up (0.41.0).
func test_two_men_shoulder_to_shoulder_in_a_gateway_get_through() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 182, BattleSetup.FIELD)
	world.attacker_controlled = true
	world.army_balance = true
	world.siege = SiegeBattle.new(db.siege, world.bounds)
	world.siege.assault_end = 6000
	world.spawn_squad(&"militia", 0, Vector2(320, 65), Vector2.RIGHT, 1)
	var squad := world.spawn_squad(&"swordsman", 1, Vector2(1430, 320), Vector2.LEFT, 6)
	var gate := world.siege.fortress.gate_index
	world.queue_command(SiegeCommand.create(1, SiegeCommand.Action.OPEN_GATE, gate))
	world.queue_command(MoveCommand.create(2, PackedInt32Array([squad.id]), Vector2(700, 320)))
	for tick in 1400:
		world.step()
	for member in squad.members:
		assert_true(member.pos.x < world.siege.fortress.x, "left at the gate: %s" % member.pos)
