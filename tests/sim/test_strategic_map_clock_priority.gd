extends TestCase
## Actual UI input during a drawn-but-not-yet-committed strategic minute.
## A contact produced by the signed scheduler outranks a later player action.

const TX = preload("res://src/core/story_strategic_transactions.gd")
const ROAD = preload("res://src/core/story_strategic_transactions_road.gd")
const STORE = preload("res://src/core/story_campaign_checkpoint.gd")
const RUN := "map_action_clock_priority"
const ENEMY := "union_riders"
const TARGET := "north_track"
const ENEMY_ARRIVAL := 23
var _screen: StrategicMapScreen
var _campaign: StrategicCampaign


func after_each() -> void:
	if is_instance_valid(_screen):
		_screen.queue_free()
	await frames(3)


func _fixture(contact: bool, empty: bool = false, gold: int = 100) -> StrategicChapter:
	var raw: Dictionary = DataConvert.parse_json(
		FileAccess.get_file_as_string(StrategicChapter.EXPANDED_PATH)
	)
	raw["armies"][0]["party"] = [] if empty else ["militia"]
	raw["stocks"]["player_gold"] = {"gold": gold}
	raw["stocks"]["fork_muster_stock"] = {"powder": 9}
	raw["orders"] = []
	if contact:
		raw["orders"] = [
			{
				"id": "clock_priority_contact",
				"minute": 3,
				"army": ENEMY,
				"route": ["river_mill", "south_track", "west_fork"]
			}
		]
	raw["live_road"] = {
		"pursuers": [ENEMY],
		"scout_minutes": 5,
		"scout_memory_minutes": 8,
		"pursuit_horizon_minutes": 20,
		"convoy_capacity": {"powder": 10, "supplies": 5}
	}
	for road: Dictionary in raw["roads"]:
		road["minutes"] = 10
	for site: Dictionary in raw["holdings"]["sites"]:
		for grant: Dictionary in site["yields"]:
			grant["amounts"] = {"gold": 11}
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	db.get_unit(&"militia").cost_gold = 17
	db.get_unit(&"militia").squad_size = 4
	return StrategicChapter.parse(JSON.stringify(raw), db)


func _open(chapter: StrategicChapter, slot: String) -> void:
	assert_empty(chapter.errors)
	_campaign = StrategicCampaign.begin(chapter, RUN, slot)
	assert_true(_campaign != null)
	if _campaign == null:
		return
	_screen = StrategicMapScreen.new()
	tree.root.add_child(_screen)
	_screen.set_process(false)
	_screen.size = Vector2(1280, 720)
	_screen.open(_campaign)
	await frames(4)


func _signed() -> PackedByteArray:
	return FileAccess.get_file_as_bytes(
		STORE.slot_path(_campaign.snapshot.run_id, _campaign.snapshot.slot_id)
	)


func _draw_minutes(seconds: float) -> int:
	_screen._pause.pressed.emit()
	assert_false(_screen._paused)
	var before := _signed()
	_screen._process(seconds)
	assert_true(_screen._elapsed >= 1.0 and _screen._elapsed < 30.0)
	assert_eq(_campaign.snapshot.turn.minute(), 0)
	assert_eq(_signed(), before, "drawn clock has not written a step yet")
	return floori(_screen._elapsed)


func _oracle(minutes: int) -> StoryStrategicSnapshot:
	var before := _signed()
	var expected := TX.advance(_campaign.snapshot, minutes)
	assert_true(expected != null, "independent owner advance")
	assert_eq(_signed(), before)
	return expected


func _expect_contact(expected: StoryStrategicSnapshot) -> void:
	assert_eq(expected.turn.minute(), ENEMY_ARRIVAL)
	assert_false(expected.turn.pending_encounter().is_empty())
	assert_eq(expected.turn.position(_campaign.chapter.army).get("node"), "west_fork")
	assert_eq(
		_campaign.snapshot.write(), expected.write(), "the signed scheduler's contact must win"
	)
	assert_eq(
		_signed(),
		STORE.encode_strategic(RUN, _campaign.snapshot.slot_id, expected).to_utf8_buffer()
	)
	assert_true(_screen._contact.visible and _screen._contact.active())
	assert_true(_screen._paused)
	assert_false(_campaign.snapshot.turn.is_marching(_campaign.chapter.army))


