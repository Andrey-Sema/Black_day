extends TestCase
## Genuine Ridge commands: no injected camp, fake free slot or forced deadline.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://tools/siege_baseline/session_snapshot.gd")
const Fixture = preload("res://tests/sim/test_session_campaign.gd")
const Site = preload("res://tests/sim/test_story_field_camp.gd")
const C = SiegeSession.Command


func _build(w: SimWorld, owner: SiegeSession, index: int) -> bool:
	var key := StoryFieldCamp.BUILDINGS[index]
	var pos := Site.new()._site(w, key)
	assert_true(pos.is_finite())
	assert_true(w.queue_command(AssaultPlayerCommand.build_camp(w.tick + 1, key, pos)))
	var packet := PackedInt64Array([C.BUILD_CAMP, index, pos.x, pos.y])
	if index > 0:
		var before := owner.snapshot()
		assert_false(owner.step(PackedInt64Array([C.BUILD_CAMP, index - 1, pos.x, pos.y])))
		assert_true(owner.snapshot() == before)
	return owner.step(packet)


func _replace(w: SimWorld, owner: SiegeSession) -> bool:
	assert_true(w.queue_command(AssaultPlayerCommand.hire_engine(w.tick + 1, &"ladder")))
	return owner.step(PackedInt64Array([C.BUY_ENGINE, SiegeSession.ENGINES.find(&"ladder")]))


func _dispatch(w: SimWorld, owner: SiegeSession) -> bool:
	var machine := w.siege.machines.back() as SiegeMachine
	var site := w.siege.fortress.gate_index
	assert_eq(machine.profile.id, &"ladder")
	assert_true(w.queue_command(AssaultPlayerCommand.order_engine(w.tick + 1, machine.id, site)))
	return owner.step(PackedInt64Array([C.ADVANCE_ENGINE, machine.id, site, 0]))


func _run_day(db: GameDB, state: CampaignState, day: Day, gen: int, first: bool) -> SimWorld:
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var owner := day.session
	var recorder := Recorder.new()
	var fixture := Fixture.new()
	var orders := fixture._orders(w)
	assert_empty(fixture.failures)
	var bought := false
	var sent := false
	assert_true(recorder.capture(w, gen) == owner.snapshot())
	for t in range(1, w.siege.assault_end + 1):
		var valid := false
		if t == 1:
			valid = owner.step(orders)
		elif first and t < 6:
			valid = _build(w, owner, t - 2)
		elif first and not bought and w.assault_player.engine_room(w) > 0:
			bought = true
			valid = _replace(w, owner)
		elif bought and not sent:
			sent = true
			valid = _dispatch(w, owner)
		else:
			valid = owner.step()
		if not valid:
			fail("command refused t%d" % t)
			return null
		w.step()
		var a := recorder.capture(w, gen)
		var b := owner.snapshot()
		if a != b:
			for j in mini(a.size(), b.size()):
				if a[j] != b[j]:
					fail("day %d t%d [%d] %d != %d" % [gen, t, j, a[j], b[j]])
					return null
			fail("length mismatch at %d" % t)
			return null
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	if first:
		assert_true(sent)
		assert_eq(w.assault_player.field_camp.entries.size(), 4)
	var report: Dictionary = owner._native.call(&"receipt", gen, w.tick)
	assert_eq(report.engines, w.assault_player.engine_purchases)
	assert_eq(report.camp_spent, w.assault_player.field_camp.spent)
	assert_eq(report.camp_stock, w.assault_player.field_camp.powder_left)
	for kind in w.assault_player.field_camp.entries:
		var machine: SiegeMachine = w.assault_player.field_camp.entries[kind]
		var i := StoryFieldCamp.BUILDINGS.find(kind)
		assert_eq(report.camp_sites[i], machine.pos)
		assert_eq(report.camp_hp[i], machine.hp)
	return w


func _campaign(seed_value: int, days: int) -> void:
	var db := Lean.load_db()
	var story := StoryProfile.new()
	story.completed.append(db.story.start)
	var state := story.prepare(db, "ridge_pass")
	state.seed_value = seed_value
	var other := StoryCodec.decode(StoryCodec.encode(story), db)
	for i in days:
		var gen := seed_value * 10 + i
		assert_true(CampaignBattle.begin(story.battle, false))
		assert_true(CampaignBattle.begin(other.battle, false))
		var owner := Day.new()
		var ok := owner.begin(other.battle, db, gen)
		if not NativeBridge.enabled or not NativeBridge.available():
			assert_false(ok)
			return
		if not ok:
			fail("cold start rejected %d" % gen)
			return
		var result := _run_day(db, story.battle, owner, gen, i == 0)
		if result == null:
			return
		assert_eq(result.tick, 2943 if seed_value == 71 and i == 1 else 3800)
		var plan := result.assault_player.director.policy
		if seed_value == 71:
			if i == 1:
				assert_eq(plan, ExpeditionDirector.Plan.RAID)
				assert_eq(result.assault_player.field_camp.inherited.size(), 4)
		else:
			assert_eq(plan, ExpeditionDirector.Plan.RAID + seed_value - 1522)
		assert_true(CampaignBattle.settle(story.battle, result))
		assert_true(owner.settle(other.battle, gen))
		assert_false(owner.settle(other.battle, gen))
		var save := StoryCodec.encode(other)
		assert_true(save == StoryCodec.encode(story))
		if i + 1 < days:
			story = StoryCodec.decode(StoryCodec.encode(story), db)
			other = StoryCodec.decode(save, db)


func test_camp_after_save_load_and_new_orders() -> void:
	_campaign(71, 2)


func test_raid() -> void:
	_campaign(1522, 1)


func test_sweep() -> void:
	_campaign(1523, 1)


func test_breakout() -> void:
	_campaign(1524, 1)
