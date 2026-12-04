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
