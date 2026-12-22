extends TestCase
## StoryProfile's unmodified first defense. No staging army, fake map, scripted
## wave, overridden seed, disabled chatter or replay modifiers.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Recorder = preload("res://tools/siege_baseline/session_snapshot.gd")
const Trial = preload("res://src/sim/siege/siege_session_director.gd")
const GEN := 1461
const Day = preload("res://src/sim/siege/siege_session_day.gd")


func _defense() -> SimWorld:
	var db := Lean.load_db()
	var state := StoryProfile.new().prepare(db, "raven_keep")
	assert_true(CampaignBattle.begin(state, false))
	return BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))


func test_fresh_raven_keep_defense_import() -> void:
	var source := _defense()
	assert_true(source.commander != null and source.commander.west_front)
	assert_true(source.talk != null)
	assert_eq(source.siege.ring_turrets.towers.size(), 12)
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
	var db := Lean.load_db()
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
	var seen := {}
	for i in reference.siege.assault_end:
		reference.step()
		if not owner.step() or owner.snapshot() != Recorder.new().capture(reference, GEN):
			fail("Defense mismatch: tick %d" % (i + 1))
			return
		_note(reference, seen)
	for milestone: String in [
		"both fronts pay",
		"west wall taken",
		"east wall climbed",
		"three waves",
		"reserves out",
		"ruse"
	]:
		assert_true(seen.has(milestone), milestone)
	assert_eq(reference.tick, 6285)
	assert_eq(reference.get_winner(), 0)
	var before := owner.snapshot()
	assert_false(owner.step())
	assert_true(owner.snapshot() == before)
	assert_true(CampaignCodec.encode(target) == before_day)
	_settle_day(day, story, other, reference, db)


## What the long day must show at least once, whenever it comes.
func _note(world: SimWorld, seen: Dictionary) -> void:
	if world.tick % 5 != 0:
		return
	var commander := world.commander
	var wall := world.siege.fortress
	if commander.spent > 0 and commander.west_spent > 0:
		seen["both fronts pay"] = true
	if commander.waves >= 3:
		seen["three waves"] = true
	if commander.ruses.turned:
		seen["ruse"] = true
	if world.siege.crown_reserves_left == 0:
		seen["reserves out"] = true
	for squad in world.squads:
		if squad.team == 1 and squad.wall_section >= 0:
			var west := wall.west_section(squad.wall_section)
			seen["west wall taken" if west else "east wall climbed"] = true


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
	assert_eq(target.gold, 10680)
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
	assert_eq(sim.units.size(), 72)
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
			assert_eq(sim.commander.smoke_until, 959)
	assert_eq(sim.tick, 3257)
	assert_eq(sim.get_winner(), 0)
	assert_eq(sim.supplies.found_gold, 672)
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
	var forced := Lean.load_db()
	forced.rules.events.king_chance = 10000
	forced.rules.events.king_chance_cap = 10000
	_repair_case(forced, morning, true)
	_repair_case(forced, morning, true, true)


func _second_day(db: GameDB, profile: StoryProfile, reference: StoryProfile) -> void:
	# No repairs, purchases or overrides. Both first-night breaches, the
	# hunger, camp and the director's marks come from settlement.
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
	assert_eq(sim.units.size(), 72)
	assert_true(sim.supplies.hungry)
	assert_eq(sim.siege.powder_hp, 850)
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
			assert_eq(sim.units.size(), 170)
		if tick == 1371:
			assert_eq(sim.commander.waves, 3)
			assert_eq(sim.commander.spent, 5980)
			assert_eq(sim.commander.west_spent, 2700)
		if sim.get_winner() >= 0:
			break
	assert_eq(sim.tick, 2448)
	assert_eq(sim.get_winner(), 1)
	assert_false(owner.step())
	assert_true(CampaignBattle.settle(reference.battle, sim))
	assert_true(session.settle(target, generation))
	assert_false(session.settle(target, generation))
	assert_eq(target.phase, CampaignState.Phase.DEFEAT)
	assert_eq(target.gold, 13665)
	assert_true(StoryCodec.encode(profile) == StoryCodec.encode(reference), "Day 2 loss differs")


func _repair_case(db: GameDB, morning: String, forced: bool, ordered := false) -> void:
	var profile := StoryCodec.decode(morning, db)
	var reference := StoryCodec.decode(morning, db)
	if profile == null or reference == null:
		fail("Cannot reopen paid morning")
		return
	for story: StoryProfile in [profile, reference]:
		var state := story.battle
		assert_eq(state.gold, 13665)
		assert_eq(state.squad_cap(), 19)
		assert_eq(state.roster.size(), 12)
		CampaignFort.repair_all(state, db)
		assert_eq(state.gold, 12199)
		for j in state.squad_cap() - 12:
			assert_eq(state.hire(db, &"archer"), "")
		assert_eq(state.gold, 10939)
		var paid := CampaignCodec.encode(state)
		assert_false(state.hire(db, &"archer").is_empty())
		assert_true(paid == CampaignCodec.encode(state))
		assert_true(CampaignBattle.begin(state, false))
	var sim := BattleSetup.from_replay(db, CampaignBattle.scenario(reference.battle, db))
	sim.native = null
	sim.grid.target_mirror = null
	sim.soldier_batch = null
	assert_eq(sim.units.size(), 112)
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
	var relieved := false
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
		var due := sim.siege.incidents.king_at
		var was_here := sim.siege.incidents.king_arrived
		sim.step()
		if not owner.step(packet) or recorder.capture(sim, generation) != owner.snapshot():
			fail("Paid morning, forced=%s: mismatch tick %d" % [forced, tick])
			return
		relieved = _check_king(sim, forced, due, was_here) or relieved
		if sim.get_winner() >= 0:
			break
	assert_eq(relieved, forced)
	assert_eq(owner.frame().commands, 2 if ordered else 0)
	assert_eq(sim.get_winner(), 1)
	assert_true(CampaignBattle.settle(reference.battle, sim))
	assert_true(trial.settle(profile.battle, generation))
	assert_false(trial.settle(profile.battle, generation))
	assert_eq(profile.battle.gold, 10939)
	assert_true(StoryCodec.encode(profile) == StoryCodec.encode(reference), "Paid profile differs")


## Every king's roll as it comes: its chance and next hour, and, once, the relief itself.
## Returns whether this tick brought the relief.
func _check_king(sim: SimWorld, forced: bool, due: int, was_here: bool) -> bool:
	var inc := sim.siege.incidents
	if due == 0 or sim.tick != due or was_here:
		return false
	var rules := sim.siege.incidents.rules
	assert_eq(inc.king_at, due + rules.king_period_ticks)
	assert_eq(inc.king_arrived, forced)
	if not forced:
		var extra := inc.lost_squads - rules.king_loss_threshold - 1
		var chance := rules.king_chance + extra * rules.king_loss_bonus
		assert_eq(inc.king_chance(), mini(rules.king_chance_cap, chance))
		return false
	var cheered := false
	var came: Array[StringName] = []
	for squad in sim.squads:
		cheered = cheered or squad.king_rally_until == due + 240
		if squad.king_destination.is_finite():
			assert_eq(squad.king_rally_until, 0)
			came.append(squad.def.id)
	assert_true(cheered, "the garrison takes heart")
	assert_eq(came, [&"guard_pike", &"guard_pike", &"winged_hussar"] as Array[StringName])
	return true
