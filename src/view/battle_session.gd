# gdlint: disable=max-file-lines
class_name BattleSession
extends Node2D
## What the battlefield scene shares with its menus: the battle in progress (world, replay,
## scenario), the campaign and story flows, and the title/pause menu actions that open, save
## and restore battles. The scene (battle_sandbox.gd) adds input, drawing and the HUD loop.

enum NativeStopPause { NONE, PLAYER, FORCED }

const RaidOrders = preload("res://src/core/siege_live_orders.gd")
const DROPPED_NOTICE := "The last orders could not be carried out. Give them again."
const RESERVE_NOTICE := "Reserve engine: the battle goes on, a little slower. A report was saved."
const PrologueRecovery = preload("res://src/core/strategic_prologue_recovery.gd")
const RecoveryPanel = preload("res://src/ui/strategic_prologue_recovery_panel.gd")
const SCRIPT_LOAD_FAILED := "The written battle could not be loaded. No result was recorded."
## Android may suspend again immediately. Do not wait indefinitely for a busy worker.
const SUSPEND_JOIN_BUDGET_USEC: int = 10_000
const SUSPEND_POLL_USEC: int = 250

## The application launch policy. The test runner owns its separate kernel gate.
static var native_launch_default := launch_requires_native(
	OS.get_cmdline_args(), OS.get_cmdline_user_args()
)

var db: GameDB
var ticker: FixedTicker = FixedTicker.new(SimWorld.TICK_RATE)
var scenario: int = 0
var world: SimWorld
var runner: SimRunner
## Admission before tick zero only. Not inferred from the loaded DLL.
var experimental_assault := OS.get_cmdline_user_args().has("--experimental-native-assault")
var experimental_defense := OS.get_cmdline_user_args().has("--experimental-native-defense")
## Fail closed for Act I battles instead of silently starting the script simulator.
var require_native := native_launch_default
var replay: Replay
var selection := Selection.new(0)  ## the player's squads (team 0)
var _native_error: String = ""
var _dropped_seen: int = 0  ## SiegeLive.dropped the player was told about
var _native_error_id: int = 0
var _native_error_label: Label
var _native_notice_active: bool = false
## A battle went over to the script simulation: save the report at the next safe frame.
var _reserve_report: bool = false
var _native_stop_pause: NativeStopPause = NativeStopPause.NONE
var _generation := 0
var _hud := BattleHud.new()
var _camera: BattleCamera
var _soldiers := SoldierArt.new()
var _feedback := BattleFeedback.new()
var _hover := HoverHint.new()
## Share of the current tick the soldiers were last drawn at: the frame's drawn_alpha, and on
## held frames that share running on towards the end of the step.
var _shown_alpha: float = 0.0
var _campaign := CampaignFlow.new()
var _review := BattleReview.new()
var _manual_report: Dictionary = {}
var _manual_report_worker: Thread
var _records := RecordBook.load_local()
var _story := StoryFlow.new()
var _strategic := StrategicBattleFlow.new()
## True while this view borrows a road owner's runner, including the frozen result screen.
var _road_view: bool = false
var _strategic_modal: ColorRect
var _cargo_panel: StrategicCargoPanel
var _strategic_outcome: StrategicBattleOutcome
var _prologue_recovery_panel: RecoveryPanel
var _prologue_recovery_plan: Dictionary = {}
var _secret_ending: bool = false
var _resume: BattleSave
var _restored_world: SimWorld
var _restored_owner: SimRunner
var _restored_attack_art: SoldierAttackArt
## A benchmark run (--bench=, BenchRun) drives the campaign and the camera; null in play.
var _bench: BenchRun
## Orders the simulation has not taken yet (given during the tactical pause), drawn as arrows.
var _pending_orders := PendingOrders.new()
## The battle was paused for a hint at first sight (and resumes when it closes).
var _hint_held: bool = false
## Application suspension is independent of the player's tactical pause or battle errors.
var _app_suspended: bool = false
var _discard_resume_delta: bool = false
var _suspend_save_path: String = ""
var _suspend_save_hash: String = ""
## UI callbacks run while the sim may own the world. Queue ids/quotes, not world reads.
var _pending_reinforcements: Array[Array] = []
var _pending_engine_orders: Array[Vector2i] = []
var _pending_engine_purchases: Array[StringName] = []
var _pending_camp_builds: Array[Array] = []
## Orders of the test mode, given at any moment: they wait for a running battle.
var _pending_trials: Array[TestCommand] = []


func _make_runner() -> SimRunner:
	_dropped_seen = 0
	_clear_native_error()
	if _review.frame_history != null:
		_review.frame_history.reset_render_probe()
	if _road_view:
		var borrowed := _strategic.road.battle.presentation_runner()
		assert(borrowed != null and borrowed.world == world and borrowed.live != null)
		world.set_meta(&"require_native_act1", true)
		world.set_meta(&"native_requested", true)
		return borrowed
	if _restored_owner != null:
		var restored := _restored_owner
		_restored_owner = null
		assert(restored.world == world and restored.live != null)
		world.set_meta(&"require_native_act1", _requires_native(_campaign.state))
		world.set_meta(&"native_requested", true)
		return restored
	var simulation := SimRunner.new(world)
	if world.has_meta(ScriptedBattle.INVALID):
		_set_native_error(SCRIPT_LOAD_FAILED, true)
		return simulation  # no native owner, reserve engine or combat ticks
	var defense := world.assault_player == null and world.commander != null
	var required := scenario == 0 and _requires_native(_campaign.state)
	world.set_meta(&"require_native_act1", required)
	var enabled := (
		(experimental_defense if defense else experimental_assault)
		or _hud.options.native_battles
		or _campaign.trial  # its orders exist only there
		or required
	)
	world.set_meta(&"native_requested", enabled)
	var handed := 0
	if enabled and scenario == 0 and world.tick == 0 and (defense or world.assault_player != null):
		_generation += 1
		var asked := Time.get_ticks_usec()
		var admitted := (
			simulation.begin_defense(_campaign.state, _generation)
			if defense
			else simulation.begin_assault(_campaign.state, _generation)
		)
		if admitted and not simulation.live.enable_display(world):
			simulation.live._halt(world, "could not open the scene display")
		handed = Time.get_ticks_usec() - asked
	var reason := ""
	if simulation.live == null:
		reason = SimRoute.refusal(world, enabled)
	elif not simulation.live.stopped.is_empty():
		reason = simulation.live.stopped
	world.set_meta(&"native_refusal", reason)
	world.set_meta(&"native_waits", scenario == 0 and enabled and _preparing(_campaign.state))
	if handed > 0 and not _preparing(_campaign.state):
		CampaignTrace.battle(world, _campaign.state, reason, handed)
	if not reason.is_empty() and not _preparing(_campaign.state):
		if required:
			_set_native_error(reason)
		elif enabled and scenario == 0:
			world.set_meta(SimRunner.RESERVE, true)
			_show_reserve(reason)
	return simulation


