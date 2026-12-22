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
	world.siege.ring_turrets.flanks.clear()
	world.siege.ring_turrets.guards.clear()
	return towers[index]


func test_two_actual_archer_arrows_from_a_corner_and_a_gatehouse() -> void:
	# A great corner tower strikes harder and oftener than a small one of a gatehouse.
	for index: int in [0, 4]:
		var world := _live()
		var turret := _isolate(world, index)
		var point := turret.ground + turret.facing() * 132.0
		world.spawn_squad(&"militia", 1, world.clamp_to_field(point), Vector2.LEFT, 1)
		world.siege.ring_turrets.fire(world, world.siege)
		assert_eq(world.projectiles.active.size(), 2, "one two-arrow volley on turret %d" % index)
		var own := SideStats.def_for(world, db.get_unit(&"archer"), 0)
		var archer := RingTurrets.shooter(db.siege, own, index == 0)
		assert_eq(archer.damage > own.damage, index == 0)
		assert_eq(archer.attack_interval_ticks < own.attack_interval_ticks, index == 0)
		assert_eq(turret.profile.period, archer.attack_interval_ticks)
		assert_near(turret.profile.reach, archer.attack_range)
		if world.projectiles.active.size() == 2:
			for arrow in world.projectiles.active:
				assert_eq(arrow.shooter_def.id, &"archer")
				assert_eq(arrow.shooter_def.damage, archer.damage)
				assert_true(arrow.origin_height > world.siege.fortress.height)
				assert_false(world.siege.fortress.courtyard_bounds().has_point(arrow.target))
			assert_true(world.projectiles.active[0].origin != world.projectiles.active[1].origin)
		world.tick += archer.attack_interval_ticks - 1
		world.siege.ring_turrets.fire(world, world.siege)
		assert_eq(world.projectiles.active.size(), 2, "no second volley before archer reload")


func test_every_drawn_tower_shoots_while_its_wall_stands() -> void:
	for id in range(1, 8):
		var siege := SiegeBattle.new(db.siege, db.siege.march_field(true, true))
		siege.fortress.reshape(db.siege, id)
		RingTurrets.install(siege, id)
		var world := SimWorld.new(db, 3, db.siege.march_field(true, true))
		world.siege = siege
		var turrets := siege.ring_turrets
		assert_eq(turrets.flanks.size(), db.siege.castle(id).towers.size())
		assert_true(turrets.flanks.size() >= 7, "castle %d has towers along its walls" % id)
		for turret in turrets.towers:
			siege.works.damage_tower(turret, turret.hp)
		for flank in turrets.flanks:
			var wall := siege.fortress.segment(flank.section)
			var foe := world.spawn_squad(
				&"militia", 1, flank.ground + flank.facing() * 150.0, Vector2.LEFT, 1
			)
			var before := world.projectiles.active.size()
			world.tick += 100
			world.grid.move(foe.members[0])
			var hp := wall.hp
			wall.hp = 0
			turrets._fire_flank(world, siege, flank)
			assert_eq(world.projectiles.active.size(), before, "a fallen wall is silent")
			wall.hp = hp
			turrets._fire_flank(world, siege, flank)
			assert_eq(
				world.projectiles.active.size(), before + 2, "castle %d %s" % [id, flank.ground]
			)


func test_the_towers_of_the_court_shoot_at_those_inside_while_a_wall_holds_them() -> void:
	var world := _live()  # the twin crown has a citadel of its own
	var siege := world.siege
	var turrets := siege.ring_turrets
	assert_true(turrets.guards.size() >= 8)
	turrets.flanks.clear()
	for tower in turrets.towers:
		siege.works.damage_tower(tower, tower.hp)
	var guard := turrets.guards[0]
	assert_true(siege.fortress.courtyard_bounds().has_point(guard.at))
	turrets.guards.assign([guard])
	var foe := world.spawn_squad(&"militia", 1, guard.at + Vector2(-70, -40), Vector2.LEFT, 1)
	turrets.fire(world, siege)
	assert_eq(world.projectiles.active.size(), RingTurrets.SHOTS)
	world.projectiles.active.clear()
	guard.ready_at = 0
	foe.members[0].pos = Vector2(siege.fortress.x + 60.0, guard.at.y)
	world.grid.move(foe.members[0])
	turrets.fire(world, siege)
	assert_eq(world.projectiles.active.size(), 0, "those outside are the outer towers' work")
	foe.members[0].pos = guard.at + Vector2(-70, -40)
	world.grid.move(foe.members[0])
	siege.works.walls.clear()
	guard.ready_at = 0
	turrets.fire(world, siege)
	assert_eq(world.projectiles.active.size(), 0, "it falls with the walls it holds")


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


