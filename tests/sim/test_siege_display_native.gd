extends TestCase
## The siege display's test scene on the real native owner, through its presentation
## protocol (SiegePublication: connect_owner, state, pending, acknowledge), beside the
## GDScript reference battle of the same Ridge assault (tests/sim/test_session_campaign.gd).
## The scene's frame loop is the only thing that steps the owner; the drawing skips frames.
## Without the native library the owner refuses the battle and only that is checked.

const Scenario = preload("res://tests/sim/test_session_campaign.gd")
const Stage = preload("res://tests/unit/test_siege_display_stage.gd")
const STAGE := preload("res://scenes/dev/siege_display_stage.tscn")
const GEN: int = 7101
const ACTOR: int = 23
const FIELDS: Array[String] = [
	"type",
	"source_id",
	"source_team",
	"target_id",
	"amount",
	"from",
	"to",
	"source_z",
	"target_z",
	"ranged",
	"critical",
	"projectile_kind",
	"line",
	"plain",
	"priority",
	"wink"
]

var _fixture := Scenario.new()
## The reference battle stepped beside the owner, and what it produced.
var _reference: SimWorld
var _expected: Array[SimEvent] = []
var _ticks := PackedInt64Array()
## [tick, section] of every wall section the reference brought down.
var _fallen: Array = []


func _native() -> bool:
	return NativeBridge.enabled and NativeBridge.available()


func _stage() -> SiegeDisplayStage:
	var stage: SiegeDisplayStage = STAGE.instantiate()
	stage.feed = SiegeDisplayFeed.new(null, stage.display, 0)  # no stand-in battle
	stage.set_process(false)  # the test draws the frames itself
	tree.root.add_child(stage)
	return stage


## A fresh Ridge assault on [param stage]: the owner, its only reader, and a reference world.
func _battle(stage: SiegeDisplayStage, db: GameDB, seed_value: int, generation: int) -> bool:
	var w := _fixture._ridge(db, seed_value, true)
	var owner := SiegeSession.start_expedition(w, generation)
	if owner == null:
		fail("owner refused the Ridge assault")
		return false
	var feed := SiegeDisplayFeed.attach(owner, w, stage.display)
	assert_true(feed != null, "the only reader, at tick 0")
	assert_true(SiegeDisplayFeed.attach(owner, w, SiegeDisplay.new()) == null, "no second one")
	if feed == null or not stage.start_battle(owner, feed):
		return false
	stage.queue_commands(_fixture._orders(w))  # the same orders wait in the reference
	_reference = w
	_expected.clear()
	_ticks.clear()
	_fallen.clear()
	stage.on_tick = _step_reference
	return true


func _step_reference() -> void:
	var w := _reference
	var standing := PackedInt64Array()
	for segment in w.siege.fortress.segments:
		standing.append(segment.hp)
	w.step()
	for i in standing.size():
		if standing[i] > 0 and w.siege.fortress.segments[i].hp == 0:
			_fallen.append([w.tick, w.siege.fortress.segments[i].index])
	for e in w.events:
		_expected.append(e)
		_ticks.append(w.tick)


## The drawn state is the reference's tick: the same soldiers, health and places.
func _same_soldiers(frame: SiegeDisplayFrame) -> bool:
	var w := _reference
	var rows: PackedFloat64Array = frame.presentation.actors
	var same := frame.tick == w.tick and rows.size() == w.units.size() * ACTOR
	for at in range(0, mini(rows.size(), w.units.size() * ACTOR), ACTOR):
		var u := w.get_unit(int(rows[at]))
		same = (
			same
			and u != null
			and int(rows[at + 4]) == u.hp
			and Vector2(rows[at + 6], rows[at + 7]) == u.pos
		)
	return same


## The messages the scene received against the reference: every SimEvent field (lines of
## speech included) tick for tick; breaches as the owner's notices. Returns
## [combat events, lines of speech, breach notices].
func _compare(history: Array[SiegeDisplayEvent], generation: int) -> Array[int]:
	var combat: Array[SiegeDisplayEvent] = []
	var breaches: Array = []
	var lines := 0
	var order := 0
	for i in history.size():
		order += int(history[i].serial == i + 1 and history[i].generation == generation)
		if history[i].kind == SiegeDisplayEvent.Kind.COMBAT:
			combat.append(history[i])
			lines += int(history[i].event.type == SimEvent.Type.TALK)
		elif history[i].notice == SiegeDisplayEvent.BREACH:
			breaches.append([history[i].tick, history[i].section])
	assert_eq(order, history.size(), "serials 1..n of this battle, once each")
	assert_eq(combat.size(), _expected.size(), "event count")
	var bad := ""
	for i in mini(combat.size(), _expected.size()):
		if combat[i].tick != _ticks[i]:
			bad = "tick of event %d: %d vs %d" % [i, combat[i].tick, _ticks[i]]
		for key in FIELDS:
			if bad == "" and combat[i].event.get(key) != _expected[i].get(key):
				bad = "%s of event %d at t%d" % [key, i, _ticks[i]]
		if bad != "":
			break
	assert_eq(bad, "", "events equal the reference's")
	assert_eq(breaches, _fallen, "breach notices: the sections the reference brought down")
	return [combat.size(), lines, breaches.size()]


