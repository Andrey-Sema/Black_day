class_name BattleHud
extends CanvasLayer
## Mounts the sandbox HUD and routes requests from its controls.

signal action_requested(action: StringName)
signal map_centered(point: Vector2)
## A title or pause menu choice the battle has to carry out (continue, commander, restart).
signal menu_requested(action: StringName)

const TITLES: Array[String] = [
	"siege campaign",
	"adaptive siege",
	"scripted siege",
	"open field",
	"endless siege",
	"assault practice",
]

const SIDEBAR_WIDTH: float = 458.0
const STATUS_ORIGIN := Vector2(16, 12)
const COMMANDER_ORIGIN := Vector2(16, 96)
const CAMPAIGN_ORIGIN := Vector2(16, 136)
const TOOLBAR_LEFT: float = -880.0
const TOOLBAR_Y := Vector2(12, 46)

var options := GameOptions.load_local()
var options_popup := OptionsPopup.new()
var report_dialog := ReportDialog.new()
var windows_update: WindowsUpdateWindow
var captions := Label.new()
var fps := FpsLabel.new()
var status: Label
var panel: SelectionPanel
var minimap: Minimap
var siege_panel: SiegePanel
var story := StoryPanel.new()
var tutorial := SiegeTutorial.new()
var campaign_panel := CampaignPanel.new()
var commander_menu := CommanderMenu.new()
var bindings: InputBindingsWindow
## Authors and licenses of the music and sounds (the title menu's "Credits").
var credits := CreditsWindow.new()
var touch := TouchBar.new()
var mobile_controls: bool = false
var result := BattleResult.new()
var bar := CommandBar.new()
var squad_tray := SquadTray.new()
var wall_popup := WallPopup.new()
var building_popup := BuildingPopup.new()
var tower_popup := TowerPopup.new()
var journal := SiegeJournal.new()
var stats_panel := StatsPanel.new()
var endless := EndlessPanel.new()
var reinforce := ReinforcePanel.new()
var engines := AssaultEnginePanel.new()
var trial := TrialPanel.new()  ## the author's test mode (docs/TEST_MODE.md)
var sounds := UiSounds.new()
var guide := Tutorial.new()
var menu := GameMenu.new()
var field_guide := FieldGuide.new()
var first_sight := FirstSight.new()
var side_menu := SideMenu.new()
## Which panels refreshed on every frame have something new to show (refresh_campaign).
var refresh := HudRefresh.new()
## Hires asked for on the army page (the tutorial's first step).
var hires: int = 0
## Formation orders the player gave (buttons or keys), for the tutorial.
var formations: int = 0
## Battle speed buttons ×1 and ×2 (the keys still offer ×3).
var speed_buttons: Array[Button] = []
## Tactical pause: the battle stands still, orders are given and wait for the resume.
var pause_button: Button
var actions := BattleHudActions.new()
var pause_banner := Label.new()
var _overlay: Control
var _expedition_tabs: bool = false
var _folded_before_expedition: bool = false
var _right := VBoxContainer.new()
var _compact_capable: bool = false
var _combat_compact: bool = false
var _last_combat_selection: bool = false
var _folded_before_combat: bool = false
var _mobile_top: float = 0.0


