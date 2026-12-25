extends SceneTree
## What a real battle keeps in memory: the process, the video memory and its largest textures.
## godot --path . --rendering-driver opengl3 --fixed-fps 30 -s tools/memory_survey.gd -- \
##     [--days=2] [--top=40]
## (in the cloud under xvfb-run). It opens the menu, then a battle of Raven Keep, and with
## --days=2 a second one after it: what the first battle leaves behind shows there.

var _days := 1
var _top := 40
var _frames := 0
var _battles := 0
var _sandbox: Node2D


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--days="):
			_days = arg.trim_prefix("--days=").to_int()
		elif arg.begins_with("--top="):
			_top = arg.trim_prefix("--top=").to_int()
	var scene: PackedScene = load("res://scenes/sandbox/battle_sandbox.tscn")
	_sandbox = scene.instantiate()
	root.add_child(_sandbox)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 6:
		_print("menu")
	if _frames == 30:
		_open_story()
	if _frames < 90:
		return false
	_print("battle %d" % (_battles + 1))
	_battles += 1
	if _battles >= _days:
		return true
	(_sandbox.get("world") as SimWorld).rng_seed += 1
	_sandbox.call("_rebuild", FrameHistory.Event.RESTORE)
	_frames = 60
	return false


## Opens the first day of Raven Keep as the story does: the battle goes to the C++ owner.
func _open_story() -> void:
	var profile := StoryProfile.new()
	var db: GameDB = _sandbox.get("db")
	var state := profile.prepare(db, "raven_keep")
	var story: Object = _sandbox.get("_story")
	story.set("profile", profile)
	story.set("open", false)
	var campaign: Object = _sandbox.get("_campaign")
	campaign.set("state", state)
	campaign.set("db", db)
	_sandbox.call("_open_scenario")
	((_sandbox.get("_hud") as Object).get("menu") as CanvasItem).hide()
	campaign.call("receive", "advance", "")


func _print(moment: String) -> void:
	var memory := MemorySnapshot.capture()
	var rows: Array[Array] = []
	_collect("res://assets", rows)
	var seen := {}
	for node in root.find_children("*", "MultiMeshInstance2D", true, false):
		var art := (node as MultiMeshInstance2D).texture as ImageTexture
		if art != null and not seen.has(art):
			seen[art] = true
			rows.append([_bytes(art), _size(art), "atlas built for a battle"])
	rows.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	print("== %s: textures %d" % [moment, rows.size()])
	for key: String in ["process_ram_bytes", "process_ram_peak_bytes", "renderer_vram_bytes"]:
		print("   %s %.0f MB" % [key, DataConvert.to_int(memory[key]) / 1e6])
	print(
		(
			"   renderer_texture_bytes %.0f MB"
			% (DataConvert.to_int(memory["renderer_texture_bytes"]) / 1e6)
		)
	)
	for row: Array in rows.slice(0, _top):
		print("%8.1f MB  %-11s %s" % [DataConvert.to_int(row[0]) / 1e6, row[1], row[2]])


## Adds every picture under [param folder] that is in memory now.
func _collect(folder: String, rows: Array[Array]) -> void:
	for sub in DirAccess.get_directories_at(folder):
		_collect(folder.path_join(sub), rows)
	for file in DirAccess.get_files_at(folder):
		var path := folder.path_join(file.trim_suffix(".import"))
		if file.ends_with(".png.import") and ResourceLoader.has_cached(path):
			var art := load(path) as Texture2D
			rows.append([_bytes(art), _size(art), path.trim_prefix("res://assets/art/")])


static func _bytes(art: Texture2D) -> int:
	return art.get_width() * art.get_height() * 4


static func _size(art: Texture2D) -> String:
	return "%dx%d" % [art.get_width(), art.get_height()]
