# gdlint: disable=max-file-lines
extends BattleSession
## Runs the campaign and sandbox battles through the fixed-tick simulation.

const BATTLE_PROJECTION := BattleSpace.PROJECTION
const PLAYER_TEAM: int = 0
## The villagers outside the walls run indoors once an enemy squad is this close to the wall
## (field px east of it).
const VILLAGE_ALARM: float = 1300.0

var last_tick_usec: int = 0
var battle_seed: int = 1
var data_error: String = ""

var _orders := BattleOrders.new()
## The next _open_scenario rebuilds the same battle after a campaign change (a hire, a
## building, a tower): the camera stays where the player left it.
var _keep_view: bool = false
var _pending_endless: bool = false
var _ground := StonewatchGround.new()
var _landscape := LandscapeLayer.new()
var _roofs := CastleRoofs.new()
## The story scene whose season the landscape wears, and that season.
var _season_scene := "-"
var _scene_season := "summer"
var _voice := OrderVoice.new()
var _scheduled_count: int = 0
var _scheduled_tick: int = 0
var _screenshot_path: String = ""
## Dev: --screenshot-view=dx,dy,zoom moves the screenshot camera from the gate view (projected
## px) and zooms it; --screenshot-clean hides the interface for art checks.
var _screenshot_view := Vector3.ZERO
var _squads: Array[SimSquad] = []  ## the selected ones, as of this tick
var _pending_hero: bool = false
var _siege_requests := SiegeRequests.new()
var _sides := SideButtons.new()
var _battle_input := BattleSandboxInput.new(self, _orders, _siege_requests)
var _seen_group_revision: int = 0
var _orders_given: int = 0


