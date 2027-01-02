extends TestCase
## Real menu/profile + native tactical saves, not manufactured seal or latest flags.

const SCENE := "res://scenes/sandbox/battle_sandbox.tscn"
const Catalog = preload("res://src/core/strategic_expedition_catalog.gd")
const Recovery = preload("res://src/core/strategic_prologue_recovery.gd")
const RecoveryPanel = preload("res://src/ui/strategic_prologue_recovery_panel.gd")

var _scene: BattleSession
var _original_window := Vector2i.ZERO
var _original_locale := ""
var _original_build := ""


func after_each() -> void:
	await _dispose()
	if _original_window != Vector2i.ZERO:
		tree.root.size = _original_window
	if not _original_locale.is_empty():
		TranslationServer.set_locale(_original_locale)
	if not _original_build.is_empty():
		ProjectSettings.set_setting("application/config/version", _original_build)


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
	# Other tests in the same shard may persist an explicit opt-out in GameOptions.
	# This fixture exercises native tactical proofs; request C++ on every fresh scene.
	_scene._hud.options.native_battles = true
	tree.root.add_child(_scene)
	await _play(3)


func _play(count: int) -> void:
	for i in count:
		await tree.process_frame
		if is_instance_valid(_scene) and DisplayServer.get_name() == "headless":
			_scene.call("_on_frame_pre_draw")


