extends SceneTree
## Actual signed saves and fresh canonical campaign starts. No edited campaign seed,
## altered catalog, injected money, altered mode or fabricated rewards. A fixed QA
## seed selects two ordinary paid actions; the game's seeds keep their real identity.
## --case=ID --control --prefix=N allow exact reruns and shortest failing prefix.
## --strict makes any native refusal fail in addition to execution/replay/receipt failures.
## A historical unverified source is excluded, never counted as completed.
const Play = preload("res://tools/act1_play.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const FIXTURES := "res://tests/sim/fixtures/"
const CASES: Array[Dictionary] = [
	{"id": "raven-m3", "file": "raven_keep_d3_morning"},
	{"id": "salt-night2", "file": "salt_road_d2_night"},
	{"id": "salt-m5", "file": "salt_road_d5_morning"},
	{"id": "white-night2", "file": "white_mill_d2_raid_charge"},
	{"id": "white-m3", "file": "white_mill_d3_cathedral_morning"},
	{"id": "linden-m4", "file": "linden_gate_d4_morning"},
	{"id": "linden-m5", "file": "linden_gate_d5_ledger_earned"},
	{"id": "cinder-night2", "file": "cinder_yard_d2_raid"},
	{"id": "cinder-m5", "file": "cinder_yard_d5_morning"},
	{"id": "pale-night4", "file": "pale_bridge_funded_d4_night"},
	{"id": "pale-m2", "file": "pale_bridge_d2_veteran"},
	{"id": "bell-fund-night4", "file": "bellfoundry_d4_funded_hungry_night"},
	{"id": "bell-m5", "file": "bellfoundry_d5_ledger_earned"},
	{"id": "bell-funded-m6", "file": "bellfoundry_d6_funded_tactical_earned"},
	{"id": "bell-m8", "file": "bellfoundry_d8_tower_damage"},
	{"id": "hard-raven", "scene": "raven_keep", "level": 1},
	{"id": "easy-white", "scene": "white_mill", "level": -1},
	{"id": "hard-linden", "scene": "linden_gate", "level": 1},
	{"id": "easy-pale", "scene": "pale_bridge", "level": -1},
	{"id": "hard-bell", "scene": "bellfoundry", "level": 1},
	{"id": "raven-doctrines", "file": "raven_keep_d1_doctrines"},
	{"id": "raven-bow-school", "file": "raven_keep_d1_bow_school_4"},
	{"id": "raven-vets", "file": "raven_keep_d1_veterans"},
	{"id": "raven-books", "file": "raven_keep_d1_books"},
	{"id": "linden-guild", "file": "linden_gate_d1_guild"},
	{"id": "linden-barracks", "file": "linden_gate_d2_barracks"},
	{"id": "pale-vets", "file": "pale_bridge_d1_veterans"},
	{"id": "bell-vets2", "file": "bellfoundry_d2_veteran"},
	{"id": "hard-cinder", "scene": "cinder_yard", "level": 1},
	{"id": "easy-salt", "scene": "salt_road", "level": -1},
]
var generation := 114000


func _initialize() -> void:
	var requested := ""
	var control := false
	var strict := false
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
		var row := _probe(entry, i, 0 if control else prefix)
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


func _probe(entry: Dictionary, index: int, prefix: int) -> Dictionary:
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
	row["qa_choice_seed"] = 20261227 + index
	row["actions"] = []
	var options := _options(db, state, index)
	row["planned"] = options
	for choice: String in options.slice(0, prefix):
		var receipt := _apply(state, db, choice)
		(row["actions"] as Array).append(receipt)
		# The action can legally refuse money/capacity; record it, never grant it manually.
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


# Choose supported preexisting actions at actual market prices and real roster cap.
static func _options(db: GameDB, state: CampaignState, index: int) -> Array[String]:
	var dice := RandomNumberGenerator.new()
	dice.seed = 20261227 + index
	var options: Array[String] = []
	var gear := ["sword", "seal"][dice.randi_range(0, 1)] as String
	options.append(gear)
	var hero := PlayerCaptainRoster.squad_row(state, 10)
	if (
		HeroProgress.level(DataConvert.to_int(hero.get("xp")), db.rules.progress)
		>= db.rules.heroes.veteran_level
	):
		options.append("inspiring")
	# Historically present Doctrine.buy remains a real campaign UI action.
	var doctrines: Array[String] = ["war", "castle", "lies", "house"]
	options.append("doctrine:" + doctrines[dice.randi_range(0, doctrines.size() - 1)])
	var ordinary: Array[String] = ["archer", "swordsman", "drummer", "pikeman", "crossbowman"]
	options.append("hire:" + ordinary[dice.randi_range(0, ordinary.size() - 1)])
	options.append("hire:" + ordinary[dice.randi_range(0, ordinary.size() - 1)])
	return options


static func _apply(state: CampaignState, db: GameDB, action: String) -> Dictionary:
	var gold := state.gold
	var mana := state.mana
	var notice := ""
	match action:
		"sword":
			notice = HeroProgress.equip(state, 10, HeroProgress.Gear.SWORD, db)
		"seal":
			notice = HeroProgress.equip(state, 10, HeroProgress.Gear.SEAL, db)
		"inspiring":
			notice = HeroProgress.choose_mastery(state, 10, "inspiring", db)
		_:
			if action.begins_with("hire:"):
				notice = state.hire(db, StringName(action.trim_prefix("hire:")))
			elif action.begins_with("doctrine:"):
				var branch := action.trim_prefix("doctrine:")
				var cost := Doctrine.next_cost(db.rules.doctrine, state.doctrine, branch)
				if cost > state.mana:
					notice = Doctrine.buy_crystals(state)
				# A successful bought pack and a failed rank are separately reflected in actual spend.
				if notice.is_empty():
					notice = Doctrine.buy(state, db, branch)
	return {
		"action": action,
		"accepted": notice.is_empty(),
		"notice": notice,
		"gold_spent": gold - state.gold,
		"mana_spent": mana - state.mana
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
	return _ticks(state, replay, runner, row)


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
