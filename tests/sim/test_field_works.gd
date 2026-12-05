extends TestCase
## Walls, towers and traps built anywhere on the field (FieldWorks): placement and spacing,
## soldiers walking round them, attackers hacking through a closed line, the campaign keeping
## them between days and saves.

const ACTION := SiegeCommand.Action

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


## A siege that stays open: one squad on each side, far from the works under test.
func _world() -> SimWorld:
	var world := SimWorld.new(db, 41, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, BattleSetup.FIELD)
	world.spawn_squad(&"militia", 0, Vector2(150, 40), Vector2.RIGHT).stance = (
		SimSquad.Stance.HOLD_GROUND
	)
	world.spawn_squad(&"militia", 1, Vector2(3100, 600), Vector2.LEFT).stance = (
		SimSquad.Stance.HOLD_GROUND
	)
	return world


func _build(world: SimWorld, action: ACTION, kind: StringName, at: Vector2) -> void:
	var command := SiegeCommand.create(world.tick + 1, action, -1, PackedInt32Array(), kind)
	command.point = at
	assert_eq(command.validate(world), "")
	assert_true(world.queue_command(command))
	world.step()


func test_walls_towers_and_traps_go_where_the_player_clicks() -> void:
	var world := _world()
	var works := world.siege.works
	_build(world, ACTION.BUILD_WALL, SiegeCommand.WALL_ALONG, Vector2(700, 200))
	_build(world, ACTION.BUILD_TOWER, &"arrow", Vector2(600, 450))
	_build(world, ACTION.BUILD_TRAP, &"stakes", Vector2(1500, 300))
	assert_eq(works.walls.size(), 1)
	assert_eq(works.towers.size(), 1)
	assert_eq(works.traps.size(), 1)
	assert_eq(works.towers[0].point(world.siege.fortress), Vector2(600, 450), "off the wall")
	_build(world, ACTION.BUILD_WALL, SiegeCommand.WALL_ALONG, Vector2(702, 312))
	assert_eq(works.walls.size(), 2)
	assert_eq(works.walls[1].center, Vector2(700, 320), "a piece near an end joins it")
	assert_false(works.blocker(FieldWorks.TOWER, Vector2(610, 470)).is_empty(), "too close")
	var wall_x := world.siege.fortress.x
	assert_false(works.blocker(FieldWorks.TOWER, Vector2(wall_x - 40, 300)).is_empty())
	var copy := SimCommand.from_dict(_command(Vector2(10.5, 20.25)).to_dict()) as SiegeCommand
	assert_eq(copy.point, Vector2(10.5, 20.25), "the spot survives a replay")
	assert_empty(world.validate())


func test_soldiers_walk_round_a_field_wall() -> void:
	var world := _world()
	world.siege.works.build_wall(Vector2(700, 320), false)
	var squad := world.spawn_squad(&"militia", 0, Vector2(500, 320), Vector2.RIGHT)
	var goal := Vector2(900, 320)
	assert_true(world.queue_command(MoveCommand.create(1, PackedInt32Array([squad.id]), goal)))
	var area := world.siege.works.wall_rect(world.siege.works.walls[0])
	for i in SimWorld.TICK_RATE * 25:
		world.step()
		for unit in squad.members:
			assert_false(area.has_point(unit.pos), "nobody walks through the wall")
	assert_true(squad.anchor.distance_to(goal) < 60.0, "the squad got round it: %s" % squad.anchor)


func test_attackers_hack_through_a_closed_line() -> void:
	var world := _world()
	var works := world.siege.works
	for y: float in [60.0, 180.0, 300.0, 420.0, 540.0]:
		assert_true(works.build_wall(Vector2(1600, y), false) != null)
	var raiders := world.spawn_squad(&"swordsman", 1, Vector2(1800, 300), Vector2.LEFT)
	world.set_team_advance(1, -1.0)
	raiders.stance = SimSquad.Stance.AGGRESSIVE
	var health := 0
	for wall in works.walls:
		health += wall.hp
	for i in SimWorld.TICK_RATE * 45:
		world.step()
	var left := 0
	for wall in works.walls:
		left += wall.hp
	assert_true(left < health, "the attackers hack at the wall (%d of %d)" % [left, health])
	assert_true(works.walls.size() < 5, "and tear a piece down")
	assert_empty(world.validate())