func _ready() -> void:
	UiTheme.install()
	if _story.demo:
		Log.info("demo", "Black Day Demo: Act I")
	_configure_native_experiments()
	if OS.has_feature("mobile"):
		Engine.max_fps = 30
		get_tree().quit_on_go_back = false
	var input_config := InputConfig.new()
	var input_problem := input_config.load_bindings()
	if not input_problem.is_empty():
		Log.warn("input", input_problem + " · using default bindings")
	db = GameDB.load_default(SimWorld.TICK_RATE)
	_review = BattleReview.new(db)
	if DisplayServer.get_name() != "headless":
		_review.frame_history = FrameHistory.new()
		_review.frame_history.flight = FrameHistory.Flight.new()
		_soldiers.history = _review.frame_history
		_ground.measure_with(_review.frame_history)
		_siege_requests.history = _review.frame_history
		_configure_render_probe()
	if not db.is_valid():
		data_error = "DATA ERRORS:\n" + "\n".join(db.load_errors)
		Log.error("data", data_error)
	_camera = BattleCamera.new()
	add_child(_camera)
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	add_child(_ground)
	add_child(_landscape)
	add_child(_soldiers)
	add_child(_roofs)
	add_child(_feedback)
	add_child(_voice)
	add_child(_hover)
	_feedback.soldiers = _soldiers
	_landscape.galleries.soldiers = _soldiers
	add_child(_hud)
	_hud.action_requested.connect(_request_action)
	_hud.map_centered.connect(_center_map)
	_hud.menu_requested.connect(_menu_action)
	_hud.build(input_config)
	_install_strategic_ui()
	_sides.attach(_hud.minimap.get_parent() as Control, _hud.minimap, _hud.mobile_controls)
	_sides.action.connect(_request_action)
	_hud.squad_tray.squad_selected.connect(_battle_input.select_tray_squad)
	_hud.squad_tray.group_selected.connect(_battle_input.select_tray_group)
	_hud.squad_tray.grouping_changed.connect(_battle_input.group_tray_squad)
	_hud.squad_tray.preset_chosen.connect(_battle_input.arm_tray_preset)
	_hud.squad_tray.touch_captured.connect(_battle_input.watch_touch)
	_hud.siege_panel.order_requested.connect(_request_siege)
	_hud.siege_panel.place_requested.connect(_battle_input.arm_placement)
	_hud.campaign_panel.requested.connect(_trace_campaign_request)
	_hud.building_popup.requested.connect(_trace_campaign_request)
	_hud.building_popup.place_requested.connect(_battle_input.arm_placement)
	_hud.campaign_panel.place_requested.connect(_battle_input.arm_placement)
	_hud.story.requested.connect(_request_story)
	_hud.story.endless_requested.connect(func() -> void: _pending_endless = true)
	_hud.options_popup.changed.connect(_apply_options)
	_hud.music.bind(_feedback.jukebox, _hud.options)
	_story.options = _hud.options
	_hud.story.keep_rules = db.rules.keep
	_hud.panel.hero_requested.connect(func() -> void: _pending_hero = true)
	_hud.wall_popup.work_requested.connect(
		func(action: SiegeCommand.Action, point: Vector2) -> void:
			var command := SiegeCommand.create(0, action)
			if action == SiegeCommand.Action.DEMOLISH:
				command.profile = SiegeCommand.DEMOLISH_FIELD_WALL
			command.point = point
			_siege_requests.pending.append(command)
	)
	_hud.wall_popup.squads_selected.connect(
		func(ids: PackedInt32Array) -> void:
			_campaign.stop_recruiting()
			selection.select_ids(ids)
	)
	_hud.tower_popup.work_requested.connect(
		func(command: SiegeCommand) -> void: _siege_requests.pending.append(command)
	)
	_hud.result.restart_requested.connect(_request_action.bind(&"restart_battle"))
	_hud.result.retry_requested.connect(_campaign.receive.bind("retry", ""))
	_hud.result.map_requested.connect(_story.request.bind("open", ""))
	_hud.endless.requested.connect(_on_endless_request)
	_hud.reinforce.requested.connect(_on_reinforcement)
	_hud.engines.requested.connect(_on_engine_order)
	_hud.engines.purchase_requested.connect(_on_engine_purchase)
	_hud.engines.camp_build_requested.connect(_on_camp_build)
	_hud.engines.camp_refund_requested.connect(_on_camp_refund)
	_hud.endless.bind(db)
	if data_error != "":
		_hud.status.text = data_error
		set_process(false)
		return
	RenderingServer.frame_pre_draw.connect(_on_frame_pre_draw)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshot="):
			_screenshot_path = arg.trim_prefix("--screenshot=")
			ticker.time_scale = 3.0
			scenario = 1
		elif arg.begins_with("--screenshot-view="):
			var parts := arg.trim_prefix("--screenshot-view=").split_floats(",")
			if parts.size() == 3:
				_screenshot_view = Vector3(parts[0], parts[1], parts[2])
		elif arg == "--screenshot-clean":
			_hud.visible = false
	_bench = BenchRun.create(self)
	_story.bind(db)
	_hud.field_guide.bind(db)
	_story.open = _screenshot_path.is_empty()
	_hud.options.apply_window()
	_new_battle()
	if _screenshot_view.z > 0.0:
		_camera.zoom = Vector2.ONE * _screenshot_view.z
		_camera.center_on(_camera.position + Vector2(_screenshot_view.x, _screenshot_view.y))
	if _story.open:
		_hud.menu.open(GameMenu.Mode.MAIN, _can_continue())


func _new_battle() -> void:
	_hud.journal.reset()
	battle_seed += 1
	if scenario == 0:
		_campaign.reset(db, battle_seed, _hud.commander_menu)
	_rebuild(FrameHistory.Event.NEW_BATTLE)


