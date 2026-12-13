extends TestCase
## Original fort towers share the authored atlas anchors. These tests use the replay loader
## and actual projectile / siege-impact paths, not a substitute for the fixed-tick game.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func _live() -> SimWorld:
	var state := StoryProfile.new().prepare(db, db.story.start)
	assert_true(CampaignBattle.begin(state, false))
	return BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))


func _isolate(world: SimWorld, index: int) -> SiegeTower:
	var works := world.siege.works
	var towers := world.siege.ring_turrets.towers
	for i in towers.size():
		if i != index:
			works.damage_tower(towers[i], towers[i].hp)
	return towers[index]


func test_two_actual_archer_arrows_from_a_corner_and_a_gatehouse() -> void:
	var archer := db.get_unit(&"archer")
	for index: int in [0, 4]:
		var world := _live()
		var turret := _isolate(world, index)
		var point := turret.ground + turret.facing() * 132.0
		world.spawn_squad(&"militia", 1, world.clamp_to_field(point), Vector2.LEFT, 1)
		world.siege.ring_turrets.fire(world, world.siege)
		assert_eq(world.projectiles.active.size(), 2, "one two-arrow volley on turret %d" % index)
		assert_eq(turret.profile.period, archer.attack_interval_ticks)
		assert_near(turret.profile.reach, archer.attack_range)
		if world.projectiles.active.size() == 2:
			for arrow in world.projectiles.active:
				assert_eq(arrow.shooter_def.id, &"archer")
				assert_eq(arrow.shooter_def.damage, SideStats.def_for(world, archer, 0).damage)
				assert_true(arrow.origin_height > world.siege.fortress.height)
				assert_false(world.siege.fortress.courtyard_bounds().has_point(arrow.target))
			assert_true(world.projectiles.active[0].origin != world.projectiles.active[1].origin)
		world.tick += archer.attack_interval_ticks - 1
		world.siege.ring_turrets.fire(world, world.siege)
		assert_eq(world.projectiles.active.size(), 2, "no second volley before archer reload")


func test_lateral_fire_is_legal_courtyard_and_backward_fire_are_not() -> void:
	var world := _live()
	var siege := world.siege
	var turf := _isolate(world, siege.ring_turrets.towers.size() - 1)
	var court := siege.fortress.courtyard_bounds()
	assert_true(turf.covers(turf.ground, turf.ground + Vector2(0, 90)))
	assert_true(turf.covers(turf.ground, turf.ground - Vector2(0, 90)))
	assert_false(turf.covers(turf.ground, court.get_center()))
	var inward := world.spawn_squad(&"militia", 1, turf.ground + Vector2(100, 0), Vector2.LEFT, 1)
	siege.ring_turrets.fire(world, siege)
	assert_eq(world.projectiles.active.size(), 0)
	inward.members[0].pos = turf.ground + Vector2(0, 100)
	world.grid.move(inward.members[0])
	world.tick += SquadAI.RETARGET_PERIOD
	siege.ring_turrets.fire(world, siege)
	assert_eq(world.projectiles.active.size(), 2, "a lateral shot along the outside of the curtain")


func test_engines_bring_down_the_turret_not_its_curtain_and_health_carries() -> void:
	var world := _live()
	var siege := world.siege
	var index := siege.ring_turrets.towers.size() - 1
	var turret := _isolate(world, index)
	var wall := siege.fortress.segment(turret.section)
	var starting_wall := wall.hp
	assert_eq(EngineAim.tower_at(siege, turret.site), turret)
	assert_true(turret.hp > 0 and turret.ring_turret)
	assert_true(siege.works.solids().has(siege.works.tower_rect(turret)))
	var engine := SiegeMachine.new(
		1, db.siege.machines[&"catapult"], turret.section, turret.ground + Vector2(-180, 0)
	)
	assert_eq(EngineAim.choose(siege, engine), turret)
	var shot := SiegeShot.new(SiegeShot.Target.TOWER, 1, engine.pos, turret.ground, 0, 1, turret.hp)
	shot.target_id = turret.site
	shot.section = wall.index
	SiegeWarfare._hit_structure(world, siege, shot)
	assert_eq(turret.hp, 0)
	assert_eq(wall.hp, starting_wall)
	assert_false(siege.works.solids().has(siege.works.tower_rect(turret)))
	assert_false(siege.ring_turrets.stands(index), "the renderer uses the same health state")
	SiegeWarfare._hit_structure(world, siege, shot)
	assert_eq(wall.hp, starting_wall, "a second projectile hits the ruins, not the wall")
	var snapshot := CampaignFort.snapshot(siege)
	var restored := CampaignFort.saved_battle(db, snapshot)
	CampaignFort.restore(restored, snapshot)
	assert_false(restored.ring_turrets.stands(index), "does not magically reappear at dawn")
	assert_eq(restored.fortress.segment(wall.index).hp, starting_wall)


