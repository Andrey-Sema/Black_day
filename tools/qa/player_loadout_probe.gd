extends SceneTree
## Paid, signed campaign variations, not invented gear or commander state.
## Default reports observations; --strict requires every case to reach C++ and replay.
## All cases start from the checked-in verified saves and use production campaign actions.
const Verify = preload("res://tools/act1_defense_replay.gd")
const Play = preload("res://tools/act1_play.gd")
const DAY := "raven_keep_d3_morning"
const NIGHT := "salt_road_d2_night"
const FIXTURES := "res://tests/sim/fixtures/"
const CASES: Array[Dictionary] = [
	{"id": "day-control", "fixture": DAY, "action": "none"},
	{"id": "night-control", "fixture": NIGHT, "action": "none"},
	{"id": "day-vest", "fixture": DAY, "action": "vest"},
	{"id": "day-seal", "fixture": DAY, "action": "seal"},
	{"id": "night-vest", "fixture": NIGHT, "action": "vest"},
	{"id": "night-seal", "fixture": NIGHT, "action": "seal"},
	{"id": "day-mastery", "fixture": DAY, "action": "mastery"},
	{"id": "day-seal-inspiring", "fixture": DAY, "action": "seal_inspiring", "full": true},
	{"id": "day-captain", "fixture": DAY, "action": "captain"},
	{"id": "day-equipped-captain", "fixture": DAY, "action": "equipped", "full": true},
	{"id": "night-captain", "fixture": NIGHT, "action": "captain"},
	{"id": "day-reservists", "fixture": DAY, "action": "refill"},
	{"id": "day-repair-tower", "fixture": DAY, "action": "repair"},
	{"id": "night-repair-tower", "fixture": NIGHT, "action": "repair"},
	{"id": "day-quarry-crew", "fixture": DAY, "action": "quarry"},
]
var generation := 99400


func _initialize() -> void:
	var selected := ""
	var strict := false
	for arg: String in OS.get_cmdline_user_args():
		if arg == "--strict":
			strict = true
		elif arg.begins_with("--case=") and not arg.trim_prefix("--case=").is_empty():
			selected = arg.trim_prefix("--case=")
		else:
			printerr("Unknown argument: " + arg)
			quit(2)
			return
	if (
		not NativeBridge.enabled
		or not NativeBridge.available()
		or SimRoute._session_version() != SiegeSession.VERSION
	):
		printerr("Current native owner not available")
		quit(1)
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var tally := {}
	var count := 0
	var fault := false
	for entry: Dictionary in CASES:
		if not selected.is_empty() and selected != str(entry["id"]):
			continue
		var row := _probe(db, entry)
		var status := str(row["status"])
		tally[status] = DataConvert.to_int(tally.get(status, 0)) + 1
		count += 1
		if status not in ["admitted", "completed"]:
			fault = fault or strict or status not in ["native_refused", "action_unavailable"]
		print("PLAYER_LOADOUT " + JSON.stringify(row))
	if count == 0:
		printerr("Unknown case: " + selected)
		quit(2)
		return
	print("Player loadouts: %d cases %s" % [count, JSON.stringify(tally)])
	quit(1 if fault else 0)