func _open_scenario() -> void:
	if runner != null:
		runner.collect()
	var keep_view := _keep_view and _camera.field.has_area()
	_keep_view = false
	var view := Vector3(_camera.position.x, _camera.position.y, _camera.zoom.x)
	var menu := _hud.commander_menu
	menu.visible = (
		scenario == 1
		or (
			scenario == 0
			and _campaign.state.story_id.is_empty()
			and _campaign.state.day == 1
			and _campaign.state.phase == CampaignState.Phase.MORNING
		)
	)
	menu.night.visible = scenario == 1
	menu.challenges.visible = scenario == 0
	_hud.campaign_panel.visible = scenario == 0
	if _road_view:
		replay = _strategic.road.battle.presentation_replay()
		world = _strategic.road.battle.world()
		_hud.campaign_panel.bind(db, _campaign.state)
		_hud.refresh.forget(&"campaign")
	else:
		match scenario:
			0:
				_bind_campaign()
			1:
				replay = BattleSetup.commander_replay(
					battle_seed, menu.difficulty, menu.oaths, menu.raid
				)
			5:
				replay = AssaultPractice.replay(battle_seed)
			4:
				replay = BattleSetup.endless_replay(
					battle_seed, menu.difficulty, menu.oaths | _hud.options.oaths
				)
			_:
				replay = BattleSetup.sandbox_replay(battle_seed, scenario == 2)
		if _resume != null:
			replay = _resume.replay
		elif not _hud.options.awareness:
			replay.setup["awareness"] = false  # a rule of the battle: its replay keeps it
		world = _restored_world if _resume != null else BattleSetup.from_replay(db, replay)
	var saved_groups: SquadGroupLayout = _resume.group_layout if _resume != null else null
	_resume = null
	_restored_world = null
	_camera.field = BATTLE_PROJECTION * world.bounds
	selection = Selection.new(1 if world.attacker_controlled else PLAYER_TEAM)
	if saved_groups != null:
		selection.restore_groups(saved_groups)
	elif not _road_view and scenario == 0 and world.supplies != null:
		var saved := _story.groups_for(_campaign.state)
		if saved != null:
			selection.restore_groups(saved.translated(world.supplies.deployment))
	_seen_group_revision = selection.group_layout().revision
	if scenario == 0 and not _road_view:
		selection.select_ids(_campaign.take_focus(world))
	_hud.siege_panel.bind_scenario(null if world.attacker_controlled else world.siege)
	var defending := world.siege != null and not world.attacker_controlled
	var attacking := world.assault_player != null
	_hud.update_tabs(defending, scenario == 0, attacking)
	# The field camp owns this space during preparations; zero combat stats distract.
	_hud.stats_panel.visible = not (
		attacking and _campaign.state.phase == CampaignState.Phase.MORNING
	)
	_hud.engines.reset(attacking and keep_view)
	_pending_reinforcements.clear()
	_pending_engine_orders.clear()
	_pending_engine_purchases.clear()
	_pending_camp_builds.clear()
	var preparing := scenario == 0 and _campaign.state.can_manage()
	var tab := _hud.bar.current
	if preparing and tab == CommandBar.ORDERS:
		_hud.bar.show_page(&"army")
	elif not preparing and tab in [&"army", &"keep"]:
		_hud.bar.show_page(CommandBar.ORDERS)
	_siege_requests.pending.clear()
	if attacking:
		_siege_requests.placing.cancel()
	_pending_orders.clear()
	runner = _make_runner()
	runner.measure_phases = _review.frame_history != null
	# The soldiers' per-tick gather runs on the worker, after the ticks (SoldierArt.prepare).
	runner.after_job = _soldiers.prepare.bind(runner.live)
	_orders.reset(world.bounds)
	if keep_view:
		_camera.zoom = Vector2.ONE * view.z
		_camera.center_on(Vector2(view.x, view.y))
		if world.siege != null:
			_set_siege_rally(world.siege.fortress)
	elif world.siege != null:
		var wall := world.siege.fortress
		_set_siege_rally(wall)
		if attacking:
			var gate := wall.center(wall.segments[wall.gate_index])
			var camera_span := gate.distance_to(_orders.rally) + 720.0
			var zoom := clampf(get_viewport_rect().size.x / camera_span, BattleCamera.MIN_ZOOM, 0.9)
			_camera.zoom = Vector2.ONE * zoom
			_camera.center_on(BattleSpace.project(gate.lerp(_orders.rally, 0.55)))
		else:
			_camera.frame_gate(wall, defending)
	else:
		_camera.zoom = Vector2(0.6, 0.6)
		_camera.center_on(_camera.field.get_center())
	_battle_input.reset_gestures()
	if _hud.mobile_controls:
		_hud.touch.reset_mode()
	_scheduled_count = 0
	_scheduled_tick = 0
	_review.reset()
	_hud.result.reset()
	if _battle_active():
		_hud.stats_panel.stats.reset()  # a lost campaign day keeps its numbers for the banner
	_hud.wall_popup.hide()
	if not keep_view:
		_hud.tower_popup.hide()
	_hud.journal.new_scene()
	_feedback.reset()
	_voice.reset()
	_soldiers.reset()
	_soldiers._attack_art = (
		_restored_attack_art
		if _restored_attack_art != null
		else SoldierAttackArt.bind(world, replay)
	)
	_restored_attack_art = null
	_apply_preferences()
	if _review.frame_history != null:
		var setup: Dictionary = replay.setup.get("campaign", {})
		(
			_review
			. frame_history
			. trace(
				Time.get_ticks_usec(),
				"battle_context",
				{
					"next_generation": true,
					"seed": replay.rng_seed,
					"day": _campaign.state.day if scenario == 0 else 0,
					"scenario": scenario,
					"mission": str(setup.get("mission", "")),
					"native_live": runner.live != null,
				}
			)
		)
	if _battle_active():
		Log.info("battle", "new battle seed %d" % world.rng_seed)