## The owner refused the battle or stopped in it, and nobody asked for C++ alone: the script
## simulation fights on. Never silently: a line stays on the screen and a report is saved.
func _show_reserve(reason: String) -> void:
	_native_error_id += 1
	_mark_native(RESERVE_NOTICE, Color("ffcf70"))
	Log.warn("native", "the reserve engine fights on: %s" % reason)
	_reserve_report = true


func _report_reserve() -> void:
	_review.report(world, replay, _hud.options, PackedStringArray(["reserve_engine"]))


func _go_on_without_owner() -> void:
	runner.hand_over()
	runner.after_job = _soldiers.prepare
	_show_reserve(str(world.get_meta(&"native_refusal", "")))


static func launch_requires_native(
	engine_arguments: PackedStringArray, user_arguments: PackedStringArray
) -> bool:
	if not user_arguments.has("--require-native"):
		return false
	# The headless suite uses this option for kernel preflight, not the game mode.
	for index in range(engine_arguments.size() - 1):
		if engine_arguments[index] in ["-s", "--script"]:
			var script_path := ProjectSettings.localize_path(engine_arguments[index + 1])
			if script_path.simplify_path() == "res://tests/run_tests.gd":
				return false
	return true


## Before the battle the owner has nothing to take: that is no refusal.
static func _preparing(state: CampaignState) -> bool:
	var fights := [CampaignState.Phase.ASSAULT, CampaignState.Phase.RAID]
	return state != null and state.phase not in fights


func _requires_native(state: CampaignState) -> bool:
	if state == null or db == null or db.story == null:
		return false
	if state.phase not in [CampaignState.Phase.ASSAULT, CampaignState.Phase.RAID]:
		return false
	if SceneCalendar.terms(state, state.day).has(ScriptedBattle.EXACT_KEY):
		return true  # only the native owner can deploy and pay an exact written army
	if (
		state.strategic_prologue
		and (
			state.story_id in [StoryCatalog.FIRST_WOYENS, StoryCatalog.SECOND_WOYENS]
			or (StoryOperationCargo.is_mission(state.story_id) and state.day == state.duration)
		)
	):
		return true  # authored Woyens battles and evacuation need their actual native owner
	if not require_native:
		return false
	var node: Dictionary = db.story.nodes.get(state.story_id, {})
	return DataConvert.to_int(node.get("act")) == 1


func _clear_native_error() -> void:
	_native_error = ""
	_native_notice_active = false
	if _native_error_label != null:
		_native_error_label.hide()
	if _native_stop_pause == NativeStopPause.FORCED:
		ticker.paused = false
	_native_stop_pause = NativeStopPause.NONE


func _set_native_error(reason: String, started: bool = false) -> void:
	_native_error = reason
	_native_error_id += 1
	var message := reason if started else "Native battle refused: %s" % reason
	_mark_native(message, Color("ff7777"))
	_log_native_error(message)


func _mark_native(message: String, colour: Color) -> void:
	if _native_error_label == null:
		_native_error_label = Label.new()
		_native_error_label.position = Vector2(16, 64)
		_native_error_label.add_theme_font_size_override("font_size", 20)
		_native_error_label.add_theme_color_override("font_outline_color", Color.BLACK)
		_native_error_label.add_theme_constant_override("outline_size", 4)
		_hud.add_child(_native_error_label)
	_native_error_label.add_theme_color_override("font_color", colour)
	_native_error_label.text = UiText.t(message)
	_native_notice_active = true
	_sync_native_notice(_hud.at_title())


## The fallback notice belongs to the current battle. A blocking error still needs to be
## visible on the map, because it may be the reason a requested battle could not open.
func _sync_native_notice(covered: bool) -> void:
	if _native_error_label != null:
		_native_error_label.visible = (
			_native_notice_active and (not covered or not _native_error.is_empty())
		)


func _log_native_error(message: String) -> void:
	Log.error("native", message)


## Only a ready display frame drains the native queue. Save/teardown uses plain join.
func _collect_battle_messages() -> Array[SimEvent]:
	var messages := runner.collect()
	if runner.live != null:
		messages.append_array(runner.live.take_display(world))
	return messages


func _submit_order(command: SimCommand) -> bool:
	var queued := _strategic.queue_order(command) if _road_view else runner.queue_command(command)
	if queued:
		# A newly confirmed raid quote no longer needs the old reservation warning.
		if not _road_view and command is RaidHireCommand and runner.live != null:
			if _campaign.notice in RaidOrders.RAID_REFUSALS:
				_campaign.notice = ""
		return true
	if runner.live != null:
		var reason := ""
		if not _road_view and command is RaidHireCommand:
			reason = _raid_order_notice(runner.refusal)
		if reason.is_empty():
			reason = OrderReasons.of(world, command)
		_campaign.notice = OrderReasons.UNKNOWN if reason.is_empty() else reason
		if reason.is_empty():
			Log.warn("orders", "refused without a reason: %s" % command.get_kind())
	return false


## Only recognized order reasons become player text, never raw native diagnostics.
## A held-frame click can reach the owner after the kit was actually used; the
## old command's own validation then gives the canonical expired-price reason.
static func _raid_order_notice(reason: String) -> String:
	if reason in RaidOrders.RAID_REFUSALS:
		return reason
	match reason:
		"invalid raid hire price":
			return RaidOrders.raid_refusal(3)
		"no more squads tonight":
			return "No more squads tonight."
		"not enough gold":
			return "Not enough gold."
	return ""


func _init() -> void:
	var test_gold := OS.is_debug_build() and OS.get_cmdline_user_args().has("--test-daily-gold")
	_campaign.test_daily_gold = test_gold
	_campaign.gameplay_recording = GameplayRecording.from_arguments(OS.get_cmdline_user_args())
	_story.test_daily_gold = test_gold
	_hud.first_sight.pause_requested.connect(_pause_for_hint)
	_hud.actions.requested.connect(_on_trial_button)
	_hud.trial.map_requested.connect(func() -> void: _story.request("open", ""))
	_hud.trial.battle_requested.connect(_on_trial_order)
	_hud.trial.campaign_requested.connect(_on_trial_request)
	_hud.trial.scene_requested.connect(_on_trial_scene)
	_hud.trial.speed_requested.connect(func(speed: float) -> void: ticker.time_scale = speed)
	_hud.menu.standalone_available = _has_standalone_save
	_hud.menu.campaign_available = func() -> bool: return not _story.unfinished().is_empty()


## A hint at first sight opens (pause, unless already paused) or closes (resume what it paused).
func _pause_for_hint(paused: bool) -> void:
	if paused:
		_hint_held = not ticker.paused
		ticker.paused = true
	elif _hint_held:
		_hint_held = false
		ticker.paused = false


## Builds the battle of [member scenario] (the scene implements it).
func _open_scenario() -> void:
	pass


func _rebuild(reason: FrameHistory.Event) -> void:
	if _review.frame_history != null:
		_review.frame_history.event(reason)
		(
			_review
			. frame_history
			. trace(
				Time.get_ticks_usec(),
				"battle_transition",
				{
					"reason": str(FrameHistory.Event.keys()[reason]).to_lower(),
				}
			)
		)
	_open_scenario()


