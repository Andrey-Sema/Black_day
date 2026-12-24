extends SceneTree
## Real GL battle renderer, deliberately staged HP fixture (not a simulated victory).
## godot --path . --rendering-driver opengl3 --resolution 1600x900 \
##   -s res://tools/art/castles/outer_damage_shot.gd -- \
##   --story=raven_keep --side=east --zoom=1.05 --out=/tmp/crown-east
## Repeat for east/west/north/south, --gate-number=2 and --wall-only, and zoom 0.65.
## Staged HP and the actual simulation sprites, not an automated combat victory.
## A disposable user directory is required: normal story deployment writes a test profile.

const STAGES: Array[String] = ["intact", "light", "heavy", "breach", "mixed", "repaired"]
var _validate_fixture := false
var _wall_only := false
var _gate_number := 1
var _module_choice := -1
var _module_place := -1
var _expected_castle := 0
var _mixed_adjacent := 0
var _mixed_stress := false
var _paired_ruins := false
var _double_breach := false
var _fixture_tick := -1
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
		elif arg.begins_with("--gate-number="):
			_gate_number = arg.trim_prefix("--gate-number=").to_int()
		elif arg.begins_with("--module="):
			_module_choice = arg.trim_prefix("--module=").to_int()
		elif arg.begins_with("--module-place="):
			_module_place = arg.trim_prefix("--module-place=").to_int()
		elif arg.begins_with("--expect-castle="):
			_expected_castle = arg.trim_prefix("--expect-castle=").to_int()
		elif arg == "--double-breach":
			_double_breach = true
		elif arg == "--mixed-stress":
			_mixed_stress = true
		elif arg == "--paired-ruins":
			_paired_ruins = true
		elif arg.begins_with("--mixed-adjacent="):
			_mixed_adjacent = arg.trim_prefix("--mixed-adjacent=").to_int()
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
	if (
		_side not in ["east", "west", "north", "south"]
		or _zoom <= 0.0
		or _gate_number < 1
		or _gate_number > 2
		or (_module_choice >= 0 and _module_place >= 0)
		or _mixed_adjacent not in [-1, 0, 1]
		or (_wall_only and _mixed_adjacent != 0)
		or (_mixed_stress and _mixed_adjacent != -1)
		or (_paired_ruins and (not _mixed_stress or _side not in ["east", "west"]))
		or (_double_breach and (not _wall_only or _side not in ["east", "west"]))
	):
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
	var campaign := _sandbox.get("_campaign") as Object
	var state := campaign.get("state") as Object if campaign != null else null
	var expected := _expected_castle if _expected_castle > 0 else _world.db.story.castle(_story)
	if (
		_art == null
		or _art._shape_id != expected
		or state == null
		or str(state.get("story_id")) != _story
	):
		printerr("Fixture did not load the requested story and castle ", _story, "/", expected)
		return false
	_fixture_tick = _world.tick
	_select_run(wall)
	if _focus < 2 or _focus + 4 >= _modules.size():
		printerr("Too few modules around selected wall.")
		return false
	if _double_breach and _modules[_focus - 1].gate:
		printerr("Double breach needs a preceding non-gate module.")
		return false
	if _mixed_adjacent != 0:
		if (
			_turrets.size() != 2
			or _modules[_focus + _mixed_adjacent].gate
			or (_mixed_stress and _modules[_focus - 2].gate)
		):
			printerr("Mixed-adjacent requires a paired gate beside a non-gate module.")
			return false
	_camera_position = BattleSpace.project(_ground_rect(wall, _modules[_focus]).get_center())
	var camera := _sandbox.get("_camera") as BattleCamera
	camera.zoom = Vector2.ONE * _zoom
	camera.center_on(_camera_position)
	_camera_position = camera.position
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
		_modules[_focus].index,
		" place ",
		CastleArt.place(wall, _modules[_focus]),
		" seed ",
		_world.rng_seed,
		" mixed-adjacent ",
		_mixed_adjacent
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
	if _module_choice >= 0 or _module_place >= 0:
		_focus = -1
		for i in _modules.size():
			var choice := _modules[i]
			if choice.index == _module_choice or CastleArt.place(wall, choice) == _module_place:
				_focus = i
				break
		if _focus < 0 or (_wall_only and _modules[_focus].gate):
			_focus = -1
			return
	elif _side in ["east", "west"] and not _wall_only:
		var count := 0
		_focus = -1
		for i in range(2, _modules.size() - 4):
			if _modules[i].gate:
				count += 1
				if count == _gate_number:
					_focus = i
					break
		if _focus < 0:
			return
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
	var focus := _modules[_focus]
	var normal := wall.outward(focus)
	_attacker_home = wall.face(focus, 1, 95.0)
	# Small enough to display separate bodies across even the narrowest genuine pass.
	_attacker = _world.spawn_squad(&"spearman", 1, _attacker_home, -normal, 3)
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
			if _double_breach:
				_modules[_focus - 1].hp = 0
		"mixed":
			block.hp = 0
			_modules[_focus - 1].hp = _modules[_focus - 1].max_hp * 3 / 4
			_modules[_focus + 1].hp = _modules[_focus + 1].max_hp / 2
			_modules[_focus + 2].hp = 0
			if _turrets.size() == 2:
				_turrets[0].hp = 0
				_turrets[1].hp = _turrets[1].max_hp(_world.siege.catalog)
			if _mixed_adjacent != 0:
				block.hp = block.max_hp * 2 / 5
				_modules[_focus + _mixed_adjacent].hp = 0
				_turrets[1].hp = _turrets[1].max_hp(_world.siege.catalog) * 2 / 5
				if _mixed_stress:
					for step: int in [1, 2]:
						_modules[_focus + step].hp = _modules[_focus + step].max_hp
					_modules[_focus - 2].hp = 0
					_turrets[0].hp = _turrets[0].max_hp(_world.siege.catalog) * 2 / 5
	if _paired_ruins and STAGES[_stage] in ["breach", "mixed"]:
		# Adjacent W/E double rupture, retaining whole gate masonry.
		block.hp = block.max_hp
		_modules[_focus - 2].hp = 0
		_modules[_focus - 1].hp = 0
		if STAGES[_stage] == "mixed":
			for tower in _turrets:
				tower.hp = 0
	# Make the actual squad's bodies cross the genuine open ground rectangle. Do not
	# merely move the squad anchor: the paused renderer may still hold last tick's rows.
	_place_attacker(_attacker_block())
	var soldiers := _sandbox.get("_soldiers") as SoldierArt
	soldiers.reset()
	soldiers.prepare(_world)
	var camera := _sandbox.get("_camera") as BattleCamera
	soldiers.render(_world, 1.0, camera.visible_area())
	# The camera and simulation tick stay fixed. The real landscape key sees the changed HP.
	(_sandbox.get("_landscape") as CanvasItem).queue_redraw()


