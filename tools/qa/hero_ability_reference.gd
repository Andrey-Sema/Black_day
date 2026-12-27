extends SceneTree
## Actual script-owner vs native-owner ability checkpoints on two verified saves.
## Default records paid gear/mastery t0 refusal as an observation. --require-native
## requires the independent and combined loadouts to match the script result.
const Verify = preload("res://tools/act1_defense_replay.gd")
const Town = preload("res://src/sim/siege/siege_session_town.gd")
const Roster = preload("res://src/sim/siege/siege_session_roster.gd")
const DAY := "raven_keep_d3_morning"
const NIGHT := "salt_road_d2_night"
const FIXTURES := "res://tests/sim/fixtures/"
var generation := 102000


func _initialize() -> void:
	var require_native := false
	for arg: String in OS.get_cmdline_user_args():
		if arg == "--require-native":
			require_native = true
		else:
			printerr("Unknown argument " + arg)
			quit(2)
			return
	if not NativeBridge.available() or SimRoute._session_version() != SiegeSession.VERSION:
		printerr("Current native owner not loaded")
		quit(1)
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var problems := 0
	var seal_reference := {}
	for file: String in [DAY, NIGHT]:
		for setting: String in ["none", "seal"] + (["combined"] if file == DAY else []):
			var reference := _rally(db, file, setting, false)
			var native := _rally(db, file, setting, true)
			print("RALLY_REFERENCE ", JSON.stringify(reference))
			print("RALLY_NATIVE ", JSON.stringify(native))
			if not _matches(reference, native, setting != "none" and not require_native):
				problems += 1
			if file == DAY and setting == "seal":
				seal_reference = reference.get("observed", {})
			elif setting == "combined" and reference.get("observed") != seal_reference:
				printerr("Mastery unexpectedly changed the paid Seal Rally timing or targets")
				problems += 1
	var morale_reference := {}
	for setting: String in ["none", "inspiring", "combined"]:
		var reference := _morale(db, setting, false)
		var native := _morale(db, setting, true)
		print("MASTERY_REFERENCE ", JSON.stringify(reference))
		print("MASTERY_NATIVE ", JSON.stringify(native))
		if not _matches(reference, native, setting != "none" and not require_native):
			problems += 1
		morale_reference[setting] = reference.get("observed")
	if (
		morale_reference["inspiring"] == morale_reference["none"]
		or morale_reference["combined"] != morale_reference["inspiring"]
	):
		printerr("Inspiring must change observed morale both with and without a Seal")
		problems += 1
	print("Hero ability oracle: %d comparisons with unexpected failures" % problems)
	quit(1 if problems else 0)


static func _matches(reference: Dictionary, native: Dictionary, allow_refusal: bool) -> bool:
	if reference.get("status") != "passed":
		return false
	if native.get("status") == "native_refused":
		return allow_refusal
	return (
		native.get("status") == "passed"
		and native.get("observed") == reference.get("observed")
		and native.get("replay") == "verified"
	)


static func _fixture(db: GameDB, file: String, setting: String) -> Dictionary:
	var state := CampaignCodec.decode(
		FileAccess.get_file_as_string(FIXTURES + file + ".json"), db, false, true
	)
	if state == null or not state.verified or not state.audit().is_empty():
		return {}
	var notice := ""
	var before := state.gold
	var paid := 0
	if _has_seal(setting):
		notice = HeroProgress.equip(state, 10, HeroProgress.Gear.SEAL, db)
		paid = HeroProgress.gear_cost(db, HeroProgress.Gear.SEAL)
		if not notice.is_empty() or paid <= 0 or state.gold != before - paid:
			return {}
	if setting in ["inspiring", "combined"]:
		notice = HeroProgress.choose_mastery(state, 10, "inspiring", db)
		if not notice.is_empty() or state.gold != before - paid:
			return {}
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	if state == null or not state.verified or not state.audit().is_empty():
		return {}
	if not CampaignBattle.begin(state, state.phase == CampaignState.Phase.NIGHT):
		return {}
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	if world == null:
		return {}
	return {"state": state, "replay": replay, "world": world, "paid_gold": paid}


static func _has_seal(setting: String) -> bool:
	return setting in ["seal", "combined"]


func _begin(db: GameDB, file: String, setting: String, native: bool, row: Dictionary) -> Dictionary:
	var opened := _fixture(db, file, setting)
	if opened.is_empty():
		row["detail"] = "invalid source or paid action"
		return {}
	var world := opened["world"] as SimWorld
	var state := opened["state"] as CampaignState
	var hero := world.get_squad(DataConvert.to_int(world.supplies.deployment[10]))
	if (
		hero == null
		or (_has_seal(setting) and hero.hero_gear != HeroProgress.Gear.SEAL)
		or (
			setting in ["inspiring", "combined"]
			and hero.hero_mastery != HeroProgress.Mastery.INSPIRING
		)
	):
		row["detail"] = "paid gear or mastery absent on the constructed hero"
		return {}
	var runner := SimRunner.new(world, false)
	var sites := PackedFloat64Array()
	Town.append_sites(world, sites)
	var deployment := PackedFloat64Array()
	Roster._deploy(deployment, hero, world)
	row["battle_seed"] = (opened["replay"] as Replay).rng_seed
	row["hero"] = hero.id
	row["level"] = hero.hero_level
	row["verified_source"] = state.verified
	row["paid_gold"] = opened["paid_gold"]
	row["gear"] = hero.hero_gear
	row["mastery"] = hero.hero_mastery
	row["uses_town"] = Town.first(world)
	row["town_first_eight"] = Array(sites.slice(0, 8))
	row["hero_fields"] = Array(deployment.slice(23, 30))
	generation += 1
	if native and not runner.begin_defense(state, generation):
		row["status"] = "native_refused"
		row["detail"] = SiegeRefusal.text()
		return {}
	if not native:
		world.native = null
		world.grid.target_mirror = null
		world.soldier_batch = null
	opened["runner"] = runner
	opened["hero"] = hero
	return opened


