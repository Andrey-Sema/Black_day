extends TestCase
## The paid morning, actual native deployment, and journal replay use the same officer identity.
const Live = preload("res://src/core/siege_live.gd")
const Proof = preload("res://src/core/siege_proof.gd")
const GEN := 21155
const MARKER := 0x4f464652


func test_assigned_defense_officer_is_native_and_replays() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		fail("requires the C++ owner")
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _morning(db, "raven_keep")
	if state == null:
		return
	var officer := state.captains.for_squad(1)
	var stats := officer.stats(db)
	var world := _field(state, db)
	if world == null:
		return
	var leader: int = world.supplies.officer_matches.get(officer.id, -1)
	assert_true(leader > 0)
	var figure := world.get_squad(leader)
	if figure == null or figure.members.is_empty():
		fail("assigned officer missing from the field")
		return
	assert_eq(figure.members[0].max_hp, stats.x)
	assert_eq(figure.members[0].def.damage, stats.y)
	assert_false(figure.members[0].player_selectable)
	var live := _open(world, state)
	if live != null:
		_verify_restored_defense(db, state, world, live, leader, officer.id)


## The army's bonus is in the troop types the C++ owner takes: the battle opens and runs on it.
func test_army_gear_reaches_the_troops_and_the_native_battle() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		fail("requires the C++ owner")
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _morning(db, "raven_keep")
	if state == null:
		return
	var plain: Dictionary[StringName, int] = {}
	var bare := _field(_morning(db, "raven_keep"), db)
	if bare == null:
		return
	for squad in bare.squads:
		if squad.team == 0:
			plain[squad.def.id] = squad.def.damage
	var gear := state.captains.equipment
	gear._receive(&"weapon_oak_mace")
	var officer := state.captains.for_squad(1)
	assert_eq(gear.equip(state, db, officer.id, &"weapon", gear.items.size()), "")
	var world := _field(state, db)
	if world == null:
		return
	assert_eq(world.army_gear[&"army_foot_attack_percent"], 3)
	var seen := 0
	for squad in world.squads:
		if squad.team != 0 or squad.def.damage <= 0:
			continue
		var base := plain[squad.def.id]
		var foot := ArmyGear.arm(squad.def) == &"foot"
		seen += int(foot)
		assert_eq(squad.def.damage, roundi(base * 1.03) if foot else base, str(squad.def.id))
	assert_true(seen > 0)
	var live := _open(world, state)
	assert_true(live != null)
	if live != null:
		assert_true(_advance_to(world, live, 150))


func _verify_restored_defense(
	db: GameDB, state: CampaignState, world: SimWorld, live: Live, leader: int, officer_id: int
) -> void:
	var pattern := MARKER
	assert_false(pattern in live.owner.snapshot())
	if not _advance_to(world, live, 150):
		fail("C++ officer battle did not reach the group checkpoint")
		return
	var save := _write_grouped_save(world, state, db, leader)
	if save == null:
		return
	var restored_state := CampaignCodec.decode(save.campaign, db, true)
	assert_true(restored_state != null)
	if restored_state == null:
		return
	var restored_officer := restored_state.captains.for_squad(1)
	assert_true(restored_officer != null)
	if restored_officer != null:
		assert_eq(restored_officer.id, officer_id)
	var second := BattleSetup.from_replay(db, save.replay)
	var replay := _open(second, restored_state)
	if replay == null:
		return
	assert_eq(save.checksum, Proof.claim(world))
	assert_true(
		replay.restore(second, save.tick, BattleWitness.taken_orders(save.replay), save.checksum)
	)
	assert_eq(live.owner.snapshot(), replay.owner.snapshot())
	assert_empty(world.validate())
	var snapshot: PackedInt64Array = live.owner.snapshot()
	var marker := snapshot.find(pattern)
	assert_true(marker > 0)
	if marker > 0:
		assert_eq(snapshot[marker + 2], officer_id)
		assert_eq(snapshot[marker + 3], leader)
		assert_eq(snapshot[marker + 5], 5)  # Captain of the Last Line, local resolve.
		assert_eq(snapshot[marker + 6], 5)  # Local steadiness, not a global doctrine.
	assert_true(_advance_to(world, live, world.siege.assault_end))
	assert_true(live.winner in [0, 1])
	assert_true(live.settle(state, world))
	assert_true(state.captains.owned.has(officer_id))


