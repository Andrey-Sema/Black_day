extends TestCase
## A real Ridge pointer order must survive the signed save and the native dusk
## receipt, returning as a prepaid work on the next authored morning.
const SCENE := "res://scenes/sandbox/battle_sandbox.tscn"
const PROFILE := "ridge_native_camp_receipt_test"
const WORK := &"warehouse"
const OTHER := &"infirmary"


class LedgerProbe:
	extends CampaignLedger
	var observed: Array[Dictionary] = []

	func record(day: int, reason: String, amount: int) -> void:
		super.record(day, reason, amount)
		observed.append({"day": day, "reason": reason, "amount": amount})


var scene: BattleSession


func _cleanup() -> void:
	BattleSave.remove(BattleSave.story_path(PROFILE))
	if is_instance_valid(scene):
		scene.queue_free()
		await frames(3)


func test_ridge_camp_pointer_continue_and_dawn_receipt_stay_native() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	await _cleanup()
	await _check_camp_receipt()
	await _cleanup()


func _check_camp_receipt() -> void:
	if not await _launch():
		return
	var w := scene.world
	var price: int = w.assault_player.field_camp.offers[WORK]
	var before := w.assault_player.gold_left()
	var point := _available_site(w)
	if not point.is_finite():
		fail("authored Ridge needs an unoccupied camp plot")
		return
	if not await _place(point, before, price):
		return
	var exact := point.round()
	if not await _resume(exact, before - price):
		return
	# Dawn deliberately opens a fresh expedition budget, replacing yesterday's
	# entries. Observe the real debit before that reset without altering ledger state.
	var state := scene._campaign.state
	var original := CampaignCodec.encode(state)
	var probe := LedgerProbe.new()
	if not probe.read(state.ledger.to_array()):
		fail("the observer must start with an exact copy of the live ledger")
		return
	probe.observed.clear()
	state.ledger = probe
	assert_eq(CampaignCodec.encode(state), original, "observer must not alter the signed state")
	await _natural_dusk(exact, price, probe)


func _launch() -> bool:
	scene = (load(SCENE) as PackedScene).instantiate() as BattleSession
	scene.experimental_assault = true
	var hud := scene._hud
	hud.menu.allow_quit = false
	tree.root.add_child(scene)
	await _draw(3)
	hud.options.native_battles = true
	hud.menu.hide()
	scene._story.profile = StoryProfile.new()
	scene._story.profile.name = PROFILE
	scene._story.profile.completed = PackedStringArray([scene.db.story.start])
	scene._story.request("deploy", "ridge_pass")
	await _draw(3)
	scene.ticker.paused = true
	hud.campaign_panel._advance.pressed.emit()
	await _draw(3)
	if scene.runner == null or scene.runner.live == null or scene.world.cpp_generation <= 0:
		fail("the authored assault must open a live C++ owner, not script fallback")
		return false
	assert_eq(scene._campaign.state.day, 1)
	return true


func _arm(kind: StringName) -> bool:
	var panel := scene._hud.engines
	panel._camp_offers.select(StoryFieldCamp.BUILDINGS.find(kind))
	await _draw(1)
	if panel._camp_place.disabled:
		fail("the camp tool must offer " + String(kind))
		return false
	panel._camp_place.pressed.emit()
	await _draw(1)
	assert_true(panel.camp_armed())
	return panel.camp_armed()


func _place(point: Vector2, before: int, price: int) -> bool:
	if not await _arm(WORK):
		return false
	var w := scene.world
	var panel := scene._hud.engines
	_pointer(w.siege.keep.point, true)
	await _draw(2)
	assert_true(panel.camp_armed(), "outside-camp touch cannot complete an order")
	assert_eq(panel._camp_problem, "Build inside your expedition camp.")
	assert_eq(scene.replay.commands.size(), 0)
	assert_eq(w.assault_player.gold_left(), before)
	_pointer(point, false)
	await _draw(3)
	if scene.replay.commands.size() != 1:
		fail("the real fractional mouse click must produce a replayable purchase")
		return false
	var order := scene.replay.commands[0] as AssaultPlayerCommand
	if order == null:
		fail("the purchase must remain an assault command")
		return false
	assert_eq(order.point, point.round())
	scene.runner.collect()
	scene.runner.start(w.db.rules.camp.infirmary_ticks + 1)
	scene.runner.collect()
	await _draw(2)
	var field := w.assault_player.field_camp
	assert_eq(field.at(WORK), point.round())
	assert_eq(field.spent, price)
	assert_eq(w.assault_player.gold_left(), before - price)
	if not await _arm(OTHER):
		return false
	_pointer(point, true)
	await _draw(2)
	assert_true(panel.camp_armed(), "overlapping touch cannot launch a second building")
	assert_eq(panel._camp_problem, "The site is occupied.")
	assert_eq(scene.replay.commands.size(), 1)
	assert_eq(field.spent, price)
	assert_eq(w.assault_player.gold_left(), before - price)
	panel.cancel_camp()
	return true


