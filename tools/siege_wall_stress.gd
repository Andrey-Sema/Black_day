extends SceneTree
## Bounded wall-walk and collapse probes on every authored castle. Not a play balance run.
## godot --headless -s res://tools/siege_wall_stress.gd

const MODES: Array[String] = ["walk", "collapse_source", "collapse_destination"]
var db: GameDB
var _count := 0
var _failed := 0
var _unavailable := 0
var _per_mode: Dictionary[String, int] = {}


func _initialize() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	for act in range(1, 10):
		var state := CampaignState.start(db, 311, 1, 0)
		state.fort["west_field"] = true
		state.fort[CampaignFort.WEST_MARCH] = true
		state.fort[CampaignFort.CASTLE] = act
		CampaignFort.refit(state, db)
		var sample := _world(state.fort)
		var runs := _runs(sample.siege.fortress)
		for run_id in runs.size():
			var run: Array = runs[run_id]
			for direction: int in [-1, 1]:
				for soldiers: int in [4, 5, 8]:
					var picked := _pick(run, direction, soldiers)
					if picked.x < 0:
						_unavailable += MODES.size()
						continue
					for mode in MODES:
						_trial(state.fort, act, run_id, picked, soldiers, mode)
	print(
		"WALL_STRESS_SUMMARY ",
		(
			JSON
			. stringify(
				{
					"tested": _count,
					"failed": _failed,
					"unavailable": _unavailable,
					"per_mode": _per_mode,
				}
			)
		)
	)
	quit(int(_failed > 0))


func _world(fort: Dictionary) -> SimWorld:
	var field := CampaignFort.field_for(db, fort)
	var world := SimWorld.new(db, 311, field)
	world.siege = SiegeBattle.new(db.siege, field)
	CampaignFort.restore(world.siege, fort)
	return world


static func _runs(wall: SiegeFortress) -> Array:
	var result: Array = [wall.segments, [], [], []]
	for piece in wall.ring.pieces:
		var target: Array = result[wall.ring.run_of(piece) + 1]
		target.append(piece)
	return result


## Prefer the legal corridor closest to a corner.
static func _pick(run: Array, direction: int, soldiers: int) -> Vector2i:
	var modules := ceili(soldiers / float(WallPlaces.MODULE_POSITIONS))
	var best := Vector2i(-1, -1)
	var score := INF
	for i in run.size():
		var goal := i + direction
		if mini(i, goal) < 0 or maxi(i, goal) + modules > run.size():
			continue
		var acceptable := true
		for step in range(mini(i, goal), maxi(i, goal) + modules):
			if not WallPlaces.eligible(run[step] as SiegeSegment):
				acceptable = false
		if not acceptable:
			continue
		var first: SiegeSegment = run[i]
		var last: SiegeSegment = run[goal]
		var rank := mini(i, run.size() - i - modules)
		if rank < score:
			score = rank
			best = Vector2i(first.index, last.index)
	return best


func _trial(
	fort: Dictionary, act: int, run_id: int, path: Vector2i, soldiers: int, mode: String
) -> void:
	var world := _world(fort)
	var siege := world.siege
	var wall := siege.fortress
	var source := wall.segment(path.x)
	var goal := wall.segment(path.y)
	var squad := world.spawn_squad(
		&"archer", 0, wall.courtyard_bounds().get_center(), Vector2.RIGHT, soldiers
	)
	var modules := PackedInt32Array([source.index])
	if soldiers > WallPlaces.MODULE_POSITIONS:
		modules.append(source.index + 1)
	if (
		not siege.mount(world, squad, source, 0, modules)
		or not WallPlaces.begin_walk(world, squad, goal)
	):
		_unavailable += 1
		return
	_count += 1
	_per_mode[mode] = _per_mode.get(mode, 0) + 1
	var flaws: PackedStringArray = []
	if mode == "walk":
		for i in 640:
			if WallPlaces.advance_walk(world, squad):
				break
		if squad.wall_section != path.y or not squad.wall_walk_path.is_empty():
			flaws.append("did not finish wall walk")
	else:
		for i in 5:
			WallPlaces.advance_walk(world, squad)
		var break_at := source
		if mode == "collapse_destination":
			break_at = wall.segment(maxi(path.x, path.y) + modules.size() - 1)
			if break_at.index in modules:
				break_at = wall.segment(mini(path.x, path.y))
		siege.damage_wall(world, break_at, break_at.hp)
		if not squad.wall_walk_path.is_empty():
			flaws.append("retained a destroyed walking corridor")
		if squad.wall_section < 0:
			for unit in squad.members:
				if not wall.courtyard_bounds().has_point(unit.pos):
					flaws.append("defender landed outside courtyard")
	flaws.append_array(world.validate())
	if not flaws.is_empty():
		_failed += 1
		print(
			"WALL_STRESS_FAILURE ",
			(
				JSON
				. stringify(
					{
						"act": act,
						"run": run_id,
						"source": path.x,
						"goal": path.y,
						"soldiers": soldiers,
						"mode": mode,
						"flaws": flaws,
					}
				)
			)
		)