func _wait(condition: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 30000
	while condition.call() != true and Time.get_ticks_msec() < deadline:
		await _play(1)
	return condition.call() == true


func _new_preparation() -> String:
	await _boot()
	_scene._hud.menu.choose(&"strategic_expeditions")
	(_scene._hud.menu.expeditions.get("_new_more") as Button).pressed.emit()
	var opened := await _wait(func() -> bool: return _scene._story.strategic_prologue)
	assert_true(opened, "actual new expedition")
	if not opened:
		return ""
	var story := _scene._story
	var ui := _scene._hud.story
	for n in 8:
		var offer := story.profile.prologue_scene(_scene.db.story)
		if offer == "union_siege":
			break
		ui._select(offer)
		await _play(2)
		assert_true(ui._offer.decline.visible, "actual optional encounter")
		ui._offer.decline.pressed.emit()
		await _play(3)
	assert_eq(story.profile.prologue_scene(_scene.db.story), "union_siege")
	ui._select("union_siege")
	await _play(2)
	ui._deploy.pressed.emit()
	var prepared := await _wait(
		func() -> bool:
			return (
				not story.open
				and _scene._campaign.state.story_id == "union_siege"
				and _scene._campaign.state.phase == CampaignState.Phase.MORNING
			)
	)
	assert_true(prepared, "native siege's signed preparations")
	return story.profile.name if prepared else ""


func _save_active(run: String, minimum_tick: int) -> PackedByteArray:
	var advanced := await _wait(
		func() -> bool: return _scene.runner.live != null and _scene.world.tick >= minimum_tick
	)
	assert_true(advanced, "actual native battle reached requested tick")
	if not advanced:
		return PackedByteArray()
	_scene._hud.menu.open(GameMenu.Mode.PAUSE)
	assert_true(await _wait(func() -> bool: return _scene.runner.is_ready()))
	_scene._hud.menu.choose(&"save")
	await _play(2)
	var path := StoryFlow.strategic_battle_path(run)
	var save := BattleSave.read(path)
	assert_true(save != null and save.latest and save.profile_name == run)
	return FileAccess.get_file_as_bytes(path)


func _cold_profile(run: String) -> bool:
	await _dispose()
	await _boot()
	_scene._hud.menu.choose(&"strategic_expeditions")
	var picker: Control = _scene._hud.menu.expeditions
	var selected: Button
	for page in 20:
		for child: Node in (picker.get("_list") as VBoxContainer).get_children():
			if child is Button and (child as Button).text.contains("#" + run.right(12)):
				selected = child as Button
				break
		if selected != null:
			break
		var next: Button = picker.get("_next")
		if next.disabled:
			break
		next.pressed.emit()
	assert_true(selected != null and not selected.disabled, "exact signed profile is selectable")
	if selected == null:
		return false
	selected.pressed.emit()
	return await _wait(
		func() -> bool:
			return _scene._story.strategic_prologue and _scene._story.profile.name == run
	)


func _click_continue() -> void:
	_scene._hud.story._select("union_siege")
	await _play(2)
	_scene._hud.story._deploy.pressed.emit()
	await _play(3)


func _archive_files(run: String) -> PackedStringArray:
	var result := PackedStringArray()
	var folder := Recovery.ARCHIVE_ROOT.path_join(run)
	if not DirAccess.dir_exists_absolute(folder):
		return result
	for child: String in DirAccess.get_directories_at(folder):
		var path := folder.path_join(child).path_join("battle.json")
		if FileAccess.file_exists(path):
			result.append(path)
	return result


func _put(path: String, content: PackedByteArray) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(content)
	file.close()
	return true


func _assert_preparation(run: String, profile: PackedByteArray, journal: PackedByteArray) -> void:
	assert_eq(_scene._story.profile.name, run)
	assert_eq(FileAccess.get_file_as_bytes(Catalog.profile_path(run)), profile)
	assert_eq(FileAccess.get_file_as_bytes(SaveJournal.PATH), journal)
	assert_false(_scene._strategic.existing_road(), "no new disposition or route")
	assert_true(_scene._story.profile.verified, "signed preparation remains verified")


func test_stale_native_checkpoint_requires_consent_and_keeps_exact_original() -> void:
	var run := await _new_preparation()
	if run.is_empty():
		return
	_scene._hud.campaign_panel._advance.pressed.emit()
	var old := await _save_active(run, 30)
	var path := StoryFlow.strategic_battle_path(run)
	var saved := BattleSave.read(path)
	if saved == null:
		return
	var first_tick := saved.tick
	_scene._hud.menu.choose(&"resume")
	var last := await _save_active(run, first_tick + 24)
	assert_true(old != last)
	assert_true(await _cold_profile(run))
	assert_true(_put(path, old))
	var rolled := BattleSave.read(path)
	assert_true(rolled != null and not rolled.latest and rolled.tick == first_tick)
	var profile := FileAccess.get_file_as_bytes(Catalog.profile_path(run))
	var journal := FileAccess.get_file_as_bytes(SaveJournal.PATH)

	await _click_continue()
	var panel: RecoveryPanel = _scene._prologue_recovery_panel
	assert_true(panel.visible and _scene._story.open, "no stale native resume")
	assert_true(panel._confirm.visible and not panel._confirm.disabled)
	assert_true(panel._detail.text.contains(tr(RecoveryPanel.REASONS["stale"])))
	assert_eq(_archive_files(run).size(), 0)
	assert_eq(FileAccess.get_file_as_bytes(path), old)
	_assert_preparation(run, profile, journal)
	panel._back.pressed.emit()
	await _play(3)
	assert_false(panel.visible)
	assert_true(_scene._story.open)
	assert_eq(FileAccess.get_file_as_bytes(path), old)
	_assert_preparation(run, profile, journal)

	await _click_continue()
	panel._confirm.pressed.emit()
	panel._confirm.pressed.emit()  # one action in this safe frame
	assert_true(await _wait(func() -> bool: return not _scene._story.open))
	assert_eq(_scene._campaign.state.phase, CampaignState.Phase.MORNING)
	assert_eq(_scene.world.tick, 0, "restart is the signed preparation, not stale replay")
	assert_false(panel.visible)
	assert_false(FileAccess.file_exists(path))
	var archives := _archive_files(run)
	assert_eq(archives.size(), 1)
	if not archives.is_empty():
		assert_eq(FileAccess.get_file_as_bytes(archives[0]), old, "exact stale evidence")
	_assert_preparation(run, profile, journal)

	# A cold reopen after relocation needs no second prompt, grant or archive.
	assert_true(await _cold_profile(run))
	await _click_continue()
	assert_false(_scene._story.open)
	assert_false(_scene._prologue_recovery_panel.visible)
	assert_eq(_scene._campaign.state.phase, CampaignState.Phase.MORNING)
	assert_eq(_archive_files(run), archives)
	_assert_preparation(run, profile, journal)


func test_changed_corrupt_checkpoint_is_not_archived_until_fresh_confirmation() -> void:
	var run := await _new_preparation()
	if run.is_empty():
		return
	var path := StoryFlow.strategic_battle_path(run)
	await _dispose()
	var first := PackedByteArray([0, 255, 128, 7, 10])
	var second := PackedByteArray([0, 253, 254, 8, 10, 2])
	assert_true(_put(path, first))
	assert_true(await _cold_profile(run))
	var profile := FileAccess.get_file_as_bytes(Catalog.profile_path(run))
	var journal := FileAccess.get_file_as_bytes(SaveJournal.PATH)
	await _click_continue()
	var panel: RecoveryPanel = _scene._prologue_recovery_panel
	assert_true(panel.visible and panel._confirm.visible and not panel._confirm.disabled)
	assert_true(panel._detail.text.contains(tr(RecoveryPanel.REASONS["unreadable"])))
	assert_eq(_archive_files(run).size(), 0)
	assert_eq(FileAccess.get_file_as_bytes(path), first)
	_assert_preparation(run, profile, journal)

	assert_true(_put(path, second))
	panel._confirm.pressed.emit()
	await _play(4)
	assert_true(panel.visible and _scene._story.open)
	assert_true(panel._notice.visible and panel._confirm.disabled)
	assert_eq(FileAccess.get_file_as_bytes(path), second)
	assert_eq(_archive_files(run).size(), 0)
	_assert_preparation(run, profile, journal)

	panel._back.pressed.emit()
	await _click_continue()
	panel._confirm.pressed.emit()
	panel._back.pressed.emit()  # cancel before the safe frame, no relocation
	await _play(4)
	assert_true(_scene._story.open)
	assert_eq(FileAccess.get_file_as_bytes(path), second)
	assert_eq(_archive_files(run).size(), 0)
	_assert_preparation(run, profile, journal)

	await _click_continue()
	panel._confirm.pressed.emit()
	assert_true(await _wait(func() -> bool: return not _scene._story.open))
	assert_eq(_scene._campaign.state.phase, CampaignState.Phase.MORNING)
	assert_false(FileAccess.file_exists(path))
	var archives := _archive_files(run)
	assert_eq(archives.size(), 1)
	if not archives.is_empty():
		assert_eq(FileAccess.get_file_as_bytes(archives[0]), second, "corrupt binary preserved")
	_assert_preparation(run, profile, journal)


func test_unpreservable_wrong_path_type_or_archive_destination_never_restarts() -> void:
	var run := await _new_preparation()
	if run.is_empty():
		return
	var path := StoryFlow.strategic_battle_path(run)
	await _dispose()
	assert_eq(DirAccess.make_dir_absolute(path), OK)
	assert_true(await _cold_profile(run))
	var profile := FileAccess.get_file_as_bytes(Catalog.profile_path(run))
	var journal := FileAccess.get_file_as_bytes(SaveJournal.PATH)
	await _click_continue()
	var panel: RecoveryPanel = _scene._prologue_recovery_panel
	assert_true(panel.visible and _scene._story.open)
	assert_false(panel._confirm.visible, "cannot promise preservation of a directory")
	assert_true(DirAccess.dir_exists_absolute(path))
	_assert_preparation(run, profile, journal)
	panel._back.pressed.emit()
	assert_eq(DirAccess.remove_absolute(path), OK)
	var oversized := PackedByteArray()
	oversized.resize(BattleSave.MAX_BYTES + 1)
	oversized[0] = 255
	assert_true(_put(path, oversized))
	await _click_continue()
	assert_true(panel.visible and not panel._confirm.visible, "oversized file is not relocated")
	assert_eq(FileAccess.get_file_as_bytes(path), oversized)
	_assert_preparation(run, profile, journal)
	panel._back.pressed.emit()
	var bytes := "unreadable source".to_utf8_buffer()
	assert_true(_put(path, bytes))

	# A blocked per-run recovery folder is not permission to drop the source.
	assert_eq(DirAccess.make_dir_recursive_absolute(Recovery.ARCHIVE_ROOT), OK)
	var blocked := Recovery.ARCHIVE_ROOT.path_join(run)
	var blocker := "do not replace this".to_utf8_buffer()
	assert_true(_put(blocked, blocker))
	await _click_continue()
	panel._confirm.pressed.emit()
	await _play(4)
	assert_true(panel.visible and panel._notice.visible and _scene._story.open)
	assert_eq(FileAccess.get_file_as_bytes(path), bytes)
	assert_eq(FileAccess.get_file_as_bytes(blocked), blocker)
	_assert_preparation(run, profile, journal)


func test_changed_signed_preparation_needs_reopen_and_new_consent() -> void:
	var run := await _new_preparation()
	if run.is_empty():
		return
	var path := StoryFlow.strategic_battle_path(run)
	await _dispose()
	var tactical := "invalid checkpoint".to_utf8_buffer()
	assert_true(_put(path, tactical))
	assert_true(await _cold_profile(run))
	await _click_continue()
	var panel: RecoveryPanel = _scene._prologue_recovery_panel
	assert_true(panel.visible and not panel._confirm.disabled)
	var old_profile := FileAccess.get_file_as_bytes(Catalog.profile_path(run))

	# Another actual StoryFlow preparation owner legally changes its saved squad
	# grouping while this dialog still refers to the old signed checkpoint.
	var other := StoryFlow.new()
	other.bind(_scene.db)
	assert_true(other.enable_strategic_prologue(run))
	var flow := CampaignFlow.new()
	flow.db = _scene.db
	other.request("deploy", other.unfinished())
	assert_true(other.process(flow))
	assert_true(not flow.state.roster.is_empty())
	var id := DataConvert.to_int(flow.state.roster[0].get("id", 0))
	assert_true(id > 0)
	var group := SquadGroupLayout.new()
	group.set_group(1, PackedInt32Array([id]))
	other.remember_groups(flow.state, group)
	var latest := FileAccess.get_file_as_bytes(Catalog.profile_path(run))
	var journal := FileAccess.get_file_as_bytes(SaveJournal.PATH)
	assert_true(latest != old_profile, "legal new signed profile")
	assert_true(DataConvert.to_bool(Catalog.checked_row(_scene.db, run)["valid"]))

	panel._confirm.pressed.emit()
	await _play(4)
	assert_true(panel.visible and panel._notice.visible and _scene._story.open)
	assert_eq(FileAccess.get_file_as_bytes(path), tactical)
	assert_eq(_archive_files(run).size(), 0)
	_assert_preparation(run, latest, journal)

	# Even opening the warning again cannot consent against the old in-memory
	# grouping. Reopen the actual newly signed profile before proceeding.
	panel._back.pressed.emit()
	await _click_continue()
	assert_true(panel.visible and not panel._confirm.visible)
	assert_eq(FileAccess.get_file_as_bytes(path), tactical)
	_assert_preparation(run, latest, journal)
	panel._back.pressed.emit()
	assert_true(await _cold_profile(run))
	await _click_continue()
	panel = _scene._prologue_recovery_panel
	assert_true(panel.visible and panel._confirm.visible)
	panel._confirm.pressed.emit()
	assert_true(await _wait(func() -> bool: return not _scene._story.open))
	assert_eq(_scene._story.profile.group_layout.members(1), PackedInt32Array([id]))
	assert_eq(_archive_files(run).size(), 1)
	_assert_preparation(run, latest, journal)


func test_latest_native_checkpoint_continues_without_recovery_or_archive() -> void:
	var run := await _new_preparation()
	if run.is_empty():
		return
	_scene._hud.campaign_panel._advance.pressed.emit()
	var bytes := await _save_active(run, 30)
	assert_true(not bytes.is_empty())
	var path := StoryFlow.strategic_battle_path(run)
	var save := BattleSave.read(path)
	if save == null:
		return
	var tick := save.tick
	var profile := FileAccess.get_file_as_bytes(Catalog.profile_path(run))
	assert_true(await _cold_profile(run))
	await _click_continue()
	assert_false(_scene._prologue_recovery_panel.visible)
	assert_false(_scene._story.open)
	assert_true(_scene.runner.live != null and _scene.world.tick >= tick)
	assert_true(_scene._campaign.state.verified, "latest native state is verified")
	assert_eq(FileAccess.get_file_as_bytes(Catalog.profile_path(run)), profile)
	assert_false(FileAccess.file_exists(path), "existing valid save consumption")
	assert_eq(_archive_files(run).size(), 0)


func test_empty_interrupted_checkpoint_is_preserved_exactly() -> void:
	var run := await _new_preparation()
	if run.is_empty():
		return
	var path := StoryFlow.strategic_battle_path(run)
	await _dispose()
	var empty := PackedByteArray()
	assert_true(_put(path, empty))
	assert_true(FileAccess.file_exists(path))
	assert_true(await _cold_profile(run))
	var profile := FileAccess.get_file_as_bytes(Catalog.profile_path(run))
	var journal := FileAccess.get_file_as_bytes(SaveJournal.PATH)
	await _click_continue()
	var panel: RecoveryPanel = _scene._prologue_recovery_panel
	assert_true(panel.visible and panel._confirm.visible and not panel._confirm.disabled)
	panel._confirm.pressed.emit()
	assert_true(await _wait(func() -> bool: return not _scene._story.open))
	assert_false(FileAccess.file_exists(path))
	var archives := _archive_files(run)
	assert_eq(archives.size(), 1)
	if not archives.is_empty():
		assert_true(FileAccess.file_exists(archives[0]))
		assert_eq(FileAccess.get_file_as_bytes(archives[0]), empty)
	_assert_preparation(run, profile, journal)


func test_previous_build_tactical_record_requires_explicit_recovery() -> void:
	var run := await _new_preparation()
	if run.is_empty():
		return
	_scene._hud.campaign_panel._advance.pressed.emit()
	var bytes := await _save_active(run, 30)
	assert_true(not bytes.is_empty())
	var path := StoryFlow.strategic_battle_path(run)
	assert_true(await _cold_profile(run))
	var before := BattleSave.read(path)
	assert_true(before != null and before.latest, "actual native save signed on previous build")
	var profile := FileAccess.get_file_as_bytes(Catalog.profile_path(run))
	var journal := FileAccess.get_file_as_bytes(SaveJournal.PATH)
	# Emulate only the real build metadata comparison. No replay or seal edits,
	# and no claim that a different native ABI reproduces the prior battle.
	_original_build = BugReport.build_version()
	ProjectSettings.set_setting("application/config/version", _original_build + ".next-test")
	assert_eq(BattleSave.read(path), null)
	await _click_continue()
	var panel: RecoveryPanel = _scene._prologue_recovery_panel
	assert_true(panel.visible and panel._confirm.visible and not panel._confirm.disabled)
	assert_true(_scene._story.open)
	assert_eq(FileAccess.get_file_as_bytes(path), bytes)
	_assert_preparation(run, profile, journal)
	panel._confirm.pressed.emit()
	assert_true(await _wait(func() -> bool: return not _scene._story.open))
	assert_eq(_scene._campaign.state.phase, CampaignState.Phase.MORNING)
	assert_false(FileAccess.file_exists(path))
	var archives := _archive_files(run)
	assert_eq(archives.size(), 1)
	if not archives.is_empty():
		assert_eq(FileAccess.get_file_as_bytes(archives[0]), bytes)
	_assert_preparation(run, profile, journal)


func _rect(control: Control) -> Rect2:
	return (
		control.get_viewport().get_final_transform()
		* control.get_global_transform_with_canvas()
		* Rect2(Vector2.ZERO, control.size)
	)


func test_recovery_actions_fit_short_and_portrait_window() -> void:
	_original_window = tree.root.size
	_original_locale = TranslationServer.get_locale()
	await _boot()
	var panel: RecoveryPanel = _scene._prologue_recovery_panel
	for locale: String in ["en", "ru"]:
		TranslationServer.set_locale(locale)
		for extent: Vector2i in [Vector2i(740, 380), Vector2i(390, 740)]:
			tree.root.size = extent
			panel.offer(
				{
					"reason": "stale",
					"profile_ok": true,
					"can_restart": true,
					"day": 1,
					"phase": CampaignState.Phase.MORNING
				},
				"Union siege"
			)
			await _play(6)
			assert_eq(panel._confirm.text, tr("Keep battle record and open preparations"))
			if locale == "ru":
				assert_true(panel._confirm.text != "Keep battle record and open preparations")
			for button: Button in [panel._confirm, panel._back]:
				var target := _rect(button)
				assert_true(target.size.y >= 43.99, "physical touch target %s" % str(target))
				assert_true(
					Rect2(Vector2.ZERO, Vector2(extent)).encloses(target),
					"action fits %s in %s" % [str(target), str(extent)]
				)
			panel.dismiss()
			await _play(2)
