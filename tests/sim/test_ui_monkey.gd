extends TestCase
## Monkey test: boots the real game scene headless (rendering and audio are dummies), visits
## every battlefield, presses every button, picks every option of every list and fires random
## clicks, drags and key presses. Nothing may raise a script error. Seeded, so it reproduces.
## Runs with a throwaway user:// (tools/run_tests.sh), so saves and settings are safe.

const SCENE: String = "res://scenes/sandbox/battle_sandbox.tscn"
const SCENARIOS: Array[int] = [0, 1, 2, 3, 4, 5]

var rng := RandomNumberGenerator.new()
var sandbox: Node


func test_every_battlefield_survives_every_button_and_random_input() -> void:
	rng.seed = 9001
	sandbox = (load(SCENE) as PackedScene).instantiate()
	(sandbox.get("_hud") as BattleHud).menu.allow_quit = false
	tree.root.add_child(sandbox)
	await play(6)
	for scenario in SCENARIOS:
		sandbox.set("scenario", scenario)
		sandbox.call("_new_battle")
		_close_menu()
		await play(30)
		await _command_army()
		await _press_everything(sandbox)
		await _random_input(140)
		await play(40)
	assert_true(is_instance_valid(sandbox))
	sandbox.queue_free()
	await frames(3)


func test_story_route_campaign_day_and_options_through_the_interface() -> void:
	rng.seed = 77
	sandbox = (load(SCENE) as PackedScene).instantiate()
	(sandbox.get("_hud") as BattleHud).menu.allow_quit = false
	tree.root.add_child(sandbox)
	await play(6)
	var story: StoryFlow = sandbox.get("_story")
	var campaign: CampaignFlow = sandbox.get("_campaign")
	story.request("profile", "monkey")
	story.request("deploy", "raven_keep")
	_close_menu()
	await play(6)
	assert_eq(campaign.state.story_id, "raven_keep")
	for action: String in ["hire", "build", "stock", "banner", "gear", "dismiss", "ransom"]:
		campaign.receive(action, "archer" if action == "hire" else "market")
	campaign.receive("advance", "")
	await play(60)
	await _command_army()
	await _random_input(120)
	await play(200)
	story.request("open", "")
	await play(4)
	await _press_everything(sandbox)
	await play(10)
	sandbox.queue_free()
	await frames(3)


## The game opens on the title menu; these tests drive battles under it.
func _close_menu() -> void:
	(sandbox.get("_hud") as BattleHud).menu.visible = false


## Runs [param count] frames and the simulation ticks they schedule (headless rendering never
## emits frame_pre_draw, which starts the background ticks in the real game).
func play(count: int) -> void:
	for i in count:
		await tree.process_frame
		if is_instance_valid(sandbox):
			sandbox.call("_on_frame_pre_draw")


## Selects the whole player army, gives it every panel order and a few pointer orders.
func _command_army() -> void:
	var world: SimWorld = sandbox.get("world")
	var selection: Selection = sandbox.get("selection")
	var everywhere := Rect2(-100000, -100000, 200000, 200000)
	selection.select_rect(world.units, everywhere, BattleSpace.PROJECTION, 0.0, false)
	await play(2)
	var panel: Node = (sandbox.get("_hud") as Node).get("panel")
	for node in panel.find_children("*", "BaseButton", true, false):
		(node as BaseButton).pressed.emit()
		await play(1)
	var size := tree.root.get_visible_rect().size
	for i in 6:
		var at := Vector2(rng.randf_range(0, size.x), rng.randf_range(0, size.y * 0.7))
		_push_mouse(at, MOUSE_BUTTON_RIGHT, true)
		var motion := InputEventMouseMotion.new()
		motion.position = at + Vector2(160, 40)
		tree.root.push_input(motion)
		await play(2)
		_push_mouse(at + Vector2(160, 40) * float(i % 2), MOUSE_BUTTON_RIGHT, false)
		await play(4)
	_push_mouse(size * 0.2, MOUSE_BUTTON_LEFT, true)
	_push_mouse(size * 0.6, MOUSE_BUTTON_LEFT, false)
	_push_mouse(size * 0.4, MOUSE_BUTTON_LEFT, true, true)
	await play(4)


