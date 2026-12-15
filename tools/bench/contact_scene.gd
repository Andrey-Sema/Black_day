extends Node
## Headless correctness only, with the actual scene. Supply the missing draw boundary
## after all normal _process handlers. Never write synthetic FPS/frametimes.
var scene: BattleSession


func _ready() -> void:
	if (
		DisplayServer.get_name() != "headless"
		or not BenchRun.arguments(OS.get_cmdline_user_args()).has("bench")
	):
		get_tree().quit(2)
		return
	_scene.call_deferred()


func _scene() -> void:
	scene = (
		(load("res://scenes/sandbox/battle_sandbox.tscn") as PackedScene).instantiate()
		as BattleSession
	)
	add_child(scene)
	var attempts := 0
	while attempts < 200000:
		await get_tree().process_frame
		attempts += 1
		if scene._bench == null or scene._bench.state == BenchRun.State.DONE:
			get_tree().quit(2)
			return
		var bench := scene._bench
		if bench.state == BenchRun.State.FINISH:
			if bench.segments.size() < 2:
				get_tree().quit(2)
				return
			var seg := bench.segments[-2]
			var native := (
				OS.get_cmdline_user_args().has("--experimental-native-defense")
				or OS.get_cmdline_user_args().has("--experimental-native-assault")
			)
			var cfg := bench.config
			var ok: bool = (
				not cfg.journal.commands.is_empty()
				and seg.kind == BenchSegment.BATTLE
				and seg.start_tick == cfg.skip_to_tick + cfg.warmup_ticks()
				and seg.end_tick == seg.start_tick + cfg.measure_ticks()
				and seg.notes.sim_cpp_ticks == (cfg.measure_ticks() if native else 0)
				and (not native or seg.notes.sim_path == "cpp")
				and scene.replay.commands.size() == cfg.journal.cursor
				and cfg.journal.cursor == cfg.journal.commands.size()
			)
			print(
				"CONTACT_SCENE ",
				JSON.stringify(
					{
						"ok": ok,
						"name": cfg.name,
						"from": seg.start_tick,
						"to": seg.end_tick,
						"orders": cfg.journal.cursor,
						"meta": seg.notes,
						"journal": cfg.journal.digest
					}
				)
			)
			get_tree().quit(int(not ok))
			return
		if scene.runner != null and not scene.runner.is_running():
			scene._on_frame_pre_draw()
		else:
			OS.delay_usec(80)
	printerr("Scene timed out")
	get_tree().quit(2)
