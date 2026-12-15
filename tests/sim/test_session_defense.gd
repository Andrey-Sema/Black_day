extends TestCase
## StoryProfile's unmodified first defense. No staging army, fake map, scripted
## wave, overridden seed, disabled chatter or replay modifiers.
const Recorder = preload("res://tools/siege_baseline/session_snapshot.gd")
const Trial = preload("res://src/sim/siege/siege_session_director.gd")
const GEN := 1461
const Day = preload("res://src/sim/siege/siege_session_day.gd")


func _defense() -> SimWorld:
	var db := GameDB.load_default(20)
	var state := StoryProfile.new().prepare(db, "raven_keep")
	assert_true(CampaignBattle.begin(state, false))
	return BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))


func test_fresh_raven_keep_defense_import() -> void:
	var source := _defense()
	assert_true(source.commander != null and source.commander.west_front)
	assert_true(source.talk != null)
	assert_eq(source.siege.ring_turrets.towers.size(), 8)
	assert_eq(source.siege.towers.size(), 3)
	assert_eq(source.siege.traps.size(), 3)
	assert_eq(source.squads.size(), 12)
	assert_eq(source.units.size(), 72)
	assert_eq(source.commander.waves, 0)
	assert_eq(source.siege.machines.size(), 0)
	assert_eq(source.opening.kind, "reserve")
	var original := Recorder.new().capture(source, GEN)
	var owner := SiegeSession.start_defense(source, GEN)
	assert_true(original == Recorder.new().capture(source, GEN))
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_true(owner == null)
		return
	if owner == null:
		fail("Real day-one import refused")
		return
	var reference := _defense()
	assert_true(owner.snapshot() == Recorder.new().capture(reference, GEN))
	assert_false(owner.step(PackedInt64Array([SiegeSession.Command.HIRE, 0])))
	assert_true(owner.snapshot() == original)
	assert_true(Recorder.new().capture(source, GEN) == original)


func test_reject_running_director_and_out_of_phase_opening() -> void:
	var world := _defense()
	world.opening.complete = true
	assert_true(SiegeSession.start_defense(world, GEN) == null)
	world.opening.complete = false
	world.step()
	assert_eq(world.commander.waves, 1)
	assert_true(world.units.size() > 72)
	assert_true(world.siege.machines.size() > 0)
	assert_true(SiegeSession.start_defense(world, GEN) == null)


func _bits(value: float) -> int:
	var bytes := PackedFloat64Array([value]).to_byte_array()
	return bytes.decode_s64(0)


func _plan(world: SimWorld) -> PackedInt64Array:
	var d := world.commander
	var c := world.camp
	var result := PackedInt64Array(
		[
			d.budget,
			d.spent,
			d.west_spent,
			d.main_section,
			d.next_wave,
			d.plan.kind,
			c.spent,
			c.stakes,
			world.siege.engine_rate,
			c.buildings.size()
		]
	)
	for kind in c.buildings:
		result.append(EnemyCamp.BUILDINGS.find(kind))
	result.append(c.tents.size())
	for tent in c.tents:
		result.append(EnemyCamp.BRANCHES.find(StringName(str(tent["branch"]))))
		result.append(DataConvert.to_int(tent["level"]))
		result.append(DataConvert.to_int(tent["spent"]))
	for engine in world.siege.machines:
		result.append_array(
			PackedInt64Array(
				[
					1,
					Trial.ENGINES.find(engine.profile.id),
					engine.target_section,
					_bits(engine.pos.x),
					_bits(engine.pos.y),
					_bits(engine.march_x),
					engine.hp,
					engine.bearers
				]
			)
		)
	for squad in world.allied_squads(1):
		result.append_array(
			PackedInt64Array(
				[
					0,
					Trial.kinds().find(squad.def.id),
					squad.assault_lane,
					_bits(squad.anchor.x),
					_bits(squad.anchor.y),
					_bits(squad.march_x),
					0,
					-1
				]
			)
		)
	return result


