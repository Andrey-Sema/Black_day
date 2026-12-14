extends TestCase
## The siege display adapter (docs/performance/siege_cpp/DISPLAY_ADAPTER.md) on the stand-in
## owner: one snapshot per job for drawing, the owner's event queue for one-shot effects
## (once, in serial order), explicit notices only, no leaks between battles.


## Runs [param ticks] steps, then reads the owner once, as the pump does after a job.
func _job(pump: SiegeDisplayPump, ticks: int) -> SiegeDisplay.Result:
	for i in ticks:
		assert_true(pump.source.call(&"step", PackedInt64Array()) as bool, "step %d" % i)
	return pump.publish_now()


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
		if item.kind == SiegeDisplayEvent.Kind.COMBAT:
			out.append(item.event.amount)
	return out


func _serials(events: Array[SiegeDisplayEvent]) -> PackedInt64Array:
	var out := PackedInt64Array()
	for item in events:
		out.append(item.serial)
	return out


func _setup(generation: int) -> SiegeDisplayPump:
	var display := SiegeDisplay.new()
	assert_true(display.begin(generation), "begin")
	return SiegeDisplayPump.new(SiegeTestSource.new(generation), display, generation, false)


func test_layout_reads_the_owner_snapshot() -> void:
	var source := SiegeTestSource.new(7, 4)
	source.step()
	source.step()
	var layout := SiegeSnapshotLayout.read(source.snapshot())
	assert_true(layout.valid, "valid")
	assert_eq([layout.version, layout.generation, layout.tick], [17, 7, 2], "header")
	assert_eq(layout.section_hp.size(), 4, "sections")
	assert_eq(layout.actor_count, 2, "actors")
	var actors := layout.actors()
	assert_eq((actors.positions as PackedVector2Array)[1], Vector2(398, 200), "position bits")


func test_layout_refuses_other_protocols_and_cut_data() -> void:
	var source := SiegeTestSource.new(1)
	source.step()
	source.step()
	var data := source.snapshot()
	assert_true(SiegeSnapshotLayout.read(data).valid, "baseline")
	source.version = 99
	assert_false(SiegeSnapshotLayout.read(source.snapshot()).valid, "unknown protocol")
	assert_false(SiegeSnapshotLayout.read(data.slice(0, 40)).valid, "cut inside the actors")
	assert_false(SiegeSnapshotLayout.read(PackedInt64Array()).valid, "empty (aborted owner)")
	var bad := data.duplicate()
	bad[14] = -3
	assert_false(SiegeSnapshotLayout.read(bad).valid, "negative section count")


func test_event_stream_round_trip_and_refusals() -> void:
	var source := SiegeTestSource.new(5)
	source.notices = {5: PackedInt64Array([SiegeEventStream.BREACH, 2])}
	for i in 5:
		source.step()
	var packet := source.display_events(5, 0, 100)
	var stream := SiegeEventStream.read(packet)
	assert_true(stream.valid, "valid")
	assert_eq([stream.generation, stream.tick, stream.first_kept], [5, 5, 1], "header")
	assert_eq(_serials(stream.events), PackedInt64Array([1, 2, 3, 4, 5, 6, 7]), "serials")
	assert_eq(_amounts(stream.events), _expected(1, 5), "combat events, in order")
	var hit := stream.events[5].event
	assert_eq([hit.type, hit.critical, hit.ranged], [SimEvent.Type.HIT, true, false], "flags")
	assert_eq(hit.to, Vector2(395, 200.5), "point bits")
	var told := stream.events[6]
	assert_eq([told.kind, told.notice, told.section, told.tick], [1, 0, 2, 5], "breach notice")
	assert_eq(
		_serials(SiegeEventStream.read(source.display_events(5, 4, 2)).events),
		PackedInt64Array([5, 6])
	)
	assert_eq(source.display_events(4, 0, 100), PackedInt64Array(), "other generation")
	var bad := packet.duplicate()
	bad[0] = 2
	assert_false(SiegeEventStream.read(bad).valid, "unknown stream version")
	assert_false(SiegeEventStream.read(packet.slice(0, packet.size() - 1)).valid, "cut")
	bad = packet.duplicate()
	bad[SiegeEventStream.HEADER + 1] = 6
	assert_false(SiegeEventStream.read(bad).valid, "event after the packet's tick")


