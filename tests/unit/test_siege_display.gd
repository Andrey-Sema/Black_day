extends TestCase
## The siege display (docs/performance/siege_cpp/DISPLAY_ADAPTER.md) on the stand-in owner,
## which follows presentation protocol v1 (SiegePublication): newest state for drawing,
## messages once and in serial order, acknowledged only when held, nothing lost when the view
## falls behind, nothing of an old battle in a new one.


func _feed(generation: int) -> SiegeDisplayFeed:
	var display := SiegeDisplay.new()
	assert_true(display.begin(generation), "begin")
	return SiegeDisplayFeed.new(SiegeTestSource.new(generation), display, generation)


func _source(feed: SiegeDisplayFeed) -> SiegeTestSource:
	return feed.source as SiegeTestSource


## [param ticks] owner steps, then one delivery: a job of SimRunner's worker.
func _job(feed: SiegeDisplayFeed, ticks: int) -> SiegeDisplay.Result:
	for i in ticks:
		assert_true(_source(feed).step(), "step %d" % i)
	return feed.deliver()


## Amounts of every combat event ticks [param first]..[param last] emit (t * 100 + i).
func _expected(first: int, last: int) -> PackedInt64Array:
	var out := PackedInt64Array()
	for t in range(first, last + 1):
		for i in t % 3:
			out.append(t * 100 + i)
	return out


func _amounts(events: Array[SiegeDisplayEvent]) -> PackedInt64Array:
	var out := PackedInt64Array()
	for item in events:
		if item.kind == SiegeDisplayEvent.Kind.COMBAT and item.event.type != SimEvent.Type.TALK:
			out.append(item.event.amount)
	return out


func _serials(events: Array[SiegeDisplayEvent]) -> PackedInt64Array:
	var out := PackedInt64Array()
	for item in events:
		out.append(item.serial)
	return out


func _count(first: int, last: int) -> int:
	var n := 0
	for t in range(first, last + 1):
		n += t % 3 + int(t % 7 == 0)
	return n


func test_skipped_frames_keep_every_message_in_order() -> void:
	var feed := _feed(1)
	_source(feed).notices = {5: PackedInt64Array([SiegeDisplayEvent.BREACH, 2])}
	# Nine ticks between two drawn frames: the view sees tick 9 and every message of 1..9.
	assert_eq(_job(feed, 9), SiegeDisplay.Result.ACCEPTED)
	var update := feed.display.take()
	assert_eq(update.frame.tick, 9, "newest state")
	assert_true(update.fresh, "fresh")
	assert_eq(_amounts(update.events), _expected(1, 9), "every tick, in order")
	var serials := _serials(update.events)
	assert_eq(serials.size(), _count(1, 9) + 1, "combat, the line of tick 7, the breach")
	for i in serials.size():
		assert_eq(serials[i], i + 1, "serials without gaps")
	assert_eq(feed.acknowledged, serials[-1], "acknowledged once held")
	assert_eq(_source(feed).held(), 0, "the owner let them go")
	_job(feed, 2)
	update = feed.display.take()
	assert_eq(update.frame.tick, 11)
	assert_eq(_amounts(update.events), _expected(10, 11), "then only what is new")
	assert_eq(update.events[0].serial, serials[-1] + 1, "serials continue")


func test_lines_of_speech_keep_their_words() -> void:
	var feed := _feed(2)
	_job(feed, 14)
	var lines: Array = []
	for item in feed.display.take().events:
		if item.kind == SiegeDisplayEvent.Kind.COMBAT and item.event.type == SimEvent.Type.TALK:
			var e := item.event
			lines.append([item.tick, e.line, e.plain, e.priority, e.wink])
	assert_eq(
		lines,
		[
			[7, "Hold the line! (7)", "Hold the line.", 2, false],
			[14, "Hold the line! (14)", "Hold the line.", 3, true]
		],
		"line, plain alternative, priority and wink"
	)


func test_reading_again_repeats_nothing() -> void:
	var feed := _feed(3)
	var source := _source(feed)
	_job(feed, 4)
	var first := feed.display.take()
	assert_eq(_amounts(first.events), _expected(1, 4))
	var again := feed.display.take()
	assert_true(again.frame == first.frame, "the same state to draw again")
	assert_false(again.fresh, "not fresh")
	assert_true(again.events.is_empty(), "no message twice")
	assert_true(first.frame.presentation.is_read_only(), "a kept state cannot change")
	assert_eq(feed.deliver(), SiegeDisplay.Result.REPEATED, "nothing new")
	# An acknowledgement that never reached the owner: the owner repeats the messages.
	source.step()
	source.step()
	var direct := feed.display.publish_stream(source.state(), source.pending())
	assert_eq(direct, SiegeDisplay.Result.ACCEPTED, "accepted, but never acknowledged")
	assert_eq(source.held(), _count(5, 6), "not acknowledged yet")
	source.step()
	assert_eq(feed.deliver(), SiegeDisplay.Result.ACCEPTED, "the repeat and tick 7")
	assert_eq(source.held(), 0, "now acknowledged")
	var update := feed.display.take()
	assert_eq(_amounts(update.events), _expected(5, 7), "each once")
	assert_eq(feed.display.stats()[&"repeated_events"], _count(5, 6), "repeats skipped")


