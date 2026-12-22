extends TestCase
## Four-way gate control and persistence, with no simulated siege waves.

const ACTION := SiegeCommand.Action

var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)


func _world() -> SimWorld:
	var world := SimWorld.new(_db, 1, _db.siege.march_field())
	world.siege = SiegeBattle.new(_db.siege, world.bounds)
	return world


func _gates(wall: SiegeFortress) -> Array[SiegeSegment]:
	var pieces := wall.segments.duplicate()
	pieces.append_array(wall.ring.pieces)
	return pieces.filter(func(section: SiegeSegment) -> bool: return section.gate)


func test_each_gate_has_its_own_door_grate_and_replay_order() -> void:
	var world := _world()
	var wall := world.siege.fortress
	var gates := _gates(wall)
	assert_eq(gates.size(), 4)
	var failed := SiegeCommand.create(1, ACTION.OPEN_GATE, 900).validate(world)
	assert_eq(failed, "unknown gate")
	for gate in gates:
		for operation: SiegeCommand.Action in [
			ACTION.OPEN_GATE, ACTION.LOWER_GRATE, ACTION.RAISE_GRATE, ACTION.CLOSE_GATE
		]:
			var fresh := SiegeCommand.create(1, operation, gate.index)
			var order := SiegeCommand.from_dict(fresh.to_dict())
			assert_eq(order.target, gate.index)
			assert_eq(order.validate(world), "")
			order.apply(world)
			assert_eq(gate.passable(), operation in [ACTION.OPEN_GATE, ACTION.RAISE_GRATE])
			for other in gates:
				if other != gate:
					assert_false(other.passable(), "an order must not move another gate")


func test_the_rear_gate_picker_emits_its_target_not_the_front_gate() -> void:
	var world := _world()
	var wall := world.siege.fortress
	var gate := _gates(wall).back() as SiegeSegment
	var panel := SiegePanel.new()
	tree.root.add_child(panel)
	panel.bind_scenario(world.siege)
	panel.choose_gate(gate.index)
	panel.update_scenario(world, [])
	var selected: Array[int] = []
	panel.order_requested.connect(
		func(
			_operation: SiegeCommand.Action, target: int, _profile: StringName, _site: int
		) -> void:
			selected.append(target)
	)
	panel.request(ACTION.OPEN_GATE)
	assert_eq(selected, [gate.index])
	panel.free()


func test_gate_panel_repair_uses_chosen_gate_instead_of_the_wall_popup() -> void:
	var world := _world()
	var wall := world.siege.fortress
	var gates := _gates(wall)
	var panel := SiegePanel.new()
	tree.root.add_child(panel)
	panel.bind_scenario(world.siege)
	assert_eq(panel._gates._buttons.size(), 4)
	for gate in gates:
		assert_true(panel._gates.has_gate(gate.index))
	var rear := gates.back() as SiegeSegment
	var front := wall.segments[wall.gate_index]
	panel.choose_gate(rear.index)
	panel.choose_site(0, -1)
	var sapper := world.spawn_squad(&"sapper", 0, wall.center(front), Vector2.RIGHT, 1)
	rear.hp -= 10
	panel.update_scenario(world, [sapper])
	assert_false(panel._gate_repair.disabled)
	assert_true(panel._gates._buttons[rear.index].button_pressed)
	assert_eq(panel._gate_info.text.get_slice(" · ", 0), panel.tr("Gate %d") % (rear.index + 1))
	var orders: Array = []
	panel.order_requested.connect(
		func(action: SiegeCommand.Action, target: int, _profile: StringName, _site: int) -> void:
			orders.append([action, target])
	)
	panel._gate_repair.pressed.emit()
	panel.request(ACTION.REPAIR)
	assert_eq(orders, [[ACTION.REPAIR, rear.index], [ACTION.REPAIR, 0]])
	panel.free()


