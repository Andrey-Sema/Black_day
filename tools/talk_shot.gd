extends SceneTree
## Dev: screenshots of speech bubbles and enemy captains in the real battle scene.
##   xvfb-run -a godot --path . --rendering-driver opengl3 -s tools/talk_shot.gd -- \
##       --out=/tmp/talk --zoom=1.0 --locale=ru
## Starts the commander assault, sets the fifteen captain looks before the gate beside
## ordinary soldiers, shows one bubble of every look over visible squads and saves
## <out>_<zoom>.png.

const LINES: Array[String] = [
	"Swords drawn. Shields up. Wait for it.",
	"We got them! Push!",
	"Saints preserve us, there's so many of them...",
	"LITTLE MEN! I SEE YOU BEHIND STONES!",
	"Close up! Fill the gaps! You're not done yet!",
	"The cook says stew thickens if you don't ask what's in it.",
	"Every one of your fallen will fill my ranks.",
	"Has anyone else noticed we only ever see the world from one side?",
]

var _out := "/tmp/talk"
var _zoom := 1.0
var _frames := 0
var _sandbox: Node2D


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg.begins_with("--zoom="):
			_zoom = arg.trim_prefix("--zoom=").to_float()
		elif arg.begins_with("--locale="):
			TranslationServer.set_locale(arg.trim_prefix("--locale="))
	var scene: PackedScene = load("res://scenes/sandbox/battle_sandbox.tscn")
	_sandbox = scene.instantiate()
	root.add_child(_sandbox)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 3:
		_stage()
	if _frames == 40:
		root.get_texture().get_image().save_png("%s_%s.png" % [_out, str(_zoom)])
		return true
	return false


func _stage() -> void:
	var runner: SimRunner = _sandbox.get("runner")
	runner.collect()
	var world: SimWorld = _sandbox.get("world")
	(_sandbox.get("_story") as Object).set("open", false)
	var menu: Object = (_sandbox.get("_hud") as Object).get("menu")
	(menu as CanvasItem).visible = false
	var ticker: FixedTicker = _sandbox.get("ticker")
	ticker.paused = true
	var wall := world.siege.fortress
	var gate := wall.segments[wall.gate_index]
	var kinds: Array[StringName] = [&"drill_captain", &"war_captain", &"shield_captain"]
	for look in 5:
		for k in kinds.size():
			var point := Vector2(wall.x + 170.0 + look * 46.0, gate.center() - 120.0 + k * 90.0)
			var squad := world.spawn_squad(kinds[k], 1, point, Vector2.LEFT)
			squad.look = look
			world.spawn_squad(&"swordsman", 1, point + Vector2(0, 40), Vector2.LEFT, 1)
	var camera: BattleCamera = _sandbox.get("_camera")
	camera.zoom = Vector2.ONE * _zoom
	camera.position = BattleSpace.project(Vector2(wall.x + 260.0, gate.center()))
	var view: TalkView = (_sandbox.get("_feedback") as BattleFeedback).talk
	view.intensity = 3
	var events: Array[SimEvent] = []
	var index := 0
	for squad in world.squads:
		if index >= LINES.size() or squad.members.is_empty():
			continue
		if squad.def.has_tag(&"captain") and index % 2 == 0:
			continue
		var event := SimEvent.new()
		event.type = SimEvent.Type.TALK
		event.source_id = squad.id
		event.target_id = squad.members[0].id
		event.from = squad.members[0].pos
		event.line = LINES[index]
		event.amount = index
		event.priority = 9
		events.append(event)
		index += 1
	view.events(events, world, camera.visible_area())
