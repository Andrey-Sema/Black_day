# gdlint: disable=max-returns
extends Node
## Controlled, real native tactical checkpoint recovery in a fresh QA profile.
## No gameplay code, player profile, raw save artifact, or archive confirmation.
const Catalog = preload("res://src/core/strategic_expedition_catalog.gd")
const Recovery = preload("res://src/core/strategic_prologue_recovery.gd")
const RecoveryPanel = preload("res://src/ui/strategic_prologue_recovery_panel.gd")
const BattleScene = preload("res://scenes/sandbox/battle_sandbox.tscn")

var _window: Window
var _wanted: Vector2i
var _capture_frame: Callable
var _recovery_scene: BattleSession


func capture_recovery(window: Window, wanted: Vector2i, capture: Callable) -> bool:
	_window = window
	_wanted = wanted
	_capture_frame = capture
	# Only this runner's freshly generated QA profile is used. The real arrival
	# clone above is not modified; create a separate actual expedition in it.
	var options := GameOptions.load_local()
	options.language = "ru"
	options.window_mode = GameOptions.WindowMode.WINDOWED
	options.confine_cursor = false
	options.native_battles = true
	if options.save_local() != OK:
		return false
	var ok := await _recovery_run()
	await _recovery_dispose()
	return ok


func _recovery_run() -> bool:
	await _recovery_boot()
	_recovery_scene._hud.menu.choose(&"strategic_expeditions")
	_recovery_scene._hud.menu.expeditions._new_more.pressed.emit()
	if not await _recovery_wait(func() -> bool: return _recovery_scene._story.strategic_prologue):
		return false
	var story := _recovery_scene._story
	var ui := _recovery_scene._hud.story
	var run := story.profile.name
	for n in 8:
		var offer := story.profile.prologue_scene(_recovery_scene.db.story)
		if offer == "union_siege":
			break
		ui._select(offer)
		await _recovery_play(2)
		if not ui._offer.decline.visible:
			return false
		ui._offer.decline.pressed.emit()
		await _recovery_play(3)
	if story.profile.prologue_scene(_recovery_scene.db.story) != "union_siege":
		return false
	ui._select("union_siege")
	await _recovery_play(2)
	ui._deploy.pressed.emit()
	var prepared := await _recovery_wait(
		func() -> bool:
			return (
				not story.open
				and _recovery_scene._campaign.state.story_id == "union_siege"
				and _recovery_scene._campaign.state.phase == CampaignState.Phase.MORNING
			)
	)
	if not prepared or not story.profile.verified:
		return false
	_recovery_scene._hud.campaign_panel._advance.pressed.emit()
	var advanced := await _recovery_wait(
		func() -> bool:
			return (
				_recovery_scene.runner.live != null
				and _recovery_scene.runner.is_ready()
				and _recovery_scene.world.tick >= 30
			),
		"native tick and visible hints",
		true
	)
	if not advanced:
		return false
	_recovery_scene._hud.menu.open(GameMenu.Mode.PAUSE)
	if not await _recovery_wait(func() -> bool: return _recovery_scene.runner.is_ready()):
		return false
	_recovery_scene._hud.menu.choose(&"save")
	await _recovery_play(3)
	var path := StoryFlow.strategic_battle_path(run)
	var saved := BattleSave.read(path)
	if saved == null or not saved.latest or saved.profile_name != run:
		return false
	if saved.tick < 30 or not saved.checksum.begins_with(BattleSave.Proof.DEFENSE_DOMAIN):
		return false
	# Keep the real native record's digest, deliberately corrupt only the copy
	# belonging to this controlled ephemeral QA run, then cold-open the profile.
	var prior_tick := saved.tick
	var prior_hash := FileAccess.get_sha256(path)
	await _recovery_dispose()
	var profile_path := Catalog.profile_path(run)
	var profile := FileAccess.get_file_as_bytes(profile_path)
	var journal := FileAccess.get_file_as_bytes(SaveJournal.PATH)
	var damaged := FileAccess.get_file_as_bytes(path)
	if profile.is_empty() or journal.is_empty() or damaged.is_empty() or prior_hash.is_empty():
		return false
	damaged[0] = 0
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(damaged)
	file.close()
	var corrupt_hash := FileAccess.get_sha256(path)
	if corrupt_hash == prior_hash or BattleSave.read(path) != null:
		return false
	if not await _recovery_cold_open(run):
		return false
	if not _recovery_preserved(run, path, damaged, profile, journal):
		return false
	_recovery_scene._hud.story._select("union_siege")
	await _recovery_play(2)
	_recovery_scene._hud.story._deploy.pressed.emit()
	var panel: RecoveryPanel = _recovery_scene._prologue_recovery_panel
	if not await _recovery_wait(func() -> bool: return panel.visible):
		return false
	if not panel._detail.text.contains(tr(RecoveryPanel.REASONS["unreadable"])):
		return false
	if not panel._confirm.visible or panel._confirm.disabled:
		return false
	if not _recovery_preserved(run, path, damaged, profile, journal):
		return false
	if not await _capture_frame.call("recovery-modal", "controlled_corrupt_native_qa_checkpoint"):
		return false
	if not _recovery_preserved(run, path, damaged, profile, journal):
		return false
	# Deliberately cancel. This test does not exercise relocation or restart;
	# existing recovery integration tests separately cover those operations.
	panel._back.pressed.emit()
	await _recovery_play(4)
	if panel.visible or not _recovery_preserved(run, path, damaged, profile, journal):
		return false
	print(
		"VISUAL_RECOVERY ",
		(
			JSON
			. stringify(
				{
					"run": run,
					"size": [_wanted.x, _wanted.y],
					"actual_native_save_tick": prior_tick,
					"native_save_sha256": prior_hash,
					"corrupt_sha256": corrupt_hash,
					"profile_sha256": FileAccess.get_sha256(profile_path),
					"journal_sha256": FileAccess.get_sha256(SaveJournal.PATH),
					"corrupt_source_unchanged": true,
					"signed_profile_unchanged": true,
					"signed_journal_unchanged": true,
					"no_archive_or_restart": true,
					"canceled": true,
				}
			)
		)
	)
	return true


