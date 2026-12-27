extends TestCase
## Real gate geometry, but fixed HP, repair rate, seed, and engineers, independent of balance.
## Tests drive the same projected map pick, Control mouse events and SiegeRequests as the HUD.

const A := SiegeCommand.Action
const FIXTURE_MAX_HP := 260
const FIXTURE_REPAIR := 17
const FIXTURE_SEED := 1927
const ENGINEER := (
	"sapper,special,2,melee,80,0,24,9,6,blunt,"
	+ "0,22,1,90,none,0,0,0,0,1,1,90,70,infantry|sapper,\n"
)
const WATCH := (
	"militia,swords,1,melee,95,0,22,9,6,blade," + "0,22,1,90,none,0,0,0,0,1,1,80,70,infantry,\n"
)


class Widgets:
	var viewport := SubViewport.new()
	var panel := SiegePanel.new()
	var popup := WallPopup.new()
	var requests := SiegeRequests.new()
	var ids := PackedInt32Array()


func _world(shape: int) -> SimWorld:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	db.units[&"sapper"] = make_db(ENGINEER).get_unit(&"sapper")
	db.units[&"militia"] = make_db(WATCH).get_unit(&"militia")
	db.siege.rules["gate_hp"] = float(FIXTURE_MAX_HP)
	db.siege.rules["repair"] = float(FIXTURE_REPAIR)
	db.siege.rules["corner_archers"] = 0.0
	var world := SimWorld.new(db, FIXTURE_SEED, db.siege.march_field(true, true))
	world.siege = SiegeBattle.new(db.siege, world.bounds)
	world.siege.fortress.reshape(db.siege, shape)
	world.supplies = BattleSupplies.new({"smithy_working": true}, db.rules.economy)
	return world


func _widgets(world: SimWorld) -> Widgets:
	var ui := Widgets.new()
	ui.viewport.size = Vector2i(1280, 800)
	tree.root.add_child(ui.viewport)
	tree.root.add_child(ui.panel)
	ui.panel.hide()
	ui.panel.bind_scenario(world.siege)
	ui.popup.siege_panel = ui.panel
	ui.viewport.add_child(ui.popup)
	ui.panel.order_requested.connect(
		func(action: SiegeCommand.Action, target: int, profile: StringName, site: int) -> void:
			ui.requests.request(action, target, profile, site, ui.ids)
	)
	return ui


func _clean(ui: Widgets) -> void:
	ui.viewport.free()
	ui.panel.free()


func _gate_at(ui: Widgets, world: SimWorld, pick: Vector2, gate: SiegeSegment, shape: int) -> bool:
	var picked := ui.popup.try_open(world, pick, Vector2(450, 270), ui.viewport.size)
	var detail := (
		"castle %d, gate %d, pick %s, got %d" % [shape, gate.index, pick, ui.popup._ring_section]
	)
	assert_true(picked and ui.popup._ring_section == gate.index, detail)
	return picked and ui.popup._ring_section == gate.index


func _breach_caption(world: SimWorld, gate: SiegeSegment) -> Vector2:
	var wall := world.siege.fortress
	var center := BattleSpace.project(wall.center(gate), wall.height)
	var count := SiegeView.held_labels.size()
	var held := SiegeView.hold_labels
	SiegeView.hold_labels = true
	SiegeView._section_status(null, gate, center)
	SiegeView.hold_labels = held
	var marker: Array = SiegeView.held_labels[count]
	SiegeView.held_labels.resize(count)
	assert_eq(marker[1], "BREACH")
	var origin: Vector2 = marker[0]
	return origin + Vector2(10, -5)


func test_the_visible_breach_caption_picks_its_side_aperture_on_all_seven_castles() -> void:
	for shape in range(1, 8):
		var world := _world(shape)
		var wall := world.siege.fortress
		assert_eq(wall.side_gates.size(), 2)
		var ui := _widgets(world)
		for gate in wall.side_gates:
			world.siege.damage_wall(world, gate, FIXTURE_MAX_HP)
			assert_eq(gate.hp, 0)
			_gate_at(ui, world, _breach_caption(world, gate), gate, shape)
		_clean(ui)