func _set_siege_rally(wall: SiegeFortress) -> void:
	var padding := StoryAssault.CAMP_X if world.assault_player != null else 165.0
	var gate := wall.segments[wall.gate_index]
	_orders.rally = world.clamp_to_field(wall.face(gate, SideStats.player_team(world), padding))


func _process(delta: float) -> void:
	if _app_suspended:
		return
	_sync_title_presentation()
	if _discard_resume_delta:
		# The first rendered frame may include time elapsed while Android held the surface.
		_discard_resume_delta = false
		delta = 0.0
	if _review.frame_history != null:
		_review.frame_history.observe(
			Time.get_ticks_usec(), get_viewport().get_viewport_rid(), _ground.measured_viewport()
		)
	# The previous background job has had a whole frame to run. If it is still running, this
	# frame keeps away from the world (see _hold_frame) instead of waiting for it.
	if not runner.is_ready():
		_hold_frame(delta)
		_measure_frame(true)
		return
	var messages := _collect_battle_messages()
	if not _suspend_save_path.is_empty():
		_retire_suspension_save()
	_finish_manual_report()
	if _review.frame_history != null:
		_review.frame_history.observe_runner(runner)
	_hud.journal.collect(world.siege)
	_soldiers.events(messages, world.tick, world)
	_feedback.events(messages, _camera)
	_hud.stats_panel.stats.feed(world, messages, 1 if world.attacker_controlled else PLAYER_TEAM)
	_hud.stats_panel.refresh()
	var recording := _campaign.gameplay_recording
	if recording != null and scenario == 0 and not _story.open and not _road_view:
		if not _hud.menu.visible and recording.arm(_campaign.state):
			_review.notice = "Recording this campaign day locally"
		if _in_battle() and world.get_winner() != SimWorld.NO_WINNER:
			_finish_gameplay_recording("terminal")
		elif _in_battle() and world.cpp_failed:
			_finish_gameplay_recording("native_stopped")
	_review_battle()
	if _process_strategic_request() or _finish_road_day():
		_battle_input.clear_pending()
		return
	_mark_stage(FrameHistory.Stage.COLLECT_REVIEW)
	_hud.siege_panel.endless_record = _records.endless_waves
	if _hud.refresh.due(&"prune", [world, world.tick]):
		selection.prune(world)
	if not _strategic_modal_open():
		_battle_input.flush()
	_store_group_changes()
	_flush_support_orders()
	if _pending_endless:
		_pending_endless = false
		_story.open = false
		scenario = 4
		_new_battle()
	_process_siege_requests()
	if not _road_view and _story.process(_campaign):
		scenario = 0
		_rebuild(FrameHistory.Event.STORY)
	if _story.assault_requested:
		_story.assault_requested = false
		_story.open = false
		scenario = 5
		_new_battle()
	if scenario == 0 and not _story.open and not _road_view:
		var changed := _campaign.process(world, _hud.commander_menu, runner.live)
		if changed:
			_story.sync(_campaign.state, changed)
			if _campaign.needs_scenario(_story.open):
				_keep_view = true
				_rebuild(FrameHistory.Event.CAMPAIGN)
	if _maybe_strategic_ending():
		return
	_hud.journal.visible = not _story.open and not _hud.menu.visible
	var road_map := _hud.menu.strategic_screen != null and _hud.menu.strategic_screen.visible
	_hud.story.visible = _story.open and not road_map
	_sync_title_presentation()
	if _story.open:
		_hud.story.show_return(scenario != 0)
	if _story.open and _story.dirty and not road_map:
		_hud.story.bind(db.story, _story.profile, _story.notice)
		_story.dirty = false
	var over_interface := get_viewport().gui_get_hovered_control() != null
	_mark_stage(FrameHistory.Stage.CAMPAIGN)
	_pan_camera(delta)
	var ids := selection.ids()
	_orders.sync_selection(ids)
	var rules := world.db.rules
	if _hud.refresh.due(&"selection", [world, world.tick, ids]):
		_squads = FormationPlan.collect(world, ids)
		_hud.panel.update_selection(_squads, _orders, world.tick, rules.heroes, rules.progress)
	var squads := _squads
	if _pending_hero:
		_pending_hero = false
		if squads.size() == 1:
			_submit(HeroCommand.create(world.tick + 1, squads[0].id))
	var management := scenario == 0 and _campaign.state.can_manage()
	_hud.journal.set_preparing(management)
	_hud.endless.refresh(world, ids.size())
	var fighting := _battle_active()
	_hud.reinforce.refresh(world, _campaign.state if scenario == 0 else null, fighting)
	_hud.engines.refresh(world, fighting, _preparing_expedition())
	if _hud.engines.take_camp_focus() and world.assault_player != null:
		_camera.center_on(BattleSpace.project(StoryFieldCamp.zone(world).get_center()))
	_hud.engines.preview_camp(
		world, FramePointer.local(self) if not over_interface else Vector2.INF
	)
	if not world.attacker_controlled:
		_hud.refresh.update_siege(
			_hud.siege_panel, world, squads, _campaign.state if management else null
		)
		_hud.wall_popup.refresh(world, _campaign.state if management else null, squads)
		_hud.building_popup.refresh(_campaign.state if scenario == 0 else null, world)
	_hud.tower_popup.refresh(
		world, _campaign.state if scenario == 0 else null, get_global_transform_with_canvas()
	)
	if not _road_view:
		_hud.tutorial.update_lesson(
			(
				_campaign.state
				if scenario == 0 and _hud.guide.done and not world.attacker_controlled
				else null
			)
		)
		_hud.update_guide(
			world,
			squads,
			_orders_given,
			_teaching_stage(),
			_soldiers.drawn,
			get_viewport().get_canvas_transform(),
			delta
		)
	if scenario == 0:
		_hud.refresh_campaign(_campaign.state, world, _campaign.notice, _campaign.changes)
	var view := _camera.visible_area()
	_hud.minimap.update_map(world, BATTLE_PROJECTION.affine_inverse() * view, ids)
	_schedule_ticks(delta)
	_mark_stage(FrameHistory.Stage.HUD)
	_shown_alpha = ticker.drawn_alpha
	if runner.last_tick_count > 0:
		last_tick_usec = runner.last_job_usec / runner.last_tick_count
	var scene_id := _campaign.state.story_id if scenario == 0 else ""
	var landscape_id := (
		StoryCatalog.LEGACY_WOYENS
		if scene_id in [StoryCatalog.FIRST_WOYENS, StoryCatalog.SECOND_WOYENS]
		else scene_id
	)
	var friendly_keep := scenario == 0 and world.assault_player == null
	_show_village()
	var history := _review.frame_history
	var terrain_started := Time.get_ticks_usec() if history != null else 0
	_ground.render_battle(view, world, ticker.drawn_alpha, landscape_id)
	if history != null:
		history.trace_ground_usec = Time.get_ticks_usec() - terrain_started
	if landscape_id != _season_scene:
		_season_scene = landscape_id
		_scene_season = CountryScene.named(landscape_id).season
	var frozen := world.front != null and world.front.weather == "winter"
	_landscape.season = "winter" if frozen else _scene_season
	_landscape.conditions = management or _hud.options.battle_bars
	BattlePainter.bars = _landscape.conditions
	_landscape.castle = db.story.castle(scene_id) if db.story != null else 0
	if (
		db.story != null
		and (db.story.nodes.get(scene_id, {}) as Dictionary).has(StoryCatalog.WorldGeometry.KEY)
	):
		var ring := world.siege.fortress.ring if world.siege != null else null
		_landscape.castle = ring.shape_id if ring != null else 0
	if history != null:
		terrain_started = Time.get_ticks_usec()
	_landscape.render(
		world,
		view,
		_soldiers.palette_pair,
		_campaign.state.buildings if friendly_keep else {},
		KeepWorks.rank(_campaign.state.keep, "masonry") if friendly_keep else 0,
		_campaign.state if friendly_keep else null,
		landscape_id
	)
	_roofs.sync(world, _landscape)
	if history != null:
		history.trace_landscape_usec = Time.get_ticks_usec() - terrain_started
	_mark_stage(FrameHistory.Stage.TERRAIN)
	_soldiers.render(world, ticker.drawn_alpha, view, delta)
	_mark_stage(FrameHistory.Stage.SPRITES)
	_feedback.update(world, selection, ticker, _camera, delta, _landscape.camp_kit)
	_voice.update(delta)
	var free_view := not (over_interface or _battle_input.is_dragging() or _story.open)
	var hover_display := runner.live.display if runner.live != null else null
	_hover.update(
		world, ticker.drawn_alpha, _soldiers.drawn, free_view, not ids.is_empty(), hover_display
	)
	_voice.paint(world, _soldiers.drawn)
	_hud.captions.text = tr(_feedback.subtitle) if _hud.options.captions and not _story.open else ""
	_update_hud()
	_fit_chatter()
	queue_redraw()
	_hud.maybe_screenshot(_screenshot_path, world.tick)
	_measure_frame(false)


