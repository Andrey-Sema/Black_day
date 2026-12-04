extends TestCase
## Soldiers move without twitching: no stepping back and forth, no surging pace, no walk/stand
## flicker (MotionProbe). The old movement rules failed every threshold here: the march
## reversed 0.8% of its steps (jerk 0.007), the skirmish 22% with 59 walk/stand flips and 23
## stop-and-go stutters per soldier a minute.

## See test_waiting_attackers_line_up_instead_of_shoving.
## Before the fix this assault had 911 such ticks, after it none.
const STACKED_LIMIT: int = 50


func test_a_marching_column_moves_evenly() -> void:
	var world := _march()
	var probe := MotionProbe.new()
	while world.tick < SimWorld.TICK_RATE * 24:
		world.step()
		probe.observe(world)
	assert_true(probe.moving_ticks > 2000, "the squads marched: %d" % probe.moving_ticks)
	assert_true(probe.reversal_rate() < 0.004, probe.summary())
	# 0.17.0: squads of 7-8 (archers eight abreast) jostle more on the march: 0.002 -> 0.007.
	assert_true(probe.speed_jerk() < 0.009, probe.summary())
	assert_true(probe.stop_go_per_minute() < 2.0, probe.summary())
	assert_empty(world.validate())


func test_a_packed_skirmish_does_not_shimmer() -> void:
	var world := _skirmish()
	var probe := MotionProbe.new()
	while world.tick < SimWorld.TICK_RATE * 30 and world.get_winner() == SimWorld.NO_WINNER:
		world.step()
		probe.observe(world)
	assert_true(probe.moving_ticks > 1000, "the squads fought: %d" % probe.moving_ticks)
	assert_true(probe.reversal_rate() < 0.10, probe.summary())
	assert_true(probe.gait_flips_per_minute() < 20.0, probe.summary())
	assert_true(probe.stop_go_per_minute() < 12.0, probe.summary())
	assert_empty(world.validate())


func test_a_squad_wheels_at_a_bounded_rate_and_finishes_the_turn() -> void:
	var world := SimWorld.new(GameDB.load_default(SimWorld.TICK_RATE), 3, BattleSetup.FIELD)
	var squad := world.spawn_squad(&"pikeman", 0, Vector2(800, 300), Vector2.RIGHT)
	world.queue_command(FormLineCommand.create(1, [squad.id], Vector2(800, 400), Vector2(800, 200)))
	var before := squad.facing
	for tick in SimWorld.TICK_RATE * 2:
		world.step()
		assert_true(absf(before.angle_to(squad.facing)) <= SquadAI.MAX_TURN + 0.0001)
		before = squad.facing
	assert_true(squad.facing.is_equal_approx(Vector2.LEFT), "turned: %s" % squad.facing)
	assert_empty(world.validate())


static func _march() -> SimWorld:
	var world := SimWorld.new(GameDB.load_default(SimWorld.TICK_RATE), 5, BattleSetup.FIELD)
	var ids := PackedInt32Array()
	for i in 3:
		var kind: StringName = [&"pikeman", &"swordsman", &"archer"][i]
		ids.append(world.spawn_squad(kind, 0, Vector2(300, 180 + 110 * i), Vector2.RIGHT).id)
	world.queue_command(MoveCommand.create(1, ids, Vector2(2200, 300)))
	world.queue_command(
		MoveCommand.create(
			SimWorld.TICK_RATE * 14, ids, Vector2(900, 260), FormationPlan.Arrangement.COLUMN
		)
	)
	return world


## Three holding squads stand shoulder to shoulder; two enemy squads charge into them.
static func _skirmish() -> SimWorld:
	var world := SimWorld.new(GameDB.load_default(SimWorld.TICK_RATE), 7, BattleSetup.FIELD)
	world.set_team_advance(0, 0.0)
	world.set_team_advance(1, -1.0)
	world.spawn_squad(&"pikeman", 0, Vector2(900, 250), Vector2.RIGHT)
	world.spawn_squad(&"swordsman", 0, Vector2(905, 320), Vector2.RIGHT)
	world.spawn_squad(&"archer", 0, Vector2(860, 390), Vector2.RIGHT)
	world.spawn_squad(&"militia", 1, Vector2(1250, 280), Vector2.LEFT)
	world.spawn_squad(&"halberdier", 1, Vector2(1260, 360), Vector2.LEFT)
	return world


func test_a_squad_keeps_its_enemy_until_another_is_clearly_nearer() -> void:
	var world := SimWorld.new(GameDB.load_default(SimWorld.TICK_RATE), 9, BattleSetup.FIELD)
	var squad := world.spawn_squad(&"swordsman", 0, Vector2(500, 300), Vector2.RIGHT)
	var first := world.spawn_squad(&"militia", 1, Vector2(800, 300), Vector2.LEFT)
	var second := world.spawn_squad(&"militia", 1, Vector2(500, 590), Vector2.LEFT)
	squad.retarget_phase = 0
	squad.target_squad_id = first.id
	assert_eq(SquadAI._target_squad(world, squad, false), first, "300 vs 290: keep the first")
	second.anchor = Vector2(500, 540)
	assert_eq(SquadAI._target_squad(world, squad, false), second, "300 vs 240: switch")


## Smoothing the wait for stragglers must not freeze shooters falling back while they reload:
## easing the pace down to zero cost frost mages this duel (and 12 more in the matrix).
func test_kiting_mages_still_outrun_swordsmen() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := BattleSetup.open_field(
		db,
		1,
		BattleSetup.army_for_gold(db, &"frost_mage", 420),
		BattleSetup.army_for_gold(db, &"swordsman", 420),
		310.0
	)
	while world.get_winner() == SimWorld.NO_WINNER and world.tick < SimWorld.TICK_RATE * 55:
		world.step()
	assert_eq(world.get_winner(), 0)