func _rally(db: GameDB, file: String, setting: String, native: bool) -> Dictionary:
	var row := {"source": file, "setting": setting, "status": "failed"}
	var opened := _begin(db, file, setting, native, row)
	if opened.is_empty():
		return row
	var world := opened["world"] as SimWorld
	var runner := opened["runner"] as SimRunner
	var replay := opened["replay"] as Replay
	var hero := opened["hero"] as SimSquad
	var base := (
		db.rules.heroes.seal_cooldown_ticks
		if _has_seal(setting)
		else db.rules.heroes.ability_cooldown_ticks
	)
	var cooldown := DoctrineDrill.cooldown(
		world, hero, HeroProgress.cooldown(db.rules.progress, hero.hero_level, base)
	)
	var observed := _rally_timeline(runner, replay, hero, cooldown)
	row["observed"] = observed
	if not DataConvert.to_bool(observed.get("passed", false)):
		row["detail"] = "rally timing/effect did not match"
		return row
	return _finish(opened, row, native)


# gdlint: disable=max-returns
static func _rally_timeline(
	runner: SimRunner, replay: Replay, hero: SimSquad, cooldown: int
) -> Dictionary:
	var world := runner.world
	var affected: Array[int] = []
	var wanted: Array[int] = []
	for ally: SimSquad in world.squads:
		if (
			ally.team == hero.team
			and ally.wall_section == hero.wall_section
			and ally.anchor.distance_squared_to(hero.anchor) <= world.db.rules.heroes.reach ** 2
		):
			wanted.append(ally.id)
	var result := {"passed": false}
	var first := HeroCommand.create(1, hero.id)
	if not runner.queue_command(first):
		result["refusal"] = runner.refusal
		return result
	replay.record(first)
	runner.start(1)
	runner.collect()
	var ready := hero.support_ready
	var duration := world.db.rules.heroes.guard_ticks
	for ally: SimSquad in world.squads:
		if ally.rally_until == 1 + duration:
			affected.append(ally.id)
	result["first_ready"] = ready
	result["affected"] = affected
	result["effect_until"] = hero.rally_until
	if ready != 1 + cooldown or affected != wanted or hero.rally_until != 1 + duration:
		return result
	if runner.queue_command(HeroCommand.create(2, hero.id)):
		result["immediate"] = "incorrectly accepted"
		return result
	result["immediate"] = "refused"
	runner.start(ready - world.tick - 1)
	runner.collect()
	result["before_expiry"] = world.tick
	if world.tick != ready - 1 or runner.queue_command(HeroCommand.create(ready, hero.id)):
		return result
	result["early_last"] = "refused"
	runner.start(1)
	runner.collect()
	result["expiry"] = world.tick
	var again := HeroCommand.create(ready + 1, hero.id)
	if world.tick != ready or not runner.queue_command(again):
		return result
	result["at_expiry"] = "accepted"
	replay.record(again)
	runner.start(1)
	runner.collect()
	result["tick"] = world.tick
	result["second_ready"] = hero.support_ready
	result["passed"] = (world.tick == ready + 1 and hero.support_ready == world.tick + cooldown)
	return result


func _morale(db: GameDB, setting: String, native: bool) -> Dictionary:
	var row := {"source": DAY, "setting": setting, "status": "failed"}
	var opened := _begin(db, DAY, setting, native, row)
	if opened.is_empty():
		return row
	var world := opened["world"] as SimWorld
	var runner := opened["runner"] as SimRunner
	runner.start(db.rules.morale.check_ticks)
	runner.collect()
	var observed := {}
	for ally: SimSquad in world.squads:
		if ally.team == 0:
			observed[ally.id] = [ally.resolve, [ally.anchor.x, ally.anchor.y]]
	row["observed"] = observed
	if world.tick != db.rules.morale.check_ticks:
		return row
	return _finish(opened, row, native)


func _finish(opened: Dictionary, row: Dictionary, native: bool) -> Dictionary:
	var world := opened["world"] as SimWorld
	var runner := opened["runner"] as SimRunner
	if not world.validate().is_empty():
		row["detail"] = str(world.validate())
		return row
	if native:
		if world.cpp_ticks != world.tick or world.cpp_failed or runner.live.dropped != 0:
			row["detail"] = runner.live.stopped
			return row
		generation += 1
		var problem := Verify.verify(
			opened["state"] as CampaignState, opened["replay"] as Replay, world, generation
		)
		if not problem.is_empty():
			row["detail"] = problem
			return row
		row["replay"] = "verified"
	row["status"] = "passed"
	return row