func _bind_campaign() -> void:
	var history := _review.frame_history
	var start := Time.get_ticks_usec() if history != null else 0
	CourtResidences.initialize(_campaign.state, db)
	replay = CampaignBattle.scenario(_campaign.state, db)
	if history != null:
		history.event(FrameHistory.Event.SCENARIO, start)
		start = Time.get_ticks_usec()
	_hud.campaign_panel.bind(db, _campaign.state)
	_hud.refresh.forget(&"campaign")
	if history != null:
		history.event(FrameHistory.Event.PANEL_BIND, start)


func _new_battle() -> void:
	pass


func _request_action(_action: StringName) -> void:
	pass


## A click on the countryside past the field: returns whether anything took fright there (the
## scene implements it).
func _poke_countryside(_point: Vector2) -> bool:
	return false


func _courtyard_plots() -> Array[CitadelBuildings.Plot]:
	return []


## Sends a command to the battle in progress (the scene implements it).
func _submit(_command: SimCommand) -> void:
	pass


## A squad hired during a night raid (ReinforcePanel), at the campaign's price.
func _on_reinforcement(kind: StringName, price: int) -> void:
	_pending_reinforcements.append([kind, price])


func _on_engine_order(engine: int, section: int) -> void:
	_pending_engine_orders.append(Vector2i(engine, section))


func _on_engine_purchase(kind: StringName) -> void:
	_pending_engine_purchases.append(kind)


func _on_camp_refund(kind: StringName) -> void:
	_campaign.receive("refund_expedition", String(kind))


func _on_camp_build(kind: StringName, point: Vector2) -> void:
	_pending_camp_builds.append([kind, point])


## Called only after the previous simulation job has been collected.
func _flush_support_orders() -> void:
	for data in _pending_reinforcements:
		var kind: StringName = data[0]
		var price: int = data[1]
		var command: SimCommand
		if world.assault_player != null:
			command = AssaultPlayerCommand.hire(world.tick + 1, kind)
		else:
			command = RaidHireCommand.create(world.tick + 1, kind, price)
		_submit(command)
	_pending_reinforcements.clear()
	for order in _pending_engine_orders:
		if world.assault_player == null:
			break
		var command := (
			AssaultPlayerCommand.hold_engine(world.tick + 1, order.x)
			if order.y < 0
			else AssaultPlayerCommand.order_engine(world.tick + 1, order.x, order.y)
		)
		_submit(command)
	_pending_engine_orders.clear()
	for kind in _pending_engine_purchases:
		if world.assault_player == null:
			break
		_submit(AssaultPlayerCommand.hire_engine(world.tick + 1, kind))
	_pending_engine_purchases.clear()
	for data in _pending_camp_builds:
		if world.assault_player == null:
			break
		var kind: StringName = data[0]
		var point: Vector2 = data[1]
		if _preparing_expedition():
			_campaign.receive("build_expedition", "%s %.4f %.4f" % [kind, point.x, point.y])
		else:
			_submit(AssaultPlayerCommand.build_camp(world.tick + 1, kind, point))
	_pending_camp_builds.clear()
	_flush_trials()


## The test mode has its own profile, saves and checkpoint. Leaving it reopens the player's.
func set_trial(on: bool) -> void:
	_campaign.trial = on
	_story.set_trial(on)
	_drop_trials()
	_hud.actions.trial = on
	_hud.trial.visible = _hud.trial.visible and on
	if on:
		_hud.trial.bind(db.story, _story.unfinished())
		_hud.trial.say("")


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if _campaign.trial and key != null and key.pressed and not key.echo:
		if key.keycode == TrialPanel.KEY:
			_hud.trial.toggle()
			get_viewport().set_input_as_handled()


func _on_trial_button(action: StringName) -> void:
	if action == &"open_trial":
		_hud.trial.toggle()


func _on_trial_scene(id: String) -> void:
	_drop_trials()
	_story.request("trial_scene", id)
	_hud.trial.select_chapter(id)


## Gold in a battle is spent there (a raid's hires, an expedition); the campaign gets it when
## the battle is over. Everything else belongs to the preparations.
func _on_trial_request(action: String, amount: int) -> void:
	if not _campaign.trial or scenario != 0 or _story.open:
		_hud.trial.say(UiText.t("Enter a chapter first."))
	elif not _in_battle():
		_campaign.receive(action, str(amount))
	elif action == "trial_gold":
		_on_trial_order(TestCommand.Kind.PURSE, amount, TestCommand.Front.EAST)


func _on_trial_order(kind: TestCommand.Kind, amount: int, side: TestCommand.Front) -> void:
	if not _campaign.trial or scenario != 0 or _story.open:
		_hud.trial.say(UiText.t("Enter a chapter first."))
		return
	_pending_trials.append(TestCommand.create(0, kind, amount, side))
	if kind == TestCommand.Kind.ENEMY_GOLD:
		_hud.campaign_panel.enemy_gift += amount
		_campaign.changes += 1
	if not _in_battle():
		_hud.trial.say(UiText.t("It will happen as soon as the battle starts."))
	elif ticker.paused:
		_hud.trial.say(UiText.t("It will happen when the battle resumes."))
	else:
		_hud.trial.say("")


func _drop_trials() -> void:
	_pending_trials.clear()
	_hud.campaign_panel.enemy_gift = 0


## A test order travels alone: it waits for a tick without other orders and for the resume.
func _flush_trials() -> void:
	if not _campaign.trial:
		return
	var fighting := scenario == 0 and _in_battle()
	_hud.trial.refresh(fighting, world.assault_player != null)
	if not fighting:
		_hud.trial.reset_battle()
	if _pending_trials.is_empty() or not fighting or not _battle_active() or ticker.paused:
		return
	if runner.live == null:
		_drop_trials()
		_hud.trial.say(UiText.t("This battle does not run on the C++ core."))
		return
	if not world._pending.is_empty() or world.get_winner() != SimWorld.NO_WINNER:
		return
	for order in _pending_trials:
		order.tick = world.tick + 1
		var problem := order.validate(world)
		if problem.is_empty() and not runner.queue_command(order):
			problem = "not possible now"
		_hud.trial.say(
			UiText.t("Refused: %s") % UiText.t(problem) if problem else UiText.t("Done.")
		)
	_drop_trials()


func _preparing_expedition() -> bool:
	return (
		scenario == 0
		and world.assault_player != null
		and _campaign.state.phase == CampaignState.Phase.MORNING
		and not _story.open
		and not _hud.menu.visible
	)


## A truce order of the endless siege (EndlessPanel): dismiss goes to the selected squads.
func _on_endless_request(operation: EndlessCommand.Action, kind: StringName) -> void:
	var ids := selection.ids() if operation == EndlessCommand.Action.DISMISS else PackedInt32Array()
	_submit(EndlessCommand.create(world.tick + 1, operation, kind, ids))