func test_a_broken_rear_gate_is_persisted_and_repaired_in_preparation() -> void:
	var state := CampaignState.start(_db, 1, 0, 0)
	var world := _world()
	var rear := _gates(world.siege.fortress).back() as SiegeSegment
	world.siege.damage_wall(world, rear, rear.max_hp)
	assert_eq(rear.hp, 0)
	var stored := CampaignFort.snapshot(world.siege)
	state.fort = stored
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), _db)
	assert_true(loaded != null, "checkpoint with perimeter is valid")
	if loaded == null:
		return
	var copy := _world()
	CampaignFort.restore(copy.siege, loaded.fort)
	assert_eq(copy.siege.fortress.segment(rear.index).hp, 0)
	CampaignSupplyFixture.commission(_db, loaded)
	var before := loaded.gold
	assert_eq(CampaignFort.change(loaded, _db, ACTION.REPAIR, rear.index, &""), "")
	assert_true(loaded.gold < before)
	copy = _world()
	CampaignFort.restore(copy.siege, loaded.fort)
	var gate := copy.siege.fortress.segment(rear.index)
	assert_true(gate.hp > 0)
	assert_false(gate.passable())
	copy.siege.set_gate(copy, ACTION.OPEN_GATE, rear.index)
	assert_true(gate.passable())


func test_morning_gate_quote_handles_sabotage_and_explains_a_missing_smithy() -> void:
	var state := CampaignState.start(_db, 1, 0, 0)
	state.gold = 2000
	state.metal = 5
	state.gate_broken = true
	var world := _world()
	var wall := world.siege.fortress
	var gate := wall.segment(wall.gate_index)
	state.fort = CampaignFort.snapshot(world.siege)
	var cost := state.event_rules.gate_repair_cost
	var blocked := SiegeGatePicker.preparation_quote(world.siege, gate, state)
	assert_eq(blocked[0], "Build a smithy before repairing the gate.")
	assert_eq(
		CampaignFort.change(state, _db, ACTION.REPAIR, gate.index, &""), CampaignSmithy.GATE_LOCK
	)
	assert_eq(state.gold, 2000)
	assert_true(state.gate_broken)
	CampaignSupplyFixture.commission(_db, state)
	state.gold = cost
	var ready := SiegeGatePicker.preparation_quote(world.siege, gate, state)
	assert_eq(ready[0], "")
	assert_true(ready[1].contains(str(cost)))
	assert_eq(CampaignFort.change(state, _db, ACTION.REPAIR, gate.index, &""), "")
	assert_eq(state.gold, 0)
	assert_eq(state.metal, 5)
	assert_false(state.gate_broken)
	assert_eq(SiegeGatePicker.preparation_quote(world.siege, gate, state)[0], UiHints.NO_DAMAGE)


func test_gate_quote_uses_the_same_doctrine_discount_as_payment() -> void:
	var state := CampaignState.start(_db, 1, 0, 0)
	state.gold = 2000
	CampaignSupplyFixture.commission(_db, state)
	var world := _world()
	var wall := world.siege.fortress
	var gate := wall.segment(wall.gate_index)
	gate.hp -= 100
	state.fort = CampaignFort.snapshot(world.siege)
	state.doctrine["ledger"] = 6
	var price := CampaignFort.repair_price(state.economy, gate)
	var discounted := Doctrine.discount(state, "repair_percent", price)
	assert_true(discounted < price)
	state.gold = discounted
	assert_eq(SiegeGatePicker.preparation_quote(world.siege, gate, state)[0], "")
	assert_eq(CampaignFort.change(state, _db, ACTION.REPAIR, gate.index, &""), "")
	assert_eq(state.gold, 0)