func test_camp_and_first_two_front_purchases_against_real_director() -> void:
	var source := _defense()
	var owner := SiegeSession.start_defense(source, GEN)
	var reference := _defense()
	var observed := PackedInt64Array()
	reference.step(
		func(tag: StringName) -> void:
			if tag == &"director":
				observed.append_array(_plan(reference))
	)
	assert_eq(reference.commander.waves, 1)
	assert_eq(reference.siege.machines.size(), 9)
	assert_eq(reference.allied_squads(1).size(), 8)
	assert_eq(reference.camp.tents.size(), 2)
	assert_true(observed.size() > 100)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_true(owner == null)
		return
	if owner == null or not owner.frame().has("first_wave"):
		fail("Real first-wave plan refused")
		return
	var planned: PackedInt64Array = owner.frame()["first_wave"]
	assert_eq(planned.size(), observed.size())
	for i in mini(planned.size(), observed.size()):
		if planned[i] != observed[i]:
			fail("First wave field %d: native %d != reference %d" % [i, planned[i], observed[i]])
			return
	planned.clear()
	var again: PackedInt64Array = owner.frame()["first_wave"]
	assert_true(observed == again)
	assert_true(Recorder.new().capture(source, GEN) == owner.snapshot())


func test_both_fronts_repeated_purchases_and_reserves() -> void:
	var db := GameDB.load_default(20)
	var story := StoryProfile.new()
	var other := StoryProfile.new()
	var state := story.prepare(db, "raven_keep")
	var target := other.prepare(db, "raven_keep")
	assert_true(CampaignBattle.begin(state, false))
	assert_true(CampaignBattle.begin(target, false))
	var day := Day.new()
	var admitted := day.begin(target, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("First wave unsupported")
		return
	var before_day := CampaignCodec.encode(target)
	assert_false(day.settle(target, GEN))
	var owner := day.session
	var reference := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	reference.native = null
	reference.grid.target_mirror = null
	reference.soldier_batch = null
	for i in reference.siege.assault_end:
		reference.step()
		if not owner.step() or owner.snapshot() != Recorder.new().capture(reference, GEN):
			fail("Defense mismatch: tick %d" % (i + 1))
			return
		if i == 0:
			assert_eq(reference.units.size(), 132)
			assert_eq(reference.siege.machines.size(), 9)
		if i == 509:
			assert_eq(reference.get_squad(17).wall_section, 60)
			assert_true(reference.siege.fortress.segment(60).captured)
			assert_eq(reference.get_squad(18).wall_section, -1)
		if i == 599:
			assert_eq(reference.get_squad(17).wall_section, -1)
			assert_eq(reference.get_squad(18).wall_section, 60)
		if i == 684:
			assert_true(reference.get_squad(17).target_squad_id > 0)
			assert_false(reference.siege.machines[4].active())
			assert_eq(reference.tick + 1, reference.commander.next_wave)
		if i == 685:
			assert_eq(reference.commander.waves, 2)
			assert_eq(reference.commander.spent, 2570)
			assert_eq(reference.commander.west_spent, 1390)
			assert_eq(reference.commander.ruses.target, 5)
			assert_eq(reference.siege.crown_reserves_left, 3)
		if i == 1099:
			assert_eq(reference.siege.crown_reserves_left, 2)
		if i == 1259:
			assert_eq(reference.get_squad(15).wall_section, 8)
			assert_eq(reference.siege.crown_reserves_left, 1)
		if i == 1369:
			assert_eq(reference.get_squad(15).wall_section, -1)
			assert_true(reference.commander.ruses.turned)
			assert_eq(reference.tick + 1, reference.commander.next_wave)
		if i == 1370:
			assert_eq(reference.commander.waves, 3)
			assert_eq(reference.commander.spent, 4035)
			assert_eq(reference.commander.west_spent, 1930)
		if i == 1459:
			assert_eq(reference.siege.fortress.segment(52).hp, 0)
		if i == 4962:
			assert_true(reference.get_squad(7).talk_flags & BattleTalk.SAID_NO_AMMO != 0)
		if i == 6239:
			assert_eq(reference.units.size(), 140)
			assert_eq(reference.siege.crown_reserves_left, 0)
	assert_eq(reference.tick, 6285)
	assert_eq(reference.get_winner(), 0)
	assert_eq(reference.units.size(), 138)
	var before := owner.snapshot()
	assert_false(owner.step())
	assert_true(owner.snapshot() == before)
	assert_true(CampaignCodec.encode(target) == before_day)
	_settle_day(day, story, other, reference, db)


func _settle_day(
	day: Day, story: StoryProfile, other: StoryProfile, reference: SimWorld, db: GameDB
) -> void:
	var target := other.battle
	var before := CampaignCodec.encode(target)
	assert_false(day.settle(story.battle, GEN))
	assert_false(day.settle(target, GEN + 1))
	target.gold += 1
	assert_false(day.settle(target, GEN))
	target.gold -= 1
	assert_true(before == CampaignCodec.encode(target))
	assert_true(CampaignBattle.settle(story.battle, reference))
	assert_true(day.settle(target, GEN))
	var night := StoryCodec.encode(other)
	assert_true(night == StoryCodec.encode(story), "Defense settlement differs")
	assert_eq(target.phase, CampaignState.Phase.NIGHT)
	assert_eq(target.gold, 4584)
	assert_false(day.settle(target, GEN))
	assert_true(night == StoryCodec.encode(other))
	assert_true(CampaignBattle.raid_due(target))
	var loaded := StoryCodec.decode(night, db)
	if loaded == null or loaded.battle == null:
		fail("Night checkpoint could not be reopened")
		return
	assert_true(CampaignBattle.begin(loaded.battle, true))
	assert_true(CampaignBattle.begin(story.battle, true))
	assert_eq(loaded.battle.phase, CampaignState.Phase.RAID)
	assert_true(StoryCodec.encode(loaded) == StoryCodec.encode(story), "Night raid differs")
	_fight_raid(db, loaded, story)


func _fight_raid(db: GameDB, profile: StoryProfile, reference: StoryProfile) -> void:
	var session := Day.new()
	var target := profile.battle
	var generation := GEN + 1
	if not session.begin(target, db, generation):
		fail("Rejected the genuine first-night raid")
		return
	var sim := BattleSetup.from_replay(db, CampaignBattle.scenario(reference.battle, db))
	sim.native = null
	sim.grid.target_mirror = null
	sim.soldier_batch = null
	var recorder := Recorder.new()
	var owner := session.session
	assert_true(sim.camp.asleep)
	assert_eq(sim.units.size(), 68)
	assert_eq(sim.siege.machines.size(), 4)
	assert_true(owner.snapshot() == recorder.capture(sim, generation))
	assert_false(session.settle(target, generation))
	for tick in range(1, sim.siege.assault_end + 1):
		sim.step()
		if not owner.step() or recorder.capture(sim, generation) != owner.snapshot():
			fail("Raid mismatch: tick %d" % tick)
			return
		if tick == 1:
			assert_eq(sim.commander.spent, 1910)
			assert_eq(sim.commander.raid_smoke_squad, 15)
			assert_eq(sim.allied_squads(1).size(), 9)
		if tick == 821:
			assert_eq(sim.commander.raid_smoke_squad, -1)
			assert_eq(sim.commander.smoke_until, 961)
	assert_eq(sim.tick, 3257)
	assert_eq(sim.get_winner(), 0)
	assert_eq(sim.supplies.found_gold, 279)
	assert_false(owner.step())
	assert_false(session.settle(target, GEN))
	assert_true(CampaignBattle.settle(reference.battle, sim))
	assert_true(session.settle(target, generation))
	assert_false(session.settle(target, generation))
	assert_true(StoryCodec.encode(profile) == StoryCodec.encode(reference), "Raid result differs")
	assert_false(CampaignBattle.raid_due(target))
	assert_true(target.advance())
	assert_true(reference.battle.advance())
	assert_eq(target.day, 2)
	assert_eq(target.phase, CampaignState.Phase.MORNING)
	assert_true(StoryCodec.encode(profile) == StoryCodec.encode(reference), "Day 2 differs")
	var morning := StoryCodec.encode(profile)
	_second_day(db, profile, reference)
	_repair_case(db, morning, false)
	# Force the rare branch on an isolated ruleset only; both the genuine
	# unmodified paid morning and the no-purchase path above run first.
	var forced := GameDB.load_default(20)
	forced.rules.events.king_chance = 10000
	forced.rules.events.king_chance_cap = 10000
	_repair_case(forced, morning, true)
	_repair_case(forced, morning, true, true)


func _second_day(db: GameDB, profile: StoryProfile, reference: StoryProfile) -> void:
	# No repairs, purchases or overrides. Both first-night breaches, the lost
	# warehouse, hunger, camp and the director's marks come from settlement.
	var target := profile.battle
	assert_true(CampaignBattle.begin(reference.battle, false))
	assert_true(CampaignBattle.begin(target, false))
	var sim := BattleSetup.from_replay(db, CampaignBattle.scenario(reference.battle, db))
	sim.native = null
	sim.grid.target_mirror = null
	sim.soldier_batch = null
	var session := Day.new()
	var generation := GEN + 2
	if not session.begin(target, db, generation):
		fail("Rejected defense after the first raid")
		return
	var owner := session.session
	var recorder := Recorder.new()
	assert_true(owner.snapshot() == recorder.capture(sim, generation))
	assert_eq(sim.units.size(), 62)
	assert_true(sim.supplies.hungry)
	assert_eq(sim.siege.powder_hp, 0)
	assert_eq(sim.camp.buildings.size(), 2)
	assert_eq(sim.siege.fortress.segment(9).hp, 0)
	assert_eq(sim.siege.fortress.segment(44).hp, 0)
	assert_false(session.settle(target, generation))
	for tick in range(1, sim.siege.assault_end + 1):
		sim.step()
		if not owner.step() or recorder.capture(sim, generation) != owner.snapshot():
			fail("Day two mismatch: tick %d" % tick)
			return
		if tick == 1:
			assert_eq(sim.camp.buildings.size(), 4)
			assert_true(sim.camp.has_building(sim, "infirmary"))
			assert_eq(sim.commander.budget, 6012)
			assert_eq(sim.commander.plan.kind, AttackPlan.Kind.SPADE)
			assert_eq(sim.units.size(), 160)
		if tick == 1371:
			assert_eq(sim.commander.waves, 3)
			assert_eq(sim.commander.spent, 5980)
			assert_eq(sim.commander.west_spent, 2700)
		if sim.get_winner() >= 0:
			break
	assert_eq(sim.tick, 1521)
	assert_eq(sim.get_winner(), 1)
	assert_false(owner.step())
	assert_true(CampaignBattle.settle(reference.battle, sim))
	assert_true(session.settle(target, generation))
	assert_false(session.settle(target, generation))
	assert_eq(target.phase, CampaignState.Phase.DEFEAT)
	assert_eq(target.gold, 5621)
	assert_true(StoryCodec.encode(profile) == StoryCodec.encode(reference), "Day 2 loss differs")


func _repair_case(db: GameDB, morning: String, forced: bool, ordered := false) -> void:
	var profile := StoryCodec.decode(morning, db)
	var reference := StoryCodec.decode(morning, db)
	if profile == null or reference == null:
		fail("Cannot reopen paid morning")
		return
	for story: StoryProfile in [profile, reference]:
		var state := story.battle
		assert_eq(state.gold, 5621)
		assert_eq(state.squad_cap(), 15)
		assert_eq(state.roster.size(), 11)
		CampaignFort.repair_all(state, db)
		assert_eq(state.gold, 3122)
		for j in 4:
			assert_eq(state.hire(db, &"archer"), "")
		assert_eq(state.gold, 2402)
		var paid := CampaignCodec.encode(state)
		assert_false(state.hire(db, &"archer").is_empty())
		assert_true(paid == CampaignCodec.encode(state))
		assert_true(CampaignBattle.begin(state, false))
	var sim := BattleSetup.from_replay(db, CampaignBattle.scenario(reference.battle, db))
	sim.native = null
	sim.grid.target_mirror = null
	sim.soldier_batch = null
	assert_eq(sim.units.size(), 94)
	assert_eq(sim.siege.fortress.segment(9).hp, 0)
	# Section 44 was the ordinary breach checked before purchases in
	# _second_day. Gate 9 alone is locked behind the staffed forge.
	assert_true(sim.siege.fortress.segment(9).gate)
	var restored := sim.siege.fortress.segment(44)
	assert_false(restored.gate)
	assert_eq(restored.max_hp, 850)
	assert_eq(restored.hp, restored.max_hp)
	for tower in sim.siege.ring_turrets.towers:
		assert_eq(tower.hp, tower.max_hp(sim.siege.catalog))
	var trial := Day.new()
	var generation := GEN + 3 + int(forced) + int(ordered)
	if not trial.begin(profile.battle, db, generation):
		fail("Rejected second morning after repair and purchases")
		return
	var owner := trial.session
	var recorder := Recorder.new()
	assert_true(owner.snapshot() == recorder.capture(sim, generation))
	for tick in range(1, sim.siege.assault_end + 1):
		var packet := PackedInt64Array()
		if ordered and tick in [1792, 1793]:
			var mode := SimSquad.FireMode.HOLD_FIRE if tick == 1792 else SimSquad.FireMode.AT_WILL
			var command := SetFireModeCommand.create(tick, PackedInt32Array([14]), mode)
			assert_true(sim.queue_command(command))
			var op := (
				SiegeSession.Command.HOLD_FIRE if tick == 1792 else SiegeSession.Command.FREE_FIRE
			)
			packet.append_array(PackedInt64Array([op, 14]))
		sim.step()
		if not owner.step(packet) or recorder.capture(sim, generation) != owner.snapshot():
			fail("Paid morning, forced=%s: mismatch tick %d" % [forced, tick])
			return
		if tick == 2832 and ordered:
			assert_eq(sim.siege.keep.hp, 333)
			assert_eq(sim.get_winner(), SimWorld.NO_WINNER)
		if tick in [1592, 1792, 1992]:
			_check_king(sim, forced, ordered)
		if sim.get_winner() >= 0:
			break
	# SimWorld._apply_commands wakes all squads for a fresh decision, even
	# when no archer is ready to fire. Keep both independent GDScript oracles.
	if ordered:
		assert_eq(owner.frame().commands, 2)
		assert_eq(sim.tick, 2930)
		assert_eq(sim.supplies.kills, 43)
	else:
		assert_eq(owner.frame().commands, 0)
		assert_eq(sim.tick, 2832 if forced else 2110)
		if forced:
			assert_eq(sim.supplies.kills, 30)
	assert_eq(sim.get_winner(), 1)
	assert_true(CampaignBattle.settle(reference.battle, sim))
	assert_true(trial.settle(profile.battle, generation))
	assert_false(trial.settle(profile.battle, generation))
	assert_eq(profile.battle.gold, 2402)
	assert_true(StoryCodec.encode(profile) == StoryCodec.encode(reference), "Paid profile differs")


func _check_king(sim: SimWorld, forced: bool, ordered: bool) -> void:
	var inc := sim.siege.incidents
	if sim.tick == 1592:
		assert_eq(inc.lost_squads, 4)
		assert_eq(inc.king_at, 1792)
		assert_false(inc.king_arrived)
		return
	assert_eq(inc.king_arrived, forced)
	if not forced:
		assert_eq(inc.king_chance(), mini(500, 230 + 40 * (inc.lost_squads - 4)))
		assert_eq(inc.king_at, sim.tick + 200)
		return
	assert_eq(inc.king_at, 1992)
	if sim.tick == 1792:
		if ordered:
			assert_eq(sim.get_squad(14).fire_mode, SimSquad.FireMode.HOLD_FIRE)
		else:
			assert_eq(sim.get_squad(14).fire_mode, SimSquad.FireMode.AT_WILL)
		assert_eq(sim.get_squad(14).king_rally_until, 2032)
		for id: int in [52, 53, 54]:
			var squad := sim.get_squad(id)
			assert_eq(squad.def.id, &"guard_pike" if id < 54 else &"winged_hussar")
			assert_eq(squad.king_rally_until, 0)
			assert_true(squad.king_destination.is_finite())


func test_unproven_defense_declined_before_mutation() -> void:
	# Salt Road became a pilot; Fen Bell has no end-to-end proof yet.
	var db := GameDB.load_default(20)
	var profile := StoryProfile.new()
	profile.completed.append("silt_well")
	var state := profile.prepare(db, "fen_bell")
	assert_true(CampaignBattle.begin(state, false))
	assert_false(state.story_assault)
	var before := StoryCodec.encode(profile)
	var sim := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_true(sim.validate().is_empty())
	var original := sim.checksum()
	assert_true(SiegeSession.start_defense(sim, GEN) == null)
	assert_eq(sim.checksum(), original)
	assert_eq(sim.tick, 0)
	assert_false(Day.new().begin(state, db, GEN))
	assert_true(StoryCodec.encode(profile) == before)