func _recovery_preserved(
	run: String,
	path: String,
	damaged: PackedByteArray,
	profile: PackedByteArray,
	journal: PackedByteArray
) -> bool:
	var bucket := Recovery.ARCHIVE_ROOT.path_join(run)
	return (
		_recovery_scene._story.profile.name == run
		and _recovery_scene._story.profile.verified
		and _recovery_scene._story.open
		and not _recovery_scene._strategic.existing_road()
		and FileAccess.get_file_as_bytes(path) == damaged
		and FileAccess.get_file_as_bytes(Catalog.profile_path(run)) == profile
		and FileAccess.get_file_as_bytes(SaveJournal.PATH) == journal
		and not DirAccess.dir_exists_absolute(bucket)
	)


func _recovery_cold_open(run: String) -> bool:
	await _recovery_boot()
	_recovery_scene._hud.menu.choose(&"strategic_expeditions")
	var picker := _recovery_scene._hud.menu.expeditions
	var selected: Button
	for page in 20:
		for child: Node in picker._list.get_children():
			var button := child as Button
			if button != null and button.text.contains("#" + run.right(12)):
				selected = button
				break
		if selected != null or picker._next.disabled:
			break
		picker._next.pressed.emit()
		await _recovery_play(2)
	if selected == null or selected.disabled:
		return false
	selected.pressed.emit()
	return await _recovery_wait(
		func() -> bool:
			return (
				_recovery_scene._story.strategic_prologue
				and _recovery_scene._story.profile.name == run
			)
	)


func _recovery_boot() -> void:
	_recovery_scene = BattleScene.instantiate() as BattleSession
	_recovery_scene._hud.menu.allow_quit = false
	_window.add_child(_recovery_scene)
	await _recovery_play(4)


func _recovery_play(count: int) -> void:
	for i in count:
		await get_tree().process_frame
		if is_instance_valid(_recovery_scene) and DisplayServer.get_name() == "headless":
			_recovery_scene.call("_on_frame_pre_draw")


func _recovery_wait(condition: Callable, stage := "state", acknowledge_hints := false) -> bool:
	var deadline := Time.get_ticks_msec() + 60000
	while condition.call() != true and Time.get_ticks_msec() < deadline:
		if acknowledge_hints:
			# Real player interaction: FirstSight is disabled headless but intentionally
			# pauses the graphical game until its actual Got it button is activated.
			# Do not skip hints in options, force unpause, or inject simulation ticks.
			var hint := _recovery_scene._hud.first_sight
			if hint.is_visible_in_tree() and not hint.current.is_empty():
				if hint._close.is_visible_in_tree() and not hint._close.disabled:
					print(
						"QA_RECOVERY_HINT_ACK ",
						(
							JSON
							. stringify(
								{
									"hint": hint.current,
									"text": hint._close.text,
									"paused_before": _recovery_scene.ticker.paused,
								}
							)
						)
					)
					hint._close.pressed.emit()
		await _recovery_play(1)
	if condition.call() == true:
		return true
	var runner := _recovery_scene.runner
	print(
		"QA_RECOVERY_WAIT_TIMEOUT ",
		(
			JSON
			. stringify(
				{
					"stage": stage,
					"hint": _recovery_scene._hud.first_sight.current,
					"hint_visible": _recovery_scene._hud.first_sight.visible,
					"paused": _recovery_scene.ticker.paused,
					"native": runner != null and runner.live != null,
					"runner_ready": runner != null and runner.is_ready(),
					"menu_visible": _recovery_scene._hud.menu.visible,
					"native_error": _recovery_scene._native_error,
				}
			)
		)
	)
	return false


func _recovery_dispose() -> void:
	if is_instance_valid(_recovery_scene):
		if _recovery_scene.runner != null:
			_recovery_scene.runner.join()
		_recovery_scene.queue_free()
		await _frames(4)
	_recovery_scene = null


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame
