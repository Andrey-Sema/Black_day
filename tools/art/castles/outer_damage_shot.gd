extends SceneTree
## Real GL battle renderer, deliberately staged HP fixture (not a simulated victory).
## godot --path . --rendering-driver opengl3 --resolution 1600x900 \
##   -s res://tools/art/castles/outer_damage_shot.gd -- \
##   --story=raven_keep --side=east --zoom=1.05 --out=/tmp/crown-east
## Repeat for east/west/north/south and zoom 0.65. Same camera/seed/pose in every frame.
## This is an art-only capture tool: never saves a campaign or changes game rules.

const STAGES: Array[String] = ["intact", "light", "heavy", "breach", "mixed", "repaired"]
var _validate_fixture := false
var _wall_only := false
var _attacker: SimSquad
var _attacker_home := Vector2.ZERO
var _story := "raven_keep"
var _side := "east"
var _zoom := 1.05
var _out := "/tmp/outer-damage"
var _sandbox: Node2D
var _world: SimWorld
var _art: CastleArt
var _modules: Array[SiegeSegment] = []
var _focus := -1
var _stage := 0
var _frames := 0
var _camera_position := Vector2.ZERO
var _turrets: Array[SiegeTower] = []


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--validate-fixture":
			_validate_fixture = true
		elif arg == "--wall-only":
			_wall_only = true
		elif arg.begins_with("--story="):
			_story = arg.trim_prefix("--story=")
		elif arg.begins_with("--side="):
			_side = arg.trim_prefix("--side=")
		elif arg.begins_with("--zoom="):
			_zoom = arg.trim_prefix("--zoom=").to_float()
		elif arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	if DisplayServer.get_name().to_lower() == "headless" and not _validate_fixture:
		printerr("Actual GL renderer required; a headless image is not acceptance evidence.")
		quit(2)
		return
	if _side not in ["east", "west", "north", "south"] or _zoom <= 0.0:
		quit(2)
		return
	if not _validate_fixture and DirAccess.make_dir_recursive_absolute(_out) != OK:
		printerr("Cannot create capture directory.")
		quit(2)
		return
	var scene := load("res://scenes/sandbox/battle_sandbox.tscn") as PackedScene
	_sandbox = scene.instantiate()
	root.add_child(_sandbox)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 6:
		var hud := _sandbox.get("_hud") as Object
		(hud.get("menu") as Object).call("choose", &"story")
		_unlock()
		(_sandbox.get("_story") as Object).call("request", "deploy", _story)
	elif _frames == 40:
		if not _fixture():
			quit(1)
			return true
		_set_stage()
	elif _frames > 40 and (_frames - 40) % 20 == 0:
		if not _save():
			quit(1)
			return true
		_stage += 1
		if _stage == STAGES.size():
			quit(0)
			return true
		_set_stage()
	return _frames > 200


func _unlock() -> void:
	var flow := _sandbox.get("_story") as Object
	var catalog := (_sandbox.get("db") as Object).get("story") as Object
	var profile := StoryProfile.new()
	profile.name = "outer-art-shot"
	flow.set("profile", profile)
	for id: String in catalog.get("nodes") as Dictionary:
		var next := catalog.call("next_after", id) as PackedStringArray
		if _story in next:
			profile.completed = PackedStringArray([id])
			return


func _fixture() -> bool:
	var runner := _sandbox.get("runner") as SimRunner
	runner.collect()
	(_sandbox.get("ticker") as FixedTicker).paused = true
	(_sandbox.get("_story") as Object).set("open", false)
	(_sandbox.get("_hud") as CanvasLayer).visible = false
	(_sandbox.get("_hover") as CanvasItem).visible = false
	_world = _sandbox.get("world") as SimWorld
	if _world == null or _world.siege == null:
		return false
	var wall := _world.siege.fortress
	_art = CastleArt.of(wall)
	if _art == null:
		return false
	_select_run(wall)
	if _focus < 2 or _focus + 4 >= _modules.size():
		printerr("Too few modules around selected wall.")
		return false
	_camera_position = BattleSpace.project(wall.center(_modules[_focus]))
	var camera := _sandbox.get("_camera") as BattleCamera
	camera.zoom = Vector2.ONE * _zoom
	camera.center_on(_camera_position)
	_add_props(wall)
	print(
		"castle ",
		_art._shape_id,
		" story ",
		_story,
		" side ",
		_side,
		" zoom ",
		_zoom,
		" camera ",
		_camera_position,
		" tick ",
		_world.tick,
		" focus ",
		_modules[_focus].index
	)
	return true


