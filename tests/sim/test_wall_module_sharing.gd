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


func test_archers_take_the_places_five_musketeers_leave_on_a_section() -> void:
	var lane := wall.segments[4]
	var musketeers := _mount(&"musketeer", lane)
	var home: Array[int] = [4, 5]
	assert_eq(musketeers.members.size(), 5)
	assert_eq(_parts(musketeers, home), Vector2i(3, 2), "alone they stand as any squad")
	var first_pose := musketeers.members[0].pos
	var archers := _mount(&"archer", lane)
	assert_eq(_parts(archers, home), Vector2i(1, 2), "parapet first, then the rear")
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
	assert_eq(squad.wall_modules, RangedWallSlots.modules_from(second, front.index))
	for i in squad.members.size():
		assert_eq(
			squad.members[i].rampart_slot, RangedWallSlots.position(scene.siege.fortress, second[i])
		)


func test_native_encoder_preserves_the_wall_order_and_encodes_compact() -> void:
	var lane := wall.segments[4]
	var musketeers := world.spawn_squad(&"musketeer", 0, wall.face(lane, 0, 32.0), Vector2.RIGHT)
	var order := SiegeCommand.create(1, ACTION.MOUNT, lane.index, [musketeers.id])
	var packed := LIVE_ORDERS.encode(world, null, order)
	assert_eq(packed, PackedInt64Array([SiegeSession.Command.MOUNT, musketeers.id, lane.index, 0]))
	assert_true(WallGarrison.mount_shared(world, musketeers, lane))
	var compact := SiegeCommand.create(1, ACTION.COMPACT_RANGED_POST, -1, [musketeers.id])
	assert_eq(
		LIVE_ORDERS.encode(world, null, compact),
		PackedInt64Array([LIVE_ORDERS.COMPACT_POST, musketeers.id])
	)
	world.siege.shared_ranged_wall_slots = false
	assert_eq(
		LIVE_ORDERS.encode(world, null, order),
		PackedInt64Array([SiegeSession.Command.MOUNT, musketeers.id, lane.index, 0])
	)


func _row_squad(battle: SimWorld, row: Dictionary) -> SimSquad:
	var uid: int = battle.supplies.deployment[DataConvert.to_int(row["id"])]
	return battle.get_squad(uid)


func _unit_seat(battle: SimWorld, soldier: SimUnit, squad: SimSquad) -> int:
	for id in squad.wall_modules:
		for local in WallPlaces.MODULE_POSITIONS:
			var seat := id * WallPlaces.MODULE_POSITIONS + local
			if soldier.rampart_slot == RangedWallSlots.position(battle.siege.fortress, seat):
				return seat
	return -1


func _make_archer_state() -> CampaignState:
	var state := CampaignState.start(db, 112, 1, 0)
	state.roster.clear()
	for i in 2:
		state.reinforce(db.get_unit(&"archer"))
		assert_eq(state.build(db, "infirmary"), "")
	return state


func _post_archers(state: CampaignState, battle: SimWorld) -> void:
	var fort := battle.siege.fortress
	var home := fort.segments[4]
	for row in state.roster:
		var id := DataConvert.to_int(row["id"])
		assert_eq(CampaignDeployment.post(state, db, [id], fort.center(home), home.index), "")


func test_infirmary_restores_six_archers_without_taking_the_survivors_seats() -> void:
	var state := _make_archer_state()
	var preview := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	_post_archers(state, preview)
	assert_true(CampaignBattle.begin(state, false))
	var day := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var first := _row_squad(day, state.roster[0])
	var second := _row_squad(day, state.roster[1])
	assert_eq(first.members.size(), 8)
	assert_eq(second.members.size(), 8)
	for i in range(2, 8):
		first.members[i].state = SimUnit.State.DEAD
	for i in range(4, 8):
		second.members[i].state = SimUnit.State.DEAD
	second.members[3].hp = 1
	day.siege.winner = 0
	assert_true(CampaignBattle.settle(state, day))
	assert_eq(state.roster[0]["fit"], 2)
	assert_eq(state.roster[1]["fit"], 3)
	assert_eq((state.roster[0]["wounded"] as Array).size(), 3)
	assert_eq((state.roster[1]["wounded"] as Array).size(), 3)
	_post_archers(state, day)  # the survivors regroup during preparations at dusk
	var before_a := CampaignDeployment.seats_of(state.roster[0])
	var before_b := CampaignDeployment.seats_of(state.roster[1])
	assert_eq(before_a.size(), 2)
	assert_eq(before_b.size(), 3)
	for seat in before_a + before_b:
		assert_true(RangedWallSlots.module_of(seat) in [4, 5])
	assert_true(state.advance())
	assert_eq(state.roster[0]["fit"], 5)
	assert_eq(state.roster[1]["fit"], 6)
	assert_eq(state.roster[0]["wounded"], [])
	assert_eq(state.roster[1]["wounded"], [])

	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(loaded != null)
	if loaded == null:
		return
	var replay := CampaignBattle.scenario(loaded, db)
	var dawn := BattleSetup.from_replay(db, replay)
	var restored_a := _row_squad(dawn, loaded.roster[0])
	var restored_b := _row_squad(dawn, loaded.roster[1])
	assert_eq(restored_a.members.size(), 5)
	assert_eq(restored_b.members.size(), 6)
	assert_eq(dawn.siege.works.defenders_on(dawn, 4) + dawn.siege.works.defenders_on(dawn, 5), 8)
	var overflow := 0
	for soldier in restored_b.members:
		var module := RangedWallSlots.module_of(_unit_seat(dawn, soldier, restored_b))
		overflow += int(module not in [4, 5])
	assert_eq(overflow, 3)
	var occupied: Dictionary[int, bool] = {}
	for unit in restored_a.members:
		var seat := _unit_seat(dawn, unit, restored_a)
		assert_true(seat >= 0 and not occupied.has(seat))
		occupied[seat] = true
	for unit in restored_b.members:
		var seat := _unit_seat(dawn, unit, restored_b)
		assert_true(seat >= 0 and not occupied.has(seat))
		occupied[seat] = true
	assert_eq(occupied.size(), 11)
	for i in before_a.size():
		assert_eq(_unit_seat(dawn, restored_a.members[i], restored_a), before_a[i])
	for i in before_b.size():
		assert_eq(_unit_seat(dawn, restored_b.members[i], restored_b), before_b[i])
	assert_empty(dawn.validate())
	var roundtrip := BattleSetup.from_replay(db, Replay.from_json(replay.to_json()))
	assert_eq(roundtrip.checksum(), dawn.checksum())


