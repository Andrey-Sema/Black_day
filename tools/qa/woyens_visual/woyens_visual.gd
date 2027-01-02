# gdlint: disable=max-returns
extends Node
## Controlled, disposable stage visual test of the actual authored SECOND siege.
## The ordinary BattleSandbox and native owner are the only renderer/simulator.
## No fake FIRST victory, no profile signing, no authored row/roster edit.
## Logic-only writes metadata, never PNGs. Real GL is required for image capture.

const MISSION := "woyens_second_siege"
const DAY := 3
const SIDES: Array[int] = [0, 1, 3]
const NAMES := {0: "east", 1: "north", 3: "south"}
const INWARD := {0: Vector2.LEFT, 1: Vector2.DOWN, 3: Vector2.UP}
const OFFSETS: Array[int] = [0, 40, 100]
const ZOOMS: Array[float] = [0.65, 1.05]
const WINDOW_SIZE := Vector2i(1920, 1080)
const Defense = preload("res://tools/act1_defense_bot.gd")
const HeroScreen = preload("res://tools/act1_hero_screen.gd")

var _battle: BattleSession
var _out := ""
var _logic_only := false
var _hud := false
var _lead := 300 * SimWorld.TICK_RATE
var _targets: Dictionary[int, int] = {}
var _groups: Dictionary[int, Dictionary] = {}
var _records: Array[Dictionary] = []
var _problem := ""
var _bot: Defense
var _day_bot: Defense.CampaignDay
var _input_sha := ""
var _catalog_sha := ""
var _native_sha := ""
var _fixture_details: Dictionary = {}
var _last_step := -1


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg == "--logic-only":
			_logic_only = true
		elif arg == "--hud":
			_hud = true
		elif arg.begins_with("--lead="):
			_lead = arg.trim_prefix("--lead=").to_int() * SimWorld.TICK_RATE
	if _out.is_empty() or _lead < 0:
		_fail("required --out and nonnegative --lead")
		return
	if DisplayServer.get_name() == "headless" and not _logic_only:
		_fail("real renderer unavailable; no images produced (use --logic-only for metrics)")
		return
	if DirAccess.make_dir_recursive_absolute(_out) != OK:
		_fail("cannot open output directory")
		return
	var scene := load("res://scenes/sandbox/battle_sandbox.tscn") as PackedScene
	_battle = scene.instantiate() as BattleSession
	_battle._hud.menu.allow_quit = false
	add_child(_battle)
	_battle.ticker.paused = true
	_battle.set_process(false)
	if not _logic_only:
		var window := get_window()
		window.mode = Window.MODE_WINDOWED
		window.borderless = true
		window.position = Vector2i.ZERO
		window.size = WINDOW_SIZE
		await get_tree().process_frame
	_battle.runner.join()
	var state := _fixture(_battle.db)
	if state == null:
		_fail("authored SECOND fixture cannot legally open")
		return
	_catalog_sha = FileAccess.get_sha256("res://data/prologue.json")
	var os := OS.get_name()
	var native_path := (
		"res://bin/libblackday.windows.template_debug.x86_64.dll"
		if os == "Windows"
		else "res://bin/libblackday.linux.template_debug.x86_64.so"
	)
	if not OS.is_debug_build():
		native_path = native_path.replace("template_debug", "template_release")
	_native_sha = FileAccess.get_sha256(native_path)
	_input_sha = CampaignCodec.encode(state).sha256_text()
	_battle.scenario = 0
	_battle._campaign.state = state
	_battle._story.open = false
	_battle._hud.menu.hide()
	_battle.require_native = true
	_battle.experimental_defense = true
	_battle._hud.options.native_battles = true
	_battle.call("_open_scenario")
	_battle.runner.join()
	_battle._hud.visible = _hud
	_battle.ticker.paused = true
	_battle.runner.drop_backlog()
	if (
		_battle.runner.live == null
		or _battle.world.cpp_owner == null
		or _battle.world.siege == null
		or _battle.world.siege.scripted == null
	):
		_fail("actual sandbox's native owner did not admit: " + SiegeRefusal.text())
		return
	var script := _battle.world.siege.scripted
	if (script.get("exact_plan") as Dictionary).is_empty():
		_fail("actual authored row is not the exact written plan")
		return
	if not _select_rows(script):
		_fail("no mass infantry rows for all three sides")
		return
	_bot = Defense.new(_battle.replay)
	_bot.hero_screen = HeroScreen.new()
	_day_bot = Defense.CampaignDay.new(_battle.replay)
	_log("SOURCE", _manifest())
	if not await _sample_battle():
		_fail(_problem)
		return
	_finish(0)