func test_sapper_can_click_live_repair_on_every_destroyed_side_gate() -> void:
	for shape in range(1, 8):
		var world := _world(shape)
		var ui := _widgets(world)
		world.spawn_squad(&"militia", 1, world.bounds.end - Vector2(80, 80), Vector2.LEFT, 1)
		for gate in world.siege.fortress.side_gates:
			await _repair_after_click(world, ui, gate, shape)
		_clean(ui)


func _repair_after_click(world: SimWorld, ui: Widgets, gate: SiegeSegment, shape: int) -> void:
	var wall := world.siege.fortress
	world.siege.damage_wall(world, gate, FIXTURE_MAX_HP)
	# Also verify the rubble itself is still clickable, independently of the label.
	if not _gate_at(ui, world, BattleSpace.project(wall.center(gate)), gate, shape):
		return
	ui.popup.refresh(world)
	var repair: Button = ui.popup._buttons[A.REPAIR]
	assert_true(repair.visible, "castle %d, gate %d: no live Repair button" % [shape, gate.index])
	assert_true(repair.disabled and repair.tooltip_text.contains(UiText.t(UiHints.NEEDS_SAPPERS)))
	var near := WallGarrison.foot(wall, gate, 13.0)
	var sapper := world.spawn_squad(&"sapper", 0, near, Vector2.RIGHT, 1)
	var squads: Array[SimSquad] = [sapper]
	ui.ids = PackedInt32Array([sapper.id])
	world.supplies.smithy_working = false
	ui.popup.refresh(world, null, squads)
	assert_true(
		repair.disabled and repair.tooltip_text.contains(UiText.t(CampaignSmithy.GATE_LOCK))
	)
	world.supplies.smithy_working = true
	ui.panel.update_scenario(world, squads)
	ui.popup.refresh(world, null, squads)
	assert_false(ui.panel._gate_repair.disabled, "main gate tab offers the same repair")
	assert_false(repair.disabled, "popup repair enabled only for eligible work")
	if not await _mouse_order(world, ui, repair, gate.index, A.REPAIR, squads):
		return
	assert_eq(gate.hp, 0, "input does not directly mend the simulation")
	assert_eq(ui.requests.pending[0].squad_ids, ui.ids)
	ui.requests.flush(world, null, false, world.queue_command)
	assert_eq(gate.hp, 0, "paused gate cannot be repaired before the next tick")
	world.step()
	assert_eq(gate.hp, FIXTURE_REPAIR, "first repair pulse uses the fixed fixture value")
	assert_false(gate.passable())
	assert_false(gate.leaves_open)
	assert_true(gate.grate_raised)


func test_all_four_mechanism_clicks_target_only_the_selected_side_gate() -> void:
	for shape in range(1, 8):
		var world := _world(shape)
		var wall := world.siege.fortress
		var ui := _widgets(world)
		world.spawn_squad(&"militia", 0, wall.courtyard_bounds().get_center(), Vector2.RIGHT, 1)
		world.spawn_squad(&"militia", 1, world.bounds.end - Vector2(80, 80), Vector2.LEFT, 1)
		for gate in wall.side_gates:
			await _mechanisms(world, ui, gate, shape)
		_clean(ui)


