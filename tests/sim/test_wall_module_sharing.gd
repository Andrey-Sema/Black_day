extends TestCase
## Actual mount and compact commands use the same seats as campaign preparation.

const ACTION := SiegeCommand.Action
const LIVE_ORDERS := preload("res://src/core/siege_live_orders.gd")

var db: GameDB
var world: SimWorld
var wall: SiegeFortress


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	world = SimWorld.new(db, 713, db.siege.march_field())
	world.siege = SiegeBattle.new(db.siege, world.bounds)
	world.siege.shared_ranged_wall_slots = true
	wall = world.siege.fortress


func _mount(kind: StringName, lane: SiegeSegment, cap := -1) -> SimSquad:
	var squad := world.spawn_squad(kind, 0, wall.face(lane, 0, 32.0), Vector2.RIGHT, cap)
	var order := SiegeCommand.create(1, ACTION.MOUNT, lane.index, [squad.id])
	assert_eq(order.validate(world), "")
	order.apply(world)
	assert_true(SiegeOrders.prepare(world, squad))
	assert_true(squad.shares_wall_slots)
	return squad


func _parts(squad: SimSquad, modules: Array[int]) -> Vector2i:
	var ranks := Vector2i.ZERO
	for unit in squad.members:
		for id in modules:
			var part := wall.segment(id)
			for site in WallPlaces.MODULE_POSITIONS:
				if unit.rampart_slot == WallPlaces.module_slot(wall, part, site):
					ranks[site / WallPlaces.MODULE_FILES] += 1
	return ranks


func test_five_musketeers_fill_front_then_archers_finish_the_section() -> void:
	var lane := wall.segments[4]
	var musketeers := _mount(&"musketeer", lane)
	var home: Array[int] = [4, 5]
	assert_eq(musketeers.members.size(), 5)
	assert_eq(_parts(musketeers, home), Vector2i(4, 1))
	var first_pose := musketeers.members[0].pos
	var archers := _mount(&"archer", lane)
	assert_eq(_parts(archers, home), Vector2i(0, 3))
	assert_eq(archers.members.size(), 8)
	assert_eq(musketeers.members[0].pos, first_pose)
	assert_eq(world.siege.works.defenders_on(world, 4), 4)
	assert_eq(world.siege.works.defenders_on(world, 5), 4)
	assert_empty(world.validate())


func test_four_modules_fill_sixteen_places_and_new_fieldwork_never_mints_slots() -> void:
	var lane := wall.segments[4]
	var modules: Array[int] = [4, 5, 6, 7]
	var first := _mount(&"musketeer", lane)
	var second := _mount(&"archer", lane)
	var third := _mount(&"archer", wall.segments[6], 3)
	var first_pose := first.members[0].pos
	var second_pose := second.members[0].pos
	var third_pose := third.members[0].pos
	assert_eq(
		_parts(first, modules) + _parts(second, modules) + _parts(third, modules), Vector2i(8, 8)
	)
	var build := SiegeCommand.create(1, ACTION.BUILD_WALL, -1, [], SiegeCommand.WALL_ACROSS)
	build.point = wall.face(lane, 1, 78.0)
	assert_eq(build.validate(world), "")
	build.apply(world)
	assert_eq(world.siege.works.walls.size(), 1)
	if not world.siege.works.walls.is_empty():
		var rect := world.siege.works.wall_rect(world.siege.works.walls[0])
		assert_near(rect.position.x, wall.x + wall.half_width, 0.001)
	assert_eq(first.members[0].pos, first_pose)
	assert_eq(second.members[0].pos, second_pose)
	assert_eq(third.members[0].pos, third_pose)
	assert_eq(
		_parts(first, modules) + _parts(second, modules) + _parts(third, modules), Vector2i(8, 8)
	)
	assert_empty(world.validate())


func test_compact_command_refuses_without_moving_then_uses_only_its_own_frontage() -> void:
	var lane := wall.segments[4]
	var musketeers := _mount(&"musketeer", lane)
	var archers := _mount(&"archer", lane)
	var order := SiegeCommand.create(1, ACTION.COMPACT_RANGED_POST, -1, [archers.id])
	var restored := SimCommand.from_dict(order.to_dict()) as SiegeCommand
	assert_true(restored != null)
	if restored == null:
		return
	assert_eq(restored.validate(world), "")
	var before := archers.members[-1].pos
	restored.apply(world)
	assert_eq(archers.members[-1].pos, before)
	assert_false(world.siege.warning_log.is_empty())
	if not world.siege.warning_log.is_empty():
		assert_eq(world.siege.warning_log[-1], "No free wall positions for this squad.")
	world.siege.dismount(world, musketeers, 0)
	assert_eq(musketeers.wall_section, -1)
	restored.apply(world)
	var home: Array[int] = [4, 5]
	assert_eq(_parts(archers, home), Vector2i(4, 4))
	assert_empty(world.validate())


func test_campaign_checkpoint_reinstates_exact_seats() -> void:
	var state := CampaignState.start(db, 44, 0, 0)
	var archer: Dictionary
	for row in state.roster:
		if row["kind"] == "archer":
			archer = row
			break
	assert_false(archer.is_empty())
	if archer.is_empty():
		return
	var musket := archer.duplicate(true)
	musket["kind"] = "musketeer"
	musket["fit"] = 5
	musket["id"] = state.next_id
	state.next_id += 1
	state.roster.append(musket)
	var scene := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var front := scene.siege.fortress.segments[4]
	for row: Dictionary in [musket, archer]:
		var id := DataConvert.to_int(row["id"])
		var point := scene.siege.fortress.center(front)
		var result := CampaignDeployment.post(state, db, [id], point, front.index)
		assert_eq(result, "")
	var first := CampaignDeployment.seats_of(musket)
	var second := CampaignDeployment.seats_of(archer)
	assert_eq(first.size(), 5)
	assert_eq(second.size(), 8)
	for shot in first:
		assert_false(second.has(shot))
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(loaded != null)
	if loaded == null:
		return
	scene = BattleSetup.from_replay(db, CampaignBattle.scenario(loaded, db))
	var archer_id: int = scene.supplies.deployment[DataConvert.to_int(archer["id"])]
	var squad := scene.get_squad(archer_id)
	assert_eq(squad.wall_modules, RangedWallSlots.modules_of(second))
	for i in squad.members.size():
		assert_eq(
			squad.members[i].rampart_slot, RangedWallSlots.position(scene.siege.fortress, second[i])
		)


func test_old_native_owner_rejects_only_the_new_shooter_placement() -> void:
	var lane := wall.segments[4]
	var musketeers := world.spawn_squad(&"musketeer", 0, wall.face(lane, 0, 32.0), Vector2.RIGHT)
	var order := SiegeCommand.create(1, ACTION.MOUNT, lane.index, [musketeers.id])
	assert_true(LIVE_ORDERS.encode(world, null, order).is_empty())
	world.siege.shared_ranged_wall_slots = false
	assert_eq(
		LIVE_ORDERS.encode(world, null, order),
		PackedInt64Array([SiegeSession.Command.MOUNT, musketeers.id, lane.index, 0])
	)
