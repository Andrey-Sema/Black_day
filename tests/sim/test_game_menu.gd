extends TestCase
## The title and pause menus (the game opens on the title menu, Esc pauses a battle and the
## battle stands still under the menu) and the hover hint over squads, engines and walls.

const SCENE: String = "res://scenes/sandbox/battle_sandbox.tscn"

var sandbox: Node


func test_title_menu_then_pause_on_escape_stops_the_battle() -> void:
	sandbox = (load(SCENE) as PackedScene).instantiate()
	var hud: BattleHud = sandbox.get("_hud")
	hud.menu.allow_quit = false
	tree.root.add_child(sandbox)
	await play(3)
	# An earlier test in this process may have left a campaign under way in the profile; then
	# "continue" would rightly open its map. This test is about the commander's battle.
	var flow: StoryFlow = sandbox.get("_story")
	flow.profile.battle = null
	var menu := hud.menu
	assert_true(menu.visible, "the game opens on the title menu")
	for window: Control in [hud.building_popup, hud.wall_popup, hud.tower_popup, hud.journal]:
		assert_true(
			hud.squad_tray.get_index() < window.get_index(), "the squads' strip lies under windows"
		)
	assert_eq(menu.mode, GameMenu.Mode.MAIN)
	assert_false(
		DataConvert.to_bool(sandbox.call("_battle_active")), "nothing runs under the title menu"
	)
	menu.choose(&"commander")
	await play(3)
	assert_false(menu.visible)
	assert_eq(sandbox.get("scenario"), 1)
	assert_true(DataConvert.to_bool(sandbox.call("_battle_active")), "the commander's battle runs")
	await play(10)
	_escape()
	await play(2)
	assert_true(menu.visible, "Esc opens the pause menu")
	assert_eq(menu.mode, GameMenu.Mode.PAUSE)
	# The last job dispatched before Esc can still finish under the pause menu.
	# Wait for the frame loop to collect it before reading the worker-owned world.
	var sim_runner: SimRunner = sandbox.get("runner")
	await play_until(func() -> bool: return not sim_runner.is_running())
	assert_false(sim_runner.is_running(), "pausing drains the in-flight simulation job")
	var world: SimWorld = sandbox.get("world")
	var paused_at := world.tick
	await play(20)
	assert_eq(world.tick, paused_at, "the battle stands still while paused")
	_escape()
	await play(20)
	assert_false(menu.visible, "Esc again resumes")
	assert_true(world.tick > paused_at, "the battle goes on after resuming")
	menu.open(GameMenu.Mode.PAUSE)
	menu.choose(&"quit")
	assert_true(menu.visible, "quitting a battle asks for a second press")
	assert_true(menu.has_item(&"quit"))
	menu.choose(&"main")
	await play(2)
	assert_eq(menu.mode, GameMenu.Mode.MAIN)
	assert_true(menu.has_item(&"continue"), "a battle under the menu can be continued")
	menu.choose(&"continue")
	await play(2)
	assert_false(menu.visible)
	assert_true(DataConvert.to_bool(sandbox.call("_battle_active")), "continued")
	menu.open(GameMenu.Mode.PAUSE)
	menu.choose(&"story")
	var story: StoryFlow = sandbox.get("_story")
	# The request waits for a frame with the world in hand (a slow machine holds a few).
	await play_until(func() -> bool: return story.open)
	assert_true(story.open, "the pause menu leads to the map")
	_escape()
	await play_until(func() -> bool: return menu.visible and menu.mode == GameMenu.Mode.MAIN)
	assert_true(menu.visible and menu.mode == GameMenu.Mode.MAIN, "Esc on the map: title menu")
	sandbox.queue_free()
	await frames(3)


func test_menu_pages_open_deeper_and_esc_comes_back() -> void:
	var menu := GameMenu.new()
	menu.allow_quit = false
	tree.root.add_child(menu)
	await frames(1)
	var said: Array[StringName] = []
	menu.chosen.connect(func(action: StringName) -> void: said.append(action))
	menu.open(GameMenu.Mode.MAIN, false)
	assert_eq(menu.page, GameMenu.FIRST_PAGE)
	assert_false(menu.has_item(&"continue"), "nothing to continue")
	assert_true(menu.has_item(&"story") and menu.has_item(&"bindings"), "items of deeper pages")
	var buttons: Dictionary = menu.get("_buttons")
	for action: StringName in [&"story", &"commander", &"endless", &"assault"]:
		var card := buttons[action] as ModeMenuCard
		assert_true(card.is_visible_in_tree(), "%s is directly on the title screen" % action)
	var settings := buttons[&"first:settings"] as Button
	settings.pressed.emit()
	assert_eq(menu.page, &"settings")
	assert_true(said.is_empty(), "opening a page is the menu's own business")
	var back := buttons[&"settings:back"] as Button
	assert_true(back.is_visible_in_tree())
	back.pressed.emit()
	await frames(2)
	assert_eq(menu.page, GameMenu.FIRST_PAGE)
	assert_true(settings.has_focus(), "Back restores focus to the entry point")
	menu.back()
	assert_true(menu.visible, "Esc on the first page keeps the title menu")
	(buttons[&"story"] as Button).pressed.emit()
	assert_eq(said, [&"story"] as Array[StringName])
	assert_false(menu.visible)
	menu.open(GameMenu.Mode.PAUSE)
	menu.show_page(&"play")
	assert_eq(menu.page, GameMenu.FIRST_PAGE, "the pause menu has no Play page")
	menu.show_page(&"settings")
	menu.back()
	assert_true(menu.visible and menu.page == GameMenu.FIRST_PAGE)
	menu.back()
	assert_false(menu.visible, "Esc on the pause menu's first page resumes")
	menu.queue_free()
	await frames(2)