## Title and map own the soundscape and hide the nonblocking battle notice. Run before the
## readiness check (no world access), and again when the safe frame changes the map.
func _sync_title_presentation() -> void:
	var covered := _hud.at_title()
	_feedback.title = covered
	_voice.covered = covered
	_sync_native_notice(covered)


## The keep's village outside the walls (CountrysideVillage): as big as the keep's houses, its
## villagers out of doors between battles and indoors while the enemy is near the walls.
func _show_village() -> void:
	var rules := world.db.rules.settlement
	var level := 1
	var folk := rules.village_folk[1] if rules.village_folk.size() > 1 else 0
	var peaceful := true
	if scenario == 0 and world.assault_player == null:
		var state := _campaign.state
		level = Settlement.house_level(state)
		folk = Settlement.villagers(state)
		peaceful = state.can_manage()
	if peaceful and world.siege != null:
		var alarm := world.siege.fortress.x + VILLAGE_ALARM
		for squad in world.squads:
			if squad.team == 1 and squad.anchor.x < alarm and squad.is_alive() and not squad.routed:
				peaceful = false
				break
	_ground.set_village(level, folk, peaceful)


func _exit_tree() -> void:
	_close_battle_review()
	if runner != null:
		runner.collect()
		_finish_manual_report(true)
		_finish_gameplay_recording("closed")