func _write_grouped_save(
	world: SimWorld, state: CampaignState, db: GameDB, leader: int
) -> BattleSave:
	var mapping := world.supplies.deployment
	var ids := PackedInt32Array([mapping.get(1, 0), mapping.get(2, 0)])
	assert_true(ids[0] > 0 and ids[1] > 0 and not leader in ids)
	var layout := SquadGroupLayout.new()
	layout.set_group(1, ids)
	var path := BattleSave.story_path("officer_formations_proof")
	var scenario := CampaignBattle.scenario(state, db)
	var signature := CampaignCodec.encode(state)
	assert_eq(
		BattleSave.write(
			world, scenario, 0, signature, "", path, "officer_formations_proof", layout.to_dict()
		),
		OK
	)
	var save := BattleSave.read(path)
	BattleSave.remove(path)
	assert_true(save != null)
	if save != null:
		assert_true(save.latest)
		assert_eq(save.group_layout.members(1), ids)
	return save


func _open(world: SimWorld, state: CampaignState) -> Live:
	var live := Live.new()
	if not live.open(world, state, GEN, not state.story_assault):
		fail("player officer battle refused by the C++ owner")
		return null
	return live


func _advance_to(world: SimWorld, live: Live, end: int) -> bool:
	var events: Array[SimEvent] = []
	while world.tick < end and live.winner == SimWorld.NO_WINNER:
		var through := mini(world.tick + 30, end)
		while live.owner._tick < through and live.winner == SimWorld.NO_WINNER:
			if not live.advance(world):
				return false
		if not live.present(world, events, true):
			return false
		events.clear()
	return true


func test_school_officer_and_clinic_keep_the_archers_shared_seats() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _morning(db, "raven_keep")
	if state == null:
		return
	assert_eq(state.build(db, "infirmary"), "")
	assert_eq(state.hire(db, &"archer"), "")
	var id := DataConvert.to_int(state.roster[-1].get("id"))
	assert_true(id > 1 and state.working("infirmary"))
	var officer := state.captains.for_squad(1)
	assert_eq(state.captains.assign(state, db, officer.id, id), "")
	var before := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var wall := before.siege.fortress
	var lane := wall.segment(4)
	assert_eq(CampaignDeployment.post(state, db, [id], wall.center(lane), lane.index), "")
	var seats := CampaignDeployment.seats_of(state.roster[-1])
	assert_eq(seats.size(), 8)
	var world := _field(state, db)
	if world == null:
		return
	var live := _open(world, state)
	if live == null:
		return
	assert_true(_advance_to(world, live, 25))
	assert_true(MARKER in live.owner.snapshot())
	assert_true(world.siege.shared_ranged_wall_slots)
	var company := world.get_squad(DataConvert.to_int(world.supplies.deployment.get(id)))
	var figure := world.get_squad(
		DataConvert.to_int(world.supplies.officer_matches.get(officer.id))
	)
	assert_true(company != null and figure != null)
	if company != null and figure != null:
		assert_true(company.shares_wall_slots)
		assert_eq(company.members.size(), seats.size())
		assert_eq(figure.wall_section, -1)
		assert_false(figure.shares_wall_slots)
	assert_empty(world.validate())


func test_owned_officer_travels_to_real_native_assault() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _morning(db, "raven_keep")
	if state == null:
		return
	var story := StoryProfile.new()
	story.battle = state
	story.battle.phase = CampaignState.Phase.VICTORY
	assert_true(story.record_victory(db))
	var attack := story.prepare(db, "ridge_pass")
	assert_true(attack != null and attack.story_assault)
	if attack == null:
		return
	assert_eq(attack.captains.for_squad(1).id, state.captains.for_squad(1).id)
	var world := _field(attack, db)
	if world == null:
		return
	var live := _open(world, attack)
	if live != null:
		assert_true(_advance_to(world, live, 90))
		assert_true(MARKER in live.owner.snapshot())
		assert_empty(world.validate())