func test_skipped_frames_keep_every_event_in_order() -> void:
	var pump := _setup(1)
	var source: SiegeTestSource = pump.source
	source.notices = {5: PackedInt64Array([SiegeEventStream.BREACH, 2])}
	# Nine ticks between two drawn frames: the view sees tick 9 and every event of 1..9.
	assert_eq(_job(pump, 9), SiegeDisplay.Result.ACCEPTED)
	var update := pump.display.take()
	assert_eq(update.frame.tick, 9, "newest snapshot")
	assert_true(update.fresh, "fresh")
	assert_eq(_amounts(update.events), _expected(1, 9), "every tick, in order")
	var serials := _serials(update.events)
	for i in serials.size():
		assert_eq(serials[i], i + 1, "serials without gaps")
	var notices := update.events.filter(
		func(item: SiegeDisplayEvent) -> bool: return item.kind == SiegeDisplayEvent.Kind.NOTICE
	)
	assert_eq(notices.size(), 1, "the breach, once")
	assert_eq(source.snapshots_built, 1, "one snapshot for nine ticks")
	_job(pump, 2)
	update = pump.display.take()
	assert_eq(update.frame.tick, 11)
	assert_eq(_amounts(update.events), _expected(10, 11), "then only what is new")
	assert_eq(update.events[0].serial, serials[-1] + 1, "serials continue")
	assert_eq(source.snapshots_built, 2, "one per job")
	assert_eq(pump.display.stats()[&"lost_events"], 0)


func test_reading_again_repeats_nothing() -> void:
	var pump := _setup(3)
	var source: SiegeTestSource = pump.source
	_job(pump, 4)
	var first := pump.display.take()
	assert_eq(_amounts(first.events), _expected(1, 4))
	var again := pump.display.take()
	assert_true(again.frame == first.frame, "the same snapshot to draw again")
	assert_false(again.fresh, "not fresh")
	assert_true(again.events.is_empty(), "no event twice")
	assert_true(pump.display.latest() == first.frame, "peek")
	# Reading the owner again with nothing new, and replaying an old packet, add nothing.
	assert_eq(pump.publish_now(), SiegeDisplay.Result.REPEATED, "nothing new")
	var old: Array[PackedInt64Array] = [source.display_events(3, 0, 100)]
	assert_eq(pump.display.publish(source.snapshot(), old), SiegeDisplay.Result.REPEATED)
	assert_true(pump.display.take().events.is_empty(), "old packet adds no events")
	assert_eq(pump.display.stats()[&"repeated_events"], _expected(1, 4).size())
	_job(pump, 1)
	assert_eq(_amounts(pump.display.take().events), _expected(5, 5))


func test_events_the_owner_dropped_are_counted_not_invented() -> void:
	var pump := _setup(1)
	var source: SiegeTestSource = pump.source
	source.retain = 5
	_job(pump, 2)
	pump.display.take()
	_job(pump, 6)  # ticks 3..8 make 7 events; the owner keeps the newest 6
	var update := pump.display.take()
	assert_eq(_amounts(update.events), _expected(3, 8).slice(1), "only what was kept")
	assert_eq(pump.display.stats()[&"lost_events"], 1, "the one dropped")


func test_breach_comes_only_from_the_owner() -> void:
	var pump := _setup(2)
	var source: SiegeTestSource = pump.source
	source.notices = {
		3: PackedInt64Array([SiegeEventStream.BREACH, 1]),
		6: PackedInt64Array([SiegeEventStream.TOWER_FELL, 4, SiegeEventStream.CAPTURE, 1])
	}
	_job(pump, 4)
	# A snapshot with a wall section at zero health but no notice: not a breach.
	assert_true(source.step())
	var snapshot := source.snapshot()
	snapshot[SiegeSnapshotLayout.HEADER + 2 * 3] = 0
	var packets: Array[PackedInt64Array] = [source.display_events(2, pump.display.cursor(), 100)]
	assert_eq(pump.display.publish(snapshot, packets), SiegeDisplay.Result.ACCEPTED)
	_job(pump, 2)
	var notices: Array = []
	for item in pump.display.take().events:
		if item.kind == SiegeDisplayEvent.Kind.NOTICE:
			notices.append([item.tick, item.notice, item.section])
	assert_eq(notices, [[3, 0, 1], [6, 3, 4], [6, 1, 1]], "exactly what the owner reported")