func test_the_scribes_speak_after_five_clicks_on_the_title() -> void:
	var menu := GameMenu.new()
	tree.root.add_child(menu)
	await frames(1)
	var subtitle: Label = menu.get("_subtitle")
	var plain := subtitle.text
	for i in GameMenu.SCRIBE_CLICKS - 1:
		menu.click_title()
	assert_eq(subtitle.text, plain, "four clicks: nothing yet")
	menu.click_title()
	assert_true(subtitle.text.contains("Claude"), subtitle.text)
	menu.click_title()
	assert_true(subtitle.text != plain and subtitle.text.contains("Brother"), subtitle.text)
	menu.queue_free()
	await frames(2)


func test_restart_in_the_pause_menu_starts_the_battle_again() -> void:
	sandbox = (load(SCENE) as PackedScene).instantiate()
	(sandbox.get("_hud") as BattleHud).menu.allow_quit = false
	tree.root.add_child(sandbox)
	await play(3)
	var menu := (sandbox.get("_hud") as BattleHud).menu
	menu.choose(&"commander")
	await play(30)
	var before: SimWorld = sandbox.get("world")
	assert_true(before.tick > 0)
	menu.open(GameMenu.Mode.PAUSE)
	menu.choose(&"restart")
	# The restart waits for the background ticks: with the bigger armies of 0.17.0 a loaded
	# machine may hold a few frames first (BattleSandbox._hold_frame).
	for i in 20:
		await play(3)
		if sandbox.get("world") != before:
			break
	var after: SimWorld = sandbox.get("world")
	assert_true(after != before, "a new battle")
	assert_false(menu.visible)
	sandbox.queue_free()
	await frames(3)


func test_hover_finds_squads_engines_and_wall_sections() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := BattleSetup.from_replay(db, BattleSetup.commander_replay(11, 1, 0))
	var unit: SimUnit
	for candidate in world.units:
		if candidate.team == 0:
			unit = candidate
			break
	var foot := BattleSpace.unit_position(unit, 1.0)
	var body := BattleSpace.body_rect(unit, foot).get_center()
	var found := HoverHint.pick(world, body, 1.0, 0)
	assert_eq(found, [HoverHint.Kind.SQUAD, unit.squad_id] as Array[int])
	assert_true(HoverHint.describe(world, HoverHint.Kind.SQUAD, unit.squad_id, 0, false) != "")
	var engine := -1
	for i in 1200:
		world.step()
		for machine in world.siege.machines:
			if machine.active():
				engine = machine.id
		if engine >= 0:
			break
	assert_true(engine >= 0, "an engine came")
	world.units.clear()
	for machine in world.siege.machines:
		if machine.id == engine:
			var point := BattleSpace.project(machine.pos) - Vector2(0, 10)
			assert_eq(
				HoverHint.pick(world, point, 1.0, 0), [HoverHint.Kind.ENGINE, engine] as Array[int]
			)
			var text := HoverHint.describe(world, HoverHint.Kind.ENGINE, engine, 0, true)
			assert_true(text.contains("HP"), text)
	var wall := world.siege.fortress
	var section := wall.segments[0]
	var top := BattleSpace.project(wall.center(section), wall.height)
	assert_eq(HoverHint.pick(world, top, 1.0, 0), [HoverHint.Kind.SECTION, 0] as Array[int])
	assert_eq(
		HoverHint.pick(world, Vector2(-99999, -99999), 1.0, 0),
		[HoverHint.Kind.NONE, -1] as Array[int]
	)
	var label := HoverHint.describe(world, HoverHint.Kind.SECTION, 0, 0, true)
	assert_true(label.contains("Click"), label)


func play(count: int) -> void:
	for i in count:
		await tree.process_frame
		if is_instance_valid(sandbox):
			sandbox.call("_on_frame_pre_draw")


## Plays frames until [param done] holds, at most [param limit] of them.
func play_until(done: Callable, limit: int = 120) -> void:
	for i in limit:
		if done.call():
			return
		await play(1)


func _escape() -> void:
	var press := InputEventAction.new()
	press.action = &"ui_cancel"
	press.pressed = true
	tree.root.push_input(press)
	var release := InputEventAction.new()
	release.action = &"ui_cancel"
	tree.root.push_input(release)


