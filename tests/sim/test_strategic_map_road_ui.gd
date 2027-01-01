extends TestCase
## Same production chart and public facade on a separate signed test slot.
## Fixed road times and convoy amounts make these interaction tests independent of balance.

const RUN := "road_map_ui"
const ENEMY := "union_riders"
const LOOK = preload("res://src/ui/strategic_map_look.gd")

var _screen: StrategicMapScreen
var _campaign: StrategicCampaign


func after_each() -> void:
	if is_instance_valid(_screen):
		_screen.queue_free()
	await frames(2)
	_screen = null


func _scenario() -> Dictionary:
	var raw: Dictionary = DataConvert.parse_json(
		FileAccess.get_file_as_string(StrategicChapter.PATH)
	)
	raw.erase("retinue")
	var stocks: Dictionary = raw["stocks"]
	stocks["player_gold"] = {"gold": 100, "powder": 3, "supplies": 1}
	stocks["union_gold"] = {"gold": 20, "powder": 2}
	stocks["river_stock"] = {"powder": 19, "supplies": 7}
	raw["live_road"] = {
		"pursuers": [ENEMY],
		"scout_minutes": 5,
		"scout_memory_minutes": 8,
		"pursuit_horizon_minutes": 20,
		"convoy_capacity": {"powder": 10, "supplies": 5},
	}
	for road: Dictionary in raw["roads"]:
		road["minutes"] = 10
	raw["orders"] = []
	return raw


func _open(raw: Dictionary, slot: String) -> bool:
	var chapter := StrategicChapter.parse(
		JSON.stringify(raw), GameDB.load_default(SimWorld.TICK_RATE)
	)
	assert_empty(chapter.errors)
	_campaign = StrategicCampaign.begin(chapter, RUN, slot)
	assert_true(_campaign != null)
	if _campaign == null:
		return false
	_screen = StrategicMapScreen.new()
	tree.root.add_child(_screen)
	_screen.size = Vector2(1280, 720)
	_screen.set_process(false)
	_screen.open(_campaign)
	await frames(4)
	return true


func test_scout_controls_reveal_only_a_stamped_sighting() -> void:
	if not await _open(_scenario(), "scout"):
		return
	var road := _screen._road
	assert_true(road.visible and not road._scout.disabled)
	assert_eq(_screen.board.marker(ENEMY), Vector2.ZERO, "never read hidden motion for drawing")
	assert_true(road._intel.text.contains(tr("Enemy positions are unknown.")))
	road._scout.pressed.emit()
	assert_true(road._scout.disabled and road.scouting())
	assert_eq(_campaign.road_scout()["due_minute"], 5)
	_screen.select_place("river_post")
	assert_true(_screen._confirm.disabled, "the dispatch site waits for its scouts")
	_screen.end_week()
	await frames(3)
	assert_eq(_campaign.snapshot.turn.minute(), 5, "the first scout result stops week skip")
	assert_true(road._intel.text.contains(tr("The river mills")))
	assert_true(_screen.board._observed.has(ENEMY))
	assert_eq(_screen.board.marker(ENEMY), Vector2.ZERO, "a report is never a live marker")
	assert_true(_campaign.advance(8) == 8)
	_screen.refresh_from_campaign()
	assert_true(road._intel.text.contains(tr("Report is old; present position unknown.")))


func test_selected_convoy_amount_moves_only_the_existing_stock() -> void:
	var raw := _scenario()
	raw["armies"][0]["node"] = "river_post"
	if not await _open(raw, "convoy"):
		return
	var road := _screen._road
	assert_true(road._transfer.visible)
	road._amount.value = 7.0
	assert_false(road._load.disabled)
	road._load.pressed.emit()
	assert_eq(_campaign.road_convoy()["carried"], {"powder": 10, "supplies": 1})
	assert_eq(_campaign.road_convoy()["stock"], {"powder": 12, "supplies": 7})
	assert_true(road._load.disabled, "the facade-reported capacity is now full")
	road._amount.value = 4.0
	road._unload.pressed.emit()
	assert_eq(_campaign.road_convoy()["carried"], {"powder": 6, "supplies": 1})
	assert_eq(_campaign.road_convoy()["stock"], {"powder": 16, "supplies": 7})
	assert_eq(_campaign.gold(), 100)


