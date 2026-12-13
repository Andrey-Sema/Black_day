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
const SHORTCUT_GAP: float = 10.0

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
var wall_popup := WallPopup.new()
var building_popup := BuildingPopup.new()
var tower_popup := TowerPopup.new()
var journal := SiegeJournal.new()
var stats_panel := StatsPanel.new()
var endless := EndlessPanel.new()
var reinforce := ReinforcePanel.new()
var engines := AssaultEnginePanel.new()
var sounds := UiSounds.new()
var guide := Tutorial.new()
var menu := GameMenu.new()
var field_guide := FieldGuide.new()
var first_sight := FirstSight.new()
var side_menu := SideMenu.new()
## Hires asked for on the army page (the tutorial's first step).
var hires: int = 0
## Formation orders the player gave (buttons or keys), for the tutorial.
var formations: int = 0
## Battle speed buttons ×1 and ×2 (the keys still offer ×3).
var speed_buttons: Array[Button] = []
## Tactical pause: the battle stands still, orders are given and wait for the resume.
var pause_button := Button.new()
var pause_banner := Label.new()
var _overlay: Control
var _right_sidebar: VBoxContainer
var _edge_inset: float
var _expedition_tabs: bool = false
var _folded_before_expedition: bool = false


func build(input_config: InputConfig) -> void:
	TranslationServer.set_locale(options.language)
	mobile_controls = (
		mobile_controls or OS.has_feature("mobile") or "--touch-ui" in OS.get_cmdline_user_args()
	)
	var overlay := Control.new()
	_overlay = overlay
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	status = Label.new()
	status.position = Vector2(16, 12)
	status.add_theme_font_size_override("font_size", 20)
	overlay.add_child(status)
	overlay.add_child(commander_menu)
	commander_menu.position = Vector2(16, 96)
	overlay.add_child(campaign_panel)
	campaign_panel.position = Vector2(16, 136)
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
	_edge_inset = edge_inset
	var right := VBoxContainer.new()
	_right_sidebar = right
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
	var settings := Button.new()
	settings.text = "Key bindings"
	settings.tooltip_text = "See and change the keyboard and mouse controls."
	settings.focus_mode = Control.FOCUS_NONE
	settings.pressed.connect(action_requested.emit.bind(&"open_bindings"))
	overlay.add_child(settings)
	settings.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	settings.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	settings.offset_left = -edge_inset - 138.0
	settings.offset_right = -edge_inset
	settings.offset_top = 12
	settings.offset_bottom = 44
	settings.visible = not mobile_controls
	bindings = InputBindingsWindow.new()
	bindings.visible = false
	bindings.config = input_config
	bindings.visibility_changed.connect(panel.refresh_shortcuts)
	add_child(bindings)
	add_child(credits)
	add_child(options_popup)
	add_child(report_dialog)
	options_popup.build(options)
	options_popup.changed.connect(_scale_overlay)
	story.options_requested.connect(options_popup.open)
	get_viewport().size_changed.connect(_scale_overlay)
	_scale_overlay()
	var actions := HBoxContainer.new()
	overlay.add_child(actions)
	actions.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	actions.offset_left = -880
	actions.offset_right = -162
	actions.offset_top = 12
	actions.offset_bottom = 44
	pause_button.text = "Pause"
	pause_button.toggle_mode = true
	pause_button.focus_mode = Control.FOCUS_NONE
	pause_button.tooltip_text = (
		(
			tr("Tactical pause (%s): the battle stands still, but you can select squads and give")
			% InputConfig.shortcut(&"pause")
		)
		+ " "
		+ tr("orders. They start the moment you resume.")
	)
	pause_button.pressed.connect(action_requested.emit.bind(&"pause"))
	actions.add_child(pause_button)
	pause_button.visible = not mobile_controls
	for speed in 2:
		var pace := Button.new()
		pace.text = "×%d" % (speed + 1)
		pace.toggle_mode = true
		pace.focus_mode = Control.FOCUS_NONE
		pace.tooltip_text = tr("Battle speed ×%d.") % (speed + 1)
		pace.pressed.connect(action_requested.emit.bind(StringName("speed_%d" % (speed + 1))))
		actions.add_child(pace)
		speed_buttons.append(pace)
	var menu_button := Button.new()
	menu_button.text = "Menu"
	menu_button.tooltip_text = "Pause and open the menu (Esc)."
	menu_button.pressed.connect(
		func() -> void: menu.open(GameMenu.Mode.MAIN if story.visible else GameMenu.Mode.PAUSE)
	)
	actions.add_child(menu_button)
	menu_button.visible = not mobile_controls
	var map_button := Button.new()
	map_button.text = "World map"
	map_button.tooltip_text = "Story campaign: profiles, routes between battles and upgrades."
	map_button.pressed.connect(story.requested.emit.bind("open", ""))
	actions.add_child(map_button)
	var prefs := Button.new()
	prefs.text = "Options"
	prefs.tooltip_text = "Language, interface size, sound, captions and colors."
	prefs.pressed.connect(options_popup.open)
	actions.add_child(prefs)
	var report := Button.new()
	report.text = "Report bug"
	report.tooltip_text = "Save a bug report with a replay of this battle (also F9)."
	report.pressed.connect(action_requested.emit.bind(&"bug_report"))
	actions.add_child(report)
	var guide_button := Button.new()
	guide_button.text = "Guide"
	guide_button.tooltip_text = "Troops, counters and how the game works (F1)."
	guide_button.pressed.connect(field_guide.toggle)
	actions.add_child(guide_button)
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
		var layout := touch.layout.bind(overlay, bar, minimap)
		get_viewport().size_changed.connect(layout)
		options_popup.changed.connect(layout)
		layout.call()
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
	side_menu.minimum_size_changed.connect(_dock_shortcuts)
	side_menu.resized.connect(_dock_shortcuts)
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
	if not mobile_controls:
		return
	touch.show_placement(placing)
	touch.sync(
		has_selection, campaign, bar.has_tab(&"walls") or bar.has_tab(&"keep"), fighting, rally
	)
	touch.visible = not touch_blocked()
	if not touch.visible and touch.mode != TouchBar.Mode.CAMERA:
		touch.reset_mode()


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
	elif in_battle:
		menu.open(GameMenu.Mode.PAUSE)
	else:
		menu.open(GameMenu.Mode.MAIN, story_battle)