func test_a_new_battle_never_shows_the_old_one() -> void:
	var old := _setup(4)
	var display := old.display
	_job(old, 5)
	# The old siege's events were not taken before the battle changed: they are dropped.
	assert_true(display.begin(5), "next battle")
	assert_eq(display.latest(), null, "no old snapshot to draw")
	var update := display.take()
	assert_true(update.frame == null and update.events.is_empty(), "nothing of battle 4")
	# The old owner finishing a job on its thread after the switch is refused.
	assert_eq(_job(old, 1), SiegeDisplay.Result.STALE)
	var fresh := SiegeDisplayPump.new(SiegeTestSource.new(5), display, 5, false)
	_job(fresh, 2)
	assert_eq(_job(old, 1), SiegeDisplay.Result.STALE)
	# Mixed: a new snapshot with an old packet is refused whole.
	var mixed: Array[PackedInt64Array] = [(old.source as SiegeTestSource).display_events(4, 0, 9)]
	var snapshot: PackedInt64Array = (fresh.source as SiegeTestSource).snapshot()
	assert_eq(display.publish(snapshot, mixed), SiegeDisplay.Result.STALE)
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
	assert_eq(fresh.publish_now(), SiegeDisplay.Result.CLOSED, "closed")
	assert_eq(display.take().frame, null)


func test_refused_publishes_change_nothing() -> void:
	var pump := _setup(2)
	var source: SiegeTestSource = pump.source
	_job(pump, 3)
	source.step()
	var ahead: Array[PackedInt64Array] = [source.display_events(2, pump.display.cursor(), 100)]
	var behind := SiegeTestSource.new(2)
	for i in 3:
		behind.step()
	assert_eq(
		pump.display.publish(behind.snapshot(), ahead),
		SiegeDisplay.Result.REFUSED,
		"events ahead of the snapshot"
	)
	source.version = 99
	assert_eq(pump.publish_now(), SiegeDisplay.Result.REFUSED, "unknown protocol")
	source.version = 17
	source.abort()
	assert_eq(pump.publish_now(), SiegeDisplay.Result.REFUSED, "aborted owner")
	assert_eq(pump.display.latest().tick, 3, "last good snapshot stays")
	assert_eq(_amounts(pump.display.take().events), _expected(1, 3), "and nothing more")
	var finished := SiegeDisplayPump.new(SiegeTestSource.new(6), pump.display, 6, false)
	(finished.source as SiegeTestSource).finish_at = 2
	pump.display.begin(6)
	_job(finished, 2)
	assert_false(finished.source.call(&"step", PackedInt64Array()) as bool, "owner refuses")
	assert_eq([pump.display.latest().winner, pump.display.latest().phase], [0, 2], "outcome")


func test_overflow_drops_the_oldest() -> void:
	var pump := _setup(1)
	var ticks := SiegeDisplay.MAX_PENDING  # about MAX_PENDING events, never taken
	for i in 8:
		_job(pump, ticks / 8)
	var events := pump.display.take().events
	var total := _expected(1, ticks).size()
	assert_eq(events.size(), SiegeDisplay.MAX_PENDING, "capped")
	assert_eq(pump.display.stats()[&"overflowed"], total - SiegeDisplay.MAX_PENDING)
	assert_eq(events[-1].serial, total, "newest kept")


func test_threaded_owner_and_drawing_frames() -> void:
	var source := SiegeTestSource.new(9)
	source.notices = {40: PackedInt64Array([SiegeEventStream.BREACH, 3])}
	var display := SiegeDisplay.new()
	display.begin(9)
	var pump := SiegeDisplayPump.new(source, display, 9)
	var seen := PackedInt64Array()
	var last_serial := 0
	var last_tick := 0
	for job in 30:
		pump.start(1 + job % 4)  # 1..4 ticks a frame, as after a hitch
		for read in 3:  # the view reads while the worker runs, then again
			var update := display.take()
			if update.frame != null:
				assert_true(update.frame.tick >= last_tick, "snapshots never go back")
				last_tick = update.frame.tick
			for item in update.events:
				assert_eq(item.serial, last_serial + 1, "in order, no repeats")
				last_serial = item.serial
				assert_true(item.tick <= last_tick, "no event ahead of its snapshot")
			seen.append_array(_amounts(update.events))
		pump.wait()
	var update := display.take()
	seen.append_array(_amounts(update.events))
	last_serial = update.events[-1].serial if not update.events.is_empty() else last_serial
	assert_eq(update.frame.tick, 73, "every tick ran (30 jobs of 1..4)")
	assert_eq(seen, _expected(1, 73), "every event once, in order")
	assert_eq(last_serial, _expected(1, 73).size() + 1, "and the breach")
	assert_eq(source.snapshots_built, 30, "one snapshot per job, not per tick")
	assert_eq(pump.refused, 0)
	assert_eq(display.stats()[&"lost_events"], 0)