func test_replay_marker_keeps_the_legacy_corner_implementation() -> void:
	var replay := BattleSetup.commander_replay(532, 0, 0)
	var second := Replay.from_json(replay.to_json())
	var world := BattleSetup.from_replay(db, replay)
	var twin := BattleSetup.from_replay(db, second)
	for tick in 120:
		world.step()
		twin.step()
	assert_eq(SiegeAudit.checksum(world), SiegeAudit.checksum(twin))
	assert_true(world.siege.ring_turrets != null)
	second.setup.erase(BattleSetup.CASTLE_BALANCE)
	var classic := BattleSetup.from_replay(db, second)
	classic.siege.step(classic)
	assert_eq(classic.siege.ring_turrets, null)
	assert_eq(classic.siege.corners.archers, 3)


func test_wall_platform_and_old_overlapping_works_are_compatible() -> void:
	var world := _live()
	var siege := world.siege
	var original := _isolate(world, 4)
	var original_hp := original.hp
	var platform := original.section - 2
	var site := WallTowerWorks.platform_site(siege.fortress, platform)
	assert_true(site >= 0)
	siege.build_tower(platform, &"arrow", site)
	assert_true(siege.towers.has(site), "old wall platforms remain buildable")
	var legacy := SiegeTower.new(-1, db.siege.towers[&"arrow"], -1)
	legacy.set_ground(original.ground, siege.fortress)
	siege.works.towers.append(legacy)
	RingTurrets.refresh_overlap(siege)
	assert_false(siege.ring_turrets.stands(4))
	assert_false(EngineAim.standing(siege, original))
	assert_eq(original.hp, original_hp)
	siege.works.towers.erase(legacy)
	RingTurrets.refresh_overlap(siege)
	assert_true(siege.ring_turrets.stands(4))
	assert_eq(original.hp, original_hp)


func test_gate_can_open_and_be_breached_independently_of_its_turret() -> void:
	var world := _live()
	var siege := world.siege
	var fortress := siege.fortress
	assert_true(siege.ring_turrets.gatehouses.size() >= 4)
	for gate in fortress.gates:
		var turret: SiegeTower = siege.ring_turrets.gatehouses.get(gate.index)
		var health := turret.hp
		siege.set_gate(world, SiegeCommand.Action.OPEN_GATE, gate.index)
		siege.set_gate(world, SiegeCommand.Action.RAISE_GRATE, gate.index)
		assert_true(gate.passable())
		var center := fortress.center(gate)
		var normal := fortress.outward(gate)
		var before := center + normal * 180.0
		for step in 36:
			var point := before - normal * 10.0
			assert_true(siege.works.step(before, point, 12.0).is_equal_approx(point))
			before = point
		siege.damage_wall(world, gate, gate.hp)
		assert_eq(turret.hp, health, "a broken gate does not destroy the narrow turret")
		assert_true(gate.passable())


func test_troop_route_can_skirt_an_intact_turret_and_enter_on_both_fronts() -> void:
	for west: bool in [false, true]:
		var world := _live()
		var siege := world.siege
		var wall := siege.fortress
		var gate: SiegeSegment
		for candidate in wall.gates:
			if wall.west_section(candidate.index) == west:
				gate = candidate
				break
		assert_true(gate != null, "the story has both fronts")
		if gate == null:
			continue
		var tower: SiegeTower = siege.ring_turrets.gatehouses[gate.index]
		var hp := tower.hp
		siege.set_gate(world, SiegeCommand.Action.OPEN_GATE, gate.index)
		siege.set_gate(world, SiegeCommand.Action.RAISE_GRATE, gate.index)
		assert_true(gate.passable(), "only the selected gate opens")
		var outward := wall.outward(gate)
		var origin := tower.ground + outward * 105.0
		var goal := tower.ground - outward * 233.0
		var squad := world.spawn_squad(&"pikeman", 1, origin, -outward)
		squad.assault_lane = gate.index
		var solid := siege.works.tower_rect(tower).grow(squad.def.radius)
		assert_true(FieldWorks._entry(solid, origin, goal) >= 0.0, "a straight route would hit it")
		for step in 220:
			var waypoint := siege.anchor_goal(squad, goal)
			var desired := squad.anchor.move_toward(waypoint, 3.0)
			squad.anchor = siege.anchor_step(squad, desired)
			assert_false(solid.has_point(squad.anchor), "cannot march through the turret")
			if wall.courtyard_bounds().has_point(squad.anchor):
				break
		assert_true(wall.courtyard_bounds().has_point(squad.anchor), "detour through the gate")
		assert_eq(tower.hp, hp, "opening a passage never removes turret collision")
