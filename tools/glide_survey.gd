extends SceneTree
## Dev: how the drawn soldiers follow the simulation (SoldierArt.glide) on a big open-field
## battle (docs/OPTIMIZATION.md, "Задержка ввода").
##   godot --headless -s res://tools/glide_survey.gd -- [--units=600] [--fps=60] [--no-native]
## lag: how far (px) a walking soldier is drawn behind his interpolated simulated place;
## shimmer: drawn back-and-forth steps (a frame's motion against the last one's, both over
## SHIMMER_STEP px) per soldier and second, the jostle of a crowd that the smoothing is there
## to hide; set off: frames until a soldier who sets off is drawn a pixel and a half along his
## first step.

const SHIMMER_STEP: float = 0.1

var _walk_lag := 0.0
var _walks := 0
var _shake := 0.0
var _shakes := 0
var _starts: Array[int] = []


func _initialize() -> void:
	var per_side := 600
	var fps := 60
	for arg: String in OS.get_cmdline_user_args():
		if arg == "--no-native":
			NativeBridge.enabled = false
		elif arg.begins_with("--units="):
			per_side = arg.trim_prefix("--units=").to_int()
		elif arg.begins_with("--fps="):
			var value := arg.trim_prefix("--fps=")
			fps = value.to_int() if value.is_valid_int() else 0
			if fps < 20 or fps > 240 or fps % SimWorld.TICK_RATE != 0:
				printerr(
					(
						"--fps must be an integer from 20 to 240 and a multiple of %d."
						% SimWorld.TICK_RATE
					)
				)
				quit(1)
				return
	var frames_per_tick := fps / SimWorld.TICK_RATE
	var delta := 1.0 / fps
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var shares := {&"pikeman": 30, &"swordsman": 30, &"arquebusier": 20, &"gendarme": 20}
	var army := {}
	for kind: StringName in shares:
		army[kind] = (
			per_side * DataConvert.to_int(shares[kind]) / 100 / db.get_unit(kind).squad_size
		)
	var world := BattleSetup.open_field(db, 1, army, army)
	var art := SoldierArt.new()
	root.add_child(art)
	var view := Rect2(-100000, -100000, 200000, 200000)
	var before: Dictionary[int, Vector2] = {}
	var older: Dictionary[int, Vector2] = {}
	var walking: Dictionary[int, bool] = {}
	var still: Dictionary[int, int] = {}  # soldier -> ticks stood still
	var setting_off: Dictionary[int, Array] = {}  # soldier -> [frame, drawn, heading]
	var frame := 0
	for i in SimWorld.TICK_RATE * 60:
		world.step()
		walking.clear()
		for unit in world.units:
			var step := unit.pos - unit.prev_pos
			var walks := unit.state == SimUnit.State.MOVING and step.length() > 0.5
			walking[unit.id] = walks
			if walks and still.get(unit.id, 0) >= SimWorld.TICK_RATE and art.drawn.has(unit.id):
				var screen := BattleSpace.project(step) - BattleSpace.project(Vector2.ZERO)
				setting_off[unit.id] = [frame, art.drawn[unit.id], screen.normalized()]
			still[unit.id] = 0 if step.length() > 0.5 else still.get(unit.id, 0) + 1
		for f in frames_per_tick:
			var alpha := float(f) / frames_per_tick
			if f == 0:
				art.render(world, alpha, view, delta)
			else:
				art.glide(alpha, delta)
			frame += 1
			_measure(world, art, alpha, walking, before, older)
			_starts_of(art, frame, setting_off, fps)
			older = before.duplicate()
			before = art.drawn.duplicate()
	_starts.sort()
	print(
		(
			(
				"%s (%d fps): walking lag %.2f px, shimmer %.3f a second, set off in %.1f frames"
				+ " (median %d, %d soldiers)"
			)
			% [
				"native" if art.is_native() else "GDScript",
				fps,
				_walk_lag / maxi(_walks, 1),
				_shake / maxi(_shakes, 1) * fps,
				_mean(_starts),
				_starts[_starts.size() / 2] if not _starts.is_empty() else -1,
				_starts.size()
			]
		)
	)
	art.free()
	quit()


func _measure(
	world: SimWorld,
	art: SoldierArt,
	alpha: float,
	walking: Dictionary[int, bool],
	before: Dictionary[int, Vector2],
	older: Dictionary[int, Vector2]
) -> void:
	for unit in world.units:
		if not art.drawn.has(unit.id):
			continue
		var drawn := art.drawn[unit.id]
		if walking.get(unit.id, false):
			var target := BattleSpace.project(unit.prev_pos.lerp(unit.pos, alpha), unit.z)
			_walk_lag += drawn.distance_to(target)
			_walks += 1
		if before.has(unit.id) and older.has(unit.id):
			var now := drawn - before[unit.id]
			var last := before[unit.id] - older[unit.id]
			var long := SHIMMER_STEP * SHIMMER_STEP
			if now.dot(last) < 0.0 and now.length_squared() > long and last.length_squared() > long:
				_shake += 1.0
			_shakes += 1


func _starts_of(art: SoldierArt, frame: int, setting_off: Dictionary[int, Array], fps: int) -> void:
	for id: int in setting_off.keys():
		var entry := setting_off[id]
		var from: Vector2 = entry[1]
		var heading: Vector2 = entry[2]
		if not art.drawn.has(id) or frame - DataConvert.to_int(entry[0]) > fps:
			setting_off.erase(id)
		elif (art.drawn[id] - from).dot(heading) >= 1.5:
			_starts.append(frame - DataConvert.to_int(entry[0]))
			setting_off.erase(id)


static func _mean(values: Array[int]) -> float:
	var total := 0
	for value in values:
		total += value
	return float(total) / maxi(values.size(), 1)
