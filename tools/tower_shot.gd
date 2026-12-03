extends SceneTree
## Dev: screenshot of towers packed along the wall at the smallest allowed spacing
## (SiegeBattle.TOWER_SPACING), to check that neighbours do not run into each other.
##   xvfb-run -a godot --path . --rendering-driver opengl3 -s tools/tower_shot.gd -- \
##       --out=/tmp/towers --zoom=1.0
## Saves <out>_<zoom>.png.

const KINDS: Array[StringName] = [
	&"arrow", &"cannon", &"ballista", &"flame", &"frost", &"arcane", &"mortar"
]

var _out := "/tmp/towers"
var _zoom := 1.0
var _frames := 0
var _sandbox: Node2D


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg.begins_with("--zoom="):
			_zoom = arg.trim_prefix("--zoom=").to_float()
	var scene: PackedScene = load("res://scenes/sandbox/battle_sandbox.tscn")
	_sandbox = scene.instantiate()
	root.add_child(_sandbox)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 30:
		_stage()
	if _frames == 60:
		_aim()
	if _frames == 70:
		root.get_texture().get_image().save_png("%s_%s.png" % [_out, str(_zoom)])
		return true
	return false


func _stage() -> void:
	var runner: SimRunner = _sandbox.get("runner")
	runner.collect()
	var world: SimWorld = _sandbox.get("world")
	(_sandbox.get("_story") as Object).set("open", false)
	var hud := _sandbox.get("_hud") as CanvasLayer
	hud.visible = false
	var ticker: FixedTicker = _sandbox.get("ticker")
	ticker.paused = true
	var siege := world.siege
	var wall := siege.fortress
	siege.towers.clear()
	var gate := wall.segments[wall.gate_index]
	var start := roundi(gate.center()) - SiegeBattle.TOWER_SPACING * 3
	for i in KINDS.size() + 1:
		var site := start + i * SiegeBattle.TOWER_SPACING
		var kind := KINDS[i % KINDS.size()]
		if siege.catalog.towers.has(kind):
			siege.build_tower(wall.section_at(site).index, kind, site)
			var tower: SiegeTower = siege.towers.get(site)
			if tower != null:
				tower.level = 1 + i % 3


## Points the camera at the towers and redraws the landscape (it redraws only on a new tick).
func _aim() -> void:
	var world: SimWorld = _sandbox.get("world")
	var wall := world.siege.fortress
	var camera: BattleCamera = _sandbox.get("_camera")
	camera.zoom = Vector2.ONE * _zoom
	camera.center_on(
		BattleSpace.project(Vector2(wall.x - 60.0, wall.segments[wall.gate_index].center()))
	)
	(_sandbox.get("_landscape") as CanvasItem).queue_redraw()