func test_the_campaign_buys_and_keeps_field_works() -> void:
	var state := CampaignState.start(db, 9, 0, 0)
	var gold := state.gold
	var at := Vector2(500, 600)
	var notice := CampaignFort.change(
		state, db, ACTION.BUILD_WALL, -1, SiegeCommand.WALL_ACROSS, -1, at
	)
	assert_eq(notice, "")
	assert_eq(gold - state.gold, db.rules.economy.field_wall_cost)
	notice = CampaignFort.change(
		state, db, ACTION.BUILD_TOWER, -1, &"cannon", -1, Vector2(450, 800)
	)
	assert_eq(notice, "")
	var works: Dictionary = state.fort["works"]
	assert_eq((works["walls"] as Array).size(), 1)
	assert_eq((works["towers"] as Array).size(), 1)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_eq(world.siege.works.walls.size(), 1, "the battle stands on the bought works")
	assert_eq(world.siege.works.towers.size(), 1)
	var restored := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(restored != null, "the save keeps them")
	assert_eq(((restored.fort["works"] as Dictionary)["walls"] as Array).size(), 1)
	assert_empty(state.audit())
	var bad := CampaignFort.change(state, db, ACTION.BUILD_TOWER, -1, &"cannon", -1, at)
	assert_false(bad.is_empty(), "no tower on top of the wall: %s" % bad)


func _command(at: Vector2) -> SiegeCommand:
	var command := SiegeCommand.create(3, ACTION.BUILD_TOWER, -1, PackedInt32Array(), &"arrow")
	command.point = at
	return command


## 0.18.0 playtest: a field tower showed green over a pit in front of the wall and was built
## into it; and during the campaign's assault the outline was green though nothing could be
## built. The preview now asks the same questions as the order.
func test_the_preview_refuses_traps_and_the_assault_like_the_order() -> void:
	var world := _world()
	var siege := world.siege
	siege.build_trap(1, &"stakes")
	var pit := siege.traps[1].position
	assert_false(siege.works.blocker(FieldWorks.TOWER, pit).is_empty(), "not on a wall trap")
	assert_true(
		siege.works.blocker(FieldWorks.TOWER, pit + Vector2(400, 0)).is_empty(), "the field"
	)
	var state := CampaignState.start(db, 7, 1, 0)
	var permit := WorkPermit.refusal(state, db, siege, ACTION.BUILD_TOWER, &"arrow")
	assert_eq(permit, "", "the morning: build")
	state.pay("fort", state.gold)
	permit = WorkPermit.refusal(state, db, siege, ACTION.BUILD_TOWER, &"arrow")
	assert_true(permit.begins_with("This work costs"), permit)
	state.earn("loot", 5000)
	state.phase = CampaignState.Phase.ASSAULT
	permit = WorkPermit.refusal(state, db, siege, ACTION.BUILD_TOWER, &"arrow")
	assert_eq(permit, "Fortification work is available in the morning and at night.")


## 0.18.0 playtest: the ram rolled straight through the player's field walls. It goes round a
## wall piece, and batters a line that closes its way until a piece falls.
func test_a_ram_goes_round_field_walls_or_batters_them() -> void:
	var world := _world()
	var siege := world.siege
	var works := siege.works
	var gate := siege.fortress.segments[siege.fortress.gate_index]
	var line_x := siege.fortress.x + 260.0
	works.build_wall(Vector2(line_x, gate.center()), false)
	var ram := siege.add_machine(&"ram", gate.index, Vector2(line_x + 300.0, gate.center()))
	for tick in SimWorld.TICK_RATE * 30:
		world.step()
		for wall in works.walls:
			var inside := works.wall_rect(wall).grow(EngineRoute.RADIUS - 1.0)
			assert_false(inside.has_point(ram.pos), "the ram is in a wall at %s" % ram.pos)
		if ram.state != SiegeMachine.State.APPROACH:
			break
	assert_eq(ram.state, SiegeMachine.State.WORK, "round the piece to the gate: %s" % ram.pos)
	# A line across the whole field: the ram must break through.
	world = _world()
	siege = world.siege
	works = siege.works
	for y: float in [60.0, 180.0, 300.0, 420.0, 540.0]:
		works.build_wall(Vector2(line_x, y), false)
	# The last 40 px: a piece the blocker refuses (it overlaps), laid down by hand.
	var hp := roundi(siege.catalog.number("field_wall_hp"))
	works.walls.append(FieldWall.new(99, Vector2(line_x, 580.0), false, hp))
	works.revision += 1
	ram = siege.add_machine(&"ram", gate.index, Vector2(line_x + 300.0, gate.center()))
	var pieces := works.walls.size()
	var hurt := false
	for tick in SimWorld.TICK_RATE * 120:
		world.step()
		hurt = hurt or works.walls.size() < pieces
		for wall in works.walls:
			hurt = hurt or wall.hp < wall.max_hp
			var inside := works.wall_rect(wall).grow(EngineRoute.RADIUS - 1.0)
			assert_false(inside.has_point(ram.pos), "through a standing wall at %s" % ram.pos)
		if works.walls.size() < pieces:
			break
	assert_true(hurt, "the ram batters the line")
	assert_true(works.walls.size() < pieces, "and breaks a piece")


