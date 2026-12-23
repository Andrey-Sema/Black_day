extends SceneTree
## Every siege engine from its three sides with its crew, on the march and at work, and the
## missiles in flight (docs/art/SIEGE_ENGINES.md).
## Usage: xvfb-run -a godot --path . --rendering-driver opengl3 -s res://tools/engine_shot.gd --
##   [--out=/tmp/engines.png] [--phase=0.5] (share of the reload)

const SIZE := Vector2i(1700, 1500)
const COLUMN: float = 270.0
const ROW: float = 180.0


class Sheet:
	extends Node2D

	var db: GameDB
	var phase: float = 0.5

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, SIZE), Color("66774a"))
		var row := 0
		for kind: StringName in SiegeEngineArt.CELLS:
			if kind == &"wreck":
				continue
			for column in 6:
				_engine(kind, column, Vector2((column + 0.5) * COLUMN, (row + 0.86) * ROW))
			row += 1

	func _engine(kind: StringName, column: int, foot: Vector2) -> void:
		var machine := SiegeMachine.new(column, db.siege.machines[kind], 0, Vector2(500, 300))
		var tick := 1000
		if column >= 3:
			machine.state = SiegeMachine.State.WORK
			machine.shots = 1
			machine.ready_at = tick + roundi(machine.profile.period * (1.0 - phase))
		var view := column % 3 as SiegeEngineArt.View
		SiegeEngineArt.paint(self, machine, foot, tick, view)
		if column >= 3 and SiegeEngineArt.MUZZLES.has(kind):
			var out := foot + SiegeEngineArt.muzzle(kind, view, 1.0)
			ProjectileArt.draw(self, ProjectileArt.siege_look(kind), out, Vector2(-1, -0.2))


func _initialize() -> void:
	var sheet := Sheet.new()
	sheet.db = GameDB.load_default(SimWorld.TICK_RATE)
	var out := "/tmp/engines.png"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out = arg.trim_prefix("--out=")
		elif arg.begins_with("--phase="):
			sheet.phase = arg.trim_prefix("--phase=").to_float()
	var stage := SubViewport.new()
	stage.size = SIZE
	stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	stage.add_child(sheet)
	root.add_child(stage)
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var error := stage.get_texture().get_image().save_png(out)
	print("saved %s: %s" % [out, error_string(error)])
	quit(0 if error == OK else 1)