func _attacker_block() -> SiegeSegment:
	var stage := STAGES[_stage]
	var beside := stage == "mixed" or (_paired_ruins and stage == "breach")
	return _modules[_focus + (_mixed_adjacent if beside else 0)]


func _ground_rect(wall: SiegeFortress, block: SiegeSegment) -> Rect2:
	if wall.ring != null and block.index >= wall.segments.size():
		return wall.ring.rect(block)
	return Rect2(
		wall.x - wall.half_width, block.band.x, wall.half_width * 2.0, block.band.y - block.band.x
	)


func _place_attacker(block: SiegeSegment) -> void:
	var wall := _world.siege.fortress
	var normal := wall.outward(block)
	var tangent := normal.orthogonal()
	var area := _ground_rect(wall, block)
	var radius := 0.0
	for member in _attacker.members:
		radius = maxf(radius, member.def.radius)
	var safe := area.grow(-radius - 1.0)
	var centre := _attacker_home
	var count := _attacker.members.size()
	var spread := radius * 2.25
	if CastleArt.ruined(block):
		centre = safe.get_center()
		if STAGES[_stage] == "mixed":
			centre -= normal * safe.size.dot(normal.abs()) * 0.18
		spread = minf(spread, safe.size.dot(tangent.abs()) / maxf(1.0, count - 1.0))
	_attacker.anchor = centre
	_attacker.prev_anchor = centre
	_attacker.facing = -normal
	_attacker.refresh_formation()
	for i in count:
		var member := _attacker.members[i]
		var at := centre + tangent * (i - (count - 1.0) * 0.5) * spread
		member.pos = at
		member.prev_pos = at
		member.velocity = Vector2.ZERO
		member.z = 0.0
		member.soldier_dirty = true
		_world.grid.move(member)