func test_attached_ramparts_reserve_eight_independent_positions_per_layer() -> void:
	var world := _world()
	var siege := world.siege
	var field := siege.works
	var section := siege.fortress.segments[1]
	var position := siege.fortress.center(section)
	var occupied: Dictionary[Vector2, bool] = {}
	for layer in 3:
		if layer > 0:
			var at := field.attached_center(section, layer)
			_build(world, ACTION.BUILD_WALL, SiegeCommand.WALL_ALONG, at + Vector2(5, 4))
			assert_eq(field.walls[layer - 1].center, at)
		assert_eq(field.rampart_capacity(section), (layer + 1) * 8)
		var squad := world.spawn_squad(&"swordsman", 0, Vector2(750, 220), Vector2.RIGHT)
		assert_true(siege.mount(world, squad, section))
		for unit in squad.members:
			assert_false(occupied.has(unit.pos), "each fighter holds a separate position")
			occupied[unit.pos] = true
			assert_eq(siege.unit_step(unit, position + Vector2(200, -500)), unit.pos)
			assert_eq(unit.z, siege.fortress.height)
		assert_eq(occupied.size(), (layer + 1) * 8)
	var extra := world.spawn_squad(&"swordsman", 0, Vector2(750, 220), Vector2.RIGHT)
	assert_false(siege.mount(world, extra, section))
	assert_eq(extra.wall_section, -1)
	assert_empty(world.validate())


func test_free_towers_use_eighty_percent_of_the_old_spacing() -> void:
	var field := _world().siege.works
	var at := Vector2(600, 350)
	assert_true(field.build_tower(at, &"arrow") != null)
	assert_false(field.blocker(FieldWorks.TOWER, at + Vector2(0, 63)).is_empty())
	assert_true(field.blocker(FieldWorks.TOWER, at + Vector2(0, 64)).is_empty())
	var wall := field.build_wall(Vector2(800, 350), false)
	assert_true(wall != null)
	assert_false(field.blocker(FieldWorks.TOWER, wall.center).is_empty())


func test_wall_upgrades_and_paid_repairs_survive_a_campaign_save() -> void:
	var state := CampaignState.start(db, 53, 0, 0)
	var at := Vector2(600, 300)
	assert_eq(
		CampaignFort.change(state, db, ACTION.BUILD_WALL, -1, SiegeCommand.WALL_ALONG, -1, at), ""
	)
	var before := state.gold
	assert_eq(CampaignFort.change(state, db, ACTION.UPGRADE_WALL, -1, &"", -1, at), "")
	assert_eq(before - state.gold, 100)
	assert_false(CampaignFort.change(state, db, ACTION.UPGRADE_WALL, -1, &"", -1, at).is_empty())
	assert_eq(before - state.gold, 100)
	assert_eq(CampaignFort.change(state, db, ACTION.UPGRADE_WALL, 1, &""), "")
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var wall := world.siege.works.wall_at(at)
	assert_eq(wall.max_hp, int(db.siege.number("field_wall_hp")) + 300)
	assert_eq(world.siege.fortress.segments[1].max_hp, int(db.siege.number("wall_hp")) + 300)
	wall.hp -= 42
	state.fort = CampaignFort.snapshot(world.siege)
	var saved := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(saved != null)
	assert_eq(CampaignFort.change(saved, db, ACTION.REPAIR_FIELD_WALL, -1, &"", -1, at), "")
	world = BattleSetup.from_replay(db, CampaignBattle.scenario(saved, db))
	wall = world.siege.works.wall_at(at)
	assert_eq(wall.level, 2)
	assert_eq(wall.hp, wall.max_hp)
	assert_empty(saved.audit())