func test_campaign_repairs_turrets_from_zero_with_wall_price_and_no_gate_changes() -> void:
	var state := StoryProfile.new().prepare(db, db.story.start)
	var siege := CampaignFort.saved_battle(db, state.fort)
	CampaignFort.restore(siege, state.fort)
	var corner := siege.ring_turrets.towers[0]
	var gatehouse := siege.ring_turrets.towers[4]
	var gate := siege.fortress.segment(gatehouse.section)
	gate.hp = 0
	state.gate_broken = true
	siege.works.damage_tower(corner, corner.hp)
	siege.works.damage_tower(gatehouse, gatehouse.hp)
	CampaignFort.store(state, siege)
	var before := state.gold
	var price := CampaignTowerRepair.field_wall_price(state)
	var action := SiegeCommand.Action.REPAIR_RING_TURRET
	for site: int in [corner.site, gatehouse.site]:
		assert_eq(CampaignFort.change(state, db, action, site, &""), "")
	assert_eq(state.gold, before - 2 * price)
	assert_true(state.gate_broken)
	var saved := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(saved != null)
	if saved == null:
		return
	CampaignFort.restore(siege, saved.fort)
	for site: int in [corner.site, gatehouse.site]:
		var turret := siege.ring_turrets.by_site(site)
		assert_eq(turret.hp, CampaignFort.repair_amount(saved))
		assert_true(siege.works.solids().has(siege.works.tower_rect(turret)))
	gate = siege.fortress.segment(gatehouse.section)
	assert_eq(gate.hp, 0)
	assert_eq(gate.gate_state(), SiegeSegment.GateState.BROKEN)
	assert_true(gate.passable())
	assert_true(CampaignBattle.begin(saved, false))
	var replay := CampaignBattle.scenario(saved, db)
	var replayed := BattleSetup.from_replay(db, Replay.from_json(replay.to_json()))
	assert_eq(
		replayed.siege.ring_turrets.by_site(corner.site).hp, CampaignFort.repair_amount(saved)
	)


func test_ruined_turret_popup_uses_exact_site_and_disables_unaffordable_action() -> void:
	var state := StoryProfile.new().prepare(db, db.story.start)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var siege := world.siege
	var turret := siege.ring_turrets.towers[0]
	var gatehouse := siege.ring_turrets.towers[4]
	var gate := siege.fortress.segment(gatehouse.section)
	assert_eq(
		CastleDress.pick_turret(siege, BattleSpace.project(siege.fortress.center(gate), 30.0)),
		null,
		"the gate entrance stays available to the gate controls"
	)
	assert_eq(
		CastleDress.pick_turret(siege, BattleSpace.project(gatehouse.ground, 77.0)), gatehouse
	)
	for row in siege.ring_turrets.plan:
		var body := CastleArt.of(siege.fortress).tower_area(siege.fortress, row)
		assert_eq(
			CastleDress.pick_turret(siege, body.position + Vector2(body.size.x * 0.5, 12.0)),
			siege.ring_turrets.towers[row.phase],
			"every tower answers a click on its own head"
		)
	siege.works.damage_tower(turret, turret.hp)
	var popup := TowerPopup.new()
	var offers: Array[SiegeCommand] = []
	popup.work_requested.connect(func(command: SiegeCommand) -> void: offers.append(command))
	assert_true(popup.try_open(world, BattleSpace.project(turret.ground), 0.0))
	popup.refresh(world, state, Transform2D.IDENTITY)
	assert_true("0/" in popup._condition.text)
	assert_true(str(CampaignTowerRepair.field_wall_price(state)) in popup._repair.text)
	assert_false(popup._repair.disabled)
	assert_false(popup._power.visible or popup._range.visible or popup._demolish.visible)
	popup._repair.pressed.emit()
	assert_eq(offers.size(), 1)
	if offers.size() == 1:
		assert_eq(offers[0].operation, SiegeCommand.Action.REPAIR_RING_TURRET)
		assert_eq(offers[0].target, turret.site)
	state.pay("fort", state.gold)
	popup.refresh(world, state, Transform2D.IDENTITY)
	assert_true(popup._repair.disabled)
	assert_false(popup._repair.tooltip_text.is_empty())
	popup._repair.pressed.emit()
	assert_eq(offers.size(), 1)
	popup.free()
	var before := state.fort.duplicate(true)
	assert_true(
		not (
			CampaignFort
			. change(state, db, SiegeCommand.Action.REPAIR_RING_TURRET, turret.site, &"")
			. is_empty()
		)
	)
	assert_eq(state.gold, 0)
	assert_eq(state.fort, before)