func test_legacy_march_checkpoint_preserves_health_when_gate_locations_move() -> void:
	var state := CampaignState.start(_db, 1, 0, 0)
	var world := _world()
	var wall := world.siege.fortress
	var legacy := SiegeBattle.new(_db.siege, _db.siege.march_field(), true)
	var stored := CampaignFort.snapshot(legacy)
	stored.erase("perimeter")
	var hp: Array = stored["walls"]
	var midpoint := hp.size() / 2
	var gate_hp := roundi(_db.siege.number("gate_hp"))
	var wall_hp := roundi(_db.siege.number("wall_hp"))
	hp.fill(wall_hp)
	hp[midpoint] = gate_hp / 2
	hp[0] = 0
	state.fort = stored
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), _db)
	assert_true(loaded != null, "the old one-gate checkpoint remains readable")
	if loaded == null:
		return
	CampaignFort.restore(world.siege, loaded.fort)
	assert_eq(wall.segments[0].hp, 0)
	assert_eq(wall.segments[1].hp, 0)
	assert_eq(wall.segments[midpoint * 2].hp, wall_hp / 2)
	for module in wall.segments:
		if module.gate:
			assert_eq(module.hp, gate_hp / 2)


func test_wide_ring_snapshot_migrates_gates_and_roster_to_short_modules() -> void:
	var state := CampaignState.start(_db, 1, 0, 0)
	var siege := SiegeBattle.new(_db.siege, _db.siege.march_field(), true)
	var old_wall := siege.fortress
	var gate := old_wall.ring.pieces[old_wall.ring.side_pieces + 4]
	gate.hp = 0
	state.fort = CampaignFort.snapshot(siege)
	var posted := -1
	for i in state.roster.size():
		if state.roster[i]["kind"] == "archer":
			posted = i
			state.roster[i]["wall"] = 17
			break
	assert_true(posted >= 0)
	if posted < 0:
		return
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), _db)
	assert_true(loaded != null, "wide ring snapshot loads")
	if loaded == null:
		return
	var walls: Array = loaded.fort["walls"]
	var perimeter: Array = loaded.fort["perimeter"]
	assert_eq(walls.size(), 26)
	var side := roundi(_db.siege.number("march_side_modules"))
	assert_eq(perimeter.size(), side * 2 + 26)
	assert_eq(perimeter[side + 9], 0)
	assert_eq(CampaignDeployment.modules_of(loaded.roster[posted]).size(), 2)
	var world := _world()
	CampaignFort.restore(world.siege, loaded.fort)
	var module := world.siege.fortress.segment(
		DataConvert.to_int(loaded.roster[posted].get("wall"), -1)
	)
	assert_true(module != null)
	assert_eq(world.siege.fortress.ring.run_of(module), SiegeRing.TOP)
	assert_true(CampaignCodec.decode(CampaignCodec.encode(loaded), _db) != null)


func test_earliest_ring_snapshot_migrates_four_side_segments() -> void:
	var state := CampaignState.start(_db, 1, 0, 0)
	var siege := SiegeBattle.new(_db.siege, _db.siege.march_field(), true)
	state.fort = CampaignFort.snapshot(siege)
	var wide: Array = state.fort["perimeter"]
	var narrow_side := 4
	var old: Array = wide.slice(0, narrow_side)
	old.append_array(wide.slice(8, 8 + 13))
	old.append_array(wide.slice(8 + 13, 8 + 13 + narrow_side))
	old[0] = 0
	state.fort["perimeter"] = old
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), _db)
	assert_true(loaded != null)
	if loaded == null:
		return
	var perimeter: Array = loaded.fort["perimeter"]
	assert_eq(perimeter.slice(0, 4), [0, 0, 0, 0])


func test_wide_towers_keep_legal_sites_and_integrated_towers_avoid_gates() -> void:
	var state := CampaignState.start(_db, 1, 0, 0)
	var siege := SiegeBattle.new(_db.siege, _db.siege.march_field(), true)
	siege.build_tower(4, &"arrow", 608)  # reserved by the new gate, but not by the old post site
	assert_true(WallTowerWorks.build(siege, 6, &"arrow"))
	state.fort = CampaignFort.snapshot(siege)
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), _db)
	assert_true(loaded != null)
	if loaded == null:
		return
	var world := _world()
	CampaignFort.restore(world.siege, loaded.fort)
	assert_eq(world.siege.towers.size(), 2)
	assert_true(world.siege.towers.has(608), "legal ordinary tower stays beside gate")
	var integrated := 0
	for tower: SiegeTower in world.siege.towers.values():
		var section := world.siege.fortress.segments[tower.section]
		if not section.tower_profile.is_empty():
			assert_false(section.gate)
			integrated += 1
	assert_eq(integrated, 1)