func build(input_config: InputConfig) -> void:
	TranslationServer.set_locale(options.language)
	mobile_controls = (
		mobile_controls or OS.has_feature("mobile") or "--touch-ui" in OS.get_cmdline_user_args()
	)
	var overlay := Control.new()
	_overlay = overlay
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay)
	add_child(refresh)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	status = Label.new()
	status.position = STATUS_ORIGIN
	status.add_theme_font_size_override("font_size", 20)
	overlay.add_child(status)
	overlay.add_child(commander_menu)
	commander_menu.position = COMMANDER_ORIGIN
	overlay.add_child(campaign_panel)
	campaign_panel.position = CAMPAIGN_ORIGIN
	overlay.add_child(tutorial)
	tutorial.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	tutorial.offset_left = 12
	tutorial.offset_top = -370
	tutorial.offset_bottom = -303
	tutorial.visible = false
	overlay.add_child(bar)
	bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_left = 12
	bar.offset_right = -300
	bar.offset_top = -292
	bar.offset_bottom = -12
	bar.expansion_changed.connect(_place_battle_tabs)
	overlay.resized.connect(_place_battle_tabs)
	panel = SelectionPanel.new()
	panel.action_requested.connect(action_requested.emit)
	var orders_icon := UiIcons.section(&"orders")
	bar.add_page(CommandBar.ORDERS, "Orders", UiHints.TABS[&"orders"], panel, &"", orders_icon)
	minimap = Minimap.new()
	minimap.centered.connect(map_centered.emit)
	overlay.add_child(minimap)
	minimap.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	minimap.offset_left = -288
	minimap.offset_right = -12
	minimap.offset_top = -174
	minimap.offset_bottom = -12
	# Keep interactive HUD controls outside the camera edge zone even at the smallest scale.
	var edge_inset := ceilf(BattleCamera.EDGE_ZONE / GameOptions.SCALES[0])
	var right := _right
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(right)
	right.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	right.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	right.offset_left = -edge_inset - SIDEBAR_WIDTH
	right.offset_right = -edge_inset
	right.offset_top = 52
	siege_panel = SiegePanel.new()
	right.add_child(siege_panel)
	siege_panel.visible = false
	right.add_child(endless)
	right.add_child(engines)
	right.add_child(reinforce)
	right.add_child(stats_panel)
	var army_icon := UiIcons.section(&"army")
	bar.add_page(&"army", "Army", UiHints.TABS[&"army"], campaign_panel.army_page, &"", army_icon)
	bar.add_section(&"build", "Building", UiHints.TABS[&"build"], UiIcons.section(&"build"))
	for entry: Array in [
		[&"walls", "Gates", siege_panel.walls_page],
		[&"towers", "Towers", siege_panel.towers_page],
		[&"traps", "Traps", siege_panel.traps_page],
		[&"keep", "Keep", campaign_panel.keep_page],
	]:
		var id: StringName = entry[0]
		var page: Control = entry[2]
		bar.add_page(id, str(entry[1]), UiHints.TABS[id], page, &"build", UiIcons.section(id))
	campaign_panel.page_requested.connect(bar.show_page)
	bindings = InputBindingsWindow.new()
	bindings.visible = false
	bindings.config = input_config
	bindings.visibility_changed.connect(panel.refresh_shortcuts)
	add_child(bindings)
	add_child(credits)
	add_child(trial)
	add_child(options_popup)
	add_child(report_dialog)
	options_popup.build(options)
	options_popup.changed.connect(_scale_overlay)
	story.options_requested.connect(options_popup.open)
	get_viewport().size_changed.connect(_scale_overlay)
	_scale_overlay()
	overlay.add_child(actions)
	actions.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	actions.offset_left = TOOLBAR_LEFT
	actions.offset_right = -edge_inset
	actions.offset_top = TOOLBAR_Y.x
	actions.offset_bottom = TOOLBAR_Y.y
	actions.setup(mobile_controls)
	actions.requested.connect(_on_toolbar)
	pause_button = actions.pause_button
	speed_buttons = actions.speed_buttons
	overlay.add_child(pause_banner)
	pause_banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	pause_banner.offset_top = 60
	pause_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	pause_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pause_banner.add_theme_font_size_override("font_size", 24)
	pause_banner.add_theme_color_override("font_color", Color("f2c94c"))
	pause_banner.add_theme_color_override("font_outline_color", Color.BLACK)
	pause_banner.add_theme_constant_override("outline_size", 6)
	pause_banner.text = "PAUSE · give orders, they start when you resume"
	pause_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pause_banner.visible = false
	overlay.add_child(fps)
	fps.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	fps.offset_left = -110
	fps.offset_top = 6
	fps.offset_right = -10
	fps.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	overlay.add_child(captions)
	captions.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	captions.offset_top = -414
	captions.offset_bottom = -370
	captions.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	captions.add_theme_font_size_override("font_size", 21)
	captions.add_theme_color_override("font_outline_color", Color.BLACK)
	captions.add_theme_constant_override("outline_size", 6)
	overlay.add_child(touch)
	touch.action.connect(action_requested.emit)
	touch.panel_requested.connect(touch.toggle_panel.bind(bar))
	touch.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE)
	touch.grow_horizontal = Control.GROW_DIRECTION_BOTH
	touch.grow_vertical = Control.GROW_DIRECTION_BEGIN
	touch.visible = mobile_controls
	if mobile_controls:
		bar.hide()
	overlay.add_child(guide)
	guide.done = options.tutorial_done
	guide.visible = false
	guide.finished.connect(
		func() -> void:
			options.tutorial_done = true
			options.save_local()
	)
	wall_popup.siege_panel = siege_panel
	campaign_panel.requested.connect(
		func(action: String, _argument: String) -> void: hires += int(action == "hire")
	)
	overlay.add_child(field_guide)
	overlay.add_child(side_menu)
	side_menu.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	side_menu.grow_vertical = Control.GROW_DIRECTION_BOTH
	side_menu.set_folded(false)
	side_menu.visible = not mobile_controls
	side_menu.set_anchors_and_offsets_preset(
		Control.PRESET_CENTER_RIGHT, Control.PRESET_MODE_MINSIZE, roundi(edge_inset)
	)
	side_menu.action.connect(action_requested.emit)
	side_menu.hero.connect(panel.hero_requested.emit)
	if not mobile_controls:
		side_menu.dock(overlay, right, edge_inset, SIDEBAR_WIDTH)
	overlay.add_child(first_sight)
	first_sight.options = options
	first_sight.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	first_sight.position.y = 120.0
	field_guide.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	field_guide.offset_left = -FieldGuide.SIZE.x * 0.5
	field_guide.offset_right = FieldGuide.SIZE.x * 0.5
	field_guide.offset_top = -FieldGuide.SIZE.y * 0.5
	field_guide.offset_bottom = FieldGuide.SIZE.y * 0.5
	overlay.add_child(journal)
	journal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(wall_popup)
	overlay.add_child(building_popup)
	building_popup.page_requested.connect(func(_id: StringName) -> void: show_recruitment())
	overlay.add_child(tower_popup)
	overlay.add_child(result)
	result.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	result.grow_horizontal = Control.GROW_DIRECTION_BOTH
	result.grow_vertical = Control.GROW_DIRECTION_BOTH
	overlay.add_child(story)
	story.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	story.visible = false
	overlay.add_child(menu)
	menu.visible = false
	menu.chosen.connect(_on_menu)
	squad_tray.attach(overlay, bar, touch)
	if mobile_controls:
		get_viewport().size_changed.connect(_layout_mobile)
		options_popup.changed.connect(_layout_mobile)
		_layout_mobile()
	add_child(sounds)
	sounds.watch(self)


