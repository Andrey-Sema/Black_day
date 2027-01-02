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
	await frames(3)
	assert_eq(_campaign.snapshot.turn.minute(), StrategicTurn.DAY_MINUTES)
	assert_true(_campaign.at_goal() and _screen._retinue.can_wait())
	assert_true(_screen._paused)


## One real frame between durable dawns; no concurrent player commands may
## mutate the still-visible roadmap during an explicit, cancellable skip.
func test_week_skip_yields_and_blocks_commands_until_application_pause() -> void:
	var raw := _scenario()
	raw["armies"][0]["node"] = "river_post"
	raw["retinue"] = {"deployed": 5, "reserve": 3, "equipment_account": "reinhard_stock"}
	raw["armies"][0]["party"] = ["militia"]
	if not await _open(raw, "paced_pause"):
		return
	_screen.select_place("quarry_post")
	var before := _campaign.snapshot.write()
	assert_false(_screen._confirm.disabled)
	assert_false(_screen._road._load.disabled)
	assert_true(_screen._retinue.base_button.visible and not _screen._retinue.base_button.disabled)
	_screen.end_week()
	assert_eq(_campaign.snapshot.turn.minute(), 0, "click cannot synchronously skip seven dawns")
	assert_true(_screen._week.disabled and _screen._confirm.disabled)
	assert_true(_screen._road._scout.disabled and _screen._road._load.disabled)
	assert_true(_screen._retinue.base_button.disabled)
	assert_false(_screen._pause.disabled, "stop stays available")
	_screen._week.pressed.emit()
	_screen._confirm.pressed.emit()
	_screen._road._scout.pressed.emit()
	_screen._road._load.pressed.emit()
	_screen._retinue.base_button.pressed.emit()
	_screen._retinue.base.recruit_requested.emit()
	assert_false(_screen._retinue.blocked(), "busy skip cannot launch a base modal")
	_screen.board.place_button("west_fork").pressed.emit()
	assert_eq(_screen._destination, "quarry_post")
	assert_true(_campaign.snapshot.write() == before, "duplicate player signals cannot race a dawn")
	await frames(2)
	var now := _campaign.snapshot.turn.minute()
	assert_true(now > 0 and now <= 2 * StrategicTurn.DAY_MINUTES)
	assert_eq(_screen.clock_commits, now / StrategicTurn.DAY_MINUTES)
	var path := StoryCampaignCheckpoint.slot_path(RUN, "paced_pause")
	var durable := FileAccess.get_file_as_bytes(path)
	_screen._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	await frames(10)
	assert_eq(_campaign.snapshot.turn.minute(), now)
	assert_eq(FileAccess.get_file_as_bytes(path), durable, "pause prevents any later write")
	assert_true(_screen._paused and not _screen._week.disabled)
	assert_false(_screen._road._load.disabled, "controls return after cancellation")
	assert_false(_screen._retinue.base_button.disabled)


func test_week_skip_write_refusal_keeps_last_signed_dawn_and_explicit_retry() -> void:
	if not await _open(_scenario(), "paced_refusal"):
		return
	_screen.end_week()
	await frames(2)
	var minute := _campaign.snapshot.turn.minute()
	assert_true(minute > 0 and minute < StrategicTurn.WEEK_MINUTES)
	var commits := _screen.clock_commits
	var path := StoryCampaignCheckpoint.slot_path(RUN, "paced_refusal")
	var old := FileAccess.get_file_as_bytes(path)
	# Occupy only the transient sibling, forcing a real write refusal without
	# altering the existing signed slot or any production file.
	var temporary := ProjectSettings.globalize_path("%s.%d.tmp" % [path, OS.get_process_id()])
	assert_eq(DirAccess.make_dir_recursive_absolute(temporary), OK)
	await frames(5)
	assert_eq(_campaign.snapshot.turn.minute(), minute)
	assert_eq(_screen.clock_commits, commits)
	assert_eq(FileAccess.get_file_as_bytes(path), old)
	assert_true(_screen._notice.visible, "failed commit shows the refusal")
	assert_eq(DirAccess.remove_absolute(temporary), OK)
	_screen.end_week()
	await frames(10)
	assert_eq(_campaign.snapshot.turn.minute(), StrategicTurn.WEEK_MINUTES)
	assert_eq(_screen.clock_commits, 7, "each dawn is committed once, including explicit retry")
	var restored := StrategicCampaign.load_slot(_campaign.chapter, RUN, "paced_refusal")
	assert_true(restored != null and restored.snapshot.write() == _campaign.snapshot.write())


func test_week_skip_back_cancels_future_dawns_and_reopens_last_durable_snapshot() -> void:
	if not await _open(_scenario(), "paced_back"):
		return
	_screen.end_week()
	await frames(2)
	var minute := _campaign.snapshot.turn.minute()
	assert_true(minute > 0 and minute < StrategicTurn.WEEK_MINUTES)
	var path := StoryCampaignCheckpoint.slot_path(RUN, "paced_back")
	var durable := FileAccess.get_file_as_bytes(path)
	_screen.close()
	await frames(10)
	assert_false(_screen.visible)
	assert_eq(_campaign.snapshot.turn.minute(), minute)
	assert_eq(FileAccess.get_file_as_bytes(path), durable)
	var restored := StrategicCampaign.load_slot(_campaign.chapter, RUN, "paced_back")
	assert_true(restored != null and restored.snapshot.write() == _campaign.snapshot.write())


