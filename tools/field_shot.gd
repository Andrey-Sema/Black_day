extends SceneTree
## Dev: a clean screenshot of a story scene's battlefield (no interface), for environment art.
##   xvfb-run -a godot --path . --rendering-driver opengl3 --resolution 1600x900 \
##       -s tools/field_shot.gd -- --story=sable_ford --zoom=0.35 --view=600,0 --out=/tmp/f.png
## --story= picks the scene (empty: the first campaign siege), --view=dx,dy moves the camera
## from the gate in projected px, --zoom= sets the camera zoom, --ticks= lets the battle run
## before the shot (townsfolk, wind and smoke move), --wall-look=N dresses the castle ring in
## look N (WallGrowth: 0 bare, 1 ivy, 2 overgrown) whatever the battle's seed.

var _out := "/tmp/field.png"
var _story := ""
var _zoom := 0.35
var _view := Vector2(600.0, 0.0)
var _ticks := 0
var _frames := 0
## --houses=N: the keep's house level (the village outside grows with it); --raided: the
## village plundered by last night's raid; --wait=N: frames more for the villagers to come out.
var _houses := -1
## --ranks=warehouse:2,infirmary:2: the rank each listed courtyard building is shown at (only
## buildings already standing in the scene; the shot prints the kinds it has).
var _ranks: Dictionary[String, int] = {}
var _raided := false
var _fast := false
var _wait := 0
## --build=market,barracks,cathedral: courtyard buildings raised on their default plots
## (CampaignBuildings.default_site) before the shot, to check how the courtyard fills up.
var _build: PackedStringArray = []
## --man=archer:16: squads of this unit and size on every stretch of wall that takes them, to
## check how a garrison stands along the bows, the points and the salients of the castle.
var _man: String = ""
## --hurt=0.3: courtyard buildings left with this share of their hit points.
var _hurt: float = -1.0
## --engines=ram:-90,40;bombard:220,-60: enemy engines at work, world px from the eastern gate.
var _engines: String = ""
## --shots=zoom,dx,dy,path;...: more pictures of the same battle after the first.
var _more: PackedStringArray = []
var _next_at: int = -1
## --fast (with the engine's --fixed-fps 60): draws only the frames before each picture.
## --night: the same battle under the night raid's light (BattleAtmosphere).
var _night := false
var _sandbox: Node2D


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg.begins_with("--story="):
			_story = arg.trim_prefix("--story=")
		elif arg.begins_with("--zoom="):
			_zoom = arg.trim_prefix("--zoom=").to_float()
		elif arg.begins_with("--ticks="):
			_ticks = arg.trim_prefix("--ticks=").to_int()
		elif arg.begins_with("--houses="):
			_houses = arg.trim_prefix("--houses=").to_int()
		elif arg.begins_with("--ranks="):
			for pair in arg.trim_prefix("--ranks=").split(",", false):
				var parts := pair.split(":")
				_ranks[parts[0]] = parts[1].to_int() if parts.size() > 1 else 2
		elif arg.begins_with("--build="):
			_build = arg.trim_prefix("--build=").split(",", false)
		elif arg.begins_with("--hurt="):
			_hurt = arg.trim_prefix("--hurt=").to_float()
		elif arg.begins_with("--man="):
			_man = arg.trim_prefix("--man=")
		elif arg.begins_with("--engines="):
			_engines = arg.trim_prefix("--engines=")
		elif arg.begins_with("--shots="):
			_more = arg.trim_prefix("--shots=").split(";", false)
		elif arg == "--night":
			_night = true
		elif arg == "--fast":
			_fast = true
		elif arg == "--raided":
			_raided = true
		elif arg.begins_with("--wait="):
			_wait = arg.trim_prefix("--wait=").to_int()
		elif arg.begins_with("--wall-look="):
			var growth := load("res://src/view/art/wall_growth.gd") as GDScript
			growth.set("forced", arg.trim_prefix("--wall-look=").to_int())
		elif arg.begins_with("--view="):
			var parts := arg.trim_prefix("--view=").split_floats(",")
			if parts.size() == 2:
				_view = Vector2(parts[0], parts[1])
	var scene: PackedScene = load("res://scenes/sandbox/battle_sandbox.tscn")
	_sandbox = scene.instantiate()
	root.add_child(_sandbox)