func test_real_owner_skipped_frames_lines_and_breach() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	if not _native():
		assert_true(SiegeSession.start_expedition(_fixture._ridge(db, 71, true), GEN) == null)
		return
	var stage := _stage()
	if not _battle(stage, db, 71, GEN):
		stage.queue_free()
		return
	var job := 0
	var drawn := 0
	var mismatched := 0
	while _reference.tick < 1800:
		assert_true(stage.advance(1 + job % 6), "job %d" % job)
		job += 1
		if job % 3 == 0:  # two frames of three are skipped
			stage.show_frame(0.016)
			drawn += 1
			mismatched += int(not _same_soldiers(stage.shown()))
	stage.show_frame(0.016)
	Stage.drain(stage)
	assert_eq(mismatched, 0, "every drawn state is the reference's tick")
	assert_true(_same_soldiers(stage.shown()), "and the last one")
	var counts := _compare(stage.history, GEN)
	assert_true(counts[1] > 0, "lines of speech were said")
	assert_true(counts[2] > 0, "the wall was breached")
	assert_eq(Array(stage.lines), _lines(stage.history), "every line shown once, in order")
	_once(stage)
	assert_eq(stage.feed.acknowledged, stage.history.size(), "all acknowledged")
	assert_eq(stage.display.stats()[&"repeated_events"], 0)
	assert_true(drawn * 2 < job, "frames were skipped")
	stage.queue_free()
	await frames(1)


func test_real_owner_battle_change() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	if not _native():
		return
	var stage := _stage()
	if not _battle(stage, db, 71, GEN):
		stage.queue_free()
		return
	var old_feed := stage.feed
	var old_owner: SiegeSession = stage.owner_steps
	for job in 80:
		stage.advance(5)
		if job % 4 == 0:
			stage.show_frame(0.016)
	stage.advance(6)  # held by the display, not yet taken by the view
	assert_true(stage.display.latest().tick > stage.shown_tick(), "battle 1 left unshown")
	var seen := stage.history.size()
	var played := stage.sound_log.size()
	var said := stage.line_log.size()
	assert_true(seen > 0 and said > 0, "battle 1 was shown and spoke")
	# Battle 2: another seed, a new generation, a new owner and reader.
	if not _battle(stage, db, 72, GEN + 1):
		stage.queue_free()
		return
	assert_eq(stage.sounds_waiting(), 0, "waiting sounds of battle 1 dropped")
	assert_true(old_owner.step(PackedInt64Array()), "the old owner still steps")
	assert_eq(old_feed.deliver(), SiegeDisplay.Result.STALE, "but reaches nothing")
	for job in 120:
		stage.advance(1 + job % 4)
		if job % 2 == 1:
			stage.show_frame(0.016)
	stage.show_frame(0.016)
	Stage.drain(stage)
	var fresh: Array[SiegeDisplayEvent] = stage.history.slice(seen)
	var counts := _compare(fresh, GEN + 1)
	assert_true(counts[0] > 0 and counts[1] > 0, "battle 2 fights and speaks")
	var late := 0
	for serial in stage.sound_log.slice(played):
		late += int(serial > fresh.size())
	assert_eq(late, 0, "sounds only from battle 2's messages")
	assert_eq(stage.line_log.slice(said).size(), counts[1], "battle 2's lines, once")
	assert_eq(Array(stage.lines.slice(said)), _lines(fresh), "and only them")
	assert_true(_same_soldiers(stage.shown()), "battle 2's state")
	stage.queue_free()
	await frames(1)


static func _lines(history: Array[SiegeDisplayEvent]) -> Array:
	var out: Array = []
	for item in history:
		if item.kind == SiegeDisplayEvent.Kind.COMBAT and item.event.type == SimEvent.Type.TALK:
			out.append(item.event.line)
	return out


## Each effect, sound and line exactly once, in order, for every message that has one.
func _once(stage: SiegeDisplayStage) -> void:
	var effects := PackedInt64Array()
	var sounds := PackedInt64Array()
	for item in stage.history:
		if SiegeDisplayStage.effect_of(item) != &"":
			effects.append(item.serial)
		if SiegeDisplayStage.sound_of(item) != "":
			sounds.append(item.serial)
	assert_eq(stage.effect_log, effects, "each effect once, in order")
	assert_eq(stage.sound_log, sounds, "each sound once, in order")