func test_recovered_squad_without_adjacent_room_lands_intact() -> void:
	var state := _make_archer_state()
	state.roster[0]["fit"] = 2
	state.roster[1]["fit"] = 3
	var night := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	_post_archers(state, night)
	state.roster[0]["fit"] = 5
	state.roster[1]["fit"] = 6
	night.siege.fortress.segment(3).hp = 0
	night.siege.fortress.segment(6).hp = 0
	state.fort = CampaignFort.snapshot(night.siege)
	var dawn := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var first := _row_squad(dawn, state.roster[0])
	var second := _row_squad(dawn, state.roster[1])
	assert_eq(first.members.size(), 5)
	assert_eq(second.members.size(), 6)
	assert_true(first.wall_section >= 0)
	assert_eq(second.wall_section, -1)
	for man in second.members:
		assert_eq(man.z, 0.0)
		assert_false(man.rampart_slot.is_finite())
	assert_true("No free wall positions for this squad." in dawn.siege.warning_log)
	assert_empty(dawn.validate())


func _native_state() -> CampaignState:
	var state := StoryProfile.new().prepare(db, "raven_keep")
	state.reinforce(db.get_unit(&"archer"))
	state.reinforce(db.get_unit(&"archer"))
	state.roster[-2]["fit"] = 5
	var preview := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var fort := preview.siege.fortress
	var empty: Dictionary[int, int] = {}
	var lane := -1
	for part in fort.segments:
		if (
			part.index % 2 == 0
			and RangedWallSlots.plan(fort, part.index, 8, empty, false).size() == 8
		):
			if RangedWallSlots.plan(fort, part.index, 13, empty).size() == 13:
				lane = part.index
				break
	assert_true(lane >= 0)
	if lane < 0:
		return state
	var point := fort.center(fort.segment(lane))
	for i in range(state.roster.size() - 2, state.roster.size()):
		var id := DataConvert.to_int(state.roster[i]["id"])
		assert_eq(CampaignDeployment.post(state, db, [id], point, lane), "")
	return state


func _matches_post(reference: SimWorld, native: SimWorld, row: Dictionary) -> void:
	var a := _row_squad(reference, row)
	var b := _row_squad(native, row)
	assert_true(a.shares_wall_slots and b.shares_wall_slots)
	assert_eq(a.wall_modules, b.wall_modules)
	assert_eq(a.members.size(), b.members.size())
	for i in mini(a.members.size(), b.members.size()):
		assert_eq(a.members[i].pos, b.members[i].pos)
		assert_eq(a.members[i].rampart_slot, b.members[i].rampart_slot)
		assert_eq(a.members[i].hp, b.members[i].hp)


func test_native_owner_imports_shared_seats_then_compacts_or_notifies_same_as_reference() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var state := _native_state()
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var reference := BattleSetup.from_replay(db, replay)
	var native := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(native)
	assert_true(runner.begin_defense(state, 5108), "native admission must accept shared seats")
	if runner.live == null:
		return
	for i in 2:
		# The archers cannot fit in the same frontage; the 5-member squad can.
		var row := state.roster[-1 - i]
		var squad := _row_squad(reference, row)
		var request := SiegeCommand.create(i + 1, ACTION.COMPACT_RANGED_POST, -1, [squad.id])
		assert_true(reference.queue_command(request))
		var encoded := SimCommand.from_dict(request.to_dict())
		assert_true(runner.queue_command(encoded))
		reference.step()
		runner.start(1)
		runner.collect()
		assert_eq(native.cpp_ticks, i + 1, runner.live.stopped)
		_matches_post(reference, native, state.roster[-2])
		_matches_post(reference, native, state.roster[-1])
		var refusal := "No free wall positions for this squad."
		var got := Array(native.siege.warning_log).count(refusal)
		var expected := Array(reference.siege.warning_log).count(refusal)
		assert_eq(got, expected)


## Four or fewer survivors fit one module. Alone they keep no exact seats, and a row with a
## single module and no seats is refused by the codec: the whole save would not open.
func test_a_small_lone_squad_leaves_a_row_the_codec_accepts() -> void:
	var squad := _mount(&"musketeer", wall.segments[4], 3)
	squad.wall_modules = PackedInt32Array([4])
	for i in squad.members.size():
		squad.members[i].rampart_slot = WallPlaces.module_slot(wall, wall.segments[4], i)
	var row: Dictionary = {
		"id": 1,
		"kind": "musketeer",
		"fit": 3,
		"wall": 4,
		"wall_modules": [4],
		"wall_seats": [16, 17]
	}
	assert_true(CampaignDeployment.valid(row))
	CampaignRangedPosts.keep_survivors(world, squad, row)
	assert_true(CampaignDeployment.valid(row), "the morning's row must stay readable")
	assert_eq(CampaignDeployment.wall_of(row, wall), 4, "the squad keeps its section")