## No profile predecessor is constructed or signed. Use the authored geometry,
## ordinary default army and public quiet-day dawns to reach the SECOND D3
## stage. A full signed gameplay route is a separate test.
func _fixture(db: GameDB) -> CampaignState:
	if not db.is_valid() or not db.story.nodes.has(MISSION):
		return null
	var node: Dictionary = db.story.nodes[MISSION]
	var state := CampaignState.start(
		db,
		DataConvert.to_int(node["seed"]),
		DataConvert.to_int(node["difficulty"]),
		DataConvert.to_int(node["oaths"])
	)
	state.story_id = MISSION
	state.duration = DataConvert.to_int(node["days"])
	StoryAssault.bind_state(state, db)
	state.fort["west_field"] = true
	state.fort[CampaignFort.WEST_MARCH] = true
	state.fort[CampaignFort.CASTLE] = db.story.castle(MISSION)
	CampaignFort.refit(state, db)
	SceneCalendar.bind(state, db.story)
	ChallengeLevel.choose(state, -1)
	Doctrine.grant(state, db)
	var flow := CampaignFlow.new()
	flow.db = db
	flow.state = state
	var initial: int = state.roster.size()
	while state.day < DAY:
		if not SceneCalendar.quiet(state) or not flow._advance(null):
			return null
	if state.day != DAY or SceneCalendar.quiet(state) or not state.audit().is_empty():
		return null
	_fixture_details = {
		"kind": "isolated authored visual stage, not signed FIRST progression",
		"initial_roster": initial,
		"day3_roster": state.roster.size(),
		"gold": state.gold,
		"fit": state.fit_count(),
		"challenge": state.challenge,
		"quiet_dawns": DAY - 1,
		"player_orders": "ordinary DefenseBot decisions only, no evacuation orders",
		"prep_audit": Array(state.audit()),
	}
	if not CampaignBattle.begin(state, false):
		return null
	return state


func _select_rows(script: ScriptedBattle) -> bool:
	for i: int in script.marches.size():
		var row: Array = script.marches[i]
		var side := DataConvert.to_int(row[1])
		var count := DataConvert.to_int(row[3])
		var kind := StringName(str(row[2]))
		if side not in SIDES or _targets.has(side) or DataConvert.to_int(row[0]) < _lead:
			continue
		if kind in ScriptedBattle.ENGINES or count < 14:
			continue
		var def := _battle.db.get_unit(kind)
		if def.has_tag(&"cavalry") or def.flyer:
			continue
		_targets[side] = i
	return _targets.size() == SIDES.size()


func _sample_battle() -> bool:
	var world := _battle.world
	var script := world.siege.scripted
	var before := script.get("plan_deployed") as PackedInt64Array
	var due := _lead
	while _records.size() < SIDES.size() * OFFSETS.size() * ZOOMS.size():
		if world.cpp_failed or not _battle.runner.live.stopped.is_empty():
			_problem = "native stops at %d: %s" % [world.tick, _battle.runner.live.stopped]
			return false
		if world.get_winner() != SimWorld.NO_WINNER or world.tick >= world.siege.assault_end:
			_problem = "terminal before all requested detachment frames at t%d" % world.tick
			return false
		# Real player bot orders, no fabricated survivability, no troop edits.
		if world.tick % 20 == 0:
			_bot.act(_battle.runner)
			_bot.campaign_pulse(_battle.runner, _day_bot)
			_bot.focus(_battle.runner)
		var start_id := 0
		for existing: SimSquad in world.squads:
			start_id = maxi(start_id, existing.id)
		start_id += 1
		var advance := 20 if world.tick + 20 < due else 5
		_battle.runner.start(advance)
		_battle.runner.join()
		if world.cpp_ticks != world.tick or world.tick <= _last_step:
			_problem = "lost native tick authority at t%d" % world.tick
			return false
		_last_step = world.tick
		if world.get_winner() != SimWorld.NO_WINNER:
			_problem = "terminal before all requested detachment frames at t%d" % world.tick
			return false
		var deployed := script.get("plan_deployed") as PackedInt64Array
		if deployed.size() != script.marches.size():
			_problem = "invalid live deployment ledger"
			return false
		if not _observe_births(world, script, before, deployed, start_id):
			return false
		before = deployed.duplicate()
		# Only the ordinary sandbox drains events, builds the landscape/soldier
		# scene and captures its native snapshot. The interpolation is placed
		# at the authored tick endpoint, never advancing the actual simulation.
		_endpoint_frame()
		for side: int in SIDES:
			if not _groups.has(side):
				continue
			var group: Dictionary = _groups[side]
			var elapsed := world.tick - DataConvert.to_int(group["birth"])
			if elapsed in OFFSETS and elapsed not in group["captured"]:
				if not await _capture(side, group, elapsed):
					return false
				(group["captured"] as Array).append(elapsed)
			if elapsed > OFFSETS[-1] and (group["captured"] as Array).size() != OFFSETS.size():
				_problem = "missed requested tick endpoint on %s" % str(NAMES[side])
				return false
		if world.tick % 400 == 0:
			_log(
				"PROGRESS",
				{
					"tick": world.tick,
					"paid": script.get("plan_paid"),
					"known_actors": world.units.size(),
					"keep": world.siege.keep.hp,
					"frames": _records.size()
				}
			)
	return true