func test_the_painted_title_keeps_the_pause_label_and_title_click() -> void:
	var language := TranslationServer.get_locale()
	TranslationServer.set_locale("ru")
	var menu := GameMenu.new()
	tree.root.add_child(menu)
	menu.open(GameMenu.Mode.MAIN, false)
	var title: Label = menu.get("_title")
	var logo: TextureRect = menu.get("_logo")
	var backdrop: TitleBackdrop = menu.get("_backdrop")
	assert_true(logo.visible and logo.texture != null)
	assert_false(title.visible)
	assert_true(backdrop.scenery)
	var buttons: Dictionary = menu.get("_buttons")
	var story_card := buttons[&"story"] as ModeMenuCard
	var settings_button := buttons[&"first:settings"] as Button
	assert_eq(story_card.accessibility_name, "Сюжетная кампания")
	assert_eq(settings_button.text, "Настройки  ›")
	assert_true(story_card.get_theme_stylebox("focus") is StyleBoxFlat)
	assert_true(story_card.get_theme_stylebox("normal") != story_card.get_theme_stylebox("hover"))
	assert_eq(settings_button.icon, TitleMenuArt.texture("icon_settings"))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	logo.gui_input.emit(click)
	assert_eq(menu.get("_title_clicks"), 1)
	backdrop._landscape = logo.texture
	menu.hide()
	assert_true(backdrop._landscape == null)
	backdrop._landscape = logo.texture
	menu.open(GameMenu.Mode.PAUSE)
	assert_true(backdrop._landscape == null)
	assert_true(title.visible)
	assert_false(logo.visible)
	assert_false(backdrop.scenery)
	var resume_button := buttons[&"resume"] as Button
	assert_eq(resume_button.icon, TitleMenuArt.texture("icon_resume"))
	var map_button := buttons[&"story"] as Button
	assert_eq(map_button.icon, TitleMenuArt.texture("icon_map"))
	TranslationServer.set_locale("en")
	await tree.process_frame
	settings_button = buttons[&"first:settings"] as Button
	assert_eq(settings_button.text, "Settings  ›")
	menu.free()
	TranslationServer.set_locale(language)


func test_mode_grid_reflows_and_keeps_real_click_targets() -> void:
	var menu := GameMenu.new()
	tree.root.add_child(menu)
	await frames(2)
	menu.set_anchors_preset(Control.PRESET_TOP_LEFT)
	var layout: ModeMenuLayout = menu.get("_front")
	var buttons: Dictionary = menu.get("_buttons")
	for width: int in [1920, 940, 540]:
		menu.size = Vector2(width, 1080)
		await frames(4)
		var expected := 4 if width == 1920 else (2 if width == 940 else 1)
		assert_eq(layout.modes.columns, expected)
		var previous := Rect2()
		for child: Node in layout.modes.get_children():
			var card := child as Button
			var bounds := card.get_global_rect()
			assert_true(bounds.size.x >= 200.0 and bounds.size.y >= 200.0)
			assert_true(bounds.position.x >= 0.0 and bounds.end.x <= float(width))
			assert_false(bounds.intersects(previous), "cards do not overlap")
			previous = bounds
	menu.size = Vector2(1920, 1080)
	await frames(4)
	var heard: Array[StringName] = []
	menu.chosen.connect(func(action: StringName) -> void: heard.append(action))
	var center := (buttons[&"endless"] as Button).get_global_rect().get_center()
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = center
	click.pressed = true
	tree.root.push_input(click, true)
	var release := click.duplicate() as InputEventMouseButton
	release.pressed = false
	tree.root.push_input(release, true)
	assert_eq(heard, [&"endless"] as Array[StringName], "card art does not eat pointer input")
	menu.free()


func test_unit_pick_matches_interpolated_body_edges_and_custom_projection() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var field := BattleSetup.open_field(db, 7, {&"pikeman": 1}, {&"archer": 1})
	var unit := field.units[0]
	var only: Array[SimUnit] = [unit]
	unit.prev_pos = Vector2(220, 250)
	unit.pos = Vector2(780, 360)
	unit.z = 48.0
	var transforms: Array[Transform2D] = [
		BattleSpace.PROJECTION, Transform2D(0.31, Vector2(55.0, 13.0))
	]
	for projection in transforms:
		for alpha: float in [0.0, 0.35, 1.0, 1.15]:
			var foot := (
				projection * unit.prev_pos.lerp(unit.pos, alpha)
				- Vector2(0.0, unit.z * BattleSpace.HEIGHT)
			)
			var body := BattleSpace.body_rect(unit, foot)
			var center := body.get_center()
			var inside := Vector2(body.position.x + 0.05, center.y)
			var outside := Vector2(body.end.x + 0.05, center.y)
			assert_eq(Selection.unit_at(only, inside, projection, alpha, unit.team), unit)
			assert_eq(Selection.unit_at(only, outside, projection, alpha, unit.team), null)
	unit.player_selectable = false
	var foot := BattleSpace.unit_position(unit, 1.0)
	var body_point := BattleSpace.body_rect(unit, foot).get_center()
	assert_eq(Selection.unit_at(only, body_point, BattleSpace.PROJECTION, 1.0, unit.team), unit)
	assert_eq(
		Selection.unit_at(only, body_point, BattleSpace.PROJECTION, 1.0, unit.team, true), null
	)