func test_armies_that_passed_each_other_turn_back() -> void:
	var world := SimWorld.new(GameDB.load_default(SimWorld.TICK_RATE), 4, BattleSetup.FIELD)
	world.set_team_advance(0, 1.0)
	world.set_team_advance(1, -1.0)
	var ours := world.spawn_squad(&"militia", 0, Vector2(2400, 400), Vector2.RIGHT)
	var theirs := world.spawn_squad(&"militia", 1, Vector2(700, 420), Vector2.LEFT)
	var start := ours.anchor.distance_to(theirs.anchor)
	for i in SimWorld.TICK_RATE * 23:  # 16 s before the enemy marched 30% slower (0.20.0)
		world.step()
	assert_true(
		ours.anchor.distance_to(theirs.anchor) < start * 0.5,
		"they march back at each other instead of off the field"
	)
	assert_empty(world.validate())


## Sprites used to follow the squad's front only: wounded men leaving the line, fugitives and
## squads shuffling back into their slots were drawn walking backwards (SoldierFacing).
func test_a_soldier_is_drawn_facing_the_way_it_walks() -> void:
	var world := SimWorld.new(GameDB.load_default(SimWorld.TICK_RATE), 2, BattleSetup.FIELD)
	var squad := world.spawn_squad(&"swordsman", 0, Vector2(800, 300), Vector2.RIGHT)
	var unit := squad.members[0]
	assert_eq(SoldierFacing.wanted(world, unit, squad), 1, "standing: the squad's front")
	unit.velocity = Vector2(-unit.def.speed, 0.0)
	assert_eq(SoldierFacing.wanted(world, unit, squad), -1, "walking left: faces left")
	unit.velocity = Vector2(-unit.def.speed * 0.2, unit.def.speed)
	assert_eq(SoldierFacing.wanted(world, unit, squad), 0, "a nudge while walking down: keeps")
	# 0.18.0: falling back at a slant away from the squad's front used to fall back to the
	# front itself, and the soldier walked backwards (a player: "the enemy moonwalks away").
	unit.velocity = Vector2(-unit.def.speed * 0.35, unit.def.speed * 0.6)
	assert_eq(SoldierFacing.wanted(world, unit, squad), -1, "falling back at a slant: turns")
	unit.velocity = Vector2(-unit.def.speed * 0.3, 0.0)
	assert_eq(SoldierFacing.wanted(world, unit, squad), 1, "a shuffle in place: the front")
	var state := SoldierFacing.start(1)
	for tick in SoldierFacing.TURN_TICKS - 1:
		state = SoldierFacing.next(state, -1)
		assert_eq(SoldierFacing.side(state), 1, "a short push does not mirror the sprite")
	state = SoldierFacing.next(state, 0)
	state = SoldierFacing.next(state, -1)
	assert_eq(SoldierFacing.side(state), -1, "a sustained walk turns it round")
	state = SoldierFacing.next(state, 1)
	assert_eq(SoldierFacing.side(state), -1, "and the way back needs as long")


## Attackers waiting for a way onto the wall were sent to one spot: the later squad stood inside
## the first, was shoved out at three times walking pace and danced there for minutes. Counts
## the ticks two holding attacker squads stand on top of each other (front ranks within one
## soldier of each other on the same line).
func test_waiting_attackers_line_up_instead_of_shoving() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := BattleSetup.from_replay(
		db, BattleSetup.commander_replay(1, AssaultDirector.Difficulty.VETERAN, 0)
	)
	var probe := MotionProbe.new()
	var stacked := 0
	while world.tick < SimWorld.TICK_RATE * 100 and world.get_winner() == SimWorld.NO_WINNER:
		world.step()
		probe.observe(world)
		stacked += _stacked_holders(world)
	assert_true(
		stacked < STACKED_LIMIT, "holding attacker squads on top of each other: %d" % stacked
	)
	assert_true(probe.backstep_rate() < 0.05, probe.summary())
	assert_empty(world.validate())


func test_a_facing_turned_tick_after_tick_stays_unit_length() -> void:
	# siege_sweep seed 17 (0.20.0): a sapper squad wheeling for minutes drifted off unit
	# length and validate() flagged it.
	var facing := Vector2(0.6, 0.8)
	var worst := 0.0
	for i in 20000:
		var wanted := (
			Vector2(-facing.y, facing.x) if i % 400 < 200 else Vector2(facing.y, -facing.x)
		)
		facing = SquadAI.turned(facing, wanted)
		worst = maxf(worst, absf(facing.length() - 1.0))
	assert_true(worst < 1e-6, "drift %f" % worst)


static func _stacked_holders(world: SimWorld) -> int:
	var holders: Array[SimSquad] = []
	for squad in world.squads:
		var idle := squad.anchor.distance_squared_to(squad.prev_anchor) < 0.01
		if squad.team == 1 and squad.mode == SimSquad.Mode.HOLD and idle and squad.is_alive():
			if not squad.routed and squad.wall_section < 0:
				holders.append(squad)
	var count := 0
	for a in holders.size():
		for b in range(a + 1, holders.size()):
			var gap := holders[a].anchor - holders[b].anchor
			if absf(gap.x) < holders[a].def.radius * 2.0 and absf(gap.y) < holders[a].width() * 0.5:
				count += 1
	return count