## Dev helper: `godot -- --screenshot=/path.png` saves a frame mid-battle and quits.
func maybe_screenshot(path: String, tick: int) -> void:
	if not path.is_empty() and tick >= SimWorld.TICK_RATE * 26:
		get_viewport().get_texture().get_image().save_png(path)
		get_tree().quit()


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
	if world.assault_player != null and campaign:
		detail = (
			tr("Enemy keep taken. Open the map to march on.")
			if won
			else tr("The assault failed. Retry from the morning or open the map.")
		)
	if not (campaign and won):
		detail += "\n" + stats_panel.stats.summary()
	result.show_outcome(over and not story_open, outcome, detail, campaign, can_retry)


## Lights the speed button of the current [param time_scale] and the pause button and
## banner while [param paused].
func show_speed(time_scale: float, paused: bool = false) -> void:
	for index in speed_buttons.size():
		speed_buttons[index].set_pressed_no_signal(is_equal_approx(time_scale, index + 1.0))
	pause_button.set_pressed_no_signal(paused)
	if mobile_controls:
		touch.show_pause(paused)
	pause_banner.visible = paused


## Shows the siege and campaign tabs only where they apply.
func update_tabs(siege: bool, campaign: bool, attacking: bool = false) -> void:
	for id: StringName in [&"walls", &"towers", &"traps"]:
		bar.set_available(id, siege)
	bar.set_available(&"army", campaign)
	bar.set_available(&"keep", campaign and not attacking)
	if attacking != _expedition_tabs:
		if attacking:
			_folded_before_expedition = side_menu.is_folded()
		_expedition_tabs = attacking
		side_menu.set_folded(attacking or _folded_before_expedition)
		_dock_shortcuts()


## The shortcuts always keep the same right edge. Only the attacking roster yields
## a gutter, as wide as the folded button or the expanded panel needs.
func _dock_shortcuts() -> void:
	side_menu.position.x = _overlay.size.x - _edge_inset - side_menu.size.x
	var gutter := 0.0
	if _expedition_tabs and not mobile_controls:
		gutter = ceilf(side_menu.get_combined_minimum_size().x) + SHORTCUT_GAP
	_right_sidebar.offset_left = -_edge_inset - SIDEBAR_WIDTH - gutter
	_right_sidebar.offset_right = -_edge_inset - gutter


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
		"aimed": tower_popup.turns,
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


static func heading(
	title: String, world: SimWorld, ticker: FixedTicker, queued: int, tick_usec: int, debug: bool
) -> String:
	var text := (
		UiText.t("BLACK DAY · %s   blue %d  vs  red %d")
		% [UiText.t(title), world.alive_count(0), world.alive_count(1)]
	)
	if ticker.paused:
		text += (
			UiText.t("   [PAUSE]")
			if queued == 0
			else UiText.t("   [PAUSE · %d orders ready]") % queued
		)
	var winner := world.get_winner()
	if winner != SimWorld.NO_WINNER:
		text += (
			UiText.t("   %s · restart [%s]")
			% [
				(
					UiText.t("DRAW")
					if winner == SimWorld.DRAW
					else UiText.t("WINNER: team %d") % winner
				),
				InputConfig.shortcut(&"restart_battle")
			]
		)
	if debug:
		text += (
			"\ntick %d  x%.0f  sim %.2f ms/tick  fps %d  seed %d  squads %d  arrows %d"
			% [
				world.tick,
				ticker.time_scale,
				tick_usec / 1000.0,
				Engine.get_frames_per_second(),
				world.rng_seed,
				world.squads.size(),
				world.projectiles.active.size()
			]
		)
	return text
