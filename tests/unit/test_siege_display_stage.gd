extends TestCase
## The siege display's test scene (scenes/dev/siege_display_stage.tscn) on the stand-in owner:
## effects, sounds and lines of speech once per message however many frames the drawing
## skips, and a new battle plays nothing of the old one. The same on the real owner:
## tests/sim/test_siege_display_native.gd.

const STAGE := preload("res://scenes/dev/siege_display_stage.tscn")


func _source(generation: int) -> SiegeTestSource:
	var source := SiegeTestSource.new(generation)
	source.notices = {
		7: PackedInt64Array([SiegeDisplayEvent.BREACH, 2]),
		19: PackedInt64Array([SiegeDisplayEvent.TOWER_FELL, 3, SiegeDisplayEvent.CAPTURE, 2])
	}
	return source


func _stage() -> SiegeDisplayStage:
	var stage: SiegeDisplayStage = STAGE.instantiate()
	stage.feed = SiegeDisplayFeed.new(null, stage.display, 0)  # no stand-in battle of its own
	stage.set_process(false)  # the test draws the frames itself
	tree.root.add_child(stage)
	return stage


func _start(stage: SiegeDisplayStage, source: SiegeTestSource) -> void:
	assert_true(stage.display.begin(source.generation), "display")
	var feed := SiegeDisplayFeed.new(source, stage.display, source.generation)
	assert_true(stage.start_battle(source, feed), "battle starts")


## What the stand-in battle of [param ticks] ticks should show: serials with an effect, with
## a sound (and the sounds), with a line of speech (and the lines).
func _expected(generation: int, ticks: int) -> Array:
	var twin := _source(generation)
	for i in ticks:
		twin.step()
	var batch := twin.pending()
	var effects := PackedInt64Array()
	var sounds := PackedInt64Array()
	var names: Array[String] = []
	var talk := PackedInt64Array()
	var words: Array[String] = []
	for entry: Array in batch.order:
		var item := SiegeDisplayEvent.new()
		if entry[2] == &"combat":
			item.event = (batch.events as Array)[entry[3]]
		else:
			item.kind = SiegeDisplayEvent.Kind.NOTICE
			item.notice = entry[3]
		if SiegeDisplayStage.effect_of(item) != &"":
			effects.append(entry[0] as int)
		if SiegeDisplayStage.sound_of(item) != "":
			sounds.append(entry[0] as int)
			names.append(SiegeDisplayStage.sound_of(item))
		if item.event != null and item.event.type == SimEvent.Type.TALK:
			talk.append(entry[0] as int)
			words.append(item.event.line)
	return [effects, sounds, names, talk, words]


## Lets the stage play out the sounds still waiting for a voice.
static func drain(stage: SiegeDisplayStage) -> void:
	for i in 1000:
		if stage.sounds_waiting() == 0:
			return
		stage.show_frame(0.016)


func test_message_mapping_follows_the_battle_scene() -> void:
	var item := SiegeDisplayEvent.new()
	item.event = SimEvent.new()
	item.event.type = SimEvent.Type.FIRE
	item.event.projectile_kind = UnitDef.Projectile.BULLET
	assert_eq(
		[SiegeDisplayStage.sound_of(item), SiegeDisplayStage.effect_of(item)], ["musket", &"muzzle"]
	)
	item.event.projectile_kind = UnitDef.Projectile.NONE
	assert_eq([SiegeDisplayStage.sound_of(item), SiegeDisplayStage.effect_of(item)], ["", &""])
	item.event.type = SimEvent.Type.HIT
	item.event.critical = true
	assert_eq(SiegeDisplayStage.sound_of(item), "heavy_hit", "a crit rings heavy")
	item.event.type = SimEvent.Type.DIED
	assert_eq(
		[SiegeDisplayStage.sound_of(item), SiegeDisplayStage.effect_of(item)], ["death", &"death"]
	)
	item.event.type = SimEvent.Type.TALK
	assert_eq([SiegeDisplayStage.sound_of(item), SiegeDisplayStage.effect_of(item)], ["", &"talk"])
	var notice := SiegeDisplayEvent.new()
	notice.kind = SiegeDisplayEvent.Kind.NOTICE
	notice.notice = SiegeDisplayEvent.BREACH
	assert_eq(
		[SiegeDisplayStage.sound_of(notice), SiegeDisplayStage.effect_of(notice)],
		["impact", &"breach"]
	)
	notice.notice = SiegeDisplayEvent.CAPTURE
	assert_eq(
		[SiegeDisplayStage.sound_of(notice), SiegeDisplayStage.effect_of(notice)], ["", &"capture"]
	)
	notice.notice = 17
	assert_eq([SiegeDisplayStage.sound_of(notice), SiegeDisplayStage.effect_of(notice)], ["", &""])