## Settings changed in the options window: the window mode too (a new battle keeps the window
## as the player left it, so a hire no longer leaves full screen).
func _apply_options() -> void:
	_hud.options.apply_window()
	_apply_preferences()


func _apply_preferences() -> void:
	_hud.options.apply_audio()
	_ground.set_detail_scale(_hud.options.ground_detail())
	_feedback.set_structure_debris_level(_hud.options.structure_debris_level)
	if replay == null:
		return
	var blue := _campaign.state.heraldry if scenario == 0 else 0
	var red := Heraldry.other(blue)
	if world.assault_player != null:
		_soldiers.palettes(red, blue, _hud.options.color_safe)
	else:
		_soldiers.palettes(blue, red, _hud.options.color_safe)
	_hud.options.apply_frame_limit()
	_hud.fps.visible = _hud.options.show_fps
	_feedback.talk.configure(_hud.options)
	_hud.sync_tutorial()
	_story.dirty = true


func _draw() -> void:
	if world == null:
		return
	_battle_input.draw_preview()
	_hud.engines.draw_camp_ghost(self)
	_hud.siege_panel.paint_gate_marker(self)
	var placing := _siege_requests.placing
	var pointer := FramePointer.local(self)
	var action := placing.preview_operation(world.siege, pointer)
	var campaign_build := placing.active and scenario == 0
	placing.refusal = (
		WorkPermit.refusal(_campaign.state, db, world.siege, action, placing.profile)
		if campaign_build
		else ""
	)
	placing.quoted_cost = (
		WorkPermit.fortification_cost(_campaign.state, db.siege, action, placing.profile)
		if campaign_build and action == SiegeCommand.Action.BUILD_WALL_TOWER
		else -1
	)
	var building_towers := placing.active and placing.operation == SiegeCommand.Action.BUILD_TOWER
	var selected_tower := _hud.tower_popup.selected_tower(world.siege)
	RangeRings.draw(
		self,
		world,
		selection,
		BuildPlacement.field_point(pointer),
		building_towers or (selected_tower == null and _hud.bar.current == &"towers"),
		placing.profile if building_towers else &"",
		selected_tower,
		placing.tower_wall(world.siege, pointer) if building_towers else null
	)
	if (
		not placing.active
		and scenario == 0
		and _campaign.state.can_manage()
		and not _story.open
		and not _hud.menu.visible
		and get_viewport().gui_get_hovered_control() == null
	):
		RangeRings.draw_posts(
			self,
			world,
			_campaign.state,
			selection,
			BuildPlacement.field_point(pointer),
			_battle_input.post_line_start()
		)
	ScriptText.draw(self, world)
	placing.draw(self, world, pointer)
	_pending_orders.draw(self, world)


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_APPLICATION_FOCUS_OUT]:
		if is_instance_valid(_hud) and _bench == null:
			_hud.options.watch_focus(what == NOTIFICATION_APPLICATION_FOCUS_IN)
		if _review != null and _review.frame_history != null:
			(
				_review
				. frame_history
				. trace(
					Time.get_ticks_usec(),
					"focus",
					{
						"focused": what == NOTIFICATION_APPLICATION_FOCUS_IN,
					}
				)
			)
	if not is_instance_valid(_hud) or not _hud.mobile_controls or not _hud.touch.is_node_ready():
		return
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED:
			_battle_input.cancel_mobile_contacts()
		NOTIFICATION_WM_GO_BACK_REQUEST:
			if not _app_suspended:
				_request_action(&"touch_back")