func test_endless_turret_repair_replays_checks_site_and_never_charges_at_full_health() -> void:
	var world := BattleSetup.from_replay(db, BattleSetup.endless_replay(731, 0, 0))
	var camp := world.commander.camp
	var siege := world.siege
	assert_true(siege.ring_turrets != null)
	if siege.ring_turrets == null:
		return
	camp.stage = EndlessCamp.Stage.TRUCE
	var turret := siege.ring_turrets.towers[4]
	var gate := siege.fortress.segment(turret.section)
	gate.leaves_open = true
	gate.grate_raised = true
	var gate_hp := gate.hp
	siege.works.damage_tower(turret, turret.hp)
	var command := SiegeCommand.create(1, SiegeCommand.Action.REPAIR_RING_TURRET, turret.site)
	command = SimCommand.from_dict(command.to_dict()) as SiegeCommand
	assert_eq(command.target, turret.site)
	var gold := camp.gold
	var blocker := world.spawn_squad(&"militia", 0, turret.ground, Vector2.RIGHT, 1)
	assert_eq(command.validate(world), "The site is occupied.")
	command.apply(world)
	assert_eq(camp.gold, gold)
	assert_eq(turret.hp, 0)
	blocker.members[0].state = SimUnit.State.FLED
	assert_eq(command.validate(world), "")
	command.apply(world)
	assert_eq(turret.hp, camp.economy.repair_amount)
	assert_eq(gate.gate_state(), SiegeSegment.GateState.OPEN)
	assert_eq(gate.hp, gate_hp)
	assert_eq(camp.gold, gold - camp.wall_repair_price())
	assert_true(siege.works.solids().has(siege.works.tower_rect(turret)))
	turret.hp = turret.max_hp(siege.catalog)
	assert_eq(command.validate(world), "This section is already repaired.")
	command.apply(world)
	assert_eq(camp.gold, gold - camp.wall_repair_price())


func test_campaign_batch_repair_rebuilds_both_turrets_without_recharging_full_ones() -> void:
	var state := StoryProfile.new().prepare(db, db.story.start)
	var siege := CampaignFort.saved_battle(db, state.fort)
	CampaignFort.restore(siege, state.fort)
	for index: int in [0, 4]:
		var turret := siege.ring_turrets.towers[index]
		siege.works.damage_tower(turret, turret.hp)
	CampaignFort.store(state, siege)
	var gold := state.gold
	var price := CampaignTowerRepair.field_wall_price(state)
	var amount := CampaignFort.repair_amount(state)
	var count := 0
	for index: int in [0, 4]:
		var turret := siege.ring_turrets.towers[index]
		count += ceili(float(turret.profile.hp - turret.hp) / float(amount))
	assert_false(CampaignTowerRepair.all_walls(state, db).is_empty())
	assert_eq(state.gold, gold - price * count)
	CampaignFort.restore(siege, state.fort)
	for index: int in [0, 4]:
		assert_true(siege.ring_turrets.stands(index))
		assert_eq(siege.ring_turrets.towers[index].hp, siege.ring_turrets.towers[index].profile.hp)
	assert_eq(CampaignTowerRepair.all_walls(state, db), "Nothing needs repair.")
	assert_eq(state.gold, gold - price * count)
