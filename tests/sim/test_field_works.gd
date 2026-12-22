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
	CampaignSupplyFixture.commission(db, state)
	CampaignSupplyFixture.stock(db, state)
	var gold := state.gold
	var at := Vector2(700, 1000)  # the lawn before the keep
	var notice := CampaignFort.change(
		state, db, ACTION.BUILD_WALL, -1, SiegeCommand.WALL_ACROSS, -1, at
	)
	assert_eq(notice, "")
	assert_eq(gold - state.gold, db.rules.economy.field_wall_cost)
	notice = CampaignFort.change(
		state, db, ACTION.BUILD_TOWER, -1, &"cannon", -1, Vector2(640, 1200)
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
	CampaignSupplyFixture.stock(db, state)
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
	# Rows behind a ring's wall gave no places (a dead block): since 0.26.0 they are refused.
	for index in range(1, 3):
		var point := field.attached_center(section, index)
		assert_eq(
			CampaignFort.change(
				state, db, ACTION.BUILD_WALL, -1, SiegeCommand.WALL_ALONG, -1, point
			),
			"Too close to the keep's wall."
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
	var west := siege.fortress.bounds.position.x
	var behind := Vector2((west + back.rear_x - back.half_width) * 0.5, siege.keep.point.y)
	assert_eq(CampaignBuildings.blocker(siege, behind), "")
	assert_false(CampaignBuildings.blocker(siege, Vector2(back.rear_x, behind.y)).is_empty())
	assert_false(CampaignBuildings.blocker(siege, siege.keep.point).is_empty())


func test_a_free_tower_stands_right_behind_the_wall_but_off_its_lane_gate_and_towers() -> void:
	# 0.21.0, by request: the strip inside the keep's wall was closed to free towers. Now only a
	# lane along the wall (defenders climb there, a breach opens there), the gate road and the
	# ground of the keep's own wall towers stay clear; outside the old clearance holds.
	var state := CampaignState.start(db, 87, 0, 0)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var siege := world.siege
	var works := siege.works
	var wall := siege.fortress
	var y := wall.segments[5].center()
	var close := wall.x - wall.half_width - CourtyardTowers.LANE
	var size := siege.catalog.number("field_tower_size")
	var snug := Vector2(close - size * 0.5 - 1.0, y)
	assert_eq(works.blocker(FieldWorks.TOWER, snug), "", "right behind the lane")
	assert_eq(
		works.blocker(FieldWorks.TOWER, snug + Vector2(4.0, 0.0)), "Too close to the keep's wall."
	)
	for dx: float in [0.0, 60.0, 100.0]:
		var reason := works.blocker(FieldWorks.TOWER, Vector2(wall.x + dx, y))
		assert_eq(reason, "Too close to the keep's wall.", "refused %+.0f px from the wall" % dx)
	assert_eq(
		works.blocker(FieldWorks.WALL, snug), "Too close to the keep's wall.", "walls keep off"
	)
	var gate := wall.segments[wall.gate_index]
	var at_gate := Vector2(snug.x, gate.center())
	assert_eq(works.blocker(FieldWorks.TOWER, at_gate), "Keep the gate road clear.")
	var keep_tower: SiegeTower
	for site: int in siege.towers:
		if siege.towers[site].profile.id == &"cannon":
			keep_tower = siege.towers[site]  # mid-wall, away from the gates
	var on_it := Vector2(wall.x - CourtyardTowers.SETBACK - 30.0, float(keep_tower.site))
	assert_eq(works.blocker(FieldWorks.TOWER, on_it), "Too close to another work.")
	var built := SiegeCommand.build_on_field(siege, ACTION.BUILD_TOWER, &"ballista", snug)
	assert_eq(built, "", "the order builds it like the preview")
	var tower := works.tower_at(snug, 0.0)
	assert_true(tower != null, "it stands")
	# Defenders still climb the section the tower stands behind.
	var squad := world.spawn_squad(&"archer", 0, Vector2(wall.x - 300.0, y), Vector2.RIGHT)
	var climb := SiegeCommand.create(0, ACTION.MOUNT, wall.segments[5].index, [squad.id])
	assert_eq(climb.validate(world), "")
	climb.apply(world)
	for i in SimWorld.TICK_RATE * 20:
		world.step()
		if squad.wall_section >= 0:
			break
	assert_true(squad.wall_section >= 0, "the defenders got up past the tower")
	assert_empty(world.validate())


func test_a_campaign_fort_keeps_field_works_off_the_traps_before_its_wall() -> void:
	# The campaign rebuilds its fort on fresh field works; they did not see the moat, stakes and
	# tar pit before the wall, and a tower or a trap could be put on top of them.
	var state := CampaignState.start(db, 87, 0, 0)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var siege := world.siege
	assert_false(siege.traps.is_empty(), "the keep starts with traps before its wall")
	for key: int in siege.traps:
		var trap: SiegeTrap = siege.traps[key]
		assert_eq(
			siege.works.blocker(FieldWorks.TOWER, trap.position), "Too close to another work."
		)
		assert_eq(siege.works.blocker(FieldWorks.TRAP, trap.position), "Too close to another work.")


func test_perpendicular_west_wall_touches_only_standing_west_masonry() -> void:
	var siege := SiegeBattle.new(db.siege, db.siege.march_field(true))
	var wall := siege.fortress
	var posts := wall.ring.rear_sections()
	var gate: SiegeSegment
	for section in posts:
		if section.gate:
			gate = section
			break
	assert_true(gate != null)
	if gate == null:
		return
	var block := wall.segment(gate.index + 1)
	var requested := wall.face(block, 1, 78.0)
	var joined := siege.works.snap(requested, true)
	assert_eq(siege.works.blocker(FieldWorks.WALL, joined, true), "")
	var piece := siege.works.build_wall(joined, true)
	assert_true(piece != null)
	if piece != null:
		assert_near(siege.works.wall_rect(piece).end.x, wall.ring.rear_x - wall.half_width, 0.001)
	var gate_road := wall.face(gate, 1, 75.0)
	assert_false(
		siege.works.blocker(FieldWorks.WALL, siege.works.snap(gate_road, true), true).is_empty()
	)


func test_detour_keeps_edge_contacts_when_filtering_distant_blocks() -> void:
	var works := _world().siege.works
	var target := Vector2(900, 320)
	assert_eq(works.detour(Vector2(500, 320), target, 9.0), target)
	var wall := works.build_wall(Vector2(700, 320), false)
	assert_true(wall != null)
	var area := works.wall_rect(wall).grow(10.0)
	var start := Vector2(area.position.x - 100, area.end.y)
	var finish := area.end + Vector2(100, 0)
	# The closed slab touches the line even on the half-open Rect2's far face.
	var forward := works.detour(start, finish, 9.0, null, true)
	var reverse := works.detour(finish, start, 9.0, null, true)
	assert_true(forward.is_equal_approx(Vector2(area.position.x - 2, area.end.y)))
	assert_true(reverse.is_equal_approx(area.end + Vector2(2, 0)))
	var above := Vector2(0, 0.125)
	assert_eq(works.detour(start + above, finish + above, 9.0), finish + above)
	assert_eq(works.detour(area.get_center(), finish, 9.0), finish)
	assert_eq(works.detour(finish, finish, 9.0), finish)


func test_detour_keeps_nearest_hit_after_building_a_closer_wall() -> void:
	var works := _world().siege.works
	var start := Vector2(450, 320)
	var finish := Vector2(900, 320)
	for x: float in [800.0, 600.0]:
		var wall := works.build_wall(Vector2(x, 320), false)
		assert_true(wall != null)
		var area := works.wall_rect(wall).grow(10.0)
		var stop := works.detour(start, finish, 9.0, null, true)
		assert_true(stop.is_equal_approx(Vector2(area.position.x - 2, start.y)))
		var high := Vector2(area.end.x, 120)
		var contact := works.detour(high, area.end, 9.0, null, true)
		assert_true(contact.is_equal_approx(Vector2(area.end.x, area.position.y - 2)))


func test_old_fort_keeps_two_thin_walls_even_in_a_new_battle() -> void:
	var replay := BattleSetup.sandbox_replay(13, true)
	var current := BattleSetup.from_replay(db, replay)
	assert_true(current.siege.works.unified_walls)
	replay.setup.erase(FieldWorks.UNIFIED_WALLS)
	var old := BattleSetup.from_replay(db, replay)
	assert_false(old.siege.works.unified_walls)
	var width := db.siege.number("field_wall_thickness")
	var spot := Vector2(2020, 300)
	for i in 2:
		assert_true(old.siege.works.build_wall(spot + Vector2.RIGHT * width * i, false) != null)
	var data := CampaignFort.works_of(old.siege.works)
	data.erase(FieldWorks.UNIFIED_WALLS)
	assert_true(CampaignFort.restore_works(current.siege, data))
	assert_eq(current.siege.works.walls.size(), 2)
	assert_eq(current.siege.works.wall_thickness(), width)
	var saved := CampaignFort.works_of(current.siege.works)
	assert_eq(saved[FieldWorks.UNIFIED_WALLS], false)


func test_new_campaign_width_survives_preparation_save_and_battle_creation() -> void:
	var state := CampaignState.start(db, 9, 0, 0)
	CampaignSupplyFixture.commission(db, state)
	CampaignSupplyFixture.stock(db, state)
	var action := SiegeCommand.Action.BUILD_WALL
	var at := Vector2(700, 1000)
	assert_eq(CampaignFort.change(state, db, action, -1, SiegeCommand.WALL_ACROSS, -1, at), "")
	var restored := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(restored != null)
	if restored == null:
		return
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(restored, db))
	var works := world.siege.works
	assert_true(works.unified_walls)
	assert_eq(works.wall_rect(works.walls[0]).size.y, 2.0 * world.siege.fortress.half_width)


func test_joined_wall_cannot_eject_a_body_into_the_keep() -> void:
	var siege := SiegeBattle.new(db.siege, BattleSetup.FIELD)
	var wall := siege.fortress
	var works := siege.works
	var section := wall.segments[1]
	var point := works.snap(wall.face(section, 0, 75.0), true)
	var rod := works.build_wall(point, true)
	assert_true(rod != null)
	if rod == null:
		return
	var radius := db.get_unit(&"swordsman").radius
	var inside := wall.face(section, 0, 22.0)
	var exit := works.step(inside, inside, radius)
	assert_true(exit.x + radius <= wall.x - wall.half_width)
	assert_false(works.wall_rect(rod).grow(radius).has_point(exit))
	assert_eq(works.step(exit, exit, radius), exit)
	var box := works.wall_rect(rod).grow(radius)
	var sliding := Vector2(box.position.x - 0.01, box.end.y - 21.0)
	var target := Vector2(inside.x, box.end.y + 1.0)
	var turn := works.detour(sliding, target, radius)
	assert_true(turn.y > box.end.y, "walk around the end even in the one-pixel routing margin")
	assert_true(turn.x < sliding.x, "do not push directly into the wall")