func _input(event: InputEvent) -> void:
	if _app_suspended:
		get_viewport().set_input_as_handled()
		return
	var history := _review.frame_history
	if history != null and history.flight != null:
		var mouse := event as InputEventMouseButton
		var finger := event as InputEventScreenTouch
		if mouse != null:
			(
				history
				. trace(
					Time.get_ticks_usec(),
					"mouse",
					{
						"button": mouse.button_index,
						"pressed": mouse.pressed,
						"x": roundi(mouse.position.x),
						"y": roundi(mouse.position.y),
						"wheel_factor": snappedf(mouse.factor, 0.01) if mouse.is_pressed() else 0.0,
						"shift": mouse.shift_pressed,
						"ctrl": mouse.ctrl_pressed,
					}
				)
			)
		elif finger != null:
			(
				history
				. trace(
					Time.get_ticks_usec(),
					"touch",
					{
						"index": finger.index,
						"pressed": finger.pressed,
						"canceled": finger.canceled,
						"x": roundi(finger.position.x),
						"y": roundi(finger.position.y),
					}
				)
			)
	if _hud.mobile_controls and event is InputEventScreenTouch and not _strategic_modal_open():
		_battle_input.watch_touch(event as InputEventScreenTouch)


func _unhandled_input(event: InputEvent) -> void:
	if _strategic_modal_open():
		if event.is_action_pressed(&"ui_cancel"):
			if _prologue_recovery_panel.visible:
				_prologue_recovery_panel.dismiss()
			elif _cargo_panel.visible:
				_cargo_panel.hide()
		get_viewport().set_input_as_handled()
		return
	_battle_input.receive(event)


func _poke_countryside(point: Vector2) -> bool:
	return _ground.poke(point)


func _courtyard_plots() -> Array[CitadelBuildings.Plot]:
	return _landscape.plots


func _request_action(action: StringName) -> void:
	_battle_input.request_action(action)


func _request_siege(
	operation: SiegeCommand.Action, target: int, profile: StringName, site: int
) -> void:
	if _siege_requests.request(operation, target, profile, site, selection.ids()):
		_hud.sounds.build()


func _process_siege_requests() -> void:
	if _siege_requests.flush(world, _campaign, scenario == 0 and not _road_view, _submit):
		_story.sync(_campaign.state, true)
		_keep_view = true
		_rebuild(FrameHistory.Event.FORTIFY)


