extends SceneTree
## Strict paid Vest and both legal veteran paths on unchanged canonical seeds.
## --case=ID --control --prefix=N allow exact reruns and failure minimization.
## Uses actual verified saved campaigns or fresh authored starts, no synthetic XP/gold.
const Play = preload("res://tools/act1_play.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const Checked = preload("res://src/core/siege_checked_state.gd")
const Roster = preload("res://src/sim/siege/siege_session_roster.gd")
const FIXTURES := "res://tests/sim/fixtures/"
const CASES: Array[Dictionary] = [
	{"id": "raven-vest", "file": "raven_keep_d3_morning", "actions": ["vest"]},
	{"id": "raven-steady", "file": "raven_keep_d3_morning", "actions": ["steady"]},
	{"id": "raven-vest-steady", "file": "raven_keep_d3_morning", "actions": ["vest", "steady"]},
	{
		"id": "raven-vest-inspiring",
		"file": "raven_keep_d3_morning",
		"actions": ["vest", "inspiring"]
	},
	{"id": "raven-seal-steady", "file": "raven_keep_d3_morning", "actions": ["seal", "steady"]},
	{"id": "raven-sword-steady", "file": "raven_keep_d3_morning", "actions": ["sword", "steady"]},
	{"id": "salt-night-vest", "file": "salt_road_d2_night", "actions": ["vest"]},
	{"id": "bell-veteran2-vest", "file": "bellfoundry_d2_veteran", "actions": ["vest"]},
	{"id": "pale-veterans1-vest", "file": "pale_bridge_d1_veterans", "actions": ["vest"]},
	{"id": "linden-guild1-vest", "file": "linden_gate_d1_guild", "actions": ["vest"]},
	{"id": "hard-raven-vest", "scene": "raven_keep", "level": 1, "actions": ["vest"]},
	{"id": "easy-white-vest", "scene": "white_mill", "level": -1, "actions": ["vest"]},
	{"id": "hard-linden-vest", "scene": "linden_gate", "level": 1, "actions": ["vest"]},
	{"id": "hard-bell-vest", "scene": "bellfoundry", "level": 1, "actions": ["vest"]},
	{"id": "easy-salt-vest", "scene": "salt_road", "level": -1, "actions": ["vest"]},
	{"id": "hard-cinder-vest", "scene": "cinder_yard", "level": 1, "actions": ["vest"]},
	{"id": "easy-pale-vest", "scene": "pale_bridge", "level": -1, "actions": ["vest"]},
]
var generation := 114000


func _initialize() -> void:
	var requested := ""
	var control := false
	var strict := true
	var prefix := 20
	for arg: String in OS.get_cmdline_user_args():
		if arg == "--control":
			control = true
		elif arg == "--strict":
			strict = true
		elif arg.begins_with("--case="):
			requested = arg.trim_prefix("--case=")
		elif arg.begins_with("--prefix="):
			prefix = maxi(0, arg.trim_prefix("--prefix=").to_int())
		else:
			quit(2)
			return
	if (
		not NativeBridge.enabled
		or not NativeBridge.available()
		or SimRoute._session_version() != SiegeSession.VERSION
		or SiegeSession.VERSION < 91
	):
		printerr("Matching native owner required")
		quit(1)
		return
	var total := 0
	var tally := {}
	var faults := 0
	var attempted := 0
	for i: int in CASES.size():
		var entry := CASES[i]
		if not requested.is_empty() and entry["id"] != requested:
			continue
		total += 1
		var row := _probe(entry, 0 if control else prefix)
		print("CANONICAL_SWEEP ", JSON.stringify(row))
		var status := str(row["status"])
		tally[status] = DataConvert.to_int(tally.get(status, 0)) + 1
		if status in ["completed", "native_refused"]:
			attempted += 1
		if status not in ["completed", "source_excluded", "native_refused"]:
			faults += 1
		elif strict and status == "native_refused":
			faults += 1
	print("CANONICAL_TOTAL ", JSON.stringify({"cases": total, "summary": tally}))
	if total == 0:
		quit(2)
		return
	quit(1 if faults or attempted == 0 else 0)


static func _state(db: GameDB, entry: Dictionary, row: Dictionary) -> CampaignState:
	if entry.has("file"):
		var plain := FileAccess.get_file_as_string(FIXTURES + str(entry["file"]) + ".json")
		row["source_sha256"] = plain.sha256_text()
		return CampaignCodec.decode(plain, db, false, true)
	var state := Play.new(db)._story_from_predecessor(str(entry["scene"])).prepare(
		db, str(entry["scene"])
	)
	if state != null:
		ChallengeLevel.choose(state, DataConvert.to_int(entry["level"]))
	return state


func _probe(entry: Dictionary, prefix: int) -> Dictionary:
	var row := {
		"id": entry["id"],
		"fixture": entry.get("file", "canonical_new_start"),
		"status": "setup_failed",
		"admission": "not_run",
		"execution": "not_run",
		"replay": "not_run",
		"settlement": "not_run"
	}
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _state(db, entry, row)
	if state == null or not state.verified or not state.audit().is_empty():
		row["status"] = "source_excluded"
		row["detail"] = CampaignCodec.trouble if state == null else "source explicitly unverified"
		return row
	if state.story_id not in db.story.order or db.story.is_assault(state.story_id):
		row["detail"] = "not a current canonical defense"
		return row
	row["scene"] = state.story_id
	row["challenge"] = state.challenge
	row["campaign_seed"] = state.seed_value
	row["day"] = state.day
	row["raid"] = state.phase == CampaignState.Phase.NIGHT
	row["actions"] = []
	var options: Array = entry["actions"]
	row["planned"] = options
	for choice: String in options.slice(0, prefix):
		var receipt := _apply(state, db, choice)
		(row["actions"] as Array).append(receipt)
		if not receipt["accepted"]:
			row["status"] = "action_unavailable"
			row["detail"] = receipt["notice"]
			return row
	if not entry.has("file"):
		StoryBot.prepare(db, state)
	var plain := CampaignCodec.encode(state)
	row["campaign_sha256"] = plain.sha256_text()
	state = CampaignCodec.decode(plain, db, false, true)
	if state == null or not state.verified or not state.audit().is_empty():
		row["detail"] = "modified campaign failed signed reopen: " + CampaignCodec.trouble
		return row
	row["hero"] = PlayerCaptainRoster.squad_row(state, 10)
	row["gold"] = state.gold
	row["doctrines"] = state.doctrine
	row["roster_size"] = state.roster.size()
	return _execute(db, state, row)


static func _apply(state: CampaignState, db: GameDB, action: String) -> Dictionary:
	var gold := state.gold
	var notice := ""
	match action:
		"vest":
			notice = HeroProgress.equip(state, 10, HeroProgress.Gear.VEST, db)
		"sword":
			notice = HeroProgress.equip(state, 10, HeroProgress.Gear.SWORD, db)
		"seal":
			notice = HeroProgress.equip(state, 10, HeroProgress.Gear.SEAL, db)
		"inspiring", "steady":
			notice = HeroProgress.choose_mastery(state, 10, action, db)
		_:
			notice = "unknown required campaign action"
	return {
		"action": action,
		"accepted": notice.is_empty(),
		"notice": notice,
		"gold_spent": gold - state.gold
	}


func _execute(db: GameDB, state: CampaignState, row: Dictionary) -> Dictionary:
	if not CampaignBattle.begin(state, DataConvert.to_bool(row["raid"])):
		row["detail"] = "campaign phase cannot begin"
		return row
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	if world == null or world.siege == null or not world.validate().is_empty():
		row["detail"] = "could not construct validated siege"
		return row
	row["battle_seed"] = replay.rng_seed
	row["size"] = world.units.size()
	row["wave_checkpoints"] = []
	var runner := SimRunner.new(world, false)
	generation += 1
	SiegeRefusal.clear()
	if not runner.begin_defense(state, generation):
		row["status"] = "native_refused"
		row["admission"] = "refused"
		row["detail"] = SiegeRefusal.text()
		return row
	row["admission"] = "admitted"
	var hero := world.get_squad(world.supplies.deployment[10])
	var saved: Dictionary = row["hero"]
	if (
		hero == null
		or hero.hero_gear != DataConvert.to_int(saved.get("gear"))
		or hero.hero_mastery != HeroProgress.mastery(saved)
	):
		row["status"] = "gear_mismatch"
		return row
	var expected := PackedInt64Array([0x56455354, hero.id, db.rules.heroes.vest_armor])
	var snapshot := runner.live.owner.snapshot()
	row["native_vest_marker"] = snapshot.slice(-3) == expected
	row["hero_level"] = hero.hero_level
	if (
		snapshot != Checked.new().capture(world, generation)
		or row["native_vest_marker"] != (hero.hero_gear == HeroProgress.Gear.VEST)
	):
		row["status"] = "gear_mismatch"
		return row
	var deployment := PackedFloat64Array()
	Roster._deploy(deployment, hero, world)
	row["hero_deployment"] = Array(deployment.slice(23))
	return _ticks(state, replay, runner, row)


# gdlint: disable=max-returns
func _ticks(state: CampaignState, replay: Replay, runner: SimRunner, row: Dictionary) -> Dictionary:
	var world := runner.world
	while (
		world.tick < world.siege.assault_end + Play.SLACK_TICKS
		and world.get_winner() == SimWorld.NO_WINNER
	):
		var batch := 100
		var wave := world.commander.waves
		if world.commander.has_pending():
			batch = mini(batch, maxi(1, world.commander.next_wave - world.tick))
		runner.start(batch)
		runner.collect()
		if world.commander.waves > wave:
			(row["wave_checkpoints"] as Array).append(
				[
					world.tick,
					world.commander.waves,
					world.commander.spent,
					world.commander.ruses.kind
				]
			)
		if runner.last_tick_count <= 0 or world.cpp_failed:
			break
	row["tick"] = world.tick
	row["native_ticks"] = world.cpp_ticks
	row["outcome"] = world.get_winner()
	row["status"] = "execution_failed"
	if world.cpp_failed or world.cpp_ticks != world.tick or not runner.live.stopped.is_empty():
		row["execution"] = "owner_stopped"
		row["detail"] = runner.live.stopped
		return row
	if world.get_winner() not in [0, 1] or not world.validate().is_empty():
		row["execution"] = "invalid_or_no_outcome"
		row["detail"] = str(world.validate())
		return row
	row["execution"] = "terminal"
	generation += 1
	var problem := Verify.verify(state, replay, world, generation)
	if not problem.is_empty():
		row["status"] = "replay_failed"
		row["detail"] = problem
		row["replay"] = "failed"
		return row
	row["replay"] = "verified"
	if not runner.live.settle(state, world) or not state.verified or not state.audit().is_empty():
		row["status"] = "settlement_failed"
		row["settlement"] = "refused"
		row["detail"] = str(state.audit())
		return row
	# The campaign deliberately does not reopen a defeated game.
	row["receipt_phase"] = state.phase
	var retained := PlayerCaptainRoster.squad_row(state, 10)
	row["retained_hero"] = retained
	var original: Dictionary = row["hero"]
	if (
		DataConvert.to_int(retained.get("gear")) != DataConvert.to_int(original.get("gear"))
		or HeroProgress.mastery(retained) != HeroProgress.mastery(original)
	):
		row["status"] = "settlement_failed"
		row["settlement"] = "gear_or_mastery_not_retained"
		return row
	if state.phase != CampaignState.Phase.DEFEAT:
		state = CampaignCodec.decode(CampaignCodec.encode(state), world.db, false, true)
		if state == null or not state.verified or not state.audit().is_empty():
			row["status"] = "settlement_failed"
			row["settlement"] = "reopen_failed"
			row["detail"] = CampaignCodec.trouble
			return row
	row["receipt_reopen"] = (
		"not_saveable_defeat" if row["receipt_phase"] == CampaignState.Phase.DEFEAT else "verified"
	)
	row["settlement"] = "applied"
	row["status"] = "completed"
	return row
