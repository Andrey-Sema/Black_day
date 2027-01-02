# gdlint: disable=max-returns
extends Node
## Candidate-only, developer screenshot harness. It drives real game menu/road controls on a
## fresh experimental slot. A separately named training image uses the existing UI test fixture.
## --logic-only proves the route without a renderer and never emits a PNG.

const RetinueFixture = preload("res://tests/sim/test_strategic_retinue_panel.gd")
const SIZES := [Vector2i(1920, 1080), Vector2i(1280, 720), Vector2i(740, 380), Vector2i(390, 740)]

var _out := ""
var _wanted := Vector2i(1280, 720)
var _logic_only := false
var _window: Window
var _menu: GameMenu
var _screen: StrategicMapScreen
var _talk: StrategicTalk
var _shots: Array[Dictionary] = []


func _ready() -> void:
	_window = get_window()
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			_out = argument.trim_prefix("--out=")
		elif argument.begins_with("--size="):
			var parts := argument.trim_prefix("--size=").split("x")
			if parts.size() == 2:
				_wanted = Vector2i(int(parts[0]), int(parts[1]))
		_logic_only = _logic_only or argument == "--logic-only"
	_run.call_deferred()


func _run() -> void:
	if not _wanted in SIZES:
		_fail("unsupported requested viewport")
		return
	if not _logic_only:
		if DisplayServer.get_name() == "headless" or _out.is_empty():
			_fail("real graphics display and --out required")
			return
		if DirAccess.make_dir_recursive_absolute(_out) != OK:
			_fail("cannot create output directory")
			return
		_window.mode = Window.MODE_WINDOWED
		_window.borderless = true
		_window.position = Vector2i.ZERO
	_window.size = _wanted
	TranslationServer.set_locale("ru")
	_menu = GameMenu.new()
	add_child(_menu)
	_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu.open(GameMenu.Mode.MAIN, false)
	await _frames(4)
	_menu.choose(&"strategic_expanded")
	await _frames(6)
	_screen = _menu.strategic_screen
	if _screen == null or _screen.campaign == null or not _screen.visible:
		_fail("expanded experimental menu entry did not open")
		return
	_talk = _screen.dialogue_host().get_node("StrategicTalk") as StrategicTalk
	if not await _story():
		_fail("initial story, preview, consequence or journal")
		return
	if not await _road():
		_fail("authored road did not reach a real pending battle and preparation")
		return
	if not await _training_fixture():
		_fail("separately labelled training layout fixture")
		return
	if not _logic_only:
		var report := FileAccess.open(_out.path_join("capture.json"), FileAccess.WRITE)
		if report == null:
			_fail("cannot write capture report")
			return
		report.store_string(JSON.stringify(_report(), "\t"))
		report.close()
	print("VISUAL_OK size=", _wanted, " stages=", _shots.size(), " logic_only=", _logic_only)
	get_tree().quit(0)


func _story() -> bool:
	if _talk == null or not _talk.visible:
		return false
	if not await _capture("story-intro"):
		return false
	var campaign := _screen.campaign
	var slot_path := StoryCampaignCheckpoint.slot_path(
		campaign.snapshot.run_id, campaign.snapshot.slot_id
	)
	var before := FileAccess.get_file_as_bytes(slot_path)
	if before.is_empty() or not await _first_answer():
		return false
	if FileAccess.get_file_as_bytes(slot_path) != before or _talk._selected.is_empty():
		return false
	if not await _capture("decision-preview") or not await _first_answer():
		return false
	if campaign.snapshot.story.choice_for("fork_council") != "listen":
		return false
	if not await _capture("decision-consequence") or not await _clear_story():
		return false
	if _screen._journal.disabled:
		return false
	_screen._journal.pressed.emit()
	await _frames(5)
	var journal := _screen.dialogue_host().get_node("StrategicStoryJournal") as Control
	if not journal.visible or not await _capture("decision-journal"):
		return false
	var close := journal.get("_close") as Button
	close.pressed.emit()
	await _frames(5)
	return not journal.visible