# gdlint: disable=max-returns
func _probe(db: GameDB, entry: Dictionary) -> Dictionary:
	var row := {
		"id": entry["id"],
		"fixture": entry["fixture"],
		"action": entry["action"],
		"status": "setup_failed",
		"detail": "",
		"admission": "not_run",
		"execution": "not_run",
		"replay": "not_run",
		"settlement": "not_run",
		"tick": 0,
		"native_ticks": 0
	}
	var plain := FileAccess.get_file_as_string(FIXTURES + str(entry["fixture"]) + ".json")
	var state := CampaignCodec.decode(plain, db, false, true)
	if state == null or not state.verified or not state.audit().is_empty():
		row["detail"] = "source checkpoint is not verified: " + CampaignCodec.trouble
		return row
	row["source_sha256"] = plain.sha256_text()
	row["scene"] = state.story_id
	row["seed"] = state.seed_value
	row["day"] = state.day
	var raid := state.phase == CampaignState.Phase.NIGHT
	row["night"] = raid
	row["before_gold"] = state.gold
	var notice := _action(state, db, str(entry["action"]), row)
	row["after_gold"] = state.gold
	if not notice.is_empty():
		row["status"] = "action_unavailable"
		row["detail"] = notice
		return row
	var saved := CampaignCodec.encode(state)
	row["campaign_sha256"] = saved.sha256_text()
	state = CampaignCodec.decode(saved, db, false, true)
	if state == null or not state.verified or not state.audit().is_empty():
		row["detail"] = "adjusted campaign not verified: " + CampaignCodec.trouble
		return row
	row["verified"] = state.verified
	row["captains"] = state.captains.write()
	row["hero"] = PlayerCaptainRoster.squad_row(state, 10)
	if not CampaignBattle.begin(state, raid):
		row["detail"] = "campaign phase cannot begin"
		return row
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	if world == null or world.siege == null or not world.validate().is_empty():
		row["detail"] = "invalid constructed world"
		return row
	row["battle_seed"] = replay.rng_seed
	row["officers"] = world.supplies.officer_matches.duplicate()
	row["units"] = world.units.size()
	var runner := SimRunner.new(world, false)
	generation += 1
	if not runner.begin_defense(state, generation):
		row["status"] = "native_refused"
		row["admission"] = "refused"
		row["detail"] = SimRoute.refusal(world, true)
		return row
	row["admission"] = "admitted"
	return _run(db, state, replay, runner, entry, row)


static func _action(state: CampaignState, db: GameDB, action: String, row: Dictionary) -> String:
	match action:
		"vest":
			return HeroProgress.equip(state, 10, HeroProgress.Gear.VEST, db)
		"seal":
			return HeroProgress.equip(state, 10, HeroProgress.Gear.SEAL, db)
		"mastery":
			return HeroProgress.choose_mastery(state, 10, "inspiring", db)
		"seal_inspiring":
			var before := state.gold
			var notice := HeroProgress.equip(state, 10, HeroProgress.Gear.SEAL, db)
			if not notice.is_empty():
				return notice
			row["seal_price"] = HeroProgress.gear_cost(db, HeroProgress.Gear.SEAL)
			notice = HeroProgress.choose_mastery(state, 10, "inspiring", db)
			if notice.is_empty() and before - state.gold != row["seal_price"]:
				return "Seal or mastery charged an unexpected amount"
			return notice
		"captain", "equipped":
			if not state.working("war_school"):
				var notice := state.build(db, "war_school")
				if not notice.is_empty():
					return notice
			# These offers are actually discovered from the listed saves' original RNG.
			var squad := 24 if state.story_id == "raven_keep" else 15
			var notice := state.captains.train(state, db, squad)
			if not notice.is_empty():
				return notice
			row["offer"] = (state.captains.offers.get(squad, {}) as Dictionary).duplicate()
			notice = state.captains.hire(state, db, squad)
			if not notice.is_empty():
				return notice
			notice = state.captains.study(state, db, 1, &"drill")
			if not notice.is_empty() or action == "captain":
				return notice
			return _equipment(state, db)
		"refill":
			# The source has a wounded tier-3 pikeman. House rank II legally admits refills.
			var house := state.build(db, "house")
			if not house.is_empty():
				return house
			var before := DataConvert.to_int(PlayerCaptainRoster.squad_row(state, 2).get("fit"))
			var notice := Settlement.refill(state, db, 2)
			row["fit_before"] = before
			row["fit_after"] = DataConvert.to_int(
				PlayerCaptainRoster.squad_row(state, 2).get("fit")
			)
			return notice
		"repair":
			return _repair(state, db, row)
		"quarry":
			var notice := state.build(db, "quarry")
			if not notice.is_empty():
				return notice
			notice = Settlement.crew(state, db.rules.settlement.quarry_base_crew)
			row["quarry_crew"] = state.quarry_crew
			return notice
	return ""


