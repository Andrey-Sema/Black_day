extends TestCase
## Edge cases the main scenarios never reach: Steam synchronization (with a stand-in
## singleton), broken story catalogs, unusual key bindings, invariant reports for a corrupted
## world, and the art acceptance sheet.

const Progress = preload("res://src/core/platform_progress.gd")
const ACHIEVEMENTS: String = "user://edges-achievements.json"
const BINDINGS: String = "user://edges-input.cfg"
const STORY_BREAKS: Array[String] = [
	"story: missing research",
	"story: research steps need two options",
	"story: invalid research threshold",
	"story: expected options",
	"story: invalid option",
	"story: unknown effect",
	"story: missing entries",
	"story: invalid or duplicate node",
	"story: invalid content for",
	"story: invalid start or finale",
	"story: route dead end",
]

var db: GameDB


## Records what the game asks of Steam (method names follow the GodotSteam API).
class FakeSteam:
	extends Object
	var stored: int = 0
	var set_ids: PackedStringArray = []
	var callbacks: int = 0

	# gdlint: ignore=function-name
	func steamInitEx() -> Dictionary:
		return {"status": 0}

	func run_callbacks() -> void:
		callbacks += 1

	# gdlint: ignore=function-name
	func setAchievement(id: String) -> bool:
		set_ids.append(id)
		return true

	# gdlint: ignore=function-name
	func storeStats() -> bool:
		stored += 1
		return true


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_achievements_sync_to_steam_when_it_is_present() -> void:
	var fake := FakeSteam.new()
	Engine.register_singleton("Steam", fake)
	OS.set_environment("SteamAppId", "480")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ACHIEVEMENTS))
	var progress := Progress.new(ACHIEVEMENTS)
	progress._ready()
	assert_true(progress.award("BREACHER"))
	progress._process(6.0)
	assert_true(fake.set_ids.has("BREACHER"))
	assert_true(fake.stored >= 1 and fake.callbacks >= 1)
	var endless_replay := BattleSetup.endless_replay(3, 1, 0)
	var endless := BattleSetup.from_replay(db, endless_replay)
	endless.commander.waves = 10
	progress.record_battle(endless, endless_replay)
	assert_true(progress.unlocked.has("ENDLESS_10"))
	var profile := StoryProfile.new()
	profile.completed.append(_last_scene_of_an_act())
	progress.record_mission(profile, db.story)
	assert_true(progress.unlocked.size() >= 3)
	Engine.unregister_singleton("Steam")
	OS.unset_environment("SteamAppId")
	fake.free()
	progress.free()
	var unwritable := Progress.new("user://missing-folder/deeper/achievements.json")
	unwritable._ready()
	assert_false(unwritable.award("BREACHER"), "a failed write does not unlock")
	unwritable.free()


func test_broken_story_catalogs_report_each_problem() -> void:
	var text := FileAccess.get_file_as_string(StoryCatalog.PATH)
	assert_eq(StoryCatalog.parse("[1]", db).errors.size(), 1, "not an object")
	for expected in STORY_BREAKS:
		var data: Dictionary = JSON.parse_string(text)
		_break_story(data, expected)
		var errors := "\n".join(StoryCatalog.parse(JSON.stringify(data), db).errors)
		assert_true(errors.contains(expected), "expected '%s' in:\n%s" % [expected, errors])


func test_unusual_bindings_are_validated() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(BINDINGS))
	var config := InputConfig.new(BINDINGS)
	assert_eq(config.load_bindings(), "")
	assert_eq(config.rebind(&"no_such_action", InputEventKey.new()), "Unknown action")
	var joypad := InputEventJoypadButton.new()
	assert_eq(config.rebind(&"pause", joypad), "Choose a keyboard key for this action.")
	var side_button := InputEventMouseButton.new()
	side_button.button_index = MOUSE_BUTTON_XBUTTON1
	assert_eq(config.rebind(&"order", side_button), "")
	assert_eq(InputConfig.new(BINDINGS).load_bindings(), "")
	assert_eq(InputConfig._normalized(InputEventMouseButton.new()), null)
	for raw: Variant in [3, {"key": -4}, {"key": KEY_A, "alt": "yes"}, {"button": 99}, {}]:
		assert_eq(InputConfig._decode(raw), null, "decoded %s" % [raw])
	var file := ConfigFile.new()
	file.set_value("strange", "x", 1)
	file.save(BINDINGS)
	assert_eq(InputConfig.new(BINDINGS).load_bindings(), "Unknown input configuration section")
	var corrupt := "user://edges-%s.cfg" % EXPECTED_ERROR
	var broken := FileAccess.open(corrupt, FileAccess.WRITE)
	broken.store_string("[bindings\nnot a config")
	broken.close()
	assert_true(InputConfig.new(corrupt).load_bindings().begins_with("Cannot read"))
	assert_eq(InputConfig.action_pressed(InputEventKey.new()), &"")
	assert_eq(config.reset(), "")
	var locked := InputConfig.new("user://missing-folder/deeper/input.cfg")
	assert_true(locked.reset().begins_with("Cannot save bindings"))


