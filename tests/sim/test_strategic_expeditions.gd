extends TestCase
## Actual title actions and verified saves, independently of another test's profile.

const SCENE := "res://scenes/sandbox/battle_sandbox.tscn"
const Catalog = preload("res://src/core/strategic_expedition_catalog.gd")

var _scene: BattleSession


func after_each() -> void:
	await _dispose()


func _dispose() -> void:
	if is_instance_valid(_scene):
		if _scene.runner != null:
			_scene.runner.join()
		_scene.queue_free()
		await frames(3)
	_scene = null


func _boot() -> void:
	_scene = (load(SCENE) as PackedScene).instantiate() as BattleSession
	_scene._hud.menu.allow_quit = false
	tree.root.add_child(_scene)
	await _play(3)


func _play(count: int) -> void:
	for i in count:
		await tree.process_frame
		if is_instance_valid(_scene) and DisplayServer.get_name() == "headless":
			_scene.call("_on_frame_pre_draw")


func _wait_until(condition: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 30000
	while condition.call() != true and Time.get_ticks_msec() < deadline:
		await _play(1)
	return condition.call() == true


func _picker() -> Control:
	var menu := _scene._hud.menu
	assert_true(menu.has_item(&"strategic_expeditions"), "player can find independent runs")
	menu.choose(&"strategic_expeditions")
	var panel: Control = menu.expeditions
	assert_true(panel.is_visible_in_tree())
	return panel


func _row_button(panel: Control, run: String) -> Button:
	var label := (
		tr("Original slot") if run in [Catalog.BASE, Catalog.EXPANDED] else "#" + run.right(12)
	)
	var title := (
		tr("Expanded expedition") if Catalog.mode_of(run) == 1 else tr("Strategic expedition")
	)
	var prefix := title + " · " + label
	for page in 12:
		for child: Node in (panel.get("_list") as VBoxContainer).get_children():
			var button := child as Button
			if button != null and button.text.begins_with(prefix):
				return button
		var next: Button = panel.get("_next")
		if next.disabled:
			break
		next.pressed.emit()
	return null


func _profile_bytes(run: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(Catalog.profile_path(run))


func _new_profile(run: String, db: GameDB) -> bool:
	var flow := StoryFlow.new()
	flow.bind(db)
	return flow.enable_strategic_prologue(run)


func test_new_expeditions_reopen_independently_and_preserve_original_slot() -> void:
	await _boot()
	var legacy := Catalog.BASE
	var ordinary := _scene._story.profile.name
	var ordinary_path := StoryFlow.DIRECTORY % ordinary
	var ordinary_bytes := FileAccess.get_file_as_bytes(ordinary_path)
	if not FileAccess.file_exists(Catalog.profile_path(legacy)):
		assert_true(_new_profile(legacy, _scene.db), "actual signed legacy prologue")
	var legacy_bytes := _profile_bytes(legacy)
	var panel := _picker()
	var before := Catalog.ids()
	var base: Button = panel.get("_new_base")
	base.pressed.emit()
	base.pressed.emit()  # one pending action at the same safe frame
	assert_true(await _wait_until(func() -> bool: return _scene._story.strategic_prologue))
	var first := _scene._story.profile.name
	assert_eq(Catalog.mode_of(first), 0)
	assert_false(first == legacy)
	assert_false(first in before)
	assert_eq(Catalog.ids().size(), before.size() + 1, "same-frame actions allocate only one run")
	assert_false(_scene._strategic.existing_road(), "no free map/cargo grant")
	var first_bytes := _profile_bytes(first)
	assert_true(not first_bytes.is_empty())
	assert_true(DataConvert.to_bool(Catalog.checked_row(_scene.db, first)["valid"]))
	assert_eq(_profile_bytes(legacy), legacy_bytes)
	assert_eq(FileAccess.get_file_as_bytes(ordinary_path), ordinary_bytes)
	await _dispose()
	await _boot()
	panel = _picker()
	(panel.get("_new_more") as Button).pressed.emit()
	assert_true(await _wait_until(func() -> bool: return _scene._story.strategic_prologue))
	var second := _scene._story.profile.name
	assert_eq(Catalog.mode_of(second), 1)
	assert_false(first == second)
	assert_false(second in before)
	var second_bytes := _profile_bytes(second)
	assert_eq(_profile_bytes(first), first_bytes)
	assert_eq(_profile_bytes(legacy), legacy_bytes)

	await _dispose()
	await _boot()
	var journal_before := FileAccess.get_file_as_bytes(SaveJournal.PATH)
	panel = _picker()
	var selected := _row_button(panel, first)
	assert_true(selected != null and not selected.disabled, "exact first expedition is selectable")
	assert_eq(FileAccess.get_file_as_bytes(SaveJournal.PATH), journal_before, "list is read-only")
	if selected == null:
		return
	selected.pressed.emit()
	assert_true(await _wait_until(func() -> bool: return _scene._story.strategic_prologue))
	assert_eq(_scene._story.profile.name, first)
	assert_eq(_scene._strategic.run_id(), first)
	assert_eq(_profile_bytes(first), first_bytes)
	assert_eq(_profile_bytes(second), second_bytes)
	assert_eq(_profile_bytes(legacy), legacy_bytes)
	assert_eq(FileAccess.get_file_as_bytes(ordinary_path), ordinary_bytes)


func test_only_current_scoped_signed_rows_open_and_no_missing_selection_creates() -> void:
	await _boot()
	var good := Catalog.allocate(false)
	assert_true(_new_profile(good, _scene.db))
	var stale := Catalog.allocate(false)
	assert_true(_new_profile(stale, _scene.db))
	var stale_path := Catalog.profile_path(stale)
	var content := FileAccess.get_file_as_string(stale_path)
	# Even a genuinely signed but older copy cannot be treated as current.
	var revised := StoryCodec.decode(content, _scene.db)
	revised.opening_pending += 1
	assert_eq(SaveJournal.write(stale_path, StoryCodec.encode(revised)), OK)
	assert_eq(CampaignFile.write_checkpoint(content, stale_path), OK)
	var foreign := "totally_unrelated"
	assert_true(_new_profile(foreign, _scene.db))
	assert_false(foreign in Catalog.ids())
	assert_eq(Catalog.mode_of("../strategic_route"), -1)
	assert_eq(Catalog.mode_of("exp_base_deadbeefXYZ1"), -1)
	assert_false(DataConvert.to_bool(Catalog.checked_row(_scene.db, stale)["valid"]))
	assert_false(_scene._strategic.select_route(true, good, false), "route mismatch")
	assert_false(_scene._strategic.select_route(false, stale, false), "stale signed selection")
	var count := Catalog.ids().size()
	var journal_before := FileAccess.get_file_as_bytes(SaveJournal.PATH)
	var panel := _picker()
	var row := _row_button(panel, stale)
	assert_true(row != null and row.disabled, "unverified slot is visible, but disabled")
	assert_eq(FileAccess.get_file_as_bytes(SaveJournal.PATH), journal_before)
	var formerly_good := _row_button(panel, good)
	assert_true(formerly_good != null and not formerly_good.disabled)
	# Change a valid save after listing. Admission has to reread it before opening.
	var good_path := Catalog.profile_path(good)
	assert_eq(CampaignFile.write_checkpoint("damaged after selection list", good_path), OK)
	if formerly_good != null:
		formerly_good.pressed.emit()
		await _play(4)
	assert_true(panel.is_visible_in_tree())
	assert_false(_scene._story.strategic_prologue)
	assert_eq(FileAccess.get_file_as_string(good_path), "damaged after selection list")
	_scene._hud.menu.strategic_run_requested.emit(false, "", false)
	await _play(4)
	assert_true(panel.is_visible_in_tree())
	assert_true(not (panel.get("_notice") as Label).text.is_empty())
	assert_eq(Catalog.ids().size(), count)
	assert_eq(FileAccess.get_file_as_string(stale_path), content)
	_scene._hud.menu.back()
	assert_false(panel.visible)
	assert_true(_scene._hud.menu.visible)


func test_real_signed_evacuated_road_is_selectable_without_recrediting() -> void:
	await _boot()
	var proof := preload("res://tests/sim/test_strategic_expanded_battle_ui.gd").new()
	var evidence: Dictionary = proof._native_evacuation()
	failures.append_array(proof.failures)
	var manifest := evidence.get("manifest") as StoryOperationEvacuated
	if manifest == null:
		return
	var saved_run := Catalog.allocate(true)
	var chapter := StrategicChapter.load_default(_scene.db, true)
	var saved := StrategicCampaign.begin_evacuated(chapter, saved_run, Catalog.SLOT, manifest)
	assert_true(saved != null, "authentic native evacuation receipt")
	if saved == null:
		return
	var path := StoryCampaignCheckpoint.slot_path(saved_run, Catalog.SLOT)
	var bytes := FileAccess.get_file_as_bytes(path)
	var journal_before := FileAccess.get_file_as_bytes(SaveJournal.PATH)
	var menu := _scene._hud.menu
	var panel := _picker()
	var row := _row_button(panel, saved_run)
	assert_true(row != null and not row.disabled)
	assert_eq(FileAccess.get_file_as_bytes(path), bytes)
	assert_eq(FileAccess.get_file_as_bytes(SaveJournal.PATH), journal_before)
	if row == null:
		return
	row.pressed.emit()
	var opened := await _wait_until(
		func() -> bool: return menu.strategic_screen != null and menu.strategic_screen.visible
	)
	assert_true(opened, _scene._strategic.problem)
	if not opened:
		return
	assert_eq(_scene._strategic.run_id(), saved_run)
	assert_eq(_scene._strategic.road.snapshot.evacuation_record(), manifest.write())
	assert_eq(_scene._strategic.road.gold(), manifest.gold)
	assert_eq(_scene._strategic.road.carried_powder(), manifest.powder)
	assert_eq(FileAccess.get_file_as_bytes(path), bytes, "no new cargo credit on selection")
	# A corrupt road must not fall back to an earlier good prologue, even if both exist.
	var damaged := Catalog.allocate(true)
	assert_true(_new_profile(damaged, _scene.db))
	var bad_path := StoryCampaignCheckpoint.slot_path(damaged, Catalog.SLOT)
	assert_eq(DirAccess.make_dir_recursive_absolute(bad_path.get_base_dir()), OK)
	assert_eq(CampaignFile.write_checkpoint("invalid checkpoint", bad_path), OK)
	assert_false(DataConvert.to_bool(Catalog.checked_row(_scene.db, damaged)["valid"]))
	assert_eq(FileAccess.get_file_as_string(bad_path), "invalid checkpoint")


func test_catalog_pagination_preserves_rows_and_orphan_id_is_reserved() -> void:
	await _boot()
	var ids_before := Catalog.ids().size()
	var ids := PackedStringArray()
	for i in Catalog.PAGE_SIZE + 1:
		var run := Catalog.allocate(i % 2 == 0)
		assert_true(not run.is_empty())
		assert_true(_new_profile(run, _scene.db))
		ids.append(run)
	var orphan := Catalog.allocate(false)
	assert_true(_new_profile(orphan, _scene.db))
	var path := Catalog.profile_path(orphan)
	# File loss is not an authorized reset. The last fingerprint still reserves ID.
	assert_eq(DirAccess.remove_absolute(path), OK)
	assert_true(SaveJournal.has_record(path))
	assert_true(Catalog.occupied(orphan))
	var unknown_journal := "user://expedition-unknown-journal.json"
	assert_eq(CampaignFile.write_checkpoint("invalid journal", unknown_journal), OK)
	assert_true(SaveJournal.has_record("user://possible-historical-save", unknown_journal))
	assert_eq(SaveJournal._write({}, unknown_journal), OK)
	assert_false(SaveJournal.has_record("user://possible-historical-save", unknown_journal))
	var journal_before := FileAccess.get_file_as_bytes(SaveJournal.PATH)
	var panel := _picker()
	var first_page: Dictionary = Catalog.page(_scene.db)
	var pages := DataConvert.to_int(first_page["pages"])
	assert_true(pages > 1)
	assert_eq(Catalog.ids().size(), ids_before + ids.size())
	var seen := PackedStringArray()
	for i in pages:
		var listing := Catalog.page(_scene.db, i)
		var rows: Array = listing["rows"]
		assert_true(rows.size() <= Catalog.PAGE_SIZE)
		for row: Dictionary in rows:
			var id := str(row["run"])
			assert_false(id in seen)
			seen.append(id)
			if id in ids:
				assert_true(DataConvert.to_bool(row["valid"]))
	for id: String in ids:
		assert_true(id in seen)
	var next: Button = panel.get("_next")
	assert_false(next.disabled)
	next.pressed.emit()
	assert_eq(panel.get("_page"), 1)
	assert_eq(FileAccess.get_file_as_bytes(SaveJournal.PATH), journal_before)


func test_russian_picker_keeps_fixed_actions_touch_sized_in_narrow_windows() -> void:
	var original_locale := TranslationServer.get_locale()
	var original_size := tree.root.size
	var original_reference := tree.root.content_scale_size
	var original_mode := tree.root.content_scale_mode
	var original_aspect := tree.root.content_scale_aspect
	TranslationServer.set_locale("ru")
	tree.root.content_scale_size = Vector2i(1920, 1080)
	tree.root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	tree.root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	var host := Control.new()
	tree.root.add_child(host)
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var picker := preload("res://src/ui/strategic_expedition_picker.gd").new()
	host.add_child(picker)
	picker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Layout-only rows, deliberately not used by the verified-save admission tests.
	var rows: Array[Dictionary] = []
	for i in Catalog.PAGE_SIZE:
		rows.append(
			{"run": "exp_more_%012x" % i, "expanded": true, "valid": true, "stage": "On the road"}
		)
	picker.read_page = func(index: int) -> Dictionary:
		return {"rows": rows, "page": index, "pages": 2}
	picker.open()
	for output: Vector2i in [
		Vector2i(1920, 1080), Vector2i(1280, 720), Vector2i(740, 380), Vector2i(390, 844)
	]:
		tree.root.size = output
		await frames(12)
		var safe := _projected(host)
		for control: Button in [
			picker._new_base, picker._new_more, picker._close, picker._prev, picker._next
		]:
			var bounds := _projected(control)
			assert_true(safe.grow(1.0).encloses(bounds), str(output) + " " + str(control.text))
			assert_true(
				bounds.size.y >= 42.0, str(output) + " button pixel height: " + str(bounds.size.y)
			)
		var warning := "The saved expedition could not be opened. It was not replaced."
		picker.say(warning)
		await frames(8)
		assert_true(
			safe.grow(1.0).encloses(_projected(picker._notice)), str(output) + " error in view"
		)
		assert_true(
			safe.grow(1.0).encloses(_projected(picker._close)), str(output) + " close in view"
		)
		assert_true(_projected(picker._close).size.y >= 42.0)
		picker.say("")
	host.queue_free()
	await frames(2)
	TranslationServer.set_locale(original_locale)
	tree.root.content_scale_size = original_reference
	tree.root.content_scale_mode = original_mode
	tree.root.content_scale_aspect = original_aspect
	tree.root.size = original_size
	await frames(3)


static func _projected(control: Control) -> Rect2:
	return StrategicMapLook.window_transform(control) * Rect2(Vector2.ZERO, control.size)


func test_new_expedition_capacity_bounds_exact_signed_two_phase_record() -> void:
	var journal := "user://expedition-capacity-test.json"
	var old_path := "user://existing-valid-checkpoint"
	var historical := "unmodified previous content"
	var marks := {}
	marks[old_path] = {"now": historical.sha256_text()}
	var filler := "user://filler"
	var full_peak := {"now": "a".repeat(64), "next": "b".repeat(64)}
	marks[filler] = full_peak
	var new_run := "exp_more_001122334455"
	var next_paths := PackedStringArray(
		[Catalog.profile_path(new_run), StoryFlow.strategic_battle_path(new_run)]
	)
	# Tune an isolated signed representation to the exact 256 KiB limit after
	# adding both prospective full now/next digests. No production journal changed.
	var peak := marks.duplicate(true)
	for path: String in next_paths:
		peak[path] = full_peak
	var delta := SaveJournal.MAX_BYTES - SaveJournal._encode(peak).to_utf8_buffer().size()
	assert_true(delta > 0)
	marks.erase(filler)
	filler += "x".repeat(delta)
	marks[filler] = full_peak
	assert_eq(SaveJournal._write(marks, journal), OK)
	var before := FileAccess.get_file_as_bytes(journal)
	assert_true(SaveJournal.new_mark_capacity(next_paths, journal), "exact boundary fits")
	assert_eq(FileAccess.get_file_as_bytes(journal), before, "capacity check is read-only")
	marks.erase(filler)
	marks[filler + "x"] = full_peak
	assert_eq(SaveJournal._write(marks, journal), OK)
	before = FileAccess.get_file_as_bytes(journal)
	assert_false(SaveJournal.new_mark_capacity(next_paths, journal), "one byte too large")
	assert_true(
		SaveJournal.is_latest(old_path, historical, journal), "existing continues unaffected"
	)
	assert_eq(FileAccess.get_file_as_bytes(journal), before)
	assert_eq(CampaignFile.write_checkpoint("corrupt", journal), OK)
	assert_false(SaveJournal.new_mark_capacity(next_paths, journal))


func test_back_cancels_pending_new_expedition_before_safe_frame() -> void:
	await _boot()
	var menu := _scene._hud.menu
	var before := Catalog.ids().size()
	var journal := FileAccess.get_file_as_bytes(SaveJournal.PATH)
	var panel := _picker()
	(panel.get("_new_base") as Button).pressed.emit()
	assert_eq(_scene._strategic.pending, &"expedition")
	menu.back()
	assert_false(panel.visible)
	assert_eq(_scene._strategic.pending, &"", "no deferred action survives leaving picker")
	await _play(8)
	assert_eq(Catalog.ids().size(), before)
	assert_eq(FileAccess.get_file_as_bytes(SaveJournal.PATH), journal)
	assert_false(_scene._story.strategic_prologue)
	assert_true(menu.visible)

	# Reopening before a ready frame does not resurrect the canceled choice.
	panel = _picker()
	(panel.get("_new_base") as Button).pressed.emit()
	menu.back()
	panel = _picker()
	(panel.get("_new_more") as Button).pressed.emit()
	(panel.get("_new_more") as Button).pressed.emit()
	assert_true(await _wait_until(func() -> bool: return _scene._story.strategic_prologue))
	assert_eq(
		Catalog.mode_of(_scene._story.profile.name), 1, "only the new explicit expanded choice"
	)
	assert_eq(Catalog.ids().size(), before + 1, "same-frame double press still creates one run")


func test_cancel_then_other_title_mode_does_not_open_expired_expedition() -> void:
	await _boot()
	var before := Catalog.ids().size()
	var menu := _scene._hud.menu
	var panel := _picker()
	(panel.get("_new_more") as Button).pressed.emit()
	menu.back()
	menu.choose(&"commander")
	await _play(8)
	assert_eq(Catalog.ids().size(), before, "no canceled profile durably created")
	assert_false(_scene._story.strategic_prologue)
	assert_eq(_scene.scenario, 1)
	assert_true(_scene._battle_active(), "the later title choice remains the active mode")
