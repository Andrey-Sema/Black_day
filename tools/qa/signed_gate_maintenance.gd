extends SceneTree
## Actual signed ruined/damaged gates and ordinary player repairs at real prices.
## No created damage, resource injection, or synthetic fort state.
## --earned=PATH optionally adds the naturally earned signed night from the QA generator.
## --strict fails any unexpected refusal or issue; expected no-forge/no-gold denials are covered.
const Play = preload("res://tools/act1_play.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const A := SiegeCommand.Action
const FIXTURES := "res://tests/sim/fixtures/"
const CASES: Array[Dictionary] = [
	{"id": "raven-broken-east", "file": "raven_keep_d3_morning", "gate": 9, "action": "none"},
	{
		"id": "raven-rebuilt-east",
		"file": "raven_keep_d3_morning",
		"gate": 9,
		"action": "repair",
		"smith": true,
		"full": true
	},
	{
		"id": "raven-rebuilt-second-west",
		"file": "raven_keep_d3_morning",
		"gate": 67,
		"action": "repair",
		"smith": true
	},
	{
		"id": "salt-night-deny-smith",
		"file": "salt_road_d2_night",
		"gate": 9,
		"action": "deny",
		"full": true
	},
	{
		"id": "bell-damaged-east",
		"file": "bellfoundry_d2_veteran",
		"gate": 9,
		"action": "repair",
		"full": true
	},
	{
		"id": "salt-night-idle-second-west",
		"file": "salt_road_d2_night",
		"gate": 67,
		"action": "deny"
	},
	{
		"id": "bell-rebuilt-second-west",
		"file": "bellfoundry_d2_veteran",
		"gate": 67,
		"action": "repair",
		"full": true
	},
	{"id": "linden-low-funds", "file": "linden_gate_d2_barracks", "gate": 60, "action": "deny"},
	{"id": "raven-west-upgrade", "file": "raven_keep_d3_morning", "gate": 67, "action": "upgrade"},
	{
		"id": "earned-night-rebuilt-east",
		"file": "earned_raven_night",
		"gate": 9,
		"action": "repair",
		"smith": true,
		"full": true,
		"external": true,
		"next_dawn": true
	}
]
var generation := 123000
var earned_path := ""
var strict := false


func _initialize() -> void:
	var wanted := ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--case="):
			wanted = arg.trim_prefix("--case=")
		elif arg.begins_with("--earned="):
			earned_path = arg.trim_prefix("--earned=")
		elif arg == "--strict":
			strict = true
		else:
			quit(2)
			return
	if (
		not NativeBridge.enabled
		or not NativeBridge.available()
		or SimRoute._session_version() != SiegeSession.VERSION
	):
		quit(1)
		return
	var count := 0
	var failures := 0
	var totals := {}
	for entry: Dictionary in CASES:
		if not wanted.is_empty() and entry["id"] != wanted:
			continue
		if entry.get("external", false) and earned_path.is_empty():
			continue
		var row := _probe(entry)
		print("STATE_MAINT ", JSON.stringify(row))
		var status := str(row["status"])
		totals[status] = DataConvert.to_int(totals.get(status, 0)) + 1
		failures += int(status != "completed")
		count += 1
	print("STATE_MAINT_TOTAL ", JSON.stringify({"count": count, "summary": totals}))
	quit(2 if count == 0 else (1 if strict and failures > 0 else 0))


static func _fort(db: GameDB, state: CampaignState) -> SiegeBattle:
	var result := CampaignFort.saved_battle(db, state.fort)
	CampaignFort.restore(result, state.fort)
	return result


static func _gate_info(db: GameDB, state: CampaignState, target: int) -> Array:
	var gate := _fort(db, state).fortress.segment(target)
	return [gate.hp, gate.max_hp, state.gate_broken, state.gold, state.working("smithy")]


# gdlint: disable=max-returns
func _probe(entry: Dictionary) -> Dictionary:
	var row := {
		"id": entry["id"],
		"status": "setup_failed",
		"orders": [],
		"admission": "not_run",
		"settlement": "not_run",
		"replay": "not_run"
	}
	row["next_dawn"] = DataConvert.to_bool(entry.get("next_dawn", false))
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var plain := FileAccess.get_file_as_string(
		earned_path if entry.get("external", false) else FIXTURES + str(entry["file"]) + ".json"
	)
	row["source_sha256"] = plain.sha256_text()
	var state := CampaignCodec.decode(plain, db, false, true)
	if state == null or not state.verified or not state.audit().is_empty():
		return row
	var target := DataConvert.to_int(entry["gate"])
	var before := _gate_info(db, state, target)
	row["before"] = before
	var action := str(entry["action"])
	if entry.get("smith", false):
		for building: String in ["market", "smithy"]:
			if not state.buildings.has(building):
				var notice := state.build(db, building)
				if not notice.is_empty():
					row["detail"] = notice
					return row
		# Gate work needs actual staff, not merely an existing building.
		if state.smithy_crew <= 0:
			var notice := CampaignSmithy.crew(state, 1)
			row["crew_notice"] = notice
			if not notice.is_empty():
				row["detail"] = notice
				return row
		row["staffed"] = CampaignSmithy.staffed(state)

	if action in ["repair", "deny"]:
		var paid_before := state.gold
		var saved_before := CampaignCodec.encode(state)
		var notice := CampaignFort.change(state, db, A.REPAIR, target, &"")
		row["repair_notice"] = notice
		row["repair_cost"] = paid_before - state.gold
		if action == "deny":
			if notice.is_empty() or CampaignCodec.encode(state) != saved_before:
				row["status"] = "repair_transaction_mismatch"
				return row
			row["expected_denial"] = true
		elif not notice.is_empty():
			row["status"] = "repair_action_refused"
			row["detail"] = notice
			return row
		elif state.gold >= paid_before:
			row["status"] = "repair_transaction_mismatch"
			return row
	elif action == "upgrade":
		var fort := _fort(db, state).fortress
		var chosen := -1
		for piece: SiegeSegment in fort.ring.pieces:
			if (
				not piece.gate
				and fort.west_section(piece.index)
				and piece.hp > 0
				and piece.level < 2
			):
				chosen = piece.index
				break
		if chosen < 0:
			return row
		var paid_before := state.gold
		var notice := CampaignFort.change(state, db, A.UPGRADE_WALL, chosen, &"")
		row["upgrade"] = [chosen, notice, paid_before - state.gold]
		if not notice.is_empty() or state.gold >= paid_before:
			row["status"] = "upgrade_refused"
			return row
	row["after"] = _gate_info(db, state, target)
	var after: Array = row["after"]
	if action == "repair" and after[0] <= before[0]:
		row["status"] = "repair_transaction_mismatch"
		return row
	var signed := CampaignCodec.encode(state)
	row["campaign_sha256"] = signed.sha256_text()
	state = CampaignCodec.decode(signed, db, false, true)
	if state == null or not state.verified or not state.audit().is_empty():
		return row
	if _gate_info(db, state, target) != after:
		row["status"] = "repair_reopen_mismatch"
		return row
	if not CampaignBattle.begin(state, state.phase == CampaignState.Phase.NIGHT):
		return row
	var replay := CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, replay)
	if w == null or not w.validate().is_empty():
		return row
	var gate := w.siege.fortress.segment(target)
	if gate == null or gate.hp != after[0]:
		row["status"] = "constructed_gate_mismatch"
		return row
	row["actual_gate"] = [gate.hp, gate.leaves_open, gate.grate_raised, gate.passable()]
	row["seed"] = replay.rng_seed
	var runner := SimRunner.new(w, false)
	generation += 1
	if not runner.begin_defense(state, generation):
		row["status"] = "native_refused"
		row["admission"] = "refused"
		row["detail"] = SiegeRefusal.text()
		return row
	row["admission"] = "admitted"
	return _exercise(
		state, replay, runner, gate, DataConvert.to_bool(entry.get("full", false)), row
	)


