extends TestCase
## The production pair (regular campaign settings) is in test_session_campaign.
## Only these targeted variants force rare conditions; no live state is edited
## after bootstrap. Snapshots include combat and speech RNG, all speaker fields,
## and ordered TALK events (origin, speaker, style, text/plain, priority, wink).
const Campaign = preload("res://tests/sim/test_session_campaign.gd")
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Recorder = preload("res://tools/siege_baseline/session_snapshot.gd")
const GEN := 1753

var fixture := Campaign.new()


func _start(world: SimWorld) -> SiegeSession:
	var before := Recorder.new().capture(world, GEN)
	var owner := SiegeSession.start_expedition(world, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_true(owner == null)
		return null
	assert_true(owner != null, "speech import refused")
	if owner != null:
		assert_true(owner.snapshot() == before)
	assert_true(Recorder.new().capture(world, GEN) == before)
	assert_empty(fixture.failures)
	return owner


func _compare(w: SimWorld, owner: SiegeSession) -> bool:
	var a := Recorder.new().capture(w, GEN)
	var b := owner.snapshot()
	if a == b:
		return true
	for j in mini(a.size(), b.size()):
		if a[j] != b[j]:
			fail("talk %d t%d [%d]: %d != %d" % [w.rng_seed, w.tick, j, a[j], b[j]])
			return false
	fail("talk t%d: sizes %d/%d" % [w.tick, a.size(), b.size()])
	return false


func test_reject_started_dialogue_without_partial_import() -> void:
	var w := fixture._ridge(GameDB.load_default(20), 71, true)
	var before := w.talk.dice.state
	w.talk.note(w.squads[0], &"waiting")
	assert_true(SiegeSession.start_expedition(w, GEN) == null)
	assert_eq(w.talk.dice.state, before)
	assert_eq(w.talk.pending.size(), 1)
	assert_eq(w.tick, 0)


func _awareness(seed_value: int, effects: bool, brave: bool) -> void:
	var db := GameDB.load_default(20)
	var w := fixture._ridge(db, seed_value, true)
	w.talk.awareness_effects = effects
	var r := w.talk.rules
	r.order_spam = 1
	r.aware_permille = 1000
	r.aware_max = 15
	r.aware_positive = 100 if brave else 0
	r.aware_negative = 0 if brave else 100
	db.rules.morale.rout_resolve = 200
	db.rules.troops.rally_attackers = 1
	db.rules.troops.broken_resolve = 0
	var owner := _start(w)
	if owner == null:
		return
	var orders := fixture._orders(w)
	assert_empty(fixture.failures)
	var dice := w.talk.dice.state
	var heard := PackedInt32Array()
	for tick in 14:
		assert_true(owner.step(orders if tick == 0 else PackedInt64Array()))
		w.step()
		if not _compare(w, owner):
			return
		if tick == 0:
			for e in w.events:
				if e.type == SimEvent.Type.TALK and e.amount == BattleTalk.Style.ODD:
					heard.append(e.source_id)
	assert_eq(heard.slice(0, 12), PackedInt32Array(range(18, 30)))
	assert_true(w.talk.dice.state != dice)
	assert_true(w.talk.awakened > 0)
	assert_true(w.talk.stats.has("aware_first"))
	assert_eq(w.talk.stats.has("aware_rally"), effects and brave)
	var shocked := false
	var encouraged := false
	for s in w.squads:
		if s.awareness == 3:
			shocked = shocked or s.shock > 0
			encouraged = encouraged or s.heart > 0
	assert_eq(shocked, effects and not brave)
	assert_eq(encouraged, effects and brave)


func test_brave_rally() -> void:
	_awareness(71, true, true)


func test_dread_shock() -> void:
	_awareness(1785, true, false)


func test_legacy_dialogue_without_morale_effects() -> void:
	_awareness(71, false, true)


func test_conversation_loses_reply_when_participant_dies() -> void:
	var db := Lean.old_numbers(GameDB.load_default(20))
	var w := fixture._ridge(db, 1785, true)
	# Same Ridge battle; test-only catalog guarantees a two-way exchange
	# still in progress when the answering squad is eliminated.
	w.talk.rules.step_ticks = 300
	w.talk.rules.cooldown_ticks = 18
	w.talk.rules.reply_range = 3000
	for topic in TalkCatalog.SITUATIONS:
		var plan := TalkCatalog.Talk.new()
		plan.openers.assign(db.talk.profiles.keys())
		plan.situation = topic
		for role: StringName in [&"opener", &"reply"]:
			var step := TalkCatalog.Step.new()
			step.by = role
			step.side = &"enemy"
			step.text = String(role)
			plan.steps.append(step)
		db.talk.talks[topic] = [plan]
	var owner := _start(w)
	if owner == null:
		return
	var packet := fixture._orders(w)
	assert_empty(fixture.failures)
	var checked := false
	for tick in 1406:
		var canceled: BattleTalk.Chat = null
		for chat in w.talk.chats:
			if chat.next_tick == w.tick + 1 and w.get_squad(chat.squads[&"reply"]) == null:
				canceled = chat
		assert_true(owner.step(packet if tick == 0 else PackedInt64Array()))
		w.step()
		if canceled != null:
			assert_false(canceled in w.talk.chats)
			checked = true
		if canceled != null or w.tick == 968 or not w.talk.chats.is_empty() and w.tick % 40 == 0:
			if not _compare(w, owner):
				return
	assert_true(checked)