func test_river_and_two_gate_objective_do_not_add_more_gates_to_the_ring() -> void:
	var world := _world()
	var front := Battlefront.new(
		_db,
		{
			"faction": "empire",
			"weather": "clear",
			"terrain": "plain",
			"layout": "river",
			"objective": "gates"
		},
		false
	)
	front.install(world)
	var wall := world.siege.fortress
	assert_eq(_gates(wall).size(), 4)
	var front_gates := 0
	for section in wall.segments:
		if section.gate:
			front_gates += 1
	assert_eq(front_gates, 2)


func test_wall_popup_picks_a_rear_gate_and_occupied_gate_cannot_close() -> void:
	var world := _world()
	var wall := world.siege.fortress
	var gate := _gates(wall).back() as SiegeSegment
	var point := wall.center(gate)
	var panel := SiegePanel.new()
	tree.root.add_child(panel)
	panel.bind_scenario(world.siege)
	var popup := WallPopup.new()
	popup.siege_panel = panel
	tree.root.add_child(popup)
	var pick := BattleSpace.project(point, wall.height * 0.5)
	assert_true(popup.try_open(world, pick, Vector2(500, 320), Vector2(1280, 720)))
	assert_eq(popup._ring_section, gate.index)
	popup.free()
	panel.free()
	var checksum := SiegeAudit.checksum(world)
	world.siege.set_gate(world, ACTION.OPEN_GATE, gate.index)
	assert_true(gate.passable())
	assert_true(SiegeAudit.checksum(world) != checksum)
	world.spawn_squad(&"captain", 0, point, Vector2.RIGHT, 1)
	world.siege.set_gate(world, ACTION.CLOSE_GATE, gate.index)
	assert_true(gate.passable(), "cannot close through an occupant on the rear side")


func test_saved_player_works_on_a_new_foundation_are_preserved_without_allowing_new_ones() -> void:
	var world := _world()
	var siege := world.siege
	var x := siege.fortress.ring.rear_x
	var point := Vector2(x, 300.0)
	assert_false(siege.works.blocker(FieldWorks.WALL, point, false).is_empty())
	var row := {
		"x": x, "y": point.y, "across": false, "hp": roundi(siege.catalog.number("field_wall_hp"))
	}
	assert_true(CampaignFort.restore_works(siege, {"walls": [row]}))
	assert_true(siege.works.wall_at(point) != null)
	assert_false(siege.works.restoring_saved)
	assert_false(CampaignFort.restore_works(siege, "malformed"))
	assert_false(siege.works.restoring_saved)
	assert_false(siege.works.blocker(FieldWorks.WALL, point + Vector2(0, 300), false).is_empty())