func _push_mouse(at: Vector2, button: int, pressed: bool, double: bool = false) -> void:
	var event := InputEventMouseButton.new()
	event.position = at
	event.global_position = at
	event.button_index = button as MouseButton
	event.pressed = pressed
	event.double_click = double
	tree.root.push_input(event)


## Presses every button, toggles every check and picks every option, a few frames apart.
func _press_everything(root: Node) -> void:
	var controls := root.find_children("*", "BaseButton", true, false)
	for node in controls:
		if not is_instance_valid(node):
			continue
		if node is OptionButton:
			var picker: OptionButton = node
			for index in picker.item_count:
				picker.select(index)
				picker.item_selected.emit(index)
		elif node is BaseButton:
			var button: BaseButton = node
			if button.toggle_mode:
				button.button_pressed = not button.button_pressed
			else:
				button.pressed.emit()
		await play(1)


## Random clicks, drags, wheel turns and action key presses on the game viewport.
func _random_input(count: int) -> void:
	var actions := InputMap.get_actions().filter(
		func(action: StringName) -> bool: return not String(action).begins_with("ui_")
	)
	var size := tree.root.get_visible_rect().size
	for i in count:
		var roll := rng.randf()
		var at := Vector2(rng.randf_range(0, size.x), rng.randf_range(0, size.y))
		if roll < 0.45:
			var button := [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT][rng.randi_range(0, 1)] as int
			_mouse(at, button, true)
			var to := at + Vector2(rng.randf_range(-200, 200), rng.randf_range(-120, 120))
			var motion := InputEventMouseMotion.new()
			motion.position = to
			motion.relative = to - at
			tree.root.push_input(motion)
			_mouse(to, button, false)
		elif roll < 0.55:
			var wheel: int = [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN][rng.randi_range(0, 1)]
			_mouse(at, wheel, true)
		elif not actions.is_empty():
			var action: StringName = actions[rng.randi_range(0, actions.size() - 1)]
			var press := InputEventAction.new()
			press.action = action
			press.pressed = true
			tree.root.push_input(press)
			var release := InputEventAction.new()
			release.action = action
			tree.root.push_input(release)
		if i % 4 == 0:
			await play(1)


func _mouse(at: Vector2, button: int, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = at
	event.global_position = at
	event.button_index = button as MouseButton
	event.pressed = pressed
	tree.root.push_input(event)


func test_faction_and_boss_battles_render_and_take_orders() -> void:
	rng.seed = 5150
	sandbox = (load(SCENE) as PackedScene).instantiate()
	(sandbox.get("_hud") as BattleHud).menu.allow_quit = false
	tree.root.add_child(sandbox)
	await play(4)
	var db: GameDB = sandbox.get("db")
	var campaign: CampaignFlow = sandbox.get("_campaign")
	var story: StoryFlow = sandbox.get("_story")
	story.open = false
	_close_menu()
	for id: String in ["bracken_rise", "last_ember", "black_rampart", "hollow_bank", "chalk_port"]:
		var row := db.story.nodes[id]
		var state := CampaignState.start(db, DataConvert.to_int(row["seed"]), 1, 0)
		state.story_id = id
		state.duration = DataConvert.to_int(row["days"])
		state.challenge = 1
		assert_true(CampaignBattle.begin(state, false), id)
		campaign.state = state
		sandbox.set("scenario", 0)
		sandbox.call("_open_scenario")
		await play(90)
		await _command_army()
		await _random_input(60)
		await play(120)
	sandbox.queue_free()
	await frames(3)


func test_the_game_can_open_on_a_battle_before_any_campaign_exists() -> void:
	rng.seed = 404
	sandbox = (load(SCENE) as PackedScene).instantiate()
	(sandbox.get("_hud") as BattleHud).menu.allow_quit = false
	sandbox.set("scenario", 4)
	tree.root.add_child(sandbox)
	(sandbox.get("_story") as StoryFlow).open = false
	_close_menu()
	await play(40)
	await _random_input(30)
	assert_true(is_instance_valid(sandbox))
	sandbox.queue_free()
	await frames(3)
