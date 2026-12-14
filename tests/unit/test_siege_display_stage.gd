extends TestCase
## The display adapter's test scene (scenes/dev/siege_display_stage.tscn): effects and
## sounds are made once per event however many frames the drawing skips, and a new battle
## plays nothing of the old one.

const STAGE := preload("res://scenes/dev/siege_display_stage.tscn")


func _source(generation: int) -> SiegeTestSource:
	var source := SiegeTestSource.new(generation)
	source.notices = {
		7: PackedInt64Array([SiegeEventStream.BREACH, 2]),
		19: PackedInt64Array([SiegeEventStream.TOWER_FELL, 3, SiegeEventStream.CAPTURE, 2])
	}
	return source


## What a stand-in battle of [param ticks] ticks should show: serials with an effect, serials
## with a sound (in order), and the sound names.
func _expected(generation: int, ticks: int) -> Array:
	var twin := _source(generation)
	for i in ticks:
		twin.step()
	var effects := PackedInt64Array()
	var sounds := PackedInt64Array()
	var names: Array[String] = []
	for item in SiegeEventStream.read(twin.display_events(generation, 0, 100000)).events:
		if SiegeDisplayStage.effect_of(item) != &"":
			effects.append(item.serial)
		if SiegeDisplayStage.sound_of(item) != "":
			sounds.append(item.serial)
			names.append(SiegeDisplayStage.sound_of(item))
	return [effects, sounds, names]


func _stage(source: SiegeTestSource, generation: int) -> SiegeDisplayStage:
	var stage: SiegeDisplayStage = STAGE.instantiate()
	assert_true(stage.start_battle(source, generation), "battle starts")
	stage.set_process(false)  # the test draws the frames itself
	tree.root.add_child(stage)
	return stage


## Lets the stage play out the sounds still waiting for a voice.
func _drain(stage: SiegeDisplayStage) -> void:
	for i in 100:
		if stage.sounds_waiting() == 0:
			return
		stage.show_frame(0.016)


func test_event_mapping_follows_the_battle_scene() -> void:
	var shot := SiegeDisplayEvent.new()
	shot.event = SimEvent.new()
	shot.event.type = SimEvent.Type.FIRE
	shot.event.projectile_kind = UnitDef.Projectile.BULLET
	assert_eq(
		[SiegeDisplayStage.sound_of(shot), SiegeDisplayStage.effect_of(shot)], ["musket", &"muzzle"]
	)
	shot.event.projectile_kind = UnitDef.Projectile.NONE
	assert_eq([SiegeDisplayStage.sound_of(shot), SiegeDisplayStage.effect_of(shot)], ["", &""])
	shot.event.type = SimEvent.Type.HIT
	shot.event.critical = true
	assert_eq(SiegeDisplayStage.sound_of(shot), "heavy_hit", "a crit rings heavy")
	shot.event.type = SimEvent.Type.DIED
	assert_eq(
		[SiegeDisplayStage.sound_of(shot), SiegeDisplayStage.effect_of(shot)], ["death", &"death"]
	)
	var breach := SiegeDisplayEvent.new()
	breach.kind = SiegeDisplayEvent.Kind.NOTICE
	breach.notice = SiegeEventStream.BREACH
	assert_eq(
		[SiegeDisplayStage.sound_of(breach), SiegeDisplayStage.effect_of(breach)],
		["impact", &"breach"]
	)
	breach.notice = SiegeEventStream.CAPTURE
	assert_eq(
		[SiegeDisplayStage.sound_of(breach), SiegeDisplayStage.effect_of(breach)], ["", &"capture"]
	)


func test_skipped_frames_lose_and_repeat_no_effect_or_sound() -> void:
	var stage := _stage(_source(1), 1)
	var ticks := 0
	var job := 0
	while ticks < 120:
		var run := 1 + job % 6
		stage.pump.start(run)
		ticks += run
		job += 1
		# Draw only every third job: the frames between are skipped (a hitch, a slow GPU).
		if job % 3 == 0:
			stage.show_frame(0.016)
			assert_true(stage.shown_tick() <= ticks, "never ahead of the owner")
		stage.pump.wait()
	stage.show_frame(0.016)
	_drain(stage)
	var expected := _expected(1, ticks)
	assert_eq(stage.shown_tick(), ticks, "the last snapshot is drawn")
	assert_eq(stage.effect_log, expected[0], "each effect once, in order")
	assert_eq(stage.sound_log, expected[1], "each sound once, in order")
	assert_eq(stage.sound_names, expected[2], "the battle's sound banks")
	assert_eq(stage.received.size(), stage.received[-1] as int, "every serial 1..n, once")
	assert_eq(stage.display.stats()[&"lost_events"], 0)
	assert_true(stage.pump.snapshots_read <= job + 1, "one snapshot per job")
	stage.queue_free()
	await frames(1)


func test_a_new_battle_plays_nothing_of_the_old_one() -> void:
	var old := _source(1)
	var stage := _stage(old, 1)
	var old_pump := stage.pump
	stage.pump.start(30)
	stage.pump.wait()
	stage.show_frame(0.016)  # battle 1 has sounds still waiting for a voice
	assert_true(stage.sounds_waiting() > 0, "sounds queued from the old battle")
	old.step()
	old_pump.publish_now()  # and events taken by the adapter, not yet by the view
	var played := stage.sound_log.size()
	var effects := stage.effect_log.size()
	assert_true(stage.start_battle(_source(2), 2), "battle 2")
	assert_eq(stage.sounds_waiting(), 0, "waiting sounds of battle 1 dropped")
	# The old owner's thread finishing late: refused, nothing reaches the view.
	old.step()
	assert_eq(old_pump.publish_now(), SiegeDisplay.Result.STALE)
	stage.pump.start(10)
	stage.pump.wait()
	stage.show_frame(0.016)
	_drain(stage)
	var expected := _expected(2, 10)
	assert_eq(stage.sound_log.slice(played), expected[1], "only battle 2's sounds, from 1")
	assert_eq(stage.effect_log.slice(effects), expected[0], "only battle 2's effects")
	assert_eq(stage.shown_tick(), 10, "battle 2's snapshot")
	stage.queue_free()
	await frames(1)


func test_the_scene_runs_by_itself() -> void:
	var stage: SiegeDisplayStage = STAGE.instantiate()
	tree.root.add_child(stage)  # _ready starts its own stand-in battle
	stage.ticks_per_frame = 3
	await frames(12)
	stage.pump.wait()
	assert_true(stage.shown_tick() >= 20, "frames drew the owner's progress")
	assert_true(stage.sound_log.size() > 0, "and played its sounds")
	stage.queue_free()
	await frames(1)