func test_skipped_frames_lose_and_repeat_nothing() -> void:
	var stage := _stage()
	_start(stage, _source(1))
	var ticks := 0
	var job := 0
	while ticks < 120:
		var run := 1 + job % 6
		assert_true(stage.advance(run), "job %d" % job)
		ticks += run
		job += 1
		# Draw only every third job: the frames between are skipped (a hitch, a slow GPU).
		if job % 3 == 0:
			stage.show_frame(0.016)
			assert_eq(stage.shown_tick(), ticks, "the newest state")
	stage.show_frame(0.016)
	drain(stage)
	var expected := _expected(1, ticks)
	assert_eq(stage.effect_log, expected[0], "each effect once, in order")
	assert_eq(stage.sound_log, expected[1], "each sound once, in order")
	assert_eq(stage.sound_names, expected[2], "the battle's sound banks")
	assert_eq(stage.line_log, expected[3], "each line once")
	assert_eq(Array(stage.lines), expected[4] as Array, "with its words")
	for i in stage.history.size():
		assert_eq(stage.history[i].serial, i + 1, "every serial 1..n, once")
	assert_eq((stage.feed.source as SiegeTestSource).held(), 0, "all acknowledged")
	stage.queue_free()
	await frames(1)


func test_a_new_battle_plays_nothing_of_the_old_one() -> void:
	var stage := _stage()
	var old := _source(1)
	_start(stage, old)
	var old_feed := stage.feed
	stage.advance(30)
	stage.show_frame(0.016)  # battle 1 has sounds still waiting for a voice
	assert_true(stage.sounds_waiting() > 0, "sounds queued from the old battle")
	stage.advance(3)  # and messages the display holds, not yet taken by the view
	var played := stage.sound_log.size()
	var effects := stage.effect_log.size()
	var lines := stage.line_log.size()
	var seen := stage.history.size()
	_start(stage, _source(2))
	assert_eq(stage.sounds_waiting(), 0, "waiting sounds of battle 1 dropped")
	# The old owner's job finishing late: refused, nothing reaches the view.
	old.step()
	assert_eq(old_feed.deliver(), SiegeDisplay.Result.STALE)
	stage.advance(21)
	stage.show_frame(0.016)
	drain(stage)
	var expected := _expected(2, 21)
	assert_eq(stage.sound_log.slice(played), expected[1], "only battle 2's sounds, from 1")
	assert_eq(stage.effect_log.slice(effects), expected[0], "only battle 2's effects")
	assert_eq(stage.line_log.slice(lines), expected[3], "only battle 2's lines")
	for item: SiegeDisplayEvent in stage.history.slice(seen):
		assert_eq(item.generation, 2, "generation")
	assert_eq(stage.shown_tick(), 21, "battle 2's state")
	stage.queue_free()
	await frames(1)


func test_the_scene_runs_by_itself() -> void:
	var stage: SiegeDisplayStage = STAGE.instantiate()
	tree.root.add_child(stage)  # _ready starts its own stand-in battle
	stage.ticks_per_frame = 3
	await frames(12)
	assert_true(stage.shown_tick() >= 20, "frames drew the owner's progress")
	assert_true(stage.sound_log.size() > 0 and stage.lines.size() > 0, "sounds and lines")
	stage.queue_free()
	await frames(1)