## A title or pause menu choice (the HUD handles the rest itself).
func _menu_action(action: StringName) -> void:
	if _road_view and action in [&"save", &"strategic_withdraw"]:
		_strategic.request(&"withdraw" if action == &"strategic_withdraw" else &"save")
		return
	if _story.strategic_prologue and action == &"main":
		_save_battle()
		_story.disable_strategic_prologue()
		_new_battle()
		return
	match action:
		&"continue":
			if not _story.unfinished().is_empty():
				_continue_story()
			else:
				_continue_standalone()
		&"continue_standalone":
			_continue_standalone()
		&"trial":
			set_trial(true)
			_story.request("open", "")
			_hud.trial.show()
		&"save", &"main", &"quit":
			_save_battle()
			if action != &"save":
				_finish_gameplay_recording("left_scene")
			if action == &"main":
				set_trial(false)
		&"commander":
			_story.open = false
			scenario = 1
			_new_battle()
		&"restart":
			_request_action(&"restart_battle")


func _battle_active() -> bool:
	return not _hud.menu.visible and not _strategic_modal_open() and _in_battle()


## Where the tutorial stands: a battle, the first campaign mornings (preparations, before
## the enemy comes) or nothing (a menu, the map, the night).
func _teaching_stage() -> Tutorial.Stage:
	if _road_view or world.assault_player != null:
		return Tutorial.Stage.NONE
	if _battle_active():
		return Tutorial.Stage.BATTLE
	if (
		not _hud.menu.visible
		and not _story.open
		and scenario == 0
		and _campaign.state.phase == CampaignState.Phase.MORNING
	):
		return Tutorial.Stage.MORNING
	return Tutorial.Stage.NONE


## A battle is open (paused or not): not the map, not a campaign morning or night.
func _in_battle() -> bool:
	return (
		not _story.open
		and (
			scenario != 0
			or _campaign.state.phase in [CampaignState.Phase.ASSAULT, CampaignState.Phase.RAID]
		)
	)


func _can_continue() -> bool:
	return not _story.unfinished().is_empty() or _has_standalone_save()


func _standalone_battle_path() -> String:
	if _campaign.trial:
		return "user://trial-battle.json"
	return "user://test-daily-gold-battle.json" if _campaign.test_daily_gold else BattleSave.PATH


func _story_battle_path(profile: String) -> String:
	if _story.strategic_prologue:
		return StoryFlow.strategic_battle_path(profile)
	if _campaign.trial:
		return "user://trial-battle-story-%s.json" % profile
	if _campaign.test_daily_gold:
		return "user://test-daily-gold-battle-story-%s.json" % profile
	return BattleSave.story_path(profile)


func _has_standalone_save() -> bool:
	if _story.demo:
		return false
	var save := BattleSave.read(_standalone_battle_path())
	if save == null:
		return false
	var state := CampaignCodec.decode(save.campaign, db, true) if save.scenario == 0 else null
	return _valid_save(save, state, false)


func _continue_standalone() -> void:
	if _story.demo:
		return
	if not _load_battle(_standalone_battle_path(), false):
		_story.open = true
		_failed_save()


## The map and title both resume the active story. Starting a fresh mission remains a deploy.
func _request_story(action: String, value: String) -> void:
	if _road_view:
		if action == "open":
			_strategic.request(&"save")
		return
	if _story.strategic_prologue and action == "menu":
		_story.disable_strategic_prologue()
		_new_battle()
	if action == "menu":
		set_trial(false)
		_hud.menu.open(GameMenu.Mode.MAIN, _can_continue())
	elif action == "deploy" and value == _story.unfinished() and not value.is_empty():
		_continue_story()
	else:
		if action == "open" and not _story.open:
			_save_battle()
		_story.request(action, value)


func _continue_story() -> void:
	var path := _story_battle_path(_story.profile.name)
	if _story.strategic_prologue:
		_continue_strategic_prologue(path)
		return
	# A new native refusal ends this attempt; an older error still blocks ticks
	# but must not be mistaken for the result of reading a missing or invalid save.
	var prior_error := _native_error_id
	if _load_battle(path, true) or _native_error_id != prior_error:
		return
	# Older builds wrote story and standalone battles to the same slot. Inspect it without
	# consuming it unless it is demonstrably the active story's valid save.
	if not BattleSave.exists(path):
		if _load_battle(_standalone_battle_path(), true) or _native_error_id != prior_error:
			return
	if BattleSave.exists(path):
		_failed_save()
	_continue_profile_checkpoint()


## A cold strategic Continue cannot silently adopt an older tactical record or
## abandon an unreadable one. The already-owned live world needs no disk replay.
func _continue_strategic_prologue(path: String) -> void:
	if _prologue_recovery_panel.visible:
		return
	if not BattleSave.exists(path) and not DirAccess.dir_exists_absolute(path):
		_continue_profile_checkpoint()
		return
	var observed := PrologueRecovery.tactical_fingerprint(path)
	var save := BattleSave.read(path)
	var reason := _strategic_tactical_reason(save)
	if reason.is_empty():
		var prior_error := _native_error_id
		if _load_battle(path, true) or _native_error_id != prior_error:
			return
		reason = _strategic_tactical_reason(BattleSave.read(path))
		if reason.is_empty():
			reason = "unreadable"
	if _story.can_return(_campaign.state):
		_continue_profile_checkpoint()
		return
	_prologue_recovery_plan = PrologueRecovery.plan(_story, db, reason, observed)
	var mission := str(_prologue_recovery_plan.get("mission", ""))
	var node: Dictionary = db.story.nodes.get(mission, {})
	var title := UiText.mission(mission, str(node.get("name", "")))
	_prologue_recovery_panel.offer(_prologue_recovery_plan, title)


func _strategic_tactical_reason(save: BattleSave) -> String:
	if save == null:
		return "unreadable"
	if not save.latest:
		return "stale"
	var state := CampaignCodec.decode(save.campaign, db, true) if save.scenario == 0 else null
	if state == null or not state.strategic_prologue or not _valid_save(save, state, true):
		return "scope"
	return ""


func _continue_profile_checkpoint() -> void:
	if _story.can_return(_campaign.state):
		_story.open = false
		if scenario != 0:
			scenario = 0
			_rebuild(FrameHistory.Event.RESTORE)  # switch back to the active profile
	else:
		_story.request("deploy", _story.unfinished())


## Freeze the battle replay at the F9 request, not at the end of the post-roll.
func _start_manual_report(at_usec: int) -> void:
	if not _manual_report.is_empty():
		return
	var history := _review.frame_history
	if history == null or history.flight == null:
		var saved := _review.report(world, replay, _hud.options, PackedStringArray(["manual"]))
		if not saved.is_empty() and Reports.is_configured():
			_hud.report_dialog.offer(saved)
		return
	var now := Time.get_ticks_usec()
	var stamp := Time.get_unix_time_from_system() - float(now - at_usec) / 1_000_000.0
	if not history.flight.arm(at_usec, stamp):
		return
	replay.build = BugReport.build_version()
	_manual_report = {
		"tick": world.tick,
		"seed": replay.rng_seed,
		"replay": replay.to_dict().duplicate(true),
		"settings": _hud.options.snapshot(),
	}
	history.trace(now, "report_requested", {})
	_review.notice = "Recording F9 report: 15 more seconds"