## A technical fixture run proves the paused game's renderer actually regrouped at
## these positions. A correct model/anchor alone would not prove visibility on screen.
func _validate_attackers_visible() -> bool:
	if _attacker == null or _world.tick != _fixture_tick:
		printerr("Staged fixture lost the squad or advanced the real simulation tick.")
		return false
	var wall := _world.siege.fortress
	var block := _attacker_block()
	var area := _ground_rect(wall, block)
	var soldiers := _sandbox.get("_soldiers") as SoldierArt
	for member in _attacker.members:
		var foot: Vector2 = soldiers.drawn.get(member.id, Vector2.INF)
		if not member.is_alive() or not foot.is_finite():
			printerr("Actor ", member.id, " was not drawn in ", STAGES[_stage])
			return false
		if foot.distance_to(BattleSpace.project(member.pos)) > 1.5 or member.z != 0.0:
			printerr("Actor ", member.id, " retained stale rendered position in ", STAGES[_stage])
			return false
		if CastleArt.ruined(block):
			var safe := area.grow(-member.def.radius)
			var along := member.pos.y if wall.outward(block).x != 0 else member.pos.x
			if (
				not safe.has_point(member.pos)
				or not wall.passage_contains(block, along, member.def.radius)
			):
				printerr("Actor ", member.id, " did not enter the actual open module.")
				return false
		elif area.has_point(member.pos):
			printerr("Actor entered solid masonry in the fixture.")
			return false
	return true


func _validate_capture_state() -> bool:
	var camera := _sandbox.get("_camera") as BattleCamera
	if not (
		camera.position.is_equal_approx(_camera_position)
		and camera.zoom.is_equal_approx(Vector2.ONE * _zoom)
	):
		printerr("Camera moved during capture. Park the pointer away from the viewport edges.")
		return false
	if _double_breach and STAGES[_stage] == "breach":
		if CastleArt.sheet_of(_world.siege.fortress, _attacker_block()) != CastleArt.ALL:
			printerr("Double breach fixture did not select ALL source.")
			return false
		print("double breach ALL source, module ", _attacker_block().index)
	if _paired_ruins and STAGES[_stage] in ["breach", "mixed"]:
		return _validate_paired_ruins()
	if _mixed_adjacent != 0 and STAGES[_stage] == "mixed":
		var gate := _modules[_focus]
		var wall := _world.siege.fortress
		var prefix := "rear" if _side == "west" else "front"
		var key := "%s%d" % [prefix, CastleArt.place(wall, gate)]
		var slot := CastleArt._gate_damage(_world.siege, key)
		var slot_ok := slot == 10 if _mixed_stress else slot in [11, 14]
		if (
			not slot_ok
			or (_mixed_stress and CastleArt.sheet_of(wall, _attacker_block()) != CastleArt.ALL)
			or not _attacker_block().passable()
			or gate.hp <= 0
			or gate.hp > gate.max_hp - gate.hp
		):
			printerr("Fixture must render a heavy gate, two damaged towers and its open neighbour.")
			return false
		print("mixed pair slot ", slot, " adjacent breach module ", _attacker_block().index)
	return true


func _validate_paired_ruins() -> bool:
	var gate := _modules[_focus]
	var wall := _world.siege.fortress
	var prefix := "rear" if _side == "west" else "front"
	var key := "%s%d" % [prefix, CastleArt.place(wall, gate)]
	var slot := CastleArt._gate_damage(_world.siege, key)
	var expected := 0 if STAGES[_stage] == "breach" else 15
	for tower in _turrets:
		var wanted := 0 if expected == 15 else tower.max_hp(_world.siege.catalog)
		if tower.hp != wanted:
			printerr("Wrong paired tower HP in proof stage.")
			return false
	if (
		slot != expected
		or gate.hp != gate.max_hp
		or _modules[_focus - 2].hp != 0
		or _modules[_focus - 1].hp != 0
		or _attacker_block() != _modules[_focus - 1]
		or not _attacker_block().passable()
		or CastleArt.sheet_of(wall, _attacker_block()) != CastleArt.ALL
		or _modules[_focus + 1].hp != _modules[_focus + 1].max_hp
		or _modules[_focus + 2].hp != _modules[_focus + 2].max_hp
	):
		printerr(
			"Paired ruins proof requires whole gate, paired slot ",
			expected,
			" and open preceding pair."
		)
		return false
	print(
		"paired ruins proof: ",
		STAGES[_stage],
		" slot ",
		slot,
		" whole gate; adjacent double ",
		_attacker_block().index
	)
	return true


func _save() -> bool:
	if not _validate_capture_state():
		return false
	if not _validate_attackers_visible():
		return false
	if _validate_fixture:
		print(
			"fixture only: ",
			STAGES[_stage],
			" HP ",
			_modules[_focus].hp,
			" tick ",
			_world.tick,
			" model/rendered actors ",
			_attacker.members.size(),
			"/",
			_attacker.members.size()
		)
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