## Opens the army page on its infantry: a click on the barracks, or its popup's button.
func show_recruitment() -> void:
	if mobile_controls:
		bar.show()
	bar.show_page(&"army")
	campaign_panel.show_class(&"infantry")


func touch_blocked() -> bool:
	return (
		story.visible
		or menu.visible
		or bindings.visible
		or options_popup.visible
		or report_dialog.visible
		or field_guide.visible
		or result.visible
	)


func update_touch(
	has_selection: bool, campaign: bool, fighting: bool, rally: bool, placing: bool
) -> void:
	_update_combat_layout(_compact_capable and fighting, has_selection)
	if not mobile_controls:
		return
	touch.show_placement(placing)
	touch.sync(
		has_selection, campaign, bar.has_tab(&"walls") or bar.has_tab(&"keep"), fighting, rally
	)
	touch.visible = not touch_blocked()
	if not touch.visible and touch.mode != TouchBar.Mode.CAMERA:
		touch.reset_mode()


func _layout_mobile() -> void:
	_layout_mobile_safe(TouchBar.mobile_safe_area(_overlay))


## Insets only HUD controls; the field transform stays unchanged.
func _layout_mobile_safe(safe: Rect2) -> void:
	var extent := _overlay.size
	var usable := safe.intersection(Rect2(Vector2.ZERO, extent))
	var leading := usable.position if usable.has_area() else Vector2.ZERO
	var trailing := maxf(0.0, extent.x - usable.end.x) if usable.has_area() else 0.0
	_mobile_top = leading.y
	touch.layout_safe(extent, bar, minimap, usable)
	squad_tray.layout_mobile_safe(leading.x, trailing)
	status.position = STATUS_ORIGIN + leading
	commander_menu.position = COMMANDER_ORIGIN + leading
	campaign_panel.position = CAMPAIGN_ORIGIN + leading
	var edge := ceilf(BattleCamera.EDGE_ZONE / GameOptions.SCALES[0]) + trailing
	actions.offset_left = TOOLBAR_LEFT - trailing
	actions.offset_right = -edge
	actions.offset_top = TOOLBAR_Y.x + _mobile_top
	actions.offset_bottom = TOOLBAR_Y.y + _mobile_top
	_right.offset_left = -edge - SIDEBAR_WIDTH
	_right.offset_right = -edge
	_right.offset_top = (96.0 if _combat_compact else 52.0) + _mobile_top