func _finish_manual_report(early: bool = false) -> void:
	if _manual_report.is_empty():
		return
	var history := _review.frame_history
	var now := Time.get_ticks_usec()
	if _manual_report_worker == null:
		if not early and not history.flight.due(now):
			return
		var frozen := history.flight.detach_for_export()
		_manual_report_worker = Thread.new()
		var task := func() -> Dictionary: return frozen.finish(now)
		if _manual_report_worker.start(task) != OK:
			_manual_report_worker = null
			_manual_report["flight"] = task.call()
		elif not early:
			_review.notice = "Saving F9 report"
			return
	if _manual_report_worker != null:
		if not early and _manual_report_worker.is_alive():
			return
		_manual_report["flight"] = _manual_report_worker.wait_to_finish()
		_manual_report_worker = null
	var saved := _review.report(
		world, replay, _hud.options, PackedStringArray(["manual"]), _manual_report
	)
	_manual_report = {}
	if not early and not saved.is_empty() and Reports.is_configured():
		_hud.report_dialog.offer(saved)


## Checks battle integrity and records completed battles.
func _review_battle() -> void:
	if _road_view:
		_review_road()
		return
	if runner.live != null and not runner.live.stopped.is_empty():
		world.set_meta(&"native_refusal", runner.live.stopped)
		var strict := DataConvert.to_bool(world.get_meta(&"require_native_act1", false))
		if not strict:
			_go_on_without_owner()
			return
		if _native_stop_pause == NativeStopPause.NONE:
			_native_stop_pause = NativeStopPause.PLAYER if ticker.paused else NativeStopPause.FORCED
		ticker.paused = true
		_campaign.notice = runner.live.stopped
		if _native_error.is_empty():
			_set_native_error(runner.live.stopped, true)
		return
	if runner.live != null and runner.live.dropped > _dropped_seen:
		_dropped_seen = runner.live.dropped
		_campaign.notice = DROPPED_NOTICE
		Log.warn("orders", "taken back: %s" % runner.live.last_drop)
	if _reserve_report:
		_reserve_report = false
		_report_reserve()
	if scenario == 0 and _campaign.state.verified and not Integrity.is_clean():
		_campaign.state.verified = false
	var trusted := (scenario != 0 or _campaign.state.verified) and Integrity.is_clean()
	# Such a battle cannot be replayed from its orders by one simulation: no record, no forgery.
	trusted = trusted and not world.has_meta(SimRunner.RESERVE)
	_review.update(runner, replay, _hud.options, _battle_active(), trusted, _records)
	if _review.forged > 0:
		_review.forged = 0
		_campaign.state.verified = false


## Saves the battle in progress (pause menu, leaving, closing, or mobile suspension).
func _save_battle(suspending: bool = false) -> void:
	if _road_view:
		_save_road_lifecycle(suspending)
	else:
		_save_ordinary_battle(suspending)


func _save_ordinary_battle(suspending: bool) -> void:
	# The title menu can leave test mode with that battle still standing behind the menu.
	if not _in_battle() or (scenario == 0 and _campaign.state.ledger.is_trial() != _campaign.trial):
		return
	var owner := _story.battle_owner(_campaign.state) if scenario == 0 else ""
	if scenario == 0 and not _campaign.state.story_id.is_empty() and owner.is_empty():
		return  # never place an ownerless story battle in the standalone slot
	var path := _story_battle_path(owner) if not owner.is_empty() else _standalone_battle_path()
	# A background notification is not permission to replace a saved battle, even in the same slot.
	if suspending and BattleSave.exists(path):
		return
	if suspending:
		if not _ready_to_suspend():
			Log.info("save", "suspension snapshot skipped: combat tick still in progress")
			return
		runner.join()
	else:
		runner.collect()
	if (
		world.has_meta(ScriptedBattle.INVALID)
		or (runner.live != null and not runner.live.stopped.is_empty())
		or world.get_winner() != SimWorld.NO_WINNER
	):
		return
	if runner.live == null and world.cpp_ticks > 0:
		# Fought by two simulations: its orders alone do not lead back here.
		if not suspending:
			_hud.menu.say("This battle cannot be saved: finish it or start the day again.")
		return
	var state := CampaignCodec.encode(_campaign.state) if scenario == 0 else ""
	var error := BattleSave.write(
		world,
		replay,
		scenario,
		state,
		_campaign.retry,
		path,
		owner,
		selection.group_layout().to_dict()
	)
	if suspending:
		if error == OK:
			_suspend_save_path = path
			_suspend_save_hash = FileAccess.get_sha256(path)
		else:
			Log.warn("save", "suspension snapshot failed: %s" % error_string(error))
	else:
		# If this slot was saved explicitly, it is no longer a provisional recovery save.
		if error == OK and path == _suspend_save_path:
			_suspend_save_path = ""
			_suspend_save_hash = ""
		_hud.menu.say("Battle saved." if error == OK else "Could not save the battle.")


func _ready_to_suspend() -> bool:
	var deadline := Time.get_ticks_usec() + SUSPEND_JOIN_BUDGET_USEC
	while not runner.is_ready() and Time.get_ticks_usec() < deadline:
		OS.delay_usec(SUSPEND_POLL_USEC)
	return runner.is_ready()


func _retire_suspension_save() -> void:
	# Only this still-running session can retire its own file. Process death leaves it for
	# normal Continue. A changed or explicitly saved file must not be removed.
	if (
		not _suspend_save_hash.is_empty()
		and FileAccess.file_exists(_suspend_save_path)
		and FileAccess.get_sha256(_suspend_save_path) == _suspend_save_hash
		and DirAccess.remove_absolute(ProjectSettings.globalize_path(_suspend_save_path)) == OK
	):
		SaveJournal.forget(_suspend_save_path)
	_suspend_save_path = ""
	_suspend_save_hash = ""


## Verify routing and replay before changing the active world or consuming the file.
func _load_battle(path: String, story: bool) -> bool:
	var save := BattleSave.read(path)
	if save == null or (story and _story.strategic_prologue and not save.latest):
		return false
	var state := CampaignCodec.decode(save.campaign, db, true) if save.scenario == 0 else null
	var restored := (
		BattleSetup.from_replay(db, save.replay) if _valid_save(save, state, story) else null
	)
	if restored == null or restored.has_meta(ScriptedBattle.INVALID):
		if restored == null:
			CampaignTrace.unread(path)
		else:
			Log.warn(
				"save", "invalid battle script: %s" % str(restored.get_meta(ScriptedBattle.INVALID))
			)
		return false  # do not adopt or consume a save of invalid mission data
	var attacks := SoldierAttackArt.bind(restored, save.replay)
	if state != null:
		state.verified = state.verified and save.latest
	var candidate := SimRunner.new(restored)
	var resume_owner := false
	var required := save.scenario == 0 and _requires_native(state)
	if save.scenario == 0 and state != null:
		if (
			(experimental_assault or _hud.options.native_battles or required)
			and save.checksum.begins_with(BattleSave.Proof.DOMAIN)
		):
			resume_owner = candidate.begin_assault(state, _generation + 1)
		elif (
			(experimental_defense or _hud.options.native_battles or required)
			and save.checksum.begins_with(BattleSave.Proof.DEFENSE_DOMAIN)
		):
			resume_owner = candidate.begin_defense(state, _generation + 1)
	if resume_owner:
		# A failed native replay never mutates the live scene or consumes the save.
		# After admission, there is no mid-flight switch to another solver.
		if not candidate.live.restore(
			restored,
			save.tick,
			BattleWitness.taken_orders(save.replay),
			save.checksum,
			attacks.recover
		):
			if required:
				_set_native_error("C++ owner could not restore the saved battle")
			return false
		if not candidate.live.enable_display(restored):
			if required:
				_set_native_error("could not open the scene display")
			return false
		_generation += 1
		_restored_owner = candidate
	elif required or not save.fast_forward(restored, attacks.recover):
		if required:
			_set_native_error(SimRoute.refusal(restored, true))
		return false
	if state != null:
		_story.adopt(_campaign, state, save.retry)
	_resume = save
	_restored_world = restored
	_restored_attack_art = attacks
	scenario = save.scenario
	_story.open = false
	_rebuild(FrameHistory.Event.RESTORE)
	BattleSave.remove(path)
	return true


