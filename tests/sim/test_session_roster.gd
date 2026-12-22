extends TestCase
## Isolate the opening roster from the command tape. Start through a real story
## profile, not a set of hand-spawned squads. The reference has no native AI.
const Recorder = preload("res://tools/siege_baseline/session_snapshot.gd")
const GEN := 458


func _ridge() -> SimWorld:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var profile := StoryProfile.new()
	profile.completed.append(db.story.start)
	var state := profile.prepare(db, "ridge_pass")
	state.seed_value = 71
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	replay.setup["talk"] = false
	var w := BattleSetup.from_replay(db, replay)
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	return w


func _launch(w: SimWorld) -> SiegeSession:
	var before := w.checksum()
	var owner := SiegeSession.start_expedition(w, GEN)
	assert_eq(w.checksum(), before)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_true(owner == null)
		return null
	if owner == null:
		fail("real roster was refused")
		return null
	assert_true(Recorder.new().capture(w, GEN) == owner.snapshot())
	return owner


func test_reject_pending_command_or_partial_mutation_before_import() -> void:
	var w := _ridge()
	var b := w.units[0]
	b.cooldown_ticks = 1
	assert_true(SiegeSession.start_expedition(w, GEN) == null)
	b.cooldown_ticks = 0
	var s := w.squads[0]
	s.hero_gear = 1
	assert_true(SiegeSession.start_expedition(w, GEN) == null)
	s.hero_gear = 0
	var ids := PackedInt32Array([w.allied_squads(1)[0].id])
	assert_true(w.queue_command(AttackMoveCommand.create(1, ids, w.siege.keep.point)))
	assert_true(SiegeSession.start_expedition(w, GEN) == null)
	w.step()
	assert_eq(w.tick, 1)


func test_partial_health_and_real_rampart_slots_survive_capture() -> void:
	var w := _ridge()
	var occupied := 0
	for s in w.squads:
		if s.wall_section >= 0:
			occupied += 1
			s.members[0].hp -= 1
	assert_true(occupied > 1)
	var owner := _launch(w)
	if owner == null:
		return
	var initial := owner.snapshot()
	for s in w.squads:
		if s.wall_section < 0:
			continue
		var b := s.members[0]
		b.pos = s.members[1].pos
		b.prev_pos = b.pos
		b.rampart_slot = b.pos
		w.grid.move(b)
		assert_true(SiegeSession.start_expedition(w, GEN) == null)
		assert_true(owner.snapshot() == initial)
		return


func test_innate_windows_emit_real_arrows_not_extra_troops() -> void:
	var w := _ridge()
	# Move the existing captain inside the range of just one gatehouse.
	var turret := w.siege.works.ring_towers[4]
	var s := w.get_squad(27)
	assert_eq(s.def.id, &"captain")
	var actor := s.members[0]
	s.anchor = turret.ground + Vector2(turret.profile.reach - 8, 0)
	s.prev_anchor = s.anchor
	actor.pos = s.anchor
	actor.prev_pos = actor.pos
	w.grid.move(actor)
	var owner := _launch(w)
	if owner == null:
		return
	assert_true(owner.step())
	w.step()
	var arrows := 0
	for event in w.events:
		if event.type == SimEvent.Type.FIRE and event.source_id == -1:
			assert_eq(event.source_team, 0)
			arrows += 1
	assert_eq(arrows, 4, "both towers of the gatehouse")
	assert_eq(w.units.size(), 192)
	assert_true(Recorder.new().capture(w, GEN) == owner.snapshot())


func test_destroyed_gatehouse_has_no_footprint_or_fire_clock() -> void:
	var w := _ridge()
	var turret := w.siege.works.ring_towers[4]
	assert_true(w.siege.works.damage_tower(turret, turret.hp))
	assert_eq(w.siege.works.standing_ring, 5)
	var owner := _launch(w)
	if owner == null:
		return
	assert_true(owner.step())
	w.step()
	assert_eq(turret.ready_at, 0)
	assert_true(Recorder.new().capture(w, GEN) == owner.snapshot())
