class_name BattleSession
extends Node2D
## What the battlefield scene shares with its menus: the battle in progress (world, replay,
## scenario), the campaign and story flows, and the title/pause menu actions that open, save
## and restore battles. The scene (battle_sandbox.gd) adds input, drawing and the HUD loop.

var db: GameDB
var ticker: FixedTicker = FixedTicker.new(SimWorld.TICK_RATE)
var scenario: int = 0
var world: SimWorld
var runner: SimRunner
var replay: Replay
var selection := Selection.new(0)  ## the player's squads (team 0)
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
var _records := RecordBook.load_local()
var _story := StoryFlow.new()
var _resume: BattleSave
## Orders the simulation has not taken yet (given during the tactical pause), drawn as arrows.
var _pending_orders := PendingOrders.new()
## The battle was paused for a hint at first sight (and resumes when it closes).
var _hint_held: bool = false


func _init() -> void:
	_hud.first_sight.pause_requested.connect(_pause_for_hint)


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


func _new_battle() -> void:
	pass


func _request_action(_action: StringName) -> void:
	pass


## A click on the countryside past the field: returns whether anything took fright there (the
## scene implements it).
func _poke_countryside(_point: Vector2) -> bool:
	return false


## Sends a command to the battle in progress (the scene implements it).
func _submit(_command: SimCommand) -> void:
	pass


## A squad hired during a night raid (ReinforcePanel), at the campaign's price.
func _on_raid_hire(kind: StringName, price: int) -> void:
	_submit(RaidHireCommand.create(world.tick + 1, kind, price))


## A truce order of the endless siege (EndlessPanel): dismiss goes to the selected squads.
func _on_endless_request(operation: EndlessCommand.Action, kind: StringName) -> void:
	var ids := selection.ids() if operation == EndlessCommand.Action.DISMISS else PackedInt32Array()
	_submit(EndlessCommand.create(world.tick + 1, operation, kind, ids))


## A title or pause menu choice (the HUD handles the rest itself).
func _menu_action(action: StringName) -> void:
	match action:
		&"continue":
			if _story.open and BattleSave.exists():
				_load_battle()
			elif _story.open and not _story.unfinished().is_empty():
				_story.request("deploy", _story.unfinished())
		&"save", &"main", &"quit":
			_save_battle()
		&"commander":
			_story.open = false
			scenario = 1
			_new_battle()
		&"restart":
			_request_action(&"restart_battle")


func _battle_active() -> bool:
	return not _hud.menu.visible and _in_battle()


## Where the tutorial stands: a battle, the first campaign mornings (preparations, before
## the enemy comes) or nothing (a menu, the map, the night).
func _teaching_stage() -> Tutorial.Stage:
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
	return BattleSave.exists() or not _story.unfinished().is_empty()


## Battle history, diagnostics and, once a finished battle's re-play agrees (BattleWitness),
## its achievements and records. A campaign battle its own orders cannot reach turns the
## campaign unverified.
func _review_battle() -> void:
	var trusted := scenario != 0 or _campaign.state.verified
	_review.update(runner, replay, _hud.options, _battle_active(), trusted, _records)
	if _review.forged > 0:
		_review.forged = 0
		_campaign.state.verified = false


## Saves the battle in progress (pause menu, leaving for the menu, closing the window).
func _save_battle() -> void:
	if not _in_battle() or world.get_winner() != SimWorld.NO_WINNER:
		return
	runner.collect()
	var state := CampaignCodec.encode(_campaign.state) if scenario == 0 else ""
	var error := BattleSave.write(world, replay, scenario, state, _campaign.retry)
	_hud.menu.say("Battle saved." if error == OK else "Could not save the battle.")


## Opens the saved battle; the save is used up (saving again writes a new one).
func _load_battle() -> void:
	_resume = BattleSave.read()
	BattleSave.remove()
	var state := (
		CampaignCodec.decode(_resume.campaign, db, true)
		if _resume != null and _resume.scenario == 0
		else null
	)
	if _resume == null or (_resume.scenario == 0 and state == null):
		_resume = null
		_story.notice = "The saved battle cannot be loaded on this version."
		_story.dirty = true
		return
	if state != null and not _story.can_resume(state):
		_resume = null
		if not _story.unfinished().is_empty():
			_story.request("deploy", _story.unfinished())
		return
	if state != null:
		state.verified = state.verified and _resume.latest
		_story.adopt(_campaign, state, _resume.retry)
	scenario = _resume.scenario
	_story.open = false
	_open_scenario()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and runner != null:
		_save_battle()


## The ticks that came due this frame join the runner's backlog (dropped outside a battle).
func _schedule_ticks(delta: float) -> void:
	if _battle_active():
		runner.schedule(ticker.advance(delta))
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
	if not _hud.bindings.visible:
		_camera.pan(delta, get_viewport().gui_get_hovered_control() == null)
	_shown_alpha = held_alpha(_shown_alpha, ticker, delta)
	_soldiers.glide(_shown_alpha, delta)
	_feedback.hold(_shown_alpha, ticker, _camera, delta)
	_fit_chatter()
	_schedule_ticks(delta)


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


## Drawing for this frame is done: simulate the next ticks in the background.
func _on_frame_pre_draw() -> void:
	if runner != null:
		runner.start_due()


## Debug heading suffix: how many frames skipped the world while a job overran.
func _held_note(debug: bool) -> String:
	return "  held %d" % runner.held_frames if debug and runner.held_frames > 0 else ""