func _road() -> bool:
	# At the expanded chapter's authored west fork there is a friendly muster, not training.
	var binding := _screen._retinue
	if binding.base_button.visible and not binding.base_button.disabled:
		binding.base_button.pressed.emit()
		await _frames(5)
		if not binding.base.visible or not await _capture("friendly-muster"):
			return false
		binding.base._back.pressed.emit()
		await _frames(4)
	var place := _screen.board.place_button("river_post")
	if place == null:
		return false
	place.pressed.emit()
	await _frames(4)
	if _screen._confirm.disabled or not await _capture("road-map"):
		return false
	_screen._confirm.pressed.emit()
	for i in 12:
		await _frames(2)
		if not await _clear_story():
			return false
		if _screen.campaign.snapshot.pending_request() != null:
			break
		if _screen._contact.active():
			if not _screen._contact._battle.visible or _screen._contact._battle.disabled:
				return false
			if not await _capture("road-contact"):
				return false
			_screen._contact._battle.pressed.emit()
			continue
		_screen.end_week()
		for frame in 12:
			await get_tree().process_frame
			if not _screen._skip.active:
				break
		if _screen._skip.active:
			return false
	if _screen.campaign.snapshot.pending_request() == null or _screen._fight.disabled:
		return false
	_screen._fight.pressed.emit()
	await _frames(6)
	var prep := binding.preparation
	if not prep.visible or prep._cards.is_empty() or not await _capture("retinue-preparation"):
		return false
	if prep._resource_toggle.visible:
		prep._resource_toggle.pressed.emit()
		await _frames(5)
		if not prep._resource_page.visible or not await _capture("retinue-resources"):
			return false
	prep._back.pressed.emit()
	await _frames(4)
	return not prep.visible


func _training_fixture() -> bool:
	# The authored chapter is not completed by this screenshot run. Label the view explicitly
	# as a test fixture; do not claim that the column reached Reinhard or trained any squad.
	var base := _screen._retinue.base
	base.offer(RetinueFixture._base_value(), _screen.campaign)
	_screen._retinue_opened(true)
	await _frames(6)
	if base._training_toggle.visible:
		base._training_toggle.pressed.emit()
		await _frames(5)
	if not base._briefing_plate.visible:
		return false
	return await _capture("training-layout-fixture", "fixed_ui_test_fixture")


func _first_answer() -> bool:
	for child: Node in _talk._options.get_children():
		var button := child as Button
		if button != null and button.visible and not button.disabled:
			button.pressed.emit()
			await _frames(4)
			return not _talk._refused
	return false


func _clear_story() -> bool:
	for i in 16:
		if not _talk.visible:
			return true
		if not await _first_answer():
			return false
	return not _talk.visible


func _capture(label: String, source: String = "authored_expanded_ui") -> bool:
	await _frames(8)
	var record := {"label": label, "source": source}
	if not _logic_only:
		await RenderingServer.frame_post_draw
		var image := _window.get_texture().get_image()
		if image == null or image.is_empty() or image.get_size() != _wanted:
			print(
				"VISUAL_DIMENSION_MISMATCH ", label, " actual=", _window.size, " expected=", _wanted
			)
			return false
		var palette: Dictionary[Color, bool] = {}
		for y in range(0, _wanted.y, maxi(1, floori(float(_wanted.y) / 40.0))):
			for x in range(0, _wanted.x, maxi(1, floori(float(_wanted.x) / 40.0))):
				palette[image.get_pixel(x, y)] = true
		if palette.size() < 32:
			return false
		if image.save_png(_out.path_join(label + ".png")) != OK:
			return false
		record["size"] = [_wanted.x, _wanted.y]
		record["sample_colors"] = palette.size()
	_shots.append(record)
	print("VISUAL_STAGE ", JSON.stringify(record))
	return true


func _report() -> Dictionary:
	return {
		"display": DisplayServer.get_name(),
		"method": RenderingServer.get_current_rendering_method(),
		"driver": RenderingServer.get_current_rendering_driver_name(),
		"gpu": RenderingServer.get_video_adapter_name(),
		"vendor": RenderingServer.get_video_adapter_vendor(),
		"engine": Engine.get_version_info(),
		"size": [_wanted.x, _wanted.y],
		"shots": _shots,
	}


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _fail(reason: String) -> void:
	print("VISUAL_FAIL ", reason)
	get_tree().quit(2)