func test_a_slow_view_loses_nothing() -> void:
	var feed := _feed(4)
	var source := _source(feed)
	var ticks := 0
	# The view stops taking: past MAX_PENDING the display refuses, the owner keeps the rest.
	while feed.display.stats()[&"backpressure"] == 0:
		_job(feed, 200)
		ticks += 200
	assert_true(source.held() > 0, "the owner holds what the display could not")
	var taken := feed.display.take().events
	while source.held() > 0:
		assert_eq(feed.deliver(), SiegeDisplay.Result.ACCEPTED, "caught up")
		taken.append_array(feed.display.take().events)
	assert_eq(_amounts(taken), _expected(1, ticks), "every message, once, in order")
	assert_eq(_serials(taken)[-1], taken.size(), "no gap")
	# The owner itself stops stepping when its log is full, still losing nothing.
	source.capacity = 4
	var refused := 0
	for i in 10:
		refused += int(not source.step())
	assert_true(refused > 0, "full log: the owner stops")
	assert_true(source.held() >= 4, "and keeps what it has")
	assert_eq(feed.deliver(), SiegeDisplay.Result.ACCEPTED)
	assert_eq(source.held(), 0)
	assert_true(source.step(), "steps again once acknowledged")


func test_gaps_and_malformed_batches_change_nothing() -> void:
	var feed := _feed(5)
	var source := _source(feed)
	_job(feed, 3)
	feed.display.take()
	var cases: Array[Callable] = [
		func(_s: Dictionary, b: Dictionary) -> void: b.version = 2,
		func(s: Dictionary, _b: Dictionary) -> void: s.through = (s.through as int) + 1,
		func(_s: Dictionary, b: Dictionary) -> void: (b.order as Array)[0][0] = 99,
		func(_s: Dictionary, b: Dictionary) -> void: (b.order as Array)[0][1] = 99,
		func(_s: Dictionary, b: Dictionary) -> void: (b.order as Array)[0][3] = 7,
		func(_s: Dictionary, b: Dictionary) -> void: (b.events as Array).clear(),
		func(_s: Dictionary, b: Dictionary) -> void: b.tick = 1
	]
	source.step()
	source.step()
	for change in cases:
		var state := source.state()
		var batch := source.pending()
		change.call(state, batch)
		assert_eq(feed.display.publish_stream(state, batch), SiegeDisplay.Result.REFUSED)
	assert_eq(feed.display.latest().tick, 3, "last good state stays")
	assert_true(feed.display.take().events.is_empty(), "nothing slipped in")
	# Messages acknowledged behind the display's back are a gap: refused, not skipped over.
	source.acknowledge(5, source.pending().through as int)
	source.step()
	assert_eq(feed.deliver(), SiegeDisplay.Result.REFUSED, "gap after the cursor")
	assert_eq(feed.display.cursor(), _count(1, 3), "cursor unchanged")


func test_a_new_battle_never_shows_the_old_one() -> void:
	var old := _feed(4)
	var display := old.display
	_job(old, 5)
	# The old siege's messages were not taken before the battle changed: they are dropped.
	assert_true(display.begin(5), "next battle")
	assert_eq(display.latest(), null, "no old state to draw")
	var update := display.take()
	assert_true(update.frame == null and update.events.is_empty(), "nothing of battle 4")
	# The old owner's job finishing after the switch: refused and left unacknowledged.
	var held := _source(old).held()
	assert_eq(_job(old, 2), SiegeDisplay.Result.STALE)
	assert_eq(_source(old).held(), held + _count(6, 7), "the old owner keeps its own log")
	var fresh := SiegeDisplayFeed.new(SiegeTestSource.new(5), display, 5)
	_job(fresh, 2)
	assert_eq(_job(old, 1), SiegeDisplay.Result.STALE)
	# Mixed: a new state with an old batch is refused whole.
	var source := _source(fresh)
	source.step()
	assert_eq(
		display.publish_stream(source.state(), _source(old).pending()), SiegeDisplay.Result.STALE
	)
	update = display.take()
	assert_eq([update.frame.generation, update.frame.tick], [5, 2])
	assert_eq(_amounts(update.events), _expected(1, 2), "only the new battle, from its start")
	assert_eq(update.events[0].serial, 1, "serials restart")
	for item in update.events:
		assert_eq(item.generation, 5)
	assert_false(display.begin(5), "same generation")
	assert_false(display.begin(4), "older generation")
	assert_eq(display.current_generation(), 5, "still battle 5")
	display.end()
	assert_eq(fresh.deliver(), SiegeDisplay.Result.CLOSED, "closed")
	assert_eq(display.take().frame, null)


func test_outcome_is_visible() -> void:
	var feed := _feed(6)
	_source(feed).finish_at = 2
	_job(feed, 2)
	assert_false(_source(feed).step(), "owner refuses after the outcome")
	assert_eq(feed.display.latest().winner, 0, "outcome")


func test_a_frame_on_another_thread_takes_each_message_once() -> void:
	var feed := _feed(9)
	var taken: Array[SiegeDisplayEvent] = []
	var reader := func() -> void:
		for i in 200:
			taken.append_array(feed.display.take().events)
	# One thread steps and delivers (this one); the drawing reads at the same time.
	var task := WorkerThreadPool.add_task(reader)
	for job in 40:
		_job(feed, 1 + job % 4)
	WorkerThreadPool.wait_for_task_completion(task)
	taken.append_array(feed.display.take().events)
	var ticks := 40 + (0 + 1 + 2 + 3) * 10
	assert_eq(_amounts(taken), _expected(1, ticks), "every message once, in order")
	assert_eq(_serials(taken)[-1], taken.size(), "serials 1..n")