func _valid_save(save: BattleSave, state: CampaignState, story: bool) -> bool:
	if save.scenario != 0:
		return not story and save.profile_name.is_empty()
	if state == null or state.phase not in CampaignCodec.BATTLES:
		return false
	if not story:
		return state.story_id.is_empty() and save.profile_name.is_empty()
	var config: Variant = save.replay.setup.get("campaign")
	if not config is Dictionary:
		return false
	var setup: Dictionary = config
	var raid := state.phase == CampaignState.Phase.RAID
	return (
		_story.can_resume(state, save)
		and (not _story.strategic_prologue or state.strategic_prologue)
		and str(setup.get("mission", "")) == state.story_id
		and DataConvert.to_int(setup.get("day")) == state.day
		and DataConvert.to_bool(save.replay.setup.get("raid")) == raid
		and DataConvert.to_bool(save.replay.setup.get("story_assault")) == state.story_assault
	)


func _failed_save() -> void:
	_story.notice = "The saved battle cannot be loaded on this version."
	_story.dirty = true


func _finish_gameplay_recording(reason: String) -> void:
	if _road_view:
		return
	var recording := _campaign.gameplay_recording
	if recording == null or not recording.tracks(_campaign.state):
		return
	runner.collect()
	var outcome := "terminal" if world.get_winner() != SimWorld.NO_WINNER else reason
	var path := recording.finish(_campaign.state, world, replay, outcome)
	if not path.is_empty():
		_review.notice = "Gameplay recording saved locally"
		Log.info("recording", "gameplay recording saved: " + ProjectSettings.globalize_path(path))
	else:
		_review.notice = "Could not save gameplay recording"


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_CLOSE_REQUEST:
			if runner != null:
				_save_battle()
		NOTIFICATION_APPLICATION_PAUSED:
			if _app_suspended:
				return
			_app_suspended = true
			if runner != null:
				runner.drop_backlog()
				# The pause menu is a live session; the title, map and mornings are not.
				var title := _hud.menu.visible and _hud.menu.mode == GameMenu.Mode.MAIN
				if _native_error.is_empty() and not title:
					_save_battle(true)
		NOTIFICATION_APPLICATION_RESUMED:
			if _app_suspended:
				_app_suspended = false
				_discard_resume_delta = true


## The ticks that came due this frame join the runner's backlog (dropped outside a battle).
func _schedule_ticks(delta: float) -> void:
	if _native_error.is_empty() and _battle_active():
		var before := runner.dropped_ticks + ticker.dropped_ticks
		runner.schedule(ticker.advance(delta))
		if _review.frame_history != null:
			var dropped := runner.dropped_ticks + ticker.dropped_ticks - before
			_review.frame_history.scheduling(runner.backlog(), dropped)
	else:
		runner.drop_backlog()


## A frame while the background job still runs (a heavy tick, or several at x3): the world is
## being written, so nothing here reads it. Soldiers, marks, arrows, flights, sparks and
## flyers go on from what was copied at the last tick (SoldierArt, BattleSnapshot): they move
## on to the end of that tick's step and wait there. The field, the HUD and speech bubbles
## keep what they last drew, the camera still pans, input waits in _pending_input, and the
## ticks that come due join the backlog. Waiting in collect() instead froze the whole frame.
func _hold_frame(delta: float) -> void:
	runner.held_frames += 1
	_pan_camera(delta)
	_hud.minimap.update_view(BattleSpace.PROJECTION.affine_inverse() * _camera.visible_area())
	_shown_alpha = held_alpha(_shown_alpha, ticker, delta)
	_soldiers.glide(_shown_alpha, delta)
	_feedback.hold(_shown_alpha, ticker, _camera, delta)
	_fit_chatter()
	_schedule_ticks(delta)


## A passive raid panel may fill the right edge; it must not eat edge scrolling.
func _pan_camera(delta: float) -> void:
	if _bench != null or _hud.bindings.visible or _hud.menu.visible or _story.open:
		return
	var hovered := get_viewport().gui_get_hovered_control()
	var blocks_edge := hovered is BaseButton or hovered is ScrollBar or hovered is LineEdit
	_camera.pan(delta, not blocks_edge and not _hud.mobile_controls)


func _fit_chatter() -> void:
	var speech := _feedback.talk
	if speech.bubbles.is_empty():
		return
	var areas := _hud.chatter_obstacles()
	var hint := _hover.label_area()
	if hint.has_area():
		areas.append(hint)
	speech.reserve_hud(areas)
	speech.queue_redraw()


## The share of the step to draw on a held frame: it keeps time with the battle up to the
## end of the last simulated step. The ticks after it are still being computed.
static func held_alpha(shown: float, clock: FixedTicker, delta: float) -> float:
	if clock.paused:
		return shown
	return minf(1.0, shown + delta * clock.time_scale * float(clock.tick_rate))


func _configure_render_probe() -> void:
	_soldiers.history = _review.frame_history
	var viewport := get_viewport()
	if RenderingServer.is_on_render_thread():
		RenderingServer.frame_post_draw.connect(_review.frame_history.post_draw)
		RenderingServer.viewport_set_measure_render_time(viewport.get_viewport_rid(), true)
	else:
		# A child SubViewport can disappear with its scene. Only the root Window outlives
		# the queued read; a nested battle leaves these metrics unavailable.
		var root_viewport := viewport.get_viewport_rid() if viewport == get_tree().root else RID()
		_review.frame_history.use_separate_render(root_viewport)
		if root_viewport.is_valid():
			RenderingServer.viewport_set_measure_render_time(root_viewport, true)


func _close_battle_review() -> void:
	if _review.frame_history != null:
		_review.frame_history.close_render_probe()
		var viewport := get_viewport()
		if not RenderingServer.is_on_render_thread() and viewport == get_tree().root:
			RenderingServer.viewport_set_measure_render_time(viewport.get_viewport_rid(), false)
	_review.cancel()