func _observe_births(
	world: SimWorld,
	script: ScriptedBattle,
	before: PackedInt64Array,
	after: PackedInt64Array,
	start_id: int
) -> bool:
	for side: int in _targets:
		if _groups.has(side):
			continue
		var ix := _targets[side]
		var landed := after[ix] - before[ix]
		if landed <= 0:
			continue
		var kind := StringName(str(script.marches[ix][2]))
		var ids := PackedInt32Array()
		for squad: SimSquad in world.squads:
			if squad.id >= start_id and squad.team == 1 and squad.def.id == kind:
				if _side(world, squad.anchor) == side:
					ids.append(squad.id)
		if ids.size() != landed:
			_problem = (
				"native row identity mismatch %s row%d: %d landed, %d recognized"
				% [str(NAMES[side]), ix, landed, ids.size()]
			)
			return false
		_groups[side] = {
			"row": ix,
			"kind": str(kind),
			"birth": world.tick,
			"ids": ids,
			"landed": landed,
			"due": script.marches[ix][0],
			"planned": script.marches[ix][3],
			"captured": [],
			"start": _center(world, ids)
		}
		_log("BIRTH", _groups[side])
	return true


func _side(world: SimWorld, point: Vector2) -> int:
	var fort := world.siege.fortress
	if point.x > fort.x + 500.0:
		return 0
	if point.y < fort.yard.position.y - 300.0:
		return 1
	if point.y > fort.yard.end.y + 300.0:
		return 3
	return -1


func _center(world: SimWorld, ids: PackedInt32Array) -> Vector2:
	var center := Vector2.ZERO
	var count := 0
	for id: int in ids:
		var squad := world.get_squad(id)
		if squad != null and squad.is_alive():
			center += squad.anchor
			count += 1
	return center / maxf(count, 1.0)


func _endpoint_frame() -> void:
	_battle.ticker.paused = true
	_battle.ticker._accumulator = _battle.ticker.get_tick_duration()
	_battle.call("_process", 0.0)


func _geometry(world: SimWorld, side: int, group: Dictionary) -> Dictionary:
	var ids := group["ids"] as PackedInt32Array
	var inward: Vector2 = INWARD[side]
	var across := inward.orthogonal()
	var low := INF
	var high := -INF
	var projected_low := Vector2.INF
	var projected_high := -Vector2.INF
	var body_clearance := INF
	var facing := 0.0
	var live: Array[SimSquad] = []
	var men := 0
	for id: int in ids:
		var squad := world.get_squad(id)
		if squad == null or not squad.is_alive():
			continue
		live.append(squad)
		facing += squad.facing.dot(inward)
		for unit: SimUnit in squad.members:
			if unit.hp <= 0:
				continue
			men += 1
			var lateral := unit.pos.dot(across)
			low = minf(low, lateral - unit.def.radius)
			high = maxf(high, lateral + unit.def.radius)
			var point := BattleSpace.project(unit.pos, unit.z)
			projected_low = projected_low.min(point)
			projected_high = projected_high.max(point)
	for i: int in live.size():
		for j: int in range(i + 1, live.size()):
			for a: SimUnit in live[i].members:
				for b: SimUnit in live[j].members:
					if a.hp > 0 and b.hp > 0:
						body_clearance = minf(
							body_clearance, a.pos.distance_to(b.pos) - a.def.radius - b.def.radius
						)
	var center := _center(world, ids)
	var start: Vector2 = group["start"]
	return {
		"living_squads": live.size(),
		"living_men": men,
		"frontage": high - low if men else 0.0,
		"minimum_body_clearance": body_clearance if is_finite(body_clearance) else null,
		"mean_inward_facing": facing / maxf(live.size(), 1.0),
		"inward_progress": (center - start).dot(inward),
		"lateral_drift": (center - start).dot(across),
		"center": center,
		"bbox": Rect2(projected_low, projected_high - projected_low) if men else Rect2(),
	}