func _mechanisms(world: SimWorld, ui: Widgets, gate: SiegeSegment, shape: int) -> void:
	var wall := world.siege.fortress
	var roof := BattleSpace.project(wall.center(gate), wall.height)
	if not _gate_at(ui, world, roof, gate, shape):
		return
	var rows: Array[int] = [FortressChunks.section_row(gate, world.tick)]
	for action: SiegeCommand.Action in [A.OPEN_GATE, A.LOWER_GRATE, A.RAISE_GRATE, A.CLOSE_GATE]:
		var control := (
			ui.popup._ring_door if action in [A.OPEN_GATE, A.CLOSE_GATE] else ui.popup._ring_grate
		)
		var old := gate.passable()
		ui.panel.update_scenario(world, [])
		ui.popup.refresh(world)
		if not await _mouse_order(world, ui, control, gate.index, action):
			return
		assert_eq(gate.passable(), old, "the button queues instead of applying an order")
		ui.requests.flush(world, null, false, world.queue_command)
		world.step()
		assert_eq(gate.passable(), action in [A.OPEN_GATE, A.RAISE_GRATE])
		assert_eq(gate.leaves_open, action != A.CLOSE_GATE)
		assert_eq(gate.grate_raised, action != A.LOWER_GRATE)
		rows.append(FortressChunks.section_row(gate, world.tick))
		for other in wall.all_gates:
			if other != gate:
				assert_false(other.passable(), "unselected gate stays closed")
	assert_true(rows[0] != rows[1] and rows[1] != rows[2], "gate art cache sees both mechanisms")
	assert_eq(rows[1], rows[3])
	assert_eq(rows[0], rows[4])


func _mouse_order(
	world: SimWorld,
	ui: Widgets,
	button: Button,
	target: int,
	action: SiegeCommand.Action,
	squads: Array[SimSquad] = []
) -> bool:
	await frames(2)
	if not button.visible or button.disabled:
		fail("gate %d: action %d unavailable" % [target, action])
		return false
	var center := button.get_global_rect().get_center()
	var hover := InputEventMouseMotion.new()
	hover.position = center
	ui.viewport.push_input(hover, true)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = center
	click.pressed = true
	ui.viewport.push_input(click, true)
	assert_true(ui.requests.pending.is_empty(), "press is not yet a complete click")
	ui.popup.refresh(world, null, squads)
	await frames(1)
	var release := click.duplicate() as InputEventMouseButton
	release.pressed = false
	ui.viewport.push_input(release, true)
	assert_eq(ui.requests.pending.size(), 1, "the click survives a HUD refresh")
	if ui.requests.pending.size() != 1:
		ui.requests.pending.clear()
		return false
	var command := ui.requests.pending[0]
	assert_eq(command.operation, action)
	assert_eq(command.target, target)
	return command.operation == action and command.target == target


func test_a_live_popup_does_not_take_the_gate_tab_blocker_of_a_different_gate() -> void:
	var world := _world(1)
	var wall := world.siege.fortress
	var gate := wall.side_gates[0]
	var other := wall.side_gates[1]
	var ui := _widgets(world)
	world.siege.damage_wall(world, other, FIXTURE_MAX_HP)
	assert_true(_gate_at(ui, world, BattleSpace.project(wall.center(gate), wall.height), gate, 1))
	ui.panel.choose_gate(other.index)
	ui.panel.update_scenario(world, [])
	ui.popup.refresh(world)
	assert_true(ui.panel._buttons[A.OPEN_GATE].disabled, "other gate is destroyed")
	assert_false(ui.popup._ring_door.disabled, "this gate is still working")
	assert_false(ui.popup._ring_grate.disabled, "this grate is still working")
	_clean(ui)


func test_destroyed_gate_with_a_sapper_does_not_report_obsolete_after_battle_rule() -> void:
	var world := _world(1)
	var wall := world.siege.fortress
	var gate := wall.side_gates[0]
	world.siege.damage_wall(world, gate, FIXTURE_MAX_HP)
	var sapper := world.spawn_squad(
		&"sapper", 0, WallGarrison.foot(wall, gate, 13.0), Vector2.RIGHT, 1
	)
	var order := SiegeCommand.create(1, A.REPAIR, gate.index, [sapper.id])
	assert_eq(OrderReasons.of(world, order), "")
	world.supplies.smithy_working = false
	assert_eq(OrderReasons.of(world, order), OrderReasons.SMITHY)
