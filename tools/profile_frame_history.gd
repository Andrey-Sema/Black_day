extends SceneTree
## CPU-only F9 accounting probe. No real draw, worker job, rendering or gameplay.
## Run this identical script on each checkout, e.g. with -s /absolute/path/to/this.gd.

const BATCH := 200


func _initialize() -> void:
	var duration := 10
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seconds="):
			duration = clampi(arg.trim_prefix("--seconds=").to_int(), 1, 60)
	var world := SimWorld.new(GameDB.load_default(SimWorld.TICK_RATE), 71, BattleSetup.FIELD)
	var runner := SimRunner.new(world, false)
	runner.last_ticks_usec = PackedInt64Array([4000])
	runner.last_tick_count = 1
	runner.last_job_usec = 4000
	for seconds: int in [1, duration]:
		var start := Time.get_ticks_usec()
		var done := 0
		var stop := start
		while stop - start < seconds * 1_000_000:
			_bucket(world, runner)
			done += BATCH
			stop = Time.get_ticks_usec()
		print("HISTORY_PROBE ", done, " ", stop - start, " ", float(stop - start) / done)
	quit()


static func _bucket(world: SimWorld, runner: SimRunner) -> void:
	var history := FrameHistory.new()
	# Use real marks on both builds; force one bucket close per 200 callbacks to include
	# quantile costs instead of overflowing the raw-sample bound on a tight loop.
	for i in BATCH:
		var now := Time.get_ticks_usec()
		history.observe(now)
		history.observe_render_times(1.2, 1.0)
		var held := i % 5 == 4
		if not held:
			if i % 10 == 0:
				runner.jobs += 1
				if "last_finished_usec" in runner:
					runner.set("last_finished_usec", now)
				history.observe_runner(runner)
			for stage in 6:
				history.mark(stage)
			history.scene(world, "field", 0, 1.0)
		else:
			history.mark(FrameHistory.Stage.HELD)
		history.view(0.7, Vector2(1920, 1080), 600, 25, held)
		history.pre_draw()
		history.post_draw()
	history.observe(Time.get_ticks_usec() + FrameHistory.BUCKET_USEC)