func test_week_skip_does_not_continue_when_preflush_reaches_the_goal() -> void:
	var raw := _goal_scenario()
	for road: Dictionary in raw["roads"]:
		road["minutes"] = 10
	if not await _open(raw, "paced_preflush"):
		return
	_screen.select_place("reinhard_lands")
	_screen.confirm_march()
	_screen._process(1.08)
	assert_eq(_campaign.snapshot.turn.minute(), 0)
	assert_true(floori(_screen._elapsed) >= 10)
	_screen.end_week()
	# Goal and base waiting are legal, but arrival itself pauses the old march.
	assert_eq(_campaign.snapshot.turn.minute(), 10)
	assert_true(_campaign.at_goal() and _screen._retinue.can_wait())
	await frames(10)
	assert_eq(_campaign.snapshot.turn.minute(), 10, "no hidden post-arrival week skip")
	assert_true(_screen._paused and not _screen._week.disabled)


func test_week_skip_displays_same_minute_contact_before_any_further_write() -> void:
	var raw := _scenario()
	raw["armies"][1]["node"] = "west_fork"
	if not await _open(raw, "paced_zero_contact"):
		return
	_screen.select_place("river_mill")
	_screen.confirm_march()
	var path := StoryCampaignCheckpoint.slot_path(RUN, "paced_zero_contact")
	var before := FileAccess.get_file_as_bytes(path)
	_screen.end_week()
	await frames(4)
	assert_eq(_campaign.snapshot.turn.minute(), 0)
	assert_true(_screen._contact.active() and _screen._contact.visible)
	assert_true(_screen._week.disabled and _screen._pause.disabled)
	var pending := FileAccess.get_file_as_bytes(path)
	assert_true(pending != before, "zero elapsed still records the signed contact")
	await frames(10)
	assert_eq(FileAccess.get_file_as_bytes(path), pending, "calendar cannot advance under contact")
	_screen._contact._bypass.pressed.emit()
	assert_false(_screen._contact.active())
	assert_true(StrategicMapPreview.moving(_campaign), "bypass retains zero-minute queued march")
	assert_false(_screen._week.disabled)


func test_witnessed_enemy_arrival_is_explicit_even_after_our_goal() -> void:
	var raw := _scenario()
	raw["goal"] = "river_mill"
	raw["armies"][1]["node"] = "west_fork"
	raw["live_road"]["pursuit_delay_minutes"] = 4
	raw["live_road"]["scout_memory_minutes"] = 12
	if not await _open(raw, "goal_chase_readout"):
		return
	_screen.select_place("river_mill")
	assert_false(_screen._confirm.disabled)
	assert_true(
		_screen._route.text.contains(
			tr("March: %d d %02d h %02d m · arrival day %d").get_slice("%", 0)
		)
	)
	_screen.confirm_march()
	_screen._commit_clock(1)
	assert_true(_screen._contact.active())
	_screen._contact._bypass.pressed.emit()
	_screen._commit_clock(1)
	assert_false(_campaign.at_goal())
	var known: Dictionary = _campaign.road_intel()[ENEMY]
	assert_eq(known["eta_minutes"], 13)
	_assert_enemy_arrival(13)
	assert_true(
		_screen._route.text.contains(tr("March destination: %s · %s left").get_slice("%", 0))
	)

	_screen._commit_clock(9)
	assert_true(_campaign.at_goal())
	assert_false(StrategicMapPreview.moving(_campaign))
	assert_true(_screen._route.text.contains(tr("Chapter destination reached.")))
	known = _campaign.road_intel()[ENEMY]
	assert_eq(known["eta_minutes"], 4)
	var path := StoryCampaignCheckpoint.slot_path(RUN, "goal_chase_readout")
	var before := FileAccess.get_file_as_bytes(path)
	_assert_enemy_arrival(4)
	var reopened := StrategicCampaign.load_slot(_campaign.chapter, RUN, "goal_chase_readout")
	assert_true(reopened != null and reopened.at_goal())
	if reopened == null:
		return
	_campaign = reopened
	_screen.open(reopened)
	await frames(3)
	_assert_enemy_arrival(4)
	assert_eq(FileAccess.get_file_as_bytes(path), before, "reopen and rendering are read-only")

	assert_eq(_campaign.advance(2), 2)
	_screen.refresh_from_campaign()
	assert_true(_campaign.at_goal())
	assert_true(_screen._road._intel.text.contains(tr("Report is old; present position unknown.")))
	assert_false(
		_screen._road._intel.text.contains(
			tr("Estimated enemy arrival: %s · %s in %s").get_slice("%", 0)
		)
	)
	assert_eq(_campaign.advance(2), 2)
	_screen.refresh_from_campaign()
	assert_true(_screen._contact.active(), "valid future contact was never suppressed")


func _assert_enemy_arrival(minutes: int) -> void:
	var name := tr(_campaign.chapter.army_name(ENEMY))
	var place := tr(_campaign.chapter.place("river_mill"))
	var duration := tr("%d h %02d m") % [minutes / 60, minutes % 60]
	var expected := tr("Estimated enemy arrival: %s · %s in %s") % [name, place, duration]
	assert_true(_screen._road._intel.text.contains(expected), _screen._road._intel.text)
	assert_eq(_screen._road._intel.text.count(expected), 1)