func _resume(exact: Vector2, gold: int) -> bool:
	var old := scene.world
	var field := old.assault_player.field_camp
	var work: SiegeMachine = field.entries.get(WORK)
	if work == null or not work.active():
		fail("the real work must be standing before Save")
		return false
	var hp := work.hp
	var stock := field.powder_left
	var at_tick := old.tick
	var claim := BattleSave.Proof.claim(old)
	scene._save_battle()
	var path := BattleSave.story_path(PROFILE)
	var saved := BattleSave.read(path)
	if saved == null or not saved.latest or not saved.checksum.begins_with(BattleSave.Proof.DOMAIN):
		fail("the story slot must hold the signed native assault")
		return false
	assert_eq(saved.tick, at_tick)
	assert_eq(saved.checksum, claim)
	if not scene._load_battle(path, true):
		fail("Continue must run the original purchase in the new C++ owner")
		return false
	await _draw(3)
	var w := scene.world
	if scene.runner.live == null or w.cpp_generation == old.cpp_generation:
		fail("Continue must attach a different native generation")
		return false
	assert_false(BattleSave.exists(path), "Continue consumes its own checkpoint")
	assert_eq(w.cpp_ticks, at_tick)
	assert_eq(BattleSave.Proof.claim(w), claim)
	assert_eq(scene.replay.commands.size(), 1)
	field = w.assault_player.field_camp
	work = field.entries.get(WORK)
	if work == null:
		fail("Continue lost the built warehouse")
		return false
	assert_eq(field.at(WORK), exact)
	assert_eq(work.hp, hp)
	assert_eq(field.powder_left, stock)
	assert_eq(w.assault_player.gold_left(), gold)
	return true


func _natural_dusk(exact: Vector2, price: int, probe: LedgerProbe) -> void:
	var sim := scene.runner
	var w := sim.world
	sim.start(w.siege.assault_end - w.tick)
	while not sim.is_ready():
		await tree.process_frame
	await _draw(5)
	if w.get_winner() != 0 or w.cpp_ticks != w.tick or not sim.live.stopped.is_empty():
		fail("the unmodified native assault must reach a hold and withdraw to day two")
		return
	assert_empty(w.validate())
	var owner := sim.live.owner
	var receipt: Dictionary = owner._native.call(&"receipt", w.cpp_generation, w.tick)
	if receipt.is_empty():
		fail("the terminal owner must issue the native receipt")
		return
	var i := StoryFieldCamp.BUILDINGS.find(WORK)
	var sites: PackedVector2Array = receipt.camp_sites
	var hp: PackedInt64Array = receipt.camp_hp
	assert_eq(DataConvert.to_int(receipt.camp_spent), price)
	assert_eq(sites[i], exact)
	assert_true(hp[i] > 0, "the chosen far camp work survives the actual battle")
	await _next_morning(exact, hp[i], price, probe)


func _next_morning(exact: Vector2, hp: int, price: int, probe: LedgerProbe) -> void:
	var state := scene._campaign.state
	assert_eq(state.phase, CampaignState.Phase.MORNING)
	assert_eq(state.day, 2)
	_check_campaign_debit(probe, price)
	assert_eq(probe.entries.size(), 1, "dawn opens a fresh expedition budget")
	assert_eq(probe.entries[0].reason, "expedition")
	assert_false(state.expedition_works.has(WORK), "inherited works are not morning purchases")
	var front := state.expedition_front
	var sites: Dictionary = front.get("camp", {})
	var health: Dictionary = front.get("camp_hp", {})
	assert_eq(SquadCommand.read_point(sites.get(String(WORK))), exact)
	assert_eq(DataConvert.to_int(health.get(String(WORK))), hp)
	assert_empty(state.audit())
	assert_true(CampaignCodec.decode(CampaignCodec.encode(state), scene.db) != null)
	scene._hud.campaign_panel._advance.pressed.emit()
	await _draw(3)
	if scene.runner.live == null:
		fail("day two must accept the inherited site as a native assault")
		return
	var field := scene.world.assault_player.field_camp
	var work: SiegeMachine = field.entries.get(WORK)
	if work == null:
		fail("day two did not import the receipt's warehouse")
		return
	assert_true(WORK in field.inherited)
	assert_eq(field.at(WORK), exact)
	assert_eq(work.hp, hp)
	assert_eq(field.spent, 0, "an inherited building must never charge twice")
	_check_campaign_debit(probe, price)


func _check_campaign_debit(probe: LedgerProbe, price: int) -> void:
	var debits := 0
	var paid_at := -1
	var dawn_at := -1
	for i: int in probe.observed.size():
		var entry := probe.observed[i]
		if entry.reason == "build":
			debits += 1
			paid_at = i
			assert_eq(entry.day, 1)
			assert_eq(entry.amount, -price)
		elif entry.reason == "expedition" and entry.day == 2:
			dawn_at = i
	assert_eq(debits, 1, "the campaign records exactly one paid construction")
	assert_true(paid_at >= 0 and dawn_at > paid_at, "real debit must precede dawn's budget reset")


static func _available_site(w: SimWorld) -> Vector2:
	var zone := StoryFieldCamp.zone(w).grow(-65.0)
	var field := w.assault_player.field_camp
	for x in range(floori(zone.end.x) - 1, ceili(zone.position.x), -24):
		for y in range(ceili(zone.position.y), floori(zone.end.y), 24):
			var p := Vector2(x, y) + Vector2(0.25, 0.375)
			if field.blocker(w, WORK, p.round()).is_empty():
				return p
	return Vector2.INF


func _pointer(world_point: Vector2, touch: bool) -> void:
	var at := scene.get_global_transform_with_canvas() * BattleSpace.project(world_point)
	for down: bool in [true, false]:
		if touch:
			var tap := InputEventScreenTouch.new()
			tap.position = at
			tap.pressed = down
			scene.call("_unhandled_input", tap)
		else:
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.position = at
			click.pressed = down
			scene.call("_unhandled_input", click)


func _draw(count: int) -> void:
	for i in count:
		await tree.process_frame
		if is_instance_valid(scene) and DisplayServer.get_name() == "headless":
			scene.call("_on_frame_pre_draw")