func _select_run(wall: SiegeFortress) -> void:
	if _side == "east":
		_modules.assign(wall.segments)
	else:
		var run: int = {"north": SiegeRing.TOP, "west": SiegeRing.REAR, "south": SiegeRing.BOTTOM}[_side]
		for block in wall.ring.pieces:
			if wall.ring.run_of(block) == run:
				_modules.append(block)
	_focus = _modules.size() / 2
	if _side in ["east", "west"] and not _wall_only:
		for i in range(2, _modules.size() - 4):
			if _modules[i].gate:
				_focus = i
				break
	else:
		while _focus < _modules.size() - 4 and _modules[_focus].gate:
			_focus += 1
	var siege := _world.siege
	if siege.ring_turrets != null and _modules[_focus].gate:
		for row in siege.ring_turrets.plan:
			if not row.pennon and row.section == _modules[_focus].index:
				_turrets.append(siege.ring_turrets.towers[row.phase])


func _add_props(wall: SiegeFortress) -> void:
	var siege := _world.siege
	var flank := _modules[_focus + 3]
	var outside := wall.face(flank, 1, 10.0)
	var ladder := siege.add_machine(&"ladder", flank.index, outside)
	ladder.state = SiegeMachine.State.ACCESS
	var squad := _world.spawn_squad(&"archer", 0, wall.face(flank, 0, 70.0), Vector2.RIGHT, 3)
	var mounted := false
	for offset: int in [3, 4, -3, -4, 2, -2]:
		var chosen := _focus + offset
		if chosen < 0 or chosen >= _modules.size():
			continue
		var section := _modules[chosen]
		if section.gate:
			continue
		mounted = siege.mount(_world, squad, section)
		if not mounted:
			mounted = WallGarrison.mount_shared(_world, squad, section)
		if mounted:
			break
	_attacker_home = wall.face(_modules[_focus], 1, 95.0)
	_attacker = _world.spawn_squad(&"spearman", 1, _attacker_home, Vector2.LEFT, 5)
	var tower := siege.works.build_tower(wall.face(_modules[_focus + 4], 0, 155.0), &"arrow")
	print(
		"fixture props: ladder ",
		ladder.id,
		", mounted ",
		mounted,
		", attacker ",
		_attacker.id,
		", field tower ",
		tower != null
	)


func _set_stage() -> void:
	var block := _modules[_focus]
	for i in range(_focus - 2, _focus + 3):
		_modules[i].hp = _modules[i].max_hp
	for tower in _turrets:
		tower.hp = tower.max_hp(_world.siege.catalog)
	match STAGES[_stage]:
		"light":
			block.hp = block.max_hp * 3 / 4
		"heavy":
			block.hp = block.max_hp * 2 / 5
		"breach":
			block.hp = 0
		"mixed":
			block.hp = 0
			_modules[_focus - 1].hp = _modules[_focus - 1].max_hp * 3 / 4
			_modules[_focus + 1].hp = _modules[_focus + 1].max_hp / 2
			_modules[_focus + 2].hp = 0
			if _turrets.size() == 2:
				_turrets[0].hp = 0
				_turrets[1].hp = _turrets[1].max_hp(_world.siege.catalog)
	# Real ground sprites stand in the visible opening in the staged breach frames.
	if _attacker != null:
		var at := _world.siege.fortress.center(block) if block.hp == 0 else _attacker_home
		var delta := at - _attacker.anchor
		_attacker.anchor = at
		_attacker.prev_anchor = at
		for member in _attacker.members:
			member.pos += delta
			member.prev_pos = member.pos
	# The camera and simulation tick stay fixed. The real landscape key sees the changed HP.
	(_sandbox.get("_landscape") as CanvasItem).queue_redraw()


func _save() -> bool:
	if _validate_fixture:
		print("fixture only: ", STAGES[_stage], " HP ", _modules[_focus].hp, " tick ", _world.tick)
		return true
	var image := root.get_texture().get_image()
	if image == null or image.is_empty():
		printerr("No real rendered image; capture not accepted.")
		return false
	var path := _out.path_join("%s-%s.png" % [_side, STAGES[_stage]])
	if image.save_png(path) != OK:
		return false
	var section := _modules[_focus]
	print("saved ", path, " HP ", section.hp, "/", section.max_hp, " tick ", _world.tick)
	return true
