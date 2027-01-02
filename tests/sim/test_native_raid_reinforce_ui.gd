extends TestCase
## Real signed Salt Road day two raid. UI availability must use the same accepted
## command packet as the authoritative owner, not another troop-type allowlist.

const Orders = preload("res://src/core/siege_live_orders.gd")
const FIXTURE := "res://tests/sim/fixtures/salt_road_d2_night.json"
const NATIVE_BLOCKER := "The C++ battle cannot hire this squad right now."


func test_raid_panel_agrees_with_owner_and_clicks_a_real_hire() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _raid(db)
	if state == null:
		return
	var runner := _owner(db, state, 2900041)
	if runner == null:
		return
	var w := runner.world
	var owner := runner.live.owner
	var quotes := owner._quotes.duplicate()
	var opening := w.checksum()
	var gold := state.gold
	var panel := ReinforcePanel.new()
	panel.refresh(w, state)
	assert_true(panel.visible)
	var enabled := 0
	var admitted := 0
	for kind: StringName in panel._buttons:
		var card := panel._buttons[kind]
		var price: int = panel._prices[kind]
		var command := RaidHireCommand.create(w.tick + 1, kind, price)
		var takes := Orders.takes(w, owner, command)
		var local := (
			HolyOrders.raid_refusal(state, w, kind).is_empty()
			and w.supplies.raid_price(kind) >= 0
			and w.supplies.raid_price(kind) <= w.supplies.starting_gold - w.supplies.raid_spent()
		)
		assert_eq(not card.disabled, local and takes, str(kind))
		enabled += int(not card.disabled)
		admitted += int(local and takes)
		if local and not takes:
			assert_eq(str(card.get_meta("blocker", "")), NATIVE_BLOCKER, str(kind))
	assert_true(admitted > 0, "the real raid has at least one native hire")
	assert_eq(enabled, admitted)
	assert_eq(owner._quotes, quotes, "read-only query preserves the owner's quote table")
	assert_eq(w.checksum(), opening)
	assert_eq(state.gold, gold)
	assert_true(w._pending.is_empty(), "rendering the offers cannot queue an order")
	assert_eq(w.supplies.raid_spent(), 0)

	# Use a real accepted hire; the next authoritative tick pays/spawns it.
	var chosen: StringName = &"sapper"
	var button := panel._buttons.get(chosen) as Button
	if button == null or button.disabled:
		for kind: StringName in panel._buttons:
			if not panel._buttons[kind].disabled:
				chosen = kind
				button = panel._buttons[kind]
				break
	if button == null or button.disabled:
		panel.free()
		fail("No real hire enabled")
		return
	var debit: int = panel._prices[chosen]
	var accepted: Array[bool] = []
	panel.requested.connect(
		func(kind: StringName, price: int) -> void:
			accepted.append(runner.queue_command(RaidHireCommand.create(w.tick + 1, kind, price)))
	)
	button.pressed.emit()
	assert_eq(accepted, [true])
	runner.start(1)
	runner.collect()
	assert_eq(w.tick, 1)
	assert_eq(w.cpp_ticks, 1)
	assert_eq(w.supplies.raid_spent(), debit)
	assert_eq(w.supplies.raid_kinds, PackedStringArray([String(chosen)]))
	assert_true(runner.live.stopped.is_empty())
	assert_eq(runner.live.dropped, 0)
	assert_empty(w.validate())
	panel.free()


func test_same_quote_after_handover_and_stale_button() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _raid(db)
	if state == null:
		return
	var runner := _owner(db, state, 2900042)
	if runner == null:
		return
	var w := runner.world
	var panel := ReinforcePanel.new()
	tree.root.add_child(panel)
	panel.refresh(w, state)
	var requests: Array[Array] = []
	panel.requested.connect(
		func(kind: StringName, price: int) -> void: requests.append([kind, price])
	)
	var chosen: StringName = &""
	var fallback: Array[StringName] = []
	for kind: StringName in panel._buttons:
		var price: int = panel._prices[kind]
		var command := RaidHireCommand.create(w.tick + 1, kind, price)
		if (
			command.validate(w).is_empty()
			and HolyOrders.raid_refusal(state, w, kind).is_empty()
			and not Orders.takes(w, runner.live.owner, command)
		):
			fallback.append(kind)
			panel._buttons[kind].pressed.emit()
		elif not panel._buttons[kind].disabled:
			chosen = kind
	assert_true(requests.is_empty(), "unsupported offers cannot emit a request")
	assert_true(chosen != &"")
	if chosen == &"":
		panel.free()
		return

	var last_shown := panel._shown
	runner.hand_over()  # same battle, same gold/room, different authoritative owner
	panel.refresh(w, state)
	assert_eq(panel._shown, last_shown)
	for kind: StringName in fallback:
		assert_false(panel._buttons[kind].disabled, "fallback quotes still usable: " + String(kind))
	var old_button := panel._buttons[chosen]
	panel.refresh(w, state, false)
	old_button.pressed.emit()
	assert_true(requests.is_empty(), "hidden panel cannot dispatch stale requests")

	# Rebind a fresh real raid; queued_free does not immediately destroy the old button.
	var again := _raid(db)
	if again == null:
		panel.free()
		return
	var new_world := BattleSetup.from_replay(db, CampaignBattle.scenario(again, db))
	panel.refresh(new_world, again)
	old_button.pressed.emit()
	assert_true(requests.is_empty(), "detached button must not use the replacement's quote")
	var new_button := panel._buttons[chosen]
	assert_false(new_button.disabled)
	new_button.pressed.emit()
	assert_eq(requests, [[chosen, panel._prices[chosen]]])
	panel.free()
	await frames(2)


func _raid(db: GameDB) -> CampaignState:
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(FIXTURE), db, false, true)
	if state == null or not state.verified or not state.audit().is_empty():
		fail("The signed campaign fixture should load")
		return null
	if not CampaignBattle.begin(state, true):
		fail("The actual campaign raid should start")
		return null
	return state


func _owner(db: GameDB, state: CampaignState, generation: int) -> SimRunner:
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, generation):
		fail("The signed raid must admit on native: " + SiegeRefusal.text())
		return null
	return runner