## Compact chrome does not change the simulation, input map, or touch command targets.
func _update_combat_layout(compact: bool, has_selection: bool) -> void:
	if _combat_compact != compact:
		_combat_compact = compact
		actions.set_compact(compact)
		stats_panel.set_expanded(not compact)
		if mobile_controls:
			_right.offset_top = (96.0 if compact else 52.0) + _mobile_top
		else:
			bar.set_compact(compact)
			_place_battle_tabs()
			if not _expedition_tabs:
				if compact:
					_folded_before_combat = side_menu.is_folded()
				side_menu.set_folded(compact or _folded_before_combat)
	if compact and not mobile_controls and has_selection and not _last_combat_selection:
		if bar.current == CommandBar.ORDERS:
			bar.set_expanded(true)
	_last_combat_selection = compact and has_selection


func _place_battle_tabs() -> void:
	if mobile_controls:
		return
	var height := 280.0
	bar.offset_right = -300.0
	if _combat_compact:
		var minimum := bar.get_combined_minimum_size()
		height = 216.0 if bar.is_expanded() else minimum.y
		if not bar.is_expanded():
			bar.offset_right = minf(-300.0, bar.offset_left + minimum.x - _overlay.size.x)
	bar.offset_top = bar.offset_bottom - height


## The title menu or the world map is in front of the battle (their music plays then).
func at_title() -> bool:
	return title_covers(story.visible, menu.visible, menu.mode)


static func title_covers(map: bool, menu_open: bool, mode: GameMenu.Mode) -> bool:
	return map or (menu_open and mode == GameMenu.Mode.MAIN)


## Esc: closes the wall popup or the pause menu, else opens the pause menu in a battle
## ([param in_battle]) or the title menu over the world map.
func cancel(in_battle: bool, story_battle: bool) -> void:
	if journal.dismiss():
		return
	if tower_popup.visible:
		tower_popup.hide()
	elif wall_popup.visible or building_popup.visible:
		wall_popup.hide()
		building_popup.hide()
	elif menu.visible:
		menu.back()
	elif story.visible and story.close_profile_editor():
		return
	elif not mobile_controls and _combat_compact and bar.is_expanded():
		bar.set_expanded(false)
	elif in_battle:
		menu.open(GameMenu.Mode.PAUSE)
	else:
		menu.open(GameMenu.Mode.MAIN, story_battle)


## Dev: `godot -- --screenshot=/path.png` saves a frame (mid-battle or the first morning), quits.
func maybe_screenshot(path: String, tick: int) -> void:
	if not path.is_empty() and (tick >= 520 or tick == 0 and Engine.get_frames_drawn() > 60):
		get_viewport().get_texture().get_image().save_png(path)
		get_tree().quit()


func _on_toolbar(action: StringName) -> void:
	match action:
		&"open_menu":
			menu.open(GameMenu.Mode.MAIN if story.visible else GameMenu.Mode.PAUSE)
		&"open_story":
			story.requested.emit("open", "")
		&"open_options":
			options_popup.open()
		_:
			action_requested.emit(action)


func _on_menu(action: StringName) -> void:
	match action:
		&"options":
			options_popup.open()
		&"update_windows":
			if menu.mode != GameMenu.Mode.MAIN or not WindowsUpdateWindow.offered():
				return
			if windows_update == null:
				windows_update = WindowsUpdateWindow.new()
				windows_update.hide()
				add_child(windows_update)
			windows_update.open()
		&"bindings":
			bindings.open()
		&"credits":
			credits.open()
		&"story":
			story.requested.emit("open", "")
		&"endless":
			story.endless_requested.emit()
		&"assault":
			story.requested.emit("assault", "")
		&"main":
			menu_requested.emit(action)  # the battle saves itself first
			menu.open(GameMenu.Mode.MAIN, true)
		&"quit":
			menu_requested.emit(action)
			get_tree().quit()
		_:
			menu_requested.emit(action)


## The result banner: a finished battle, or a campaign day lost ([param defeat]).
## A campaign shows the banner when it ends: [param defeat] (the keep fell) or
## [param won] (it held to its last day; the map then leads on to the next battle).
func show_outcome(
	world: SimWorld,
	campaign: bool,
	defeat: bool,
	story_open: bool,
	can_retry: bool = true,
	won: bool = false
) -> void:
	var player := 1 if world.attacker_controlled else 0
	var winner := world.get_winner()
	var over := winner != SimWorld.NO_WINNER
	var outcome := 0 if winner == SimWorld.DRAW else (1 if winner == player else -1)
	if campaign:
		over = defeat or won
		outcome = 1 if won else -1
	var detail := UiText.outcome(world, outcome, campaign)
	if not (campaign and won):
		detail += "\n" + stats_panel.stats.summary()
	result.show_outcome(over and not story_open, outcome, detail, campaign, can_retry)


