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


func _raid(db: GameDB, path: String = FIXTURE) -> CampaignState:
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(path), db, false, true)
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


## Real signed day-two Raven Keep with one forged kit. Exercise the actual
## sandbox's queued HUD callbacks, including a second click before its refresh.
func test_native_pause_keeps_quote_until_the_player_confirms_the_new_price() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var scene := _open_kit_scene()
	if scene == null:
		return
	_check_double_click(scene)
	scene.free()
	await frames(2)


func _open_kit_scene() -> BattleSession:
	const SCENE := "res://scenes/sandbox/battle_sandbox.tscn"
	const KIT_SOURCE := "res://tests/sim/fixtures/raven_keep_d2_night_one_kit.json"
	var scene := (load(SCENE) as PackedScene).instantiate() as BattleSession
	scene._hud.menu.allow_quit = false
	tree.root.add_child(scene)
	scene.set_process(false)
	scene.runner.collect()
	scene._hud.options.native_battles = true
	var state := _raid(scene.db, KIT_SOURCE)
	if state == null:
		scene.free()
		return null
	scene._campaign.state = state
	scene.scenario = 0
	scene._story.open = false
	scene._hud.menu.hide()
	scene.ticker.paused = true
	scene.call("_open_scenario")
	scene.runner.collect()
	if scene.runner.live == null or not scene._battle_active():
		fail("Signed kit raid must admit in the actual sandbox: " + SiegeRefusal.text())
		scene.free()
		return null
	return scene


func _check_double_click(scene: BattleSession) -> void:
	const KIND := &"militia"
	const PRICE_CHANGED := "Raid hire price changed. Wait for the next tick and confirm the new quote."
	var w := scene.world
	var state := scene._campaign.state
	var runner := scene.runner
	var panel := scene._hud.reinforce
	panel.refresh(w, state)
	var card := panel._buttons.get(KIND) as Button
	var prices := w.supplies.raid_quote(KIND)
	var gold := state.gold
	assert_eq(w.tick, 0)
	assert_eq(w.supplies.raid_kits(), 1)
	assert_true(w.supplies.raid_room >= 2)
	assert_true(prices[0] > prices[1] and prices[1] > 0)
	assert_true(card != null and not card.disabled)
	if card == null or card.disabled:
		return
	var received: Array[Array] = []
	panel.requested.connect(
		func(kind: StringName, price: int) -> void: received.append([kind, price])
	)
	# Both callbacks see the same displayed, discounted quote before the next
	# collected frame. The authoritative runner must reject the second.
	var old_shown := panel._shown
	var old_native := panel._shown_native.duplicate()
	assert_eq(panel._prices[KIND], prices[1])
	card.pressed.emit()
	card.pressed.emit()
	assert_eq(received, [[KIND, prices[1]], [KIND, prices[1]]])
	scene._flush_support_orders()
	assert_eq(runner.refusal, PRICE_CHANGED)
	assert_eq(scene._campaign.notice, PRICE_CHANGED, "actual HUD submission gives the exact reason")
	scene._hud.refresh_campaign(state, w, scene._campaign.notice, scene._campaign.changes)
	assert_true(scene._hud.campaign_panel._notice.text.contains(UiText.t(PRICE_CHANGED)))
	assert_eq(w._pending.size(), 1)
	assert_eq(BattleWitness.taken_orders(scene.replay).size(), 1)
	assert_eq(w.supplies.raid_spent(), 0)
	assert_eq(w.supplies.raid_kits_used, 0)
	assert_eq(state.gold, gold)
	# No tick, no actual debit: the previous gold/room cache key is identical.
	panel.refresh(w, state)
	assert_eq(panel._shown, old_shown)
	assert_true(panel._shown_native != old_native, "the pending leaf changes the native cache key")
	assert_eq(panel._prices[KIND], prices[1], "do not silently reprice a stale click")
	assert_true(card.disabled, "same-pause reservation must invalidate the cached row")
	assert_eq(str(card.get_meta("blocker", "")), PRICE_CHANGED)
	card.mouse_entered.emit()
	assert_true(panel._notice.visible)
	assert_true(panel._notice.text.contains(UiText.t(PRICE_CHANGED)))
	var reservation := panel.tr("Queued hires: %d squads · %d g reserved until the next tick.")
	assert_true(panel._info.text.contains(reservation % [1, prices[1]]))
	var available := panel.tr("Gold %d · squads you may still hire tonight: %d")
	assert_true(
		panel._info.text.begins_with(available % [old_shown.x - prices[1], old_shown.y - 1])
	)
	card.pressed.emit()
	assert_eq(received.size(), 2, "the disabled card cannot send a third stale price")
	assert_true(scene._pending_reinforcements.is_empty())
	_check_fresh_quote(scene, card, prices, gold)


