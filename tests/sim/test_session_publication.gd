extends TestCase
const Orders = preload("res://src/core/siege_live_orders.gd")
const Mirror = preload("res://src/core/siege_projection.gd")
const Bridge = preload("res://src/sim/siege/siege_publication.gd")
const Scenario = preload("res://tests/sim/test_session_campaign.gd")
const GEN := 211
const FIELDS := [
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


func test_slow_reader_does_not_lose_order_or_replay_messages() -> void:
	var db := GameDB.load_default(20)
	var fixture := Scenario.new()
	var w := fixture._ridge(db, 71, true)
	var owner := SiegeSession.start_expedition(w, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_true(owner == null)
		return
	var bridge := Bridge.new()
	assert_true(bridge.connect_owner(owner, w))
	assert_false(Bridge.new().connect_owner(owner, w))
	var initial := bridge.state()
	var stale: Dictionary = owner._native.call(&"display_state", GEN + 1)
	assert_true(stale.is_empty())
	assert_false(initial.is_empty())
	assert_eq((initial.actors as PackedFloat64Array).size(), w.units.size() * 23)
	var view := fixture._ridge(db, 71, true)
	var projection := Mirror.new()
	assert_true(projection.prepare(view))
	var commands := fixture._orders(w)
	var sent := PackedInt64Array()
	for cmd: SimCommand in w._pending:
		if not Orders.queue(view, owner, cmd, sent):
			fail("command refused at entry: " + cmd.get_kind())
			return
	assert_true(sent == commands)
	view._pending.clear()
	var expected: Array[SimEvent] = []
	var ticks := PackedInt64Array()
	var speech := false
	var breach := false
	var cursor := 0
	for t in range(1, 1801):
		if not owner.step(commands if t == 1 else PackedInt64Array()):
			fail("tick %d rejected" % t)
			return
		w.step()
		expected.append_array(w.events)
		for e in w.events:
			ticks.append(t)
		if t % 360 != 0:
			continue
		if not _check(bridge, expected, ticks, cursor, w.tick):
			return
		var p := bridge.pending()
		var state := bridge.state()
		assert_eq(p.through, state.through)
		if not projection.project(view, owner._types, state):
			fail("projection stopped t%d" % t)
			return
		assert_eq(view.units.size(), w.units.size())
		assert_eq(view.squads.size(), w.squads.size())
		assert_eq(view.siege.shots.size(), w.siege.shots.size())
		assert_eq(view.projectiles.active.size(), w.projectiles.active.size())
		for unit in view.units:
			var other := w.get_unit(unit.id)
			if (
				other == null
				or unit.pos != other.pos
				or unit.prev_pos != other.prev_pos
				or unit.hp != other.hp
			):
				fail("actor %d t%d" % [unit.id, t])
				return
		for item: Array in p.order:
			if item[2] == &"notice" and item[3] == 0:
				breach = true
		for event in expected:
			if event.type == SimEvent.Type.TALK:
				speech = true
		cursor = p.through
		assert_false(bridge.acknowledge(GEN + 1, cursor))
		assert_false(bridge.acknowledge(GEN, cursor + 1))
		assert_true(bridge.acknowledge(GEN, cursor))
		assert_true((bridge.pending().events as Array).is_empty())
		expected.clear()
		ticks.clear()
	assert_true(speech)
	assert_true(breach)
	assert_true(cursor > 0)
	assert_eq(initial.tick, 0)


func _check(
	bridge: RefCounted, expected: Array[SimEvent], ticks: PackedInt64Array, cursor: int, now: int
) -> bool:
	var p: Dictionary = bridge.call(&"pending")
	if p.is_empty():
		fail("empty stream @%d" % now)
		return false
	assert_eq(p.after, cursor)
	assert_eq(p.tick, now)
	var got: Array[SimEvent] = p.events
	if got.size() != expected.size():
		fail("combat count %d/%d" % [got.size(), expected.size()])
		return false
	for item: Array in p.order:
		cursor += 1
		assert_eq(item[0], cursor)
		if item[2] == &"combat":
			assert_eq(ticks[item[3]], item[1])
	for i in expected.size():
		for key: String in FIELDS:
			if got[i].get(key) != expected[i].get(key):
				fail(
					(
						"%s at t%d: %s vs %s"
						% [key, ticks[i], str(got[i].get(key)), str(expected[i].get(key))]
					)
				)
				return false
	return true
