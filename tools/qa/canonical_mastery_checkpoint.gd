extends SceneTree
## Actual veteran Raven D3 signed combinations. Compare no-order t20 morale,
## then the same real Rally at t21 in independent GDScript and native worlds.
const Verify = preload("res://tools/act1_defense_replay.gd")
const RAVEN := "res://tests/sim/fixtures/raven_keep_d3_morning.json"
var generation := 118000


func _initialize() -> void:
	if (
		not NativeBridge.enabled
		or not NativeBridge.available()
		or SimRoute._session_version() != SiegeSession.VERSION
		or SiegeSession.VERSION < 91
	):
		quit(1)
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var cases: Array[Array] = [
		[HeroProgress.Gear.VEST, ""],
		[HeroProgress.Gear.VEST, "steady"],
		[HeroProgress.Gear.VEST, "inspiring"],
		[HeroProgress.Gear.SEAL, ""],
		[HeroProgress.Gear.SEAL, "steady"],
	]
	var failures := 0
	for entry: Array in cases:
		var gear := DataConvert.to_int(entry[0])
		var mastery := str(entry[1])
		var script := _probe(db, gear, mastery, false)
		var native := _probe(db, gear, mastery, true)
		print(
			"MASTERY_CHECKPOINT ",
			JSON.stringify({"gear": gear, "mastery": mastery, "script": script, "native": native})
		)
		if (
			script.get("status") != "passed"
			or native.get("status") != "passed"
			or script.get("observed") != native.get("observed")
		):
			failures += 1
	print("MASTER_CHECKPOINT_TOTAL ", cases.size() - failures, "/", cases.size())
	quit(1 if failures else 0)


# gdlint: disable=max-returns
func _probe(db: GameDB, gear: int, mastery: String, cpp: bool) -> Dictionary:
	var row := {"status": "setup_failed"}
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(RAVEN), db, false, true)
	if state == null or not state.verified or not state.audit().is_empty():
		return row
	if not HeroProgress.equip(state, 10, gear, db).is_empty():
		return row
	if (
		not mastery.is_empty()
		and not HeroProgress.choose_mastery(state, 10, mastery, db).is_empty()
	):
		return row
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	if (
		state == null
		or not state.verified
		or not state.audit().is_empty()
		or not CampaignBattle.begin(state, false)
	):
		return row
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var hero := world.get_squad(world.supplies.deployment[10])
	if hero == null or hero.hero_gear != gear or hero.hero_level != 3:
		return row
	var runner := SimRunner.new(world, false)
	generation += 1
	if cpp and not runner.begin_defense(state, generation):
		row["status"] = "native_refused"
		row["detail"] = SiegeRefusal.text()
		return row
	if not cpp:
		world.native = null
		world.grid.target_mirror = null
		world.soldier_batch = null
	runner.start(20)
	runner.collect()
	var morale: Array[int] = []
	for ally: SimSquad in world.allied_squads(0):
		morale.append(ally.resolve)
	var expected := (
		[129, 245, 118, 118, 150, 150] if mastery != "inspiring" else [129, 235, 118, 118, 160, 160]
	)
	row["status"] = "morale_mismatch"
	row["morale"] = morale
	if world.tick != 20 or morale != expected:
		return row
	var command := HeroCommand.create(21, hero.id)
	if not runner.queue_command(command):
		row["status"] = "rally_refused"
		return row
	replay.record(command)
	runner.start(1)
	runner.collect()
	var affected: Array[int] = []
	for ally: SimSquad in world.allied_squads(0):
		if ally.rally_until == 21 + db.rules.heroes.guard_ticks:
			affected.append(ally.id)
	row["observed"] = {
		"morale": morale,
		"tick": world.tick,
		"rally_ready": hero.support_ready,
		"rally_until": hero.rally_until,
		"affected": affected
	}
	var cooldown := (
		db.rules.heroes.seal_cooldown_ticks
		if gear == HeroProgress.Gear.SEAL
		else db.rules.heroes.ability_cooldown_ticks
	)
	row["status"] = "rally_mismatch"
	if (
		world.tick != 21
		or (
			hero.support_ready
			!= (
				21
				+ DoctrineDrill.cooldown(
					world, hero, HeroProgress.cooldown(db.rules.progress, hero.hero_level, cooldown)
				)
			)
		)
		or affected.is_empty()
		or not world.validate().is_empty()
	):
		return row
	if cpp:
		if world.cpp_failed or world.cpp_ticks != world.tick or runner.live.dropped != 0:
			row["status"] = "owner_failed"
			return row
		generation += 1
		var problem := Verify.verify(state, replay, world, generation)
		if not problem.is_empty():
			row["status"] = "replay_failed"
			row["detail"] = problem
			return row
		row["replay"] = "verified"
	row["status"] = "passed"
	return row