func test_rear_gate_mouse_buttons_keep_a_click_across_refresh_and_wait_for_the_next_tick() -> void:
	var world := _world()
	var wall := world.siege.fortress
	var gate := _gates(wall).back() as SiegeSegment
	world.spawn_squad(&"militia", 0, wall.face(gate, 0, 230.0), Vector2.LEFT)
	world.spawn_squad(&"militia", 1, wall.face(gate, 1, 230.0), Vector2.RIGHT)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 800)
	tree.root.add_child(viewport)
	var panel := SiegePanel.new()
	tree.root.add_child(panel)
	panel.hide()
	var popup := WallPopup.new()
	popup.siege_panel = panel
	viewport.add_child(popup)
	panel.bind_scenario(world.siege)
	var requests := SiegeRequests.new()
	panel.order_requested.connect(
		func(action: SiegeCommand.Action, target: int, profile: StringName, site: int) -> void:
			requests.request(action, target, profile, site, PackedInt32Array())
	)
	var point := BattleSpace.project(wall.center(gate), wall.height * 0.5)
	assert_true(popup.try_open(world, point, Vector2(450, 270), viewport.size))
	panel.update_scenario(world, [])
	popup.refresh(world)
	await frames(3)

	await _click_after_refresh(viewport, popup._ring_door, popup, world)
	assert_eq(requests.pending.size(), 1, "the door receives exactly one complete mouse click")
	assert_false(gate.leaves_open, "the queued command does not bypass paused simulation")
	requests.flush(world, null, false, world.queue_command)
	world.step()
	assert_true(
		gate.leaves_open,
		"door applies at tick %d, world result %d" % [world.tick, world.get_winner()]
	)
	assert_true(gate.passable(), "the opening leaves the grate raised")
	panel.update_scenario(world, [])
	popup.refresh(world)
	await frames(3)
	await _click_after_refresh(viewport, popup._ring_grate, popup, world)
	assert_eq(requests.pending.size(), 1, "the grate receives its own complete mouse click")
	requests.flush(world, null, false, world.queue_command)
	world.step()
	assert_false(gate.grate_raised)
	assert_false(gate.passable())
	for other in _gates(wall):
		if other != gate:
			assert_false(other.leaves_open)
			assert_true(other.grate_raised)
	viewport.free()
	panel.free()


func _click_after_refresh(
	viewport: SubViewport, button: Button, popup: WallPopup, world: SimWorld
) -> void:
	assert_true(
		button.visible and not button.disabled,
		(
			"%s available: visible=%s disabled=%s phase=%s"
			% [button.text, button.visible, button.disabled, world.siege.phase]
		)
	)
	var center := button.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = center
	viewport.push_input(motion, true)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = center
	click.pressed = true
	viewport.push_input(click, true)
	popup.refresh(world)
	await frames(1)
	var release := click.duplicate() as InputEventMouseButton
	release.pressed = false
	viewport.push_input(release, true)


func test_gate_picker_matches_map_corners_and_highlights_only_the_chosen_gate() -> void:
	var world := SimWorld.new(_db, 8, _db.siege.march_field(true))
	world.siege = SiegeBattle.new(_db.siege, world.bounds)
	var wall := world.siege.fortress
	var picker := SiegeGatePicker.new()
	tree.root.add_child(picker)
	picker.bind_wall(wall)
	assert_eq(picker.columns, 2)
	var expected: Array[StringName] = [&"Upper left", &"Upper right", &"Lower left", &"Lower right"]
	for gate in _gates(wall):
		var slot := SiegeGatePicker.map_slot(wall, gate)
		var button := picker._buttons[gate.index]
		assert_eq(button.get_index(), slot)
		assert_eq(button.text, str(TranslationServer.translate(expected[slot])))
		picker.mark(wall, gate.index)
		var bounds := picker.active_marker()
		assert_true(bounds.has_point(BattleSpace.project(wall.center(gate), wall.height)))
		assert_true(bounds.has_point(BattleSpace.project(wall.center(gate))))
		for other in _gates(wall):
			if other != gate:
				assert_false(bounds.has_point(BattleSpace.project(wall.center(other))))
	picker.hide()
	assert_false(picker.active_marker().has_area(), "hide the battlefield cue outside the gate tab")
	picker.free()


func test_gate_positions_have_clear_russian_labels() -> void:
	var world := SimWorld.new(_db, 9, _db.siege.march_field(true))
	world.siege = SiegeBattle.new(_db.siege, world.bounds)
	var wall := world.siege.fortress
	var old := TranslationServer.get_locale()
	TranslationServer.set_locale("ru")
	var expected: PackedStringArray = [
		"Слева сверху", "Справа сверху", "Слева снизу", "Справа снизу"
	]
	for gate in _gates(wall):
		assert_eq(SiegeGatePicker.label(wall, gate), expected[SiegeGatePicker.map_slot(wall, gate)])
	TranslationServer.set_locale(old)