## Lights the speed button of the current [param time_scale] and the pause button and
## banner while [param paused].
## The campaign panel's update_state, on the frames HudRefresh finds it due ([param changes]:
## CampaignFlow.changes, a request or battle that changed the campaign without a new tick).
func refresh_campaign(state: CampaignState, world: SimWorld, notice: String, changes: int) -> void:
	if refresh.due(&"campaign", [state, world, world.tick, notice, changes]):
		campaign_panel.update_state(state, world, notice)


func show_speed(time_scale: float, paused: bool = false) -> void:
	for index in speed_buttons.size():
		speed_buttons[index].set_pressed_no_signal(is_equal_approx(time_scale, index + 1.0))
	pause_button.set_pressed_no_signal(paused)
	if mobile_controls:
		touch.show_pause(paused)
	pause_banner.visible = paused


## Shows the siege and campaign tabs only where they apply.
func update_tabs(siege: bool, campaign: bool, attacking: bool = false) -> void:
	_compact_capable = siege or attacking
	for id: StringName in [&"walls", &"towers", &"traps"]:
		bar.set_available(id, siege)
	bar.set_available(&"army", campaign)
	bar.set_available(&"keep", campaign and not attacking)
	if attacking != _expedition_tabs:
		if attacking:
			_folded_before_expedition = side_menu.is_folded()
		_expedition_tabs = attacking
		side_menu.set_folded(attacking or _folded_before_expedition)
		if not mobile_controls:
			side_menu.reserve_gutter(attacking)


## Feeds the tutorial what the player has done and where its arrow should point.
## [param squads]: the selection; [param stage]: the campaign morning, a battle, or NONE (a
## menu, the map, the night).
func update_guide(
	world: SimWorld,
	squads: Array[SimSquad],
	orders: int,
	stage: Tutorial.Stage,
	drawn: Dictionary[int, Vector2],
	canvas: Transform2D,
	delta: float
) -> void:
	first_sight.watch(world, stage != Tutorial.Stage.NONE)
	var pointer := GuidePointer.new(world, drawn, canvas)
	first_sight.point_at(pointer.hint(first_sight.current), delta)
	var banner_top := 42.0
	if first_sight.visible:
		banner_top = maxf(banner_top, first_sight.get_rect().end.y + 8.0)
	if guide.visible:
		banner_top = maxf(banner_top, guide._panel.get_rect().end.y + 8.0)
	journal.place_banner(banner_top)
	if guide.done:
		return
	var defending := not world.attacker_controlled
	var facts := {
		"hired": hires,
		"tab": bar.current,
		"popup": wall_popup.visible,
		"doctrines": campaign_panel.doctrines.visible,
		"assault": stage == Tutorial.Stage.BATTLE,
		"selected": not squads.is_empty(),
		"orders": orders,
		"formation": formations,
		"commands": false,
		"hero": squads.any(GuidePointer.has_champion),
		"seen": false,
		"siege": world.siege != null and defending,
		"hero_present": defending and GuidePointer.hero(world) != null,
		"aimed": tower_popup.aim_inspections + tower_popup.turns,
		"sector": defending and GuidePointer.sector_tower(world) != null,
	}
	guide.update_facts(facts, stage, delta)
	if not first_sight.current.is_empty():
		guide.visible = false  # one card at a time: the hint is about what is on screen
	guide.target = pointer.step(guide, self)


## Restarts the tutorial when the options switched it back on.
func sync_tutorial() -> void:
	if guide.done and not options.tutorial_done:
		guide.restart()
	elif not guide.done and options.tutorial_done:
		guide.finish()


## Actual viewport rectangles, including the player's chosen HUD scale.
func chatter_obstacles() -> Array[Rect2]:
	var areas: Array[Rect2] = []
	for widget in _overlay.get_children():
		if widget == guide or widget == journal:
			continue  # Their roots span the viewport. Only the panels inside them obscure it.
		_add_chatter_area(areas, widget as Control)
	_add_chatter_area(areas, guide._panel)
	areas.append_array(guide.pointer_reservations())
	areas.append_array(first_sight.pointer_reservations())
	for plaque in journal.chatter_panels():
		_add_chatter_area(areas, plaque)
	return areas


static func _add_chatter_area(areas: Array[Rect2], control: Control) -> void:
	if (
		control == null
		or not control.is_visible_in_tree()
		or not Rect2(Vector2.ZERO, control.size).has_area()
	):
		return
	if control is Label and (control as Label).text.is_empty():
		return
	areas.append(control.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, control.size))


func _scale_overlay() -> void:
	var ratio: float = GameOptions.SCALES[options.interface_scale]
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_overlay.size = get_viewport().get_visible_rect().size / ratio
	_overlay.scale = Vector2.ONE * ratio