func test_invariants_report_every_kind_of_corruption() -> void:
	var world := BattleSetup.open_field(db, 8, {&"pikeman": 2}, {&"archer": 2})
	assert_empty(world.validate())
	var unit := world.units[0]
	var squad := world.squads[0]
	unit.hp = 0
	unit.pos = Vector2(INF, 0)
	unit.cooldown_ticks = -1
	squad.facing = Vector2(3, 0)
	squad.stance = 99 as SimSquad.Stance
	squad.order = 99 as SimSquad.Order
	squad.order_queue.append(SquadOrder.new(99 as SimSquad.Order, Vector2.ZERO, Vector2.ZERO))
	world.projectiles.total_created += 1
	var text := "\n".join(world.validate())
	for expected: String in [
		"hp 0 outside",
		"bad position",
		"negative timer",
		"bad anchor/facing",
		"invalid stance",
		"invalid active order",
		"invalid queued order",
		"projectile pool leaked",
	]:
		assert_true(text.contains(expected), "missing '%s' in:\n%s" % [expected, text])
	var empty := BattleSetup.open_field(db, 9, {&"pikeman": 1}, {&"archer": 1})
	empty.squads[1].members.clear()
	assert_true("\n".join(empty.validate()).contains("empty squad"))
	var queued := BattleSetup.open_field(db, 10, {&"pikeman": 1}, {&"archer": 1})
	var plain := queued.checksum()
	for x: float in [900.0, 950.0]:
		queued.squads[0].issue(
			SquadOrder.new(SimSquad.Order.MOVE, Vector2(x, 200), Vector2.RIGHT), true
		)
	assert_true(queued.checksum() != plain, "queued orders count in the checksum")
	for i in SimWorld.MAX_CORPSES + 2:
		queued.add_corpse(SimCorpse.new(Vector2.ZERO, db.get_unit(&"militia"), 0, 0))
	assert_eq(queued.corpses.size(), SimWorld.MAX_CORPSES)
	assert_eq(SimWorld.new(db, 1, BattleSetup.FIELD).get_winner(), SimWorld.DRAW)


func test_art_acceptance_sheet_draws_every_pose_and_palette() -> void:
	var sheet := (load("res://scenes/dev/art_acceptance.tscn") as PackedScene).instantiate()
	tree.root.add_child(sheet)
	await frames(2)
	for keycode: Key in [KEY_2, KEY_3, KEY_4, KEY_SPACE, KEY_SPACE, KEY_1, KEY_Q]:
		var key := InputEventKey.new()
		key.keycode = keycode
		key.pressed = true
		tree.root.push_input(key)
		await frames(1)
	assert_true(is_instance_valid(sheet))
	sheet.queue_free()
	await frames(2)


## Applies the damage that should produce the error message [param problem].
func _break_story(data: Dictionary, problem: String) -> void:
	var entries: Array = data["entries"]
	var relics: Array = data["relics"]
	match problem:
		"story: missing research":
			data["research"] = 3
		"story: research steps need two options":
			(data["research"] as Array)[0] = [{}]
		"story: invalid research threshold":
			var pair: Array = (data["research"] as Array)[1]
			(pair[0] as Dictionary)["at"] = 0
		"story: expected options":
			data["relics"] = []
		"story: invalid option":
			(relics[0] as Dictionary)["id"] = "Bad Id!"
		"story: unknown effect":
			(relics[0] as Dictionary)["effect"] = "teleport"
		"story: missing entries":
			data["entries"] = {}
		"story: invalid or duplicate node":
			entries.append(entries[0])
		"story: invalid content for":
			(entries[1] as Dictionary)["budget"] = 9
		"story: invalid start or finale":
			data["finale"] = "nowhere"
		"story: route dead end":
			(entries[1] as Dictionary)["next"] = ["white_mill", "iron_chapel", "linden_gate"]


func _last_scene_of_an_act() -> String:
	for id in db.story.order:
		var act := DataConvert.to_int(db.story.nodes[id]["act"])
		var stays := false
		for next in db.story.next_after(id):
			stays = stays or DataConvert.to_int(db.story.nodes[next]["act"]) == act
		if not stays:
			return id
	return ""


func test_slice_rig_assembles_and_poses_both_units() -> void:
	for kind in SliceRig.KINDS:
		var rig := SliceRig.new()
		tree.root.add_child(rig)
		assert_true(rig.assemble(kind), kind)
		for action in SliceRig.Pose.size():
			for frame in SliceRig.FRAMES:
				rig.pose(action, frame)
		var first := str((rig.parts[0] as Dictionary)["id"])
		assert_false(rig.parts_for(first).is_empty(), kind)
		assert_true(rig.parts_for("missing").is_empty())
		rig.free()


func test_binding_window_captures_rebinds_and_cancels() -> void:
	var window := InputBindingsWindow.new()
	window.config = InputConfig.new(BINDINGS)
	tree.root.add_child(window)
	window.open()
	await frames(1)
	window._capture(&"pause")
	var shift := InputEventKey.new()
	shift.keycode = KEY_SHIFT
	shift.pressed = true
	window._input(shift)
	var key := InputEventKey.new()
	key.keycode = KEY_K
	key.physical_keycode = KEY_K
	key.pressed = true
	window._input(key)
	window._capture(&"order")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_MIDDLE
	click.pressed = true
	window._input(click)
	window._capture(&"pause")
	var cancel := InputEventAction.new()
	cancel.action = &"ui_cancel"
	cancel.pressed = true
	window._input(cancel)
	window._input(cancel)
	assert_false(window.visible, "Esc twice closes the window")
	window._restore()
	window.queue_free()
	await frames(1)