func test_road_contact_pauses_and_accepts_exactly_one_confirmed_withdrawal() -> void:
	var raw := _scenario()
	raw["orders"] = [
		{"id": "cross", "minute": 3, "army": ENEMY, "route": ["river_mill", "west_fork"]}
	]
	if not await _open(raw, "contact"):
		return
	_screen.select_place("river_mill")
	_screen._confirm.pressed.emit()
	_screen.end_week()
	await frames(3)
	var panel := _screen._contact
	assert_true(panel.visible and panel.active())
	assert_eq(_campaign.snapshot.turn.minute(), 7)
	assert_true(_screen._pause.disabled and _screen._week.disabled)
	assert_false(panel._battle.visible, "an encounter on a road cannot invent a battlefield")
	assert_true(panel._bypass.visible and panel._withdraw.visible)
	assert_eq(panel._cost.text, tr("Withdrawal loses %d powder and %d supplies.") % [3, 1])
	await _check_projected_contact(panel)
	var path := StoryCampaignCheckpoint.slot_path(RUN, "contact")
	var pending := FileAccess.get_file_as_bytes(path)
	_screen._process(8.0)
	assert_eq(FileAccess.get_file_as_bytes(path), pending, "no hidden clock write")
	for index in panel._exit.item_count:
		if panel._exit.get_item_metadata(index) == "west_fork":
			panel._exit.select(index)
			break
	panel._withdraw.pressed.emit()
	assert_false(panel.visible or panel.active())
	assert_eq(_campaign.road_convoy()["carried"], {"powder": 0, "supplies": 0})
	var settled := FileAccess.get_file_as_bytes(path)
	assert_true(settled != pending)
	panel._withdraw.pressed.emit()
	assert_eq(FileAccess.get_file_as_bytes(path), settled, "a second click cannot spend twice")


func _check_projected_contact(panel: Control) -> void:
	var window := tree.root
	var previous := window.size
	var scale_mode := window.content_scale_mode
	var scale_aspect := window.content_scale_aspect
	var scale_reference := window.content_scale_size
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	window.content_scale_size = Vector2i(1920, 1080)
	window.size = Vector2i(740, 380)
	await frames(6)
	var active_window := Rect2(Vector2.ZERO, Vector2(window.size)).grow(1.0)
	var button := panel.get("_withdraw") as Button
	var cost := panel.get("_cost") as Label
	var withdraw := LOOK.window_transform(button) * Rect2(Vector2.ZERO, button.size)
	var loss := LOOK.window_transform(cost) * Rect2(Vector2.ZERO, cost.size)
	assert_true(active_window.encloses(withdraw), "withdraw action is inside the window")
	assert_true(active_window.encloses(loss), "exact loss is readable before withdrawal")
	assert_true(withdraw.size.y >= 40.0, "target size is measured in output pixels")
	assert_false(loss.intersects(withdraw), "the fixed action row does not obscure the quote")
	window.content_scale_mode = scale_mode
	window.content_scale_aspect = scale_aspect
	window.content_scale_size = scale_reference
	window.size = previous
	await frames(3)


func _goal_scenario() -> Dictionary:
	var raw := _scenario()
	raw["retinue"] = {"deployed": 5, "reserve": 3, "equipment_account": "reinhard_stock"}
	raw["armies"][0]["node"] = "quarry_post"
	for road: Dictionary in raw["roads"]:
		road["minutes"] = 30
	for site: Dictionary in raw["holdings"]["sites"]:
		for grant: Dictionary in site["yields"]:
			grant["amounts"] = {"gold": 7}
	return raw


## Arriving exactly at a clock commit must pause, even though the goal's base
## permits player-directed waiting (training/recovery/income) afterwards.
func test_exact_clock_commit_stops_at_the_goal_and_allows_explicit_wait() -> void:
	if not await _open(_goal_scenario(), "goal_exact_commit"):
		return
	_screen.select_place("reinhard_lands")
	_screen.confirm_march()
	assert_false(_screen._paused)
	_screen._process(8.0)
	assert_eq(_campaign.snapshot.turn.minute(), 30)
	assert_true(_campaign.at_goal())
	assert_true(_screen._retinue.can_wait(), "an actual income benefit permits later waits")
	assert_true(_screen._paused, "an exact 30 minute arrival stops automatic time")
	_screen._process(8.0)
	assert_eq(_campaign.snapshot.turn.minute(), 30, "no further automatic time at arrival")
	_screen._toggle_clock()
	_screen._process(8.0)
	assert_eq(_campaign.snapshot.turn.minute(), 60, "explicit waiting remains legal")


func test_week_skip_stops_at_the_goal_even_if_arrival_equals_dawn_boundary() -> void:
	if not await _open(_goal_scenario(), "goal_exact_dawn"):
		return
	assert_eq(_campaign.advance(StrategicTurn.DAY_MINUTES - 30), StrategicTurn.DAY_MINUTES - 30)
	_screen.refresh_from_campaign()
	_screen.select_place("reinhard_lands")
	_screen.confirm_march()
	_screen.end_week()
	assert_eq(_campaign.snapshot.turn.minute(), StrategicTurn.DAY_MINUTES)
	assert_true(_campaign.at_goal() and _screen._retinue.can_wait())
	assert_true(_screen._paused)