static func _equipment(state: CampaignState, db: GameDB) -> String:
	var gear := state.captains.equipment
	while state.building_count("smithy") < 2:
		var notice := state.build(db, "smithy")
		if not notice.is_empty():
			return notice
	for slot: StringName in [&"weapon", &"chest"]:
		var notice := gear.craft(state, db, slot)
		if not notice.is_empty():
			return notice
		notice = gear.equip(state, db, 1, slot, gear.items.size())
		if not notice.is_empty():
			return notice
	# Actual seed889 day3 market slot, do not replace the daily roll or inject an item.
	var notice := gear.buy(state, db, 1, &"cloak_coarse_march")
	if not notice.is_empty():
		return notice
	return gear.equip(state, db, 1, &"cloak", gear.items.size())


static func _repair(state: CampaignState, db: GameDB, row: Dictionary) -> String:
	var siege := CampaignFort.saved_battle(db, state.fort)
	CampaignFort.restore(siege, state.fort)
	var site := 10672 if state.story_id == "raven_keep" else 992
	var tower: SiegeTower = siege.towers.get(site)
	if tower == null:
		return "saved damaged tower absent"
	row["site"] = site
	row["hp_before"] = tower.hp
	var notice := CampaignFort.change(
		state, db, SiegeCommand.Action.REPAIR_TOWER, tower.section, &"", site
	)
	if notice.is_empty():
		siege = CampaignFort.saved_battle(db, state.fort)
		CampaignFort.restore(siege, state.fort)
		tower = siege.towers.get(site)
		row["hp_after"] = tower.hp if tower != null else -1
	return notice


func _run(
	db: GameDB,
	state: CampaignState,
	replay: Replay,
	runner: SimRunner,
	entry: Dictionary,
	row: Dictionary
) -> Dictionary:
	var world := runner.world
	var full := DataConvert.to_bool(entry.get("full", false))
	var problem := ""
	if full:
		problem = Play.new(db)._run(
			runner, world.siege.assault_end + Play.SLACK_TICKS, null, null, null
		)
	else:
		runner.start(40)
		runner.collect()
	row["tick"] = world.tick
	row["native_ticks"] = world.cpp_ticks
	if (
		not problem.is_empty()
		or world.cpp_failed
		or world.cpp_ticks != world.tick
		or world.tick <= 0
		or not world.validate().is_empty()
	):
		row["status"] = "execution_failed"
		row["execution"] = "failed"
		row["detail"] = runner.live.stopped + problem + str(world.validate())
		return row
	row["execution"] = "completed" if full else "checkpoint"
	generation += 1
	problem = Verify.verify(state, replay, world, generation)
	if not problem.is_empty():
		row["status"] = "replay_failed"
		row["detail"] = problem
		row["replay"] = "failed"
		return row
	row["replay"] = "verified"
	row["status"] = "admitted"
	if full:
		row["winner"] = world.get_winner()
		if not runner.live.settle(state, world):
			row["status"] = "settlement_failed"
			row["settlement"] = "refused"
		else:
			row["status"] = "completed"
			row["settlement"] = "applied"
			return _verify_retention(state, entry, row)
	return row


static func _verify_retention(
	state: CampaignState, entry: Dictionary, row: Dictionary
) -> Dictionary:
	if entry["action"] == "equipped":
		row["officer_retained"] = state.captains.owned.has(1)
		if not DataConvert.to_bool(row["officer_retained"]):
			row["status"] = "settlement_failed"
			row["detail"] = "paid officer disappeared from ownership"
	elif entry["action"] == "seal_inspiring":
		var hero := PlayerCaptainRoster.squad_row(state, 10)
		row["retained_hero"] = hero
		if (
			not state.verified
			or not state.audit().is_empty()
			or DataConvert.to_int(hero.get("gear")) != HeroProgress.Gear.SEAL
			or HeroProgress.mastery(hero) != HeroProgress.Mastery.INSPIRING
		):
			row["status"] = "settlement_failed"
			row["detail"] = "verified hero lost paid Seal or Inspiring after settlement"
	return row