func test_confirming_selected_route_after_play_commits_displayed_whole_minutes_first() -> void:
	await _open(_fixture(false), "ordinary_march")
	if _campaign == null:
		return
	_screen.select_place(TARGET)
	assert_false(_screen._confirm.disabled)
	var elapsed := _draw_minutes(1.5)
	assert_eq(elapsed, 14)
	var advanced := _oracle(elapsed)
	if advanced == null:
		return
	var route: PackedStringArray = _screen._preview["route"]
	var mission := str(_screen._preview["mission"])
	var expected := TX.plan(advanced, _campaign.chapter.army, route, mission)
	assert_true(expected != null)
	if expected == null:
		return
	_click(_screen._confirm)
	await frames(2)
	assert_true(_campaign.snapshot.write() == expected.write(), "march begins after the drawn time")
	assert_eq(
		_signed(),
		STORE.encode_strategic(RUN, _campaign.snapshot.slot_id, expected).to_utf8_buffer()
	)
	assert_eq(_campaign.snapshot.turn.minute(), 14)
	assert_true(_campaign.snapshot.turn.is_marching(_campaign.chapter.army))


func test_confirming_a_stale_route_cannot_preempt_a_real_drawn_contact() -> void:
	await _open(_fixture(true), "contact_march")
	if _campaign == null:
		return
	_screen.select_place(TARGET)
	assert_false(_screen._confirm.disabled)
	var elapsed := _draw_minutes(2.8)
	assert_eq(elapsed, 26)
	var expected := _oracle(elapsed)
	if expected == null:
		return
	_click(_screen._confirm)
	await frames(2)
	_expect_contact(expected)
	var at_contact := _signed()
	assert_false(DataConvert.to_bool(_campaign.march_quote(TARGET).get("ok")))
	_screen.confirm_march()
	assert_true(_signed() == at_contact, "stale second click cannot issue an order after contact")


func test_paid_base_panel_cannot_obscure_contact_created_by_its_clock_flush() -> void:
	await _open(_fixture(true), "contact_base")
	if _campaign == null:
		return
	assert_true(_screen._retinue.base_button.visible)
	assert_true(DataConvert.to_bool(_campaign.recruit_quote().get("ok")))
	var elapsed := _draw_minutes(2.8)
	var expected := _oracle(elapsed)
	if expected == null:
		return
	_screen._retinue.base_button.pressed.emit()
	await frames(2)
	_expect_contact(expected)
	assert_false(_screen._retinue.base.visible, "contact cannot be covered by a paid modal")
	assert_true(_screen._retinue.base_button.disabled)
	var at_contact := _signed()
	if _screen._retinue.base.visible:
		_screen._retinue.base._recruit_button.pressed.emit()
		await frames(2)
	assert_true(_signed() == at_contact, "no purchase during the interrupted modal")
	assert_eq(_campaign.gold(), 100)


func test_readiness_wait_stops_at_contact_before_any_dawn_or_muster() -> void:
	await _open(_fixture(true, true, 0), "contact_wait")
	if _campaign == null:
		return
	_screen.select_place(TARGET)
	assert_eq(_screen._readiness.kind, "wait")
	assert_eq(_screen._readiness.wait_minute, StrategicTurn.DAY_MINUTES)
	var elapsed := _draw_minutes(2.8)
	var expected := _oracle(elapsed)
	if expected == null:
		return
	_screen._readiness.button.pressed.emit()
	await frames(4)
	_expect_contact(expected)
	assert_false(_screen._skip.active)
	assert_false(_screen._retinue.base.visible)
	assert_eq(_campaign.gold(), 0)


func _expect_road_action(expected: StoryStrategicSnapshot) -> void:
	assert_true(expected != null)
	if expected == null:
		return
	assert_true(_campaign.snapshot.write() == expected.write(), "exact clock then road action")
	assert_true(
		(
			_signed()
			== STORE.encode_strategic(RUN, _campaign.snapshot.slot_id, expected).to_utf8_buffer()
		),
		"exact signed owner bytes"
	)
	assert_eq(_campaign.snapshot.turn.minute(), 14)
	assert_false(_screen._paused, "successful road action preserves running calendar")


func test_scout_dispatch_starts_at_the_displayed_minute_not_in_the_past() -> void:
	await _open(_fixture(false), "scout_clock")
	if _campaign == null:
		return
	assert_false(_screen._road._scout.disabled)
	var advanced := _oracle(_draw_minutes(1.5))
	if advanced == null:
		return
	var expected := ROAD.step(advanced, {"kind": "scout"})
	_screen._road._scout.pressed.emit()
	_expect_road_action(expected)
	assert_eq(_campaign.road_scout()["due_minute"], 19)


