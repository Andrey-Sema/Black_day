extends SceneTree
## Dev: frames of the countryside's and the field's life (CountryLife, FieldLife and its sky)
## for a pixel A/B of a change to how they are drawn. The same command on two versions must
## give the same PNGs: the scenes, clocks, clicks and camera spots are fixed, and the life is
## drawn only when this tool asks.
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-driver opengl3 \
##       --audio-driver Dummy --resolution 1280x720 -s res://tools/life_shot.gd -- --out=/tmp/life
## Writes <out>_<scene>_<shot>.png and prints a line per shot. Each drawing is shot where it
## was drawn and then moved, without a redraw, almost as far as the paced redraw lets the
## camera go before it draws again (RedrawPace): FieldLife.SEEN_MARGIN with everything shown,
## and CountryLife.SEEN_MARGIN with the field's life hidden. So a change that leaves out
## something it should still draw for the margin shows up too.

## Scene, house level and whether the village was plundered (blazing cottages).
const SCENES: Array[Array] = [
	["raven_keep", 2, 0], ["salt_road", 3, 1], ["white_mill", 1, 0], ["cinder_yard", 2, 1]
]
## Camera spots from the field's middle (projected px) and zoom.
const SPOTS: Array[Vector3] = [
	Vector3(0, 0, 1.0), Vector3(-900, -250, 1.0), Vector3(700, 300, 0.7), Vector3(-300, 500, 1.6)
]
## Battle clock (seconds) of each drawing, and which are at night.
const CLOCKS: Array[float] = [3.0, 47.35, 131.9]
const SIZE := Vector2(1280, 720)

var _out := "/tmp/life"
var _world := Node2D.new()
var _country := Countryside.new()
var _field := Rect2()
var _wall: SiegeFortress
var _jobs: Array[Dictionary] = []
var _job: int = 0
var _wait: int = 0
var _shots: int = 0


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	root.size = Vector2i(SIZE)
	root.add_child(_world)
	_world.add_child(_country)
	_country.villagers.visible = false  # they walk on real time
	_country.field_life.set_process(false)  # drawn only when asked
	for s in SCENES.size():
		for c in CLOCKS.size():
			for p in SPOTS.size():
				var night := c == 2 and s % 2 == 0
				_jobs.append({"scene": s, "clock": c, "spot": p, "night": night})


func _process(_delta: float) -> bool:
	if _job >= _jobs.size():
		print("life_shot: %d shots" % _shots)
		return true
	var job := _jobs[_job]
	var shifts := _shifts(job)
	if _wait == 0:
		_set_up(job)
	var step := _wait - 1  # a frame after each change the picture is on the root texture
	if step >= 0 and step % 2 == 1:
		var index := step / 2
		var image := root.get_texture().get_image()
		var name := "%s_%s_%d_%d_%d" % [_out, SCENES[job.scene][0], job.clock, job.spot, index]
		image.save_png(name + ".png")
		_shots += 1
		if index + 1 >= shifts.size():
			_job += 1
			_wait = 0
			return false
	if step >= 0 and step % 2 == 0:
		var shift: Vector3 = shifts[step / 2]
		_place(job, Vector2(shift.x, shift.y))
		_country.field_life.visible = shift.z == 0.0
	_wait += 1
	return false


## Where the drawing is shot from: in place, then moved by almost the margin each way (z 1:
## the field's life hidden, for the countryside's wider margin).
func _shifts(job: Dictionary) -> Array[Vector3]:
	var zoom: float = SPOTS[job.spot].z
	var field := FieldLife.SEEN_MARGIN * zoom * 0.95
	var country := CountryLife.SEEN_MARGIN * zoom * 0.95
	return [
		Vector3.ZERO,
		Vector3(field, 0, 0),
		Vector3(-field, 0, 0),
		Vector3(0, field, 0),
		Vector3(0, -field, 0),
		Vector3(country, 0, 1),
		Vector3(-country, 0, 1),
		Vector3(0, country, 1),
		Vector3(0, -country, 1),
	]


func _set_up(job: Dictionary) -> void:
	var scene: Array = SCENES[job.scene]
	var level: int = scene[1]
	var plundered: int = scene[2]
	var night: bool = job.night
	if _job == 0 or _jobs[_job - 1].scene != job.scene:
		var db := GameDB.load_default(SimWorld.TICK_RATE)
		var siege := SiegeBattle.new(db.siege, db.siege.march_field())
		_wall = siege.fortress
		_country.clear()
		_country.set_scene(
			_wall, "", str(scene[0]), Vector4.ZERO, Vector2.INF, Vector2i(level, plundered)
		)
		_field = _country.plan.field
	var plan := _country.plan
	var life := _country.life
	var field_life := _country.field_life
	var at: float = CLOCKS[job.clock]
	# The same clicks every time: the first herd and roost are startled a second before.
	life.take(plan)
	life.set_clock(at - 1.0, 0)
	if not plan.herds.is_empty():
		life.poke(Vector2(plan.herds[0].x, plan.herds[0].y) + Vector2(30, 10))
	if not plan.roosts.is_empty():
		life.poke(plan.roosts[0])
	life.set_clock(at, 0)
	field_life.clear()
	var scene_id := str(scene[0])
	field_life.take(
		_field,
		Countryside.castle_area(_wall, _field),
		CountryScene.named(scene_id).season,
		absi(hash(scene_id))
	)
	var flocks := field_life.flocks
	var troops := PackedVector2Array()
	var t := 0.0
	while t < at - 2.0:
		t = minf(t + 0.25, at - 2.0)
		field_life.watch(t, troops, false)
	for k in range(0, flocks.size(), 2):  # every other flock takes wing two seconds before
		field_life.poke(flocks[k].at)
	while t < at:
		t = minf(t + 0.25, at)
		field_life.watch(t, troops, night)


func _place(job: Dictionary, shift: Vector2) -> void:
	var spot: Vector3 = SPOTS[job.spot]
	var zoom := spot.z
	var centre := _field.get_center() + Vector2(spot.x, spot.y)
	_world.scale = Vector2(zoom, zoom)
	_world.position = SIZE * 0.5 - centre * zoom
	if shift == Vector2.ZERO:
		_country.life.queue_redraw()
		_country.field_life.queue_redraw()
		_country.field_life._sky.queue_redraw()
	else:
		_world.position += shift