func _check_fresh_quote(scene: BattleSession, card: Button, prices: Array[int], gold: int) -> void:
	const KIND := &"militia"
	var w := scene.world
	var panel := scene._hud.reinforce
	var runner := scene.runner
	var state := scene._campaign.state
	runner.start(1)
	runner.collect()
	assert_eq(w.cpp_ticks, 1)
	assert_eq(w.supplies.raid_prices, PackedInt32Array([prices[1]]))
	assert_eq(w.supplies.raid_kits_used, 1)
	# An input captured on a held frame may reach the runner after the
	# original quote expires. It must never become the full-price order.
	scene._on_reinforcement(KIND, prices[1])
	scene._flush_support_orders()
	assert_eq(w._pending.size(), 0)
	assert_eq(
		scene._campaign.notice,
		"Raid hire price changed. Wait for the next tick and confirm the new quote."
	)
	assert_eq(BattleWitness.taken_orders(scene.replay).size(), 1)
	panel.refresh(w, state)
	assert_eq(panel._prices[KIND], prices[0])
	assert_false(card.disabled)
	assert_true(card.text.ends_with("%d g" % prices[0]))
	var reservation := panel.tr("Queued hires: %d squads · %d g reserved until the next tick.")
	assert_false(panel._info.text.contains(reservation % [1, prices[1]]))
	var available := panel.tr("Gold %d · squads you may still hire tonight: %d")
	assert_eq(
		panel._info.text,
		available % [w.supplies.starting_gold - prices[1], w.supplies.raid_room - 1]
	)
	card.pressed.emit()
	scene._flush_support_orders()
	assert_eq(w._pending.size(), 1)
	assert_eq(scene._campaign.notice, "", "accepting the fresh quote clears the stale warning")
	runner.start(1)
	runner.collect()
	assert_eq(w.cpp_ticks, 2)
	assert_eq(w.supplies.raid_prices, PackedInt32Array([prices[1], prices[0]]))
	assert_eq(w.supplies.raid_kits_used, 1)
	assert_eq(BattleWitness.taken_orders(scene.replay).size(), 2)
	assert_eq(state.gold, gold, "the campaign pays only at the actual raid receipt")
	assert_true(runner.live.stopped.is_empty())
	assert_eq(runner.live.dropped, 0)
	assert_empty(w.validate())


## Real zero-kit Salt Road: two accepted leaves may occupy all the room even
## before the next tick debits the treasury. A third button must say why.
func test_native_pause_reports_reserved_squad_slots() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _raid(db)
	if state == null:
		return
	var runner := _owner(db, state, 2900043)
	if runner == null:
		return
	var w := runner.world
	var panel := ReinforcePanel.new()
	panel.refresh(w, state)
	_check_slot_reservation(runner, panel, state)
	panel.free()