func _exercise(
	state: CampaignState,
	replay: Replay,
	r: SimRunner,
	gate: SiegeSegment,
	full: bool,
	row: Dictionary
) -> Dictionary:
	var w := r.world
	var ruined := gate.hp == 0
	var expected := [A.CLOSE_GATE, A.LOWER_GRATE, A.OPEN_GATE, A.RAISE_GRATE]
	for operation: SiegeCommand.Action in expected:
		var cmd := SiegeCommand.create(w.tick + 1, operation, gate.index)
		var accepted := r.queue_command(cmd)
		var item := {"action": str(A.keys()[operation]), "accepted": accepted, "reason": r.refusal}
		if accepted:
			replay.record(cmd)
			r.start(1)
			r.collect()
		item["state"] = [gate.hp, gate.leaves_open, gate.grate_raised, gate.passable()]
		(row["orders"] as Array).append(item)
		if ruined:
			if not gate.passable():
				row["status"] = "ruin_became_blocking"
				return row
		elif not accepted:
			row["status"] = "intact_gate_order_refused"
			return row
		elif gate.passable() != (operation == A.RAISE_GRATE):
			row["status"] = "intact_gate_effect_mismatch"
			return row
	if full:
		var problem := Play.new(w.db)._run(
			r, w.siege.assault_end + Play.SLACK_TICKS, null, null, null
		)
		if not problem.is_empty():
			row["status"] = "late_owner_or_no_outcome"
			row["detail"] = problem
			return row
	else:
		r.start(10)
		r.collect()
	row["tick"] = w.tick
	row["native_ticks"] = w.cpp_ticks
	if (
		w.cpp_failed
		or w.cpp_ticks != w.tick
		or not r.live.stopped.is_empty()
		or not w.validate().is_empty()
	):
		row["status"] = "late_owner"
		row["detail"] = r.live.stopped
		return row
	generation += 1
	var failure := Verify.verify(state, replay, w, generation)
	row["replay"] = "verified" if failure.is_empty() else failure
	if not failure.is_empty():
		row["status"] = "replay_failed"
		return row
	if full:
		row["winner"] = w.get_winner()
		if not r.live.settle(state, w) or not state.verified or not state.audit().is_empty():
			row["status"] = "settlement_failed"
			return row
		row["settlement"] = "applied"
		if state.phase != CampaignState.Phase.DEFEAT:
			row["receipt_raid_before"] = [
				int(state.phase), state.raided, CampaignBattle.raid_due(state)
			]
			var restored := CampaignCodec.decode(CampaignCodec.encode(state), w.db, false, true)
			if restored == null or not restored.verified or not restored.audit().is_empty():
				row["status"] = "receipt_reopen_failed"
				return row
			row["receipt_raid_after"] = [
				int(restored.phase), restored.raided, CampaignBattle.raid_due(restored)
			]
			row["post_receipt_gate"] = _gate_info(w.db, restored, gate.index)
			row["receipt_reopen"] = "verified"
			if row["next_dawn"]:
				return _next_dawn(w.db, restored, gate.index, row)
		else:
			row["receipt_reopen"] = "not_saveable_defeat"
	row["status"] = "completed"
	return row