func test_scout_dispatch_cannot_preempt_contact_already_due_on_the_drawn_clock() -> void:
	await _open(_fixture(true), "scout_contact")
	if _campaign == null:
		return
	assert_false(_screen._road._scout.disabled)
	var expected := _oracle(_draw_minutes(2.8))
	if expected == null:
		return
	_screen._road._scout.pressed.emit()
	await frames(2)
	_expect_contact(expected)
	assert_eq(_campaign.road_scout()["due_minute"], -1)


func _load_four() -> void:
	assert_true(_screen._road._transfer.visible)
	_screen._road._resource.select(0)
	_screen._road._amount.value = 4.0
	assert_false(_screen._road._load.disabled)


func test_convoy_moves_exact_requested_stock_at_the_displayed_minute() -> void:
	await _open(_fixture(false), "cargo_clock")
	if _campaign == null:
		return
	_load_four()
	var advanced := _oracle(_draw_minutes(1.5))
	if advanced == null:
		return
	var expected := ROAD.step(
		advanced, {"kind": "transfer", "resource": "powder", "amount": 4, "load": true}
	)
	_screen._road._load.pressed.emit()
	_expect_road_action(expected)
	assert_eq(_campaign.road_convoy()["carried"]["powder"], 4)
	assert_eq(_campaign.road_convoy()["stock"]["powder"], 5)


func test_convoy_cannot_take_stock_after_contact_already_due_on_drawn_clock() -> void:
	await _open(_fixture(true), "cargo_contact")
	if _campaign == null:
		return
	_load_four()
	var expected := _oracle(_draw_minutes(2.8))
	if expected == null:
		return
	_screen._road._load.pressed.emit()
	await frames(2)
	_expect_contact(expected)
	assert_eq(_campaign.carried_powder(), 0)
	assert_eq(_campaign.snapshot.estate.treasury.balance("fork_muster_stock", "powder"), 9)


func test_new_pending_battle_precedes_base_but_deliberate_reopening_is_legal() -> void:
	var raw: Dictionary = DataConvert.parse_json(
		FileAccess.get_file_as_string(StrategicChapter.PATH)
	)
	raw["armies"][0]["node"] = "river_post"
	raw["armies"][0]["party"] = ["militia"]
	raw["stocks"]["player_gold"] = {"gold": 100}
	raw["orders"] = []
	for road: Dictionary in raw["roads"]:
		road["minutes"] = 10
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	db.get_unit(&"militia").cost_gold = 17
	db.get_unit(&"militia").squad_size = 4
	var chapter := StrategicChapter.parse(JSON.stringify(raw), db)
	await _open(chapter, "arrival_base")
	if _campaign == null:
		return
	_screen.select_place("quarry_post")
	_screen.confirm_march()
	assert_true(_campaign.snapshot.turn.is_marching(chapter.army))
	assert_true(_screen._retinue.base_button.visible and not _screen._retinue.base_button.disabled)
	_screen._process(1.1)
	assert_eq(floori(_screen._elapsed), 10)
	var expected := _oracle(10)
	if expected == null:
		return
	assert_true(expected.pending_request() != null)
	_screen._retinue.base_button.pressed.emit()
	await frames(2)
	assert_eq(_campaign.snapshot.turn.minute(), 10)
	assert_true(_campaign.snapshot.pending_request() != null)
	assert_true(_campaign.snapshot.write() == expected.write())
	assert_true(
		(
			_signed()
			== STORE.encode_strategic(RUN, _campaign.snapshot.slot_id, expected).to_utf8_buffer()
		)
	)
	assert_false(
		_screen._retinue.base.visible,
		"first pending battle must not be covered by a stale base click"
	)
	assert_true(_screen._fight.visible)
	var before := _signed()
	_screen._retinue.base_button.pressed.emit()  # deliberate action on current pending battle
	await frames(2)
	assert_true(
		_screen._retinue.base.visible, "paid replenishment while waiting for battle remains legal"
	)
	assert_true(DataConvert.to_bool(_campaign.recruit_quote().get("ok")))
	assert_true(_signed() == before)


func _click(target: Control) -> void:
	var center := target.get_global_rect().get_center()
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = center
		event.pressed = pressed
		tree.root.push_input(event, true)