func test_reinforcing_the_rampart_does_not_let_three_squads_stack_in_one_module() -> void:
	var state := CampaignState.start(db, 61, 0, 0)
	var field := SiegeBattle.new(db.siege, db.siege.march_field()).works
	var section := field.fortress.segments[4]
	var top := field.fortress.center(section)
	for index in range(1, 3):
		var point := field.attached_center(section, index)
		assert_eq(
			CampaignFort.change(
				state, db, ACTION.BUILD_WALL, -1, SiegeCommand.WALL_ALONG, -1, point
			),
			""
		)
	var ids := PackedInt32Array()
	for entry in state.roster:
		if str(entry["kind"]) in ["swordsman", "archer"] and ids.size() < 3:
			ids.append(DataConvert.to_int(entry["id"]))
	assert_eq(ids.size(), 3)
	assert_eq(CampaignDeployment.post(state, db, ids, top), "")
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var used := PackedInt32Array()
	var fortress := world.siege.fortress
	for id in ids:
		var squad := world.get_squad(world.supplies.deployment[id])
		assert_eq(squad.wall_modules.size(), 2)
		assert_eq(squad.members.size(), 8)
		for module in squad.wall_modules:
			assert_false(used.has(module), "no two squads claim the same module")
			assert_true(fortress.same_run(section, fortress.segment(module)))
			assert_eq(world.siege.works.defenders_on(world, module), 4)
			used.append(module)
	assert_eq(used.size(), 6)
	assert_true(used.has(section.index), "at least one squad keeps the clicked post")
	assert_empty(world.validate())


func test_perpendicular_wall_joins_the_keep_without_blocking_the_gate() -> void:
	var siege := SiegeBattle.new(db.siege, db.siege.march_field())
	var wall := siege.fortress
	var segment := wall.segments[wall.gate_index + 1]
	var requested := wall.face(segment, 1, 75.0)
	var joined := siege.works.snap(requested, true)
	assert_eq(siege.works.blocker(FieldWorks.WALL, joined, true), "")
	var piece := siege.works.build_wall(joined, true)
	assert_true(piece != null)
	assert_near(siege.works.wall_rect(piece).position.x, wall.x + wall.half_width, 0.001)
	var gate := wall.face(wall.segments[wall.gate_index], 1, 75.0)
	assert_false(
		siege.works.blocker(FieldWorks.WALL, siege.works.snap(gate, true), true).is_empty()
	)


func test_building_behind_the_keep_is_allowed_but_no_overlap_with_keep() -> void:
	var siege := SiegeBattle.new(db.siege, db.siege.march_field())
	var back := siege.fortress.ring
	var behind := Vector2((back.rear_x - back.half_width) * 0.5, siege.keep.point.y)
	assert_eq(CampaignBuildings.blocker(siege, behind), "")
	assert_false(CampaignBuildings.blocker(siege, Vector2(back.rear_x, behind.y)).is_empty())
	assert_false(CampaignBuildings.blocker(siege, siege.keep.point).is_empty())


func test_a_free_tower_stays_off_the_strip_under_the_keeps_wall() -> void:
	# The strip along the keep's wall belongs to its own towers (bastions in the masonry, the
	# tower rows behind it): a field tower is refused there on either side, and fits past it.
	var state := CampaignState.start(db, 87, 0, 0)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var works := world.siege.works
	var wall := world.siege.fortress
	var y := wall.segments[5].center()
	for dx: float in [-140.0, -90.0, 0.0, 60.0, 100.0]:
		var reason := works.blocker(FieldWorks.TOWER, Vector2(wall.x + dx, y))
		assert_eq(reason, "Too close to the keep's wall.", "refused %+.0f px from the wall" % dx)
	assert_eq(works.blocker(FieldWorks.TOWER, Vector2(wall.x - 200.0, y)), "", "fits inside")
	assert_eq(works.blocker(FieldWorks.TOWER, Vector2(wall.x + 140.0, y)), "", "fits outside")
	var order := SiegeCommand.build_on_field(
		world.siege, ACTION.BUILD_TOWER, &"ballista", Vector2(wall.x - 90.0, y)
	)
	assert_eq(order, "Too close to the keep's wall.", "the order refuses it like the preview")