## Drawing for this frame is done: simulate the next ticks in the background.
func _on_frame_pre_draw() -> void:
	if _review.frame_history != null:
		_review.frame_history.pre_draw()
	if runner != null and not _app_suspended and _native_error.is_empty():
		runner.start_due(_bench.tick_dispatch_limit() if _bench != null else -1)
	if _review.frame_history != null:
		_review.frame_history.request_render_probe()


## Debug heading suffix: how many frames skipped the world while a job overran.
func _held_note(debug: bool) -> String:
	return "  held %d" % runner.held_frames if debug and runner.held_frames > 0 else ""


func _mark_stage(stage: int) -> void:
	if _review.frame_history != null:
		_review.frame_history.mark(stage)


func _measure_frame(held: bool) -> void:
	var history := _review.frame_history
	if history == null:
		return
	if not held:
		var day := _campaign.state.day if scenario == 0 else 0
		history.scene(world, _frame_mode(), day, ticker.time_scale)
	var calls := history.per_frame_draw_calls()
	history.trace_camera = _camera.position
	var area := _camera.visible_area()
	history.view(_camera.zoom.x, area.size, _soldiers.drawn.size(), calls, held, area.position)
	history.mark(FrameHistory.Stage.HELD if held else FrameHistory.Stage.FEEDBACK)


func _frame_mode() -> String:
	if _hud.menu.visible:
		return "menu"
	if _story.open:
		return "map"
	if not _in_battle():
		return str(CampaignState.Phase.keys()[_campaign.state.phase]).to_lower()
	if ticker.paused:
		return "paused"
	if world.siege == null:
		return "field"
	return "attack" if world.attacker_controlled else "defense"


## Deliberately opt-in while mobile performance and replay parity are being measured.
static func _configure_native_experiments() -> void:
	for arg in OS.get_cmdline_user_args():
		match arg:
			"--native-targets":
				TargetMirror.enabled = true
			"--native-target-simd":
				TargetMirror.enabled = true
				TargetMirror.simd = true
			"--native-workers=auto":
				NativeBridge.separation_execution = 2


## Mount the strategic controls over, not alongside, the ordinary HUD. They never read a
## worker-owned world; request callbacks only set intent until BattleSandbox's ready frame.
func _install_strategic_ui() -> void:
	_strategic.base_db = db
	_strategic_modal = ColorRect.new()
	_cargo_panel = StrategicCargoPanel.new()
	_strategic_outcome = StrategicBattleOutcome.new()
	_prologue_recovery_panel = RecoveryPanel.new()
	_strategic_modal.color = Color(0.03, 0.025, 0.02, 0.78)
	_strategic_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	(_hud.menu.get_parent() as Control).add_child(_strategic_modal)
	_strategic_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for panel: PanelContainer in [_cargo_panel, _strategic_outcome, _prologue_recovery_panel]:
		_strategic_modal.add_child(panel)
		panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
		panel.grow_vertical = Control.GROW_DIRECTION_BOTH
		panel.visibility_changed.connect(_sync_strategic_modal)
	_strategic_modal.hide()
	_hud.menu.strategic_entry_requested.connect(_strategic.request.bind(&"entry"))
	_hud.menu.strategic_expanded_entry_requested.connect(_strategic.request.bind(&"entry_expanded"))
	_hud.menu.strategic_battle_requested.connect(_strategic.request_battle)
	_hud.menu.strategic_run_requested.connect(_strategic.request_expedition)
	_hud.menu.expeditions.visibility_changed.connect(_expedition_picker_visibility)
	_hud.menu.expedition_page = _strategic.expedition_page
	_hud.menu.can_withdraw_road = _strategic.can_withdraw
	_cargo_panel.requested.connect(_queue_cargo)
	_strategic_outcome.chosen.connect(_strategic.request)
	_prologue_recovery_panel.confirmed.connect(_strategic.request.bind(&"prologue_restart"))
	_prologue_recovery_panel.cancelled.connect(_cancel_prologue_recovery)


func _expedition_picker_visibility() -> void:
	if not _hud.menu.expeditions.is_visible_in_tree():
		_strategic.cancel_expedition_request()


func _strategic_modal_open() -> bool:
	return _strategic_modal != null and _strategic_modal.visible


func _sync_strategic_modal() -> void:
	_strategic_modal.visible = (
		_cargo_panel.visible or _strategic_outcome.visible or _prologue_recovery_panel.visible
	)


func _cancel_prologue_recovery() -> void:
	_prologue_recovery_plan = {}
	if _strategic.pending == &"prologue_restart":
		_strategic.pending = &""
		_strategic.token = ""


func _recover_prologue() -> void:
	if not _prologue_recovery_panel.visible or _prologue_recovery_plan.is_empty():
		return
	if (
		_story.can_return(_campaign.state)
		or str(_prologue_recovery_plan.get("run", "")) != _strategic.run_id()
	):
		_prologue_recovery_panel.refused(PrologueRecovery.CHANGED)
		return
	var result := PrologueRecovery.preserve(_story, db, _prologue_recovery_plan)
	if not DataConvert.to_bool(result.get("ok", false)):
		_prologue_recovery_panel.refused(str(result.get("problem", PrologueRecovery.UNPRESERVED)))
		return
	_prologue_recovery_panel.hide()
	_prologue_recovery_plan = {}
	_story.request("deploy", str(result["mission"]))


func _queue_cargo(gold: int, powder: int) -> void:
	_strategic.cargo_gold = gold
	_strategic.cargo_powder = powder
	_strategic.cargo_pending = true


func _cargo_required() -> bool:
	var state := _campaign.state
	return (
		_story.strategic_prologue
		and state != null
		and StoryOperationCargo.is_mission(state.story_id)
		and state.day == state.duration
		and state.phase == CampaignState.Phase.MORNING
		and state.evacuation_cargo.is_empty()
	)