func _capture(side: int, group: Dictionary, elapsed: int) -> bool:
	var world := _battle.world
	var geometry := _geometry(world, side, group)
	if DataConvert.to_int(geometry["living_men"]) <= 0:
		_problem = "tracked detachment is gone before %s +%d" % [str(NAMES[side]), elapsed]
		return false
	var bbox: Rect2 = geometry["bbox"]
	for zoom: float in ZOOMS:
		_battle._camera.zoom = Vector2.ONE * zoom
		_battle._camera.center_on(bbox.get_center())
		_endpoint_frame()
		var row := _frame_record(world, side, group, elapsed, zoom, geometry)
		if (
			DataConvert.to_int(row["visible_feet"]) != DataConvert.to_int(geometry["living_men"])
			or DataConvert.to_int(row["drawn_feet"]) != DataConvert.to_int(geometry["living_men"])
			or DataConvert.to_float(row["drawn_endpoint_delta"]) > 0.1
		):
			_problem = "camera/renderer does not draw tracked detachment on " + str(NAMES[side])
			return false
		if not _logic_only:
			# The caller sets --rendering-driver and resolution explicitly.
			await RenderingServer.frame_post_draw
			var image := get_viewport().get_texture().get_image()
			if image == null or image.is_empty() or image.get_size() != WINDOW_SIZE:
				_problem = "actual renderer returned no image or unexpectedly sized image"
				return false
			var name := str(row["file"])
			var path := _out.path_join(name)
			if image.save_png(path) != OK:
				_problem = "PNG write failed " + name
				return false
			row["image_size"] = [image.get_width(), image.get_height()]
			row["sha256"] = FileAccess.get_sha256(path)
			var colors: Dictionary[Color, bool] = {}
			for x: int in range(0, image.get_width(), 40):
				for y: int in range(0, image.get_height(), 40):
					colors[image.get_pixel(x, y)] = true
			row["sample_colors"] = colors.size()
			if colors.size() < 32:
				_problem = "unexpectedly flat actual scene in " + name
				return false
		_records.append(row)
		_log("FRAME", row)
	return true


func _frame_record(
	world: SimWorld, side: int, group: Dictionary, elapsed: int, zoom: float, geometry: Dictionary
) -> Dictionary:
	var ids := group["ids"] as PackedInt32Array
	var drawn := 0
	var visible := 0
	var max_delta := 0.0
	var view := _battle._camera.visible_area()
	for id: int in ids:
		var squad := world.get_squad(id)
		if squad == null:
			continue
		for unit: SimUnit in squad.members:
			if unit.hp <= 0:
				continue
			var foot := BattleSpace.project(unit.pos, unit.z)
			visible += int(view.has_point(foot))
			if _battle._soldiers.drawn.has(unit.id):
				drawn += 1
				max_delta = maxf(max_delta, _battle._soldiers.drawn[unit.id].distance_to(foot))
	var row := geometry.duplicate()
	(
		row
		. merge(
			{
				"file":
				(
					"%s_t%05d_plus%03d_z%03d.png"
					% [str(NAMES[side]), world.tick, elapsed, roundi(zoom * 100.0)]
				),
				"side": str(NAMES[side]),
				"tick": world.tick,
				"native_ticks": world.cpp_ticks,
				"offset": elapsed,
				"zoom": zoom,
				"row": group["row"],
				"kind": group["kind"],
				"ids": ids,
				"actual_landed": group["landed"],
				"planned_row": group["planned"],
				"due": group["due"],
				"actual_birth": group["birth"],
				"visible_feet": visible,
				"drawn_feet": drawn,
				"drawn_endpoint_delta": max_delta,
				"view": view,
				"camera": _battle._camera.position,
				"image_size": [],
				"sha256": "",
				"logic_only": _logic_only,
				"sample_colors": 0,
			}
		)
	)
	return row


func _manifest() -> Dictionary:
	return {
		"mission": MISSION,
		"day": DAY,
		"fixture": _fixture_details,
		"state_input_digest": _input_sha,
		"prologue_digest": _catalog_sha,
		"native_digest": _native_sha,
		"abi": SiegeSession.VERSION,
		"logic_only": _logic_only,
		"capture": "BattleSandbox exact tick endpoint",
		"render": DisplayServer.get_name(),
		"driver": RenderingServer.get_current_rendering_driver_name(),
		"method": RenderingServer.get_current_rendering_method(),
		"engine": Engine.get_version_info(),
		"gpu": RenderingServer.get_video_adapter_name(),
		"lead": _lead,
		"targets": _targets,
		"expected": SIDES.size() * OFFSETS.size() * ZOOMS.size(),
		"expected_image_size": [WINDOW_SIZE.x, WINDOW_SIZE.y],
		"records": _records,
		"problem": _problem,
	}


func _log(stage: String, row: Dictionary) -> void:
	print("WOYENS_VISUAL ", stage, " ", JSON.stringify(row))


func _fail(message: String) -> void:
	_problem = message
	_log("FAILED", {"problem": message, "records": _records.size()})
	_finish(1)


func _finish(code: int) -> void:
	if not _out.is_empty():
		var file := FileAccess.open(_out.path_join("capture.json"), FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(_manifest(), "\t"))
		if code == 0:
			print("WOYENS_VISUAL DONE records=", _records.size(), " logic=", _logic_only)
	get_tree().quit(code)