# An actually won raid may pass to the next morning. Record any new world conditions
# the real campaign produces; do not copy or manipulate old fort damage.
# gdlint: disable=max-returns
func _next_dawn(db: GameDB, state: CampaignState, target: int, row: Dictionary) -> Dictionary:
	var detail := {
		"day_before": state.day,
		"status": "cannot_advance",
		"phase": int(state.phase),
		"raided": state.raided,
		"raid_due": CampaignBattle.raid_due(state)
	}

	row["day_transition"] = detail
	if (
		state.phase != CampaignState.Phase.NIGHT
		or CampaignBattle.raid_due(state)
		or not state.advance()
	):
		row["status"] = "dawn_transition_failed"
		return row
	detail["day_after"] = state.day
	# Same ordinary dawn hooks used by CampaignFlow._advance (no test funding).
	if state.phase == CampaignState.Phase.MORNING:
		LimitsReset.dawn(state, db)
		Doctrine.grant(state, db)
		detail["dawn_incident"] = CampaignEvents.arrive(state, db)
	detail["gate"] = _gate_info(db, state, target)
	var hero := PlayerCaptainRoster.squad_row(state, 10)
	var initial_gold := state.gold
	var notice := HeroProgress.equip(state, 10, HeroProgress.Gear.VEST, db)
	detail["vest"] = [notice, initial_gold - state.gold]
	if not notice.is_empty():
		row["status"] = "dawn_paid_action_refused"
		return row
	if (
		HeroProgress.level(DataConvert.to_int(hero.get("xp")), db.rules.progress)
		>= db.rules.heroes.veteran_level
	):
		notice = HeroProgress.choose_mastery(state, 10, "steady", db)
		detail["steady"] = notice
		if not notice.is_empty():
			row["status"] = "dawn_paid_action_refused"
			return row
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	if (
		state == null
		or not state.verified
		or not state.audit().is_empty()
		or not CampaignBattle.begin(state, false)
	):
		row["status"] = "dawn_signed_reopen_failed"
		return row
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	detail["seed"] = replay.rng_seed
	var r := SimRunner.new(world, false)
	generation += 1
	if not r.begin_defense(state, generation):
		detail["detail"] = SiegeRefusal.text()
		row["status"] = "dawn_native_refused"
		return row
	r.start(40)
	r.collect()
	detail["tick"] = world.tick
	detail["native_ticks"] = world.cpp_ticks
	if world.cpp_failed or world.cpp_ticks != 40 or not world.validate().is_empty():
		row["status"] = "dawn_owner_failed"
		return row
	generation += 1
	var problem := Verify.verify(state, replay, world, generation)
	detail["replay"] = "verified" if problem.is_empty() else problem
	if not problem.is_empty():
		row["status"] = "dawn_replay_failed"
		return row
	detail["status"] = "completed"
	row["status"] = "completed"
	return row