func _check_slot_reservation(
	runner: SimRunner, panel: ReinforcePanel, state: CampaignState
) -> void:
	const KIND := &"sapper"
	const RESERVED := "No more squads tonight: slots already reserved."
	var w := runner.world
	var room := w.supplies.raid_room
	var card := panel._buttons.get(KIND) as Button
	assert_true(card != null and not card.disabled)
	assert_true(room > 0)
	if card == null or card.disabled or room <= 0:
		return
	var accepted: Array[bool] = []
	panel.requested.connect(
		func(kind: StringName, price: int) -> void:
			accepted.append(runner.queue_command(RaidHireCommand.create(w.tick + 1, kind, price)))
	)
	var quote: int = panel._prices[KIND]
	var shown := panel._shown
	for i in room:
		card.pressed.emit()
		assert_true(accepted[-1], runner.refusal)
		if not accepted[-1]:
			return
		panel.refresh(w, state)
	assert_eq(w.supplies.raid_spent(), 0)
	assert_eq(panel._shown, shown)
	assert_eq(w._pending.size(), room)
	assert_true(panel.visible, "explain the accepted reservation during pause")
	assert_true(card.disabled)
	assert_eq(str(card.get_meta("blocker", "")), RESERVED)
	var available := panel.tr("Gold %d · squads you may still hire tonight: %d")
	assert_true(panel._info.text.begins_with(available % [shown.x - room * quote, 0]))
	card.pressed.emit()
	assert_eq(accepted.size(), room)
	runner.start(1)
	runner.collect()
	assert_eq(w.supplies.raid_spent(), quote * room)
	assert_eq(w.cpp_ticks, 1)
	panel.refresh(w, state)
	assert_false(panel.visible, "no slots remain after the real tick")
	assert_eq(runner.live.dropped, 0)


## Use a signed actual raid and fixed test-only costs (not the current balance)
## so each offer alone fits the purse but two pending together do not.
func test_pending_reservation_explains_insufficient_gold_without_repricing() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	const KIT_SOURCE := "res://tests/sim/fixtures/raven_keep_d2_night_one_kit.json"
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	db.get_unit(&"sapper").cost_gold = 4000
	db.get_unit(&"medic").cost_gold = 4000
	db.rules.town.armory_kit_percent = 0
	var state := _raid(db, KIT_SOURCE)
	if state == null:
		return
	var runner := _owner(db, state, 2900044)
	if runner == null:
		return
	var panel := ReinforcePanel.new()
	_check_gold_reservation(runner, panel, state)
	panel.free()


func _check_gold_reservation(
	runner: SimRunner, panel: ReinforcePanel, state: CampaignState
) -> void:
	const RESERVED := "Not enough gold after the pending raid hires."
	var w := runner.world
	var gold := w.supplies.starting_gold
	assert_true(gold >= 4000 and gold < 8000)
	panel.refresh(w, state)
	var sapper := panel._buttons[&"sapper"]
	var medic := panel._buttons[&"medic"]
	assert_false(sapper.disabled)
	assert_false(medic.disabled)
	assert_eq(panel._prices[&"sapper"], 4000)
	assert_eq(panel._prices[&"medic"], 4000)
	var accepted: Array[bool] = []
	panel.requested.connect(
		func(kind: StringName, price: int) -> void:
			accepted.append(runner.queue_command(RaidHireCommand.create(w.tick + 1, kind, price)))
	)
	sapper.pressed.emit()
	assert_eq(accepted, [true])
	panel.refresh(w, state)
	assert_eq(w.supplies.raid_spent(), 0)
	assert_eq(w._pending.size(), 1)
	assert_eq(panel._prices[&"medic"], 4000)
	assert_true(medic.disabled)
	assert_eq(str(medic.get_meta("blocker", "")), RESERVED)
	medic.mouse_entered.emit()
	assert_true(panel._notice.visible)
	assert_true(panel._notice.text.contains(UiText.t(RESERVED)))
	var available := panel.tr("Gold %d · squads you may still hire tonight: %d")
	assert_true(panel._info.text.begins_with(available % [gold - 4000, w.supplies.raid_room - 1]))
	medic.pressed.emit()
	assert_eq(accepted, [true], "the disabled budget offer cannot emit")
	runner.start(1)
	runner.collect()
	panel.refresh(w, state)
	assert_eq(w.supplies.raid_spent(), 4000)
	assert_eq(w.cpp_ticks, 1)
	assert_eq(panel._info.text, available % [gold - 4000, w.supplies.raid_room - 1])
	assert_eq(runner.live.dropped, 0)