func _submit(command: SimCommand) -> void:
	if command == null:
		return
	var active := _battle_active()
	var accepted := active and _submit_order(command)
	var recording := _campaign.gameplay_recording
	if recording != null and scenario == 0 and not _road_view:
		var status := "queued" if accepted else ("rejected" if active else "not_in_battle")
		recording.order(_campaign.state, command, status, runner.refusal if active else "")
	var history := _review.frame_history
	if history != null and history.flight != null:
		(
			history
			. trace(
				Time.get_ticks_usec(),
				"command",
				{
					"queued": accepted,
					"result":
					"queued" if accepted else ("rejected" if active else "battle_inactive"),
					"reason": runner.refusal if active and not accepted else "",
					"requested_tick": command.tick,
					"order": command.to_dict(),
				}
			)
		)
	if accepted:
		if not _road_view:
			replay.record(command)
		_pending_orders.add(command)
		_voice.acknowledge(command)
		_orders_given += 1
		if _scheduled_tick != command.tick:
			_scheduled_count = 0
			_scheduled_tick = command.tick
		_scheduled_count += 1


func _trace_campaign_request(action: String, argument: String) -> void:
	if _road_view:
		return  # only replayable tactical orders, never the ordinary campaign economy
	if _story.strategic_prologue and action == "advance":
		_strategic.request(&"prologue_advance")
		return
	var history := _review.frame_history
	if history != null:
		# Campaign UI emits internal action names, not editable text.
		history.trace(
			Time.get_ticks_usec(),
			"campaign_request",
			{"action": action, "choice": argument.left(64)}
		)
	_campaign.receive(action, argument)


func _center_map(point: Vector2) -> void:
	_camera.center_on(BattleSpace.project(point))


func _store_group_changes() -> void:
	if _road_view:
		return
	var layout := selection.group_layout()
	if layout.revision == _seen_group_revision:
		return
	_seen_group_revision = layout.revision
	var saved := _story.groups_for(_campaign.state) if scenario == 0 else null
	if world.supplies != null and saved != null:
		var alive: Dictionary[int, int] = {}
		for id: int in world.supplies.deployment:
			var deployed := world.supplies.deployment[id]
			var squad := world.get_squad(deployed)
			if squad != null and squad.is_alive():
				alive[id] = deployed
		saved.absorb_live(layout, alive)
		var roster := PackedInt32Array()
		for entry: Dictionary in _campaign.state.roster:
			roster.append(DataConvert.to_int(entry.get("id")))
		saved.keep(roster)
		_story.remember_groups(_campaign.state, saved)


func _update_hud() -> void:
	_hud.show_speed(ticker.time_scale, ticker.paused and _in_battle())
	var queued := _scheduled_count if _scheduled_tick > world.tick else 0
	# One write per frame: every Label.text change lays the label out again.
	var title: String = "expedition" if world.assault_player != null else BattleHud.TITLES[scenario]
	var text := UiText.heading(
		title, world, ticker, queued, last_tick_usec, _battle_input.show_debug, _in_battle()
	)
	if _story.demo and _in_battle() and not _battle_input.show_debug:
		text += "\n" + UiText.t(SimRoute.owner_label(world))
	text += _held_note(_battle_input.show_debug)
	if not Reports.notice.is_empty():
		_review.notice = Reports.take_notice()
	if not _review.notice.is_empty():
		text += "\n" + UiText.t(_review.notice)
	_hud.status.text = text
	var defeat := scenario == 0 and _campaign.state.phase == CampaignState.Phase.DEFEAT
	var won := scenario == 0 and _campaign.state.phase == CampaignState.Phase.VICTORY
	var can_retry := scenario != 0 or not _campaign.state.has_trial(CampaignState.Trial.IRONMAN)
	var hidden := _story.open or _hud.menu.visible
	if _road_view:
		_hud.result.hide()
	else:
		_hud.show_outcome(world, scenario == 0, defeat, hidden, can_retry, won)
		_hud.result._map.visible = not (
			_story.strategic_prologue
			and defeat
			and (
				_campaign.state.story_id == StoryCatalog.SECOND_WOYENS
				or (
					StoryOperationCargo.is_mission(_campaign.state.story_id)
					and _campaign.state.day == _campaign.state.duration
				)
			)
		)
	_hud.update_touch(
		not selection.is_empty(),
		scenario == 0,
		_in_battle(),
		_orders.armed_action == &"set_rally_point",
		_siege_requests.placing.active
	)
	var roster_visible := (
		(world.siege != null or world.assault_player != null)
		and not _siege_requests.placing.active
		and not _hud.touch_blocked()
	)
	_hud.squad_tray.sync(
		world, selection, roster_visible, _hud.mobile_controls, _preparing_expedition()
	)
	_sides.sync(world, roster_visible)