func _process(_delta: float) -> bool:
	_frames += 1
	if _fast:
		# Needs --fixed-fps 60: undrawn frames are very short. Remove it if the game gets GPU
		# particles (they only advance on drawn frames).
		var last := _next_at if _next_at > 0 else 40 + _ticks / 4 + 30 + _wait
		RenderingServer.render_loop_enabled = _frames >= last - 6
	if _frames == 6:
		var hud := _sandbox.get("_hud") as Object
		(hud.get("menu") as Object).call("choose", &"story")
		if not _story.is_empty():
			_unlock()
			(_sandbox.get("_story") as Object).call("request", "deploy", _story)
	if _frames == 40:
		(_sandbox.get("_story") as Object).set("open", false)
		(_sandbox.get("_hud") as CanvasLayer).visible = false
		_village()
	if _frames == 40 + _ticks / 4 + 10:
		(_sandbox.get("ticker") as FixedTicker).paused = true
		_aim()
	if _frames == 40 + _ticks / 4 + 30 + _wait or _frames == _next_at:
		root.get_texture().get_image().save_png(_out)
		print("saved ", _out)
		if _more.is_empty():
			return true
		var shot := _more[0].split(",")
		_more.remove_at(0)
		_zoom = shot[0].to_float()
		_view = Vector2(shot[1].to_float(), shot[2].to_float())
		_out = shot[3]
		_aim()
		_next_at = _frames + 8
	return false


func _village() -> void:
	var campaign: Object = _sandbox.get("_campaign")
	var state: CampaignState = campaign.get("state")
	if _houses >= 0:
		state.buildings["house"] = _houses
	for kind: String in _ranks:
		state.buildings[kind] = _ranks[kind]
	var siege := (_sandbox.get("world") as SimWorld).siege
	for kind in _build:
		var count := (
			siege
			. works
			. buildings
			. filter(func(building: SiegeBuilding) -> bool: return building.kind == kind)
			. size()
		)
		var point := CampaignBuildings.default_site(siege, kind, count)
		siege.works.buildings.append(SiegeBuilding.new(kind, point, 100))
		siege.works.revision += 1
	if _hurt >= 0.0:
		for building in siege.works.buildings:
			building.hp = roundi(building.max_hp * _hurt)
	if not _ranks.is_empty():
		var world: SimWorld = _sandbox.get("world")
		if world != null and world.siege != null:
			var kinds: Array[String] = []
			for building in world.siege.works.buildings:
				kinds.append(building.kind)
			print("courtyard ", kinds)
	if not _man.is_empty():
		_man_walls(_sandbox.get("world") as SimWorld)
	if _raided:
		state.raided = true
		state.phase = CampaignState.Phase.NIGHT


## The shot needs no earned route: a fresh profile that has just finished a scene before it.
func _unlock() -> void:
	# Story classes are reached by name: they need the autoloads, compiled after this script.
	var flow := _sandbox.get("_story") as Object
	var story := (_sandbox.get("db") as Object).get("story") as Object
	var profile: Object = (load("res://src/sim/story/story_profile.gd") as GDScript).new()
	profile.set("name", "field-shot")
	flow.set("profile", profile)
	for id: String in story.get("nodes") as Dictionary:
		var next := story.call("next_after", id) as PackedStringArray
		if _story in next:
			profile.set("completed", PackedStringArray([id]))
			return


func _man_walls(world: SimWorld) -> void:
	var kind := StringName(_man.get_slice(":", 0))
	var count := maxi(1, _man.get_slice(":", 1).to_int())
	var wall := world.siege.fortress
	var posted := 0
	for section in wall.segments + wall.ring.pieces:
		if section.gate or section.captured:
			continue
		var squad := world.spawn_squad(kind, 0, world.siege.court, Vector2.RIGHT, count)
		if world.siege.mount(world, squad, section):
			posted += count
			continue
		for unit: SimUnit in squad.members:
			unit.hp = 0
	print("on the walls ", posted)


func _aim() -> void:
	var world: SimWorld = _sandbox.get("world")
	if world == null or world.siege == null:
		push_warning("field_shot: no siege on the field")
		return
	if _night and world.commander != null:
		world.commander.raid = true
	var wall := world.siege.fortress
	var camera: BattleCamera = _sandbox.get("_camera")
	print(
		"field ",
		BattleSpace.PROJECTION * world.bounds,
		" wall ",
		wall.bounds,
		" gate ",
		BattleSpace.project(wall.center(wall.segments[wall.gate_index])),
		" camera ",
		camera.field
	)
	_place_engines(world)
	camera.zoom = Vector2.ONE * _zoom
	camera.center_on(BattleSpace.project(wall.center(wall.segments[wall.gate_index])) + _view)
	(_sandbox.get("_landscape") as CanvasItem).queue_redraw()
	# Layers that redraw once a tick stand still in a paused battle.
	for layer: Node in _sandbox.find_children("*", "Node2D", true, false):
		(layer as Node2D).queue_redraw()


func _place_engines(world: SimWorld) -> void:
	var siege := world.siege
	var gate := siege.fortress.segments[siege.fortress.gate_index]
	for entry in _engines.split(";", false):
		var kind := StringName(entry.get_slice(":", 0))
		var at := entry.get_slice(":", 1).split_floats(",")
		var profile: SiegeProfile = siege.catalog.machines[kind]
		var place := siege.fortress.center(gate) + Vector2(at[0], at[1])
		var id := 900 + siege.machines.size()
		var machine := SiegeMachine.new(id, profile, gate.index, place)
		machine.state = SiegeMachine.State.WORK
		machine.shots = 1
		machine.ready_at = world.tick + profile.period
		siege.machines.append(machine)