## At the start of a safe frame; true if the displayed scene was changed, so the
## caller must not proceed with the previous world's render data.
func _process_strategic_request() -> bool:
	if _strategic.cargo_pending:
		_strategic.cargo_pending = false
		if _story.load_evacuation_cargo(_campaign, _strategic.cargo_gold, _strategic.cargo_powder):
			_cargo_panel.hide()
			_rebuild(FrameHistory.Event.CAMPAIGN)
			return true
		_cargo_panel.refused()
	var action := _strategic.pending
	var token := _strategic.token
	_strategic.pending = &""
	var changed := false
	match action:
		&"entry", &"entry_expanded":
			_open_strategic_entry(action == &"entry_expanded")
			changed = true
		&"expedition":
			if not _hud.menu.expeditions.is_visible_in_tree():
				return false
			if not _strategic.pending_create and token.is_empty():
				_hud.menu.say("The saved expedition could not be opened. It was not replaced.")
			else:
				_open_strategic_entry(_strategic.pending_expanded, token, _strategic.pending_create)
			changed = true
		&"prologue_restart":
			_recover_prologue()
		&"prologue_advance":
			if _cargo_required():
				_cargo_panel.offer(_campaign.state)
			else:
				_campaign.receive("advance", "")
		&"enter":
			var value := _strategic.pending_road
			_strategic.pending_road = null
			_generation += 1
			if _strategic.enter(value, _generation):
				_attach_road_view()
				changed = true
			elif _strategic.has_defeat():
				_strategic_outcome.show_defeat(_strategic.quote())
			else:
				_say_road_problem()
		&"save", &"withdraw":
			if _road_view:
				var accepted := _strategic.suspend() if action == &"save" else _strategic.withdraw()
				if accepted:
					_show_road_map()
					changed = true
				elif _strategic.road.battle == null:
					_show_road_map()
					_say_road_problem()
					changed = true
				else:
					_hud.menu.say(_strategic.problem)
		&"retry", &"recover":
			_generation += 1
			_drop_road_view()
			var accepted := (
				_strategic.retry(_generation)
				if action == &"retry"
				else _strategic.recover(_generation)
			)
			if accepted:
				_attach_road_view()
			else:
				_show_road_map()
				_say_road_problem()
			changed = true
		&"retreat":
			var quote := _strategic.quote()
			if _strategic.retreat(token):
				_show_road_map()
				_strategic_outcome.show_result(_strategic.road, quote)
				changed = true
			else:
				_strategic_outcome.say_problem(_strategic.problem)
		&"return":
			_strategic_outcome.hide()
			if _secret_ending:
				_secret_ending = false
				_story.disable_strategic_prologue()
				_new_battle()
				_hud.menu.open(GameMenu.Mode.MAIN, _can_continue())
			elif _road_view:
				_show_road_map()
				changed = true
		&"return_saved":
			_show_road_map()
			if not _strategic.problem.is_empty():
				_say_road_problem()
			changed = true
	return changed


func _open_strategic_entry(expanded: bool = false, run: String = "", create: bool = false) -> void:
	if not _strategic.select_route(expanded, run, create):
		_hud.menu.say(_strategic.problem)
		return
	if _strategic.existing_road():
		if _strategic.load_road():
			_show_road_map()
		else:
			_hud.menu.say(_strategic.problem)
		return
	if (
		not create
		and not run.is_empty()
		and not FileAccess.file_exists(StrategicExpeditionCatalog.profile_path(run))
	):
		_hud.menu.say("The saved expedition could not be opened. It was not replaced.")
		return
	if not _story.enable_strategic_prologue(_strategic.run_id()):
		_hud.menu.say("The experimental prologue could not be opened.")
		return
	if _maybe_strategic_ending():
		return
	_hud.menu.hide()
	_story.open = true
	_story.dirty = true


## No ordinary Act I map becomes the next step after the verified final disposition.
func _maybe_strategic_ending() -> bool:
	if not _story.strategic_prologue or _secret_ending:
		return false
	match _story.strategic_ending():
		"evacuated":
			if _strategic.evacuate(_story.strategic_evacuation(), _story.profile.name):
				_show_road_map()
			else:
				_story.disable_strategic_prologue()
				_new_battle()
				_hud.menu.open(GameMenu.Mode.MAIN, _can_continue())
				_hud.menu.say(_strategic.problem)
			return true
		"held":
			_secret_ending = true
			_hud.menu.hide()
			_strategic_outcome.secret_ending()
			return true
	return false


## Common renderer/HUD, exact battle context. _open_scenario reads these three
## borrowed references instead of running BattleSetup or beginning another owner.
func _attach_road_view() -> void:
	_road_view = true
	# A borrowed day-one world is not the ordinary campaign's tutorial. Hide the
	# overlays without finishing their lessons or changing the shared options.
	_hud.guide.hide()
	_hud.tutorial.hide()
	_hud.first_sight.reset()
	db = _strategic.road.chapter.db
	scenario = 0
	_campaign.db = db
	_campaign.state = _strategic.road.battle.presentation_state()
	_campaign.requests.clear()
	_campaign.retry = ""
	_campaign.notice = ""
	_campaign.trial = false
	_story.open = false
	_hud.story.hide()
	_hud.menu.hide()
	_hud.menu.road_pause = true
	_strategic_outcome.hide()
	ticker.paused = false
	_rebuild(FrameHistory.Event.STORY)
	_generation = maxi(_generation, world.cpp_generation)


## After a bridge release the ordinary scene must not keep an old owner alive.
## A parked title gets an ordinary morning world, not a second strategic owner.
func _drop_road_view() -> void:
	if not _road_view:
		return
	if runner != null:
		runner.collect()
		runner.drop_backlog()
		runner.after_job = Callable()
	runner = null
	world = null
	replay = null
	_campaign.state = null
	_road_view = false


func _show_road_map() -> void:
	_drop_road_view()
	_story.disable_strategic_prologue()
	db = _strategic.base_db
	scenario = 0
	_story.open = true
	_hud.menu.road_pause = false
	_new_battle()
	_hud.story.hide()
	_hud.menu.show_strategic(_strategic.road)
	_strategic_outcome.hide()
	if _strategic.has_defeat():
		_strategic_outcome.show_defeat(_strategic.quote())


func _say_road_problem() -> void:
	if _strategic_outcome.visible:
		_strategic_outcome.say_problem(_strategic.problem)
	elif _hud.menu.strategic_screen != null:
		_hud.menu.strategic_screen.say_problem(_strategic.problem)
	else:
		_hud.menu.say(_strategic.problem)


func _review_road() -> void:
	if runner.live != null and not runner.live.stopped.is_empty():
		if _native_error.is_empty():
			_set_native_error(runner.live.stopped, true)
			_review.report(
				world, replay, _hud.options, PackedStringArray(["strategic_native_refusal"])
			)
			_strategic_outcome.show_refusal()
		ticker.paused = true
		runner.drop_backlog()
		return
	# The strategic receipt, not the ordinary achievements path, certifies this result.
	_review.update(runner, replay, _hud.options, false, false)
	if runner.live != null and runner.live.dropped > _dropped_seen:
		_dropped_seen = runner.live.dropped
		_campaign.notice = DROPPED_NOTICE


func _finish_road_day() -> bool:
	if (
		not _road_view
		or not _strategic.presenting
		or _strategic_modal_open()
		or world.get_winner() == SimWorld.NO_WINNER
	):
		return false
	if runner.live == null or not runner.live.stopped.is_empty():
		return false
	ticker.paused = true
	if _strategic.road.battle.has_next_day():
		_generation += 1
		if _strategic.next_day(_generation):
			_attach_road_view()
			return true
		_strategic_outcome.show_refusal()
	elif _strategic.finish():
		if _strategic.has_defeat():
			_strategic_outcome.show_defeat(_strategic.quote())
		else:
			_strategic_outcome.show_result(_strategic.road)
	else:
		_strategic_outcome.show_refusal()
	return false


func _save_road_lifecycle(suspending: bool) -> void:
	if not _strategic.presenting or runner == null:
		return
	if suspending and not _ready_to_suspend():
		return
	runner.join()
	if world.get_winner() != SimWorld.NO_WINNER:
		return  # the prior committed point remains valid if the terminal proof was not staged
	var saved := _strategic.suspend()
	if suspending and (saved or _strategic.road.battle == null):
		_strategic.request(&"return_saved")