func test_equipped_profile_changes_the_real_native_actor_and_its_company() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _morning(db, "raven_keep")
	if state == null:
		return
	var gear := state.captains.equipment
	var ring := gear._receive(&"ring_bastion_signet")
	var weapon := gear._receive(&"weapon_oath_sabre")
	assert_eq(gear.equip(state, db, 1, &"ring_1", ring), "")
	assert_eq(gear.equip(state, db, 1, &"weapon", weapon), "")
	var officer := state.captains.for_squad(1)
	var wanted_hp := roundi(officer.stats(db).x * 1.04)
	var world := _field(state, db)
	if world == null:
		return
	var live := _open(world, state)
	if live == null:
		return
	assert_true(_advance_to(world, live, 18))
	var leader := DataConvert.to_int(world.supplies.officer_matches[officer.id])
	var company := world.get_squad(DataConvert.to_int(world.supplies.deployment[1]))
	assert_eq(PlayerCaptainCatalog.role_for(company.def), &"foot")
	var frame: Dictionary = live.owner._native.call(&"display_state", GEN)
	var actual: PackedFloat64Array = frame.get("actors", PackedFloat64Array())
	var hp := -1
	for at in range(0, actual.size(), 23):
		if int(actual[at + 1]) == leader:
			hp = int(actual[at + 5])
	assert_eq(hp, wanted_hp, "the native actor itself has the ring's extra maximum health")
	var snapshot: PackedInt64Array = live.owner.snapshot()
	var marker := snapshot.find(MARKER)
	assert_true(marker >= 0)
	if marker >= 0:
		var profile: PlayerCaptainCatalog.Entry = db.player_captains.by_id[officer.kind]
		assert_eq(
			snapshot[marker + 5], profile.morale + 3, "the native company gains the sabre's resolve"
		)
	var recovered := CampaignCodec.decode(CampaignCodec.encode(state), db, true)
	assert_true(recovered != null)
	if recovered == null:
		return
	var replica := BattleSetup.from_replay(db, CampaignBattle.scenario(recovered, db))
	var replay := _open(replica, recovered)
	if replay != null:
		assert_true(replay.restore(replica, world.tick, [], Proof.claim(world)))
		assert_eq(replay.owner.snapshot(), snapshot)
	assert_empty(world.validate())


func test_bridge_defers_wounded_captain_for_one_full_day() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _morning(db, "raven_keep")
	if state == null:
		return
	var officer := state.captains.for_squad(1)
	var world := _field(state, db)
	if world == null:
		return
	var figure := world.get_squad(world.supplies.officer_matches[officer.id])
	figure.members[0].hp = 1
	assert_false(PlayerCaptainDeployment.settle(state, world, false))
	assert_false(officer.resting(state.day))
	assert_true(PlayerCaptainDeployment.settle(state, world, true))
	assert_true(officer.resting(state.day))
	assert_false(PlayerCaptainDeployment.requires_owner(state))
	var config: Dictionary = CampaignBattle.scenario(state, db).setup["campaign"]
	assert_false(config.has(PlayerCaptainDeployment.KEY))
	assert_eq(state.captains.for_squad(1).id, officer.id)
	assert_true(CampaignCodec.decode(CampaignCodec.encode(state), db, true) != null)


func _morning(db: GameDB, mission: String) -> CampaignState:
	var story := StoryProfile.new()
	story.prepare(db, mission)
	var state := story.battle
	if state == null:
		fail("campaign morning not present")
		return null
	var built := state.build(db, "war_school")
	if not built.is_empty():
		fail("war school purchase failed: %s" % built)
		return null
	# Fixtures may provide an acquired veteran captain. Production offers and
	# gold transactions are separately exercised through the paid War School action.
	var officer := PlayerCaptain.new()
	officer.id = 1
	officer.kind = &"last_line"
	officer.origin_rank = 5
	officer.squad_id = 1
	state.captains.owned[1] = officer
	state.captains.next_id = 2
	return state


func _field(state: CampaignState, db: GameDB) -> SimWorld:
	if not CampaignBattle.begin(state, false):
		fail("could not launch the campaign day")
		return null
	return BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
