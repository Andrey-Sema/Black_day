extends SceneTree
## Deterministic, bounded audit of the actual defense admission boundary and some full paths.
## No new game rules, no cheats: source cases are shipped story data and checked-in signed
## checkpoints. Extra deployment uses the same paid campaign actions as the player.
## The named derived-wear case only constructs plausible saved damage; it is not historical.
## Usage: godot --headless --path . -s res://tools/qa/defense_property_sweep.gd -- [--case=ID]
## Default: observe valid combinations; a native refusal is a finding, not a tool failure.
## --strict: also fail for any rejected admissible candidate (or refused planned command).

const Play = preload("res://tools/act1_play.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const FIXTURES := "res://tests/sim/fixtures/"
const SCENES := [
	"raven_keep",
	"salt_road",
	"white_mill",
	"linden_gate",
	"cinder_yard",
	"pale_bridge",
	"bellfoundry"
]
const SAVES: Array[Dictionary] = [
	{"id": "doctrine-drill", "file": "raven_keep_d1_doctrines.json"},
	{"id": "bow-school", "file": "raven_keep_d1_bow_school_4.json"},
	{"id": "veteran-roster", "file": "pale_bridge_d1_veterans.json"},
	{"id": "damaged-store", "file": "linden_gate_d2_night.json", "raid": true, "full": true},
	{"id": "large-yard", "file": "bellfoundry_d2_funded_prepared.json", "full": true},
	{"id": "hungry-dawn", "file": "cinder_yard_d3_morning.json"},
	{"id": "late-side-pair", "file": "salt_road_d4_morning.json", "full": true},
	{"id": "damaged-towers", "file": "bellfoundry_d8_tower_damage.json"},
	{"id": "veteran-night", "file": "pale_bridge_d2_veteran_raid.json", "raid": true},
]
const VARIANTS: Array[Dictionary] = [
	{"id": "paid-wall-normal", "scene": "raven_keep", "level": 0, "extra": "wall"},
	{"id": "paid-wall-post", "scene": "raven_keep", "level": 0, "extra": "wall-post"},
	{"id": "paid-mercenary", "scene": "white_mill", "level": 1, "extra": "mercenary", "full": true},
	{
		"id": "paid-wall-hard-north",
		"scene": "salt_road",
		"level": 1,
		"extra": "wall",
		"gate": "north",
		"full": true
	},
	{"id": "paid-roster-easy", "scene": "white_mill", "level": -1, "extra": "archer"},
	{"id": "paid-school-healer", "scene": "cinder_yard", "level": 1, "extra": "healer"},
	{"id": "derived-wear", "file": "bellfoundry_d8_tower_damage.json", "extra": "wear"},
	{
		"id": "paid-roster-normal-south",
		"scene": "raven_keep",
		"level": 0,
		"extra": "drummer",
		"gate": "south",
		"full": true
	},
]
var _generation: int = 97000


func _initialize() -> void:
	var requested := ""
	var strict := false
	for arg: String in OS.get_cmdline_user_args():
		if arg == "--strict":
			strict = true
		elif arg.begins_with("--case=") and not arg.trim_prefix("--case=").is_empty():
			requested = arg.trim_prefix("--case=")
		else:
			printerr("invalid sweep argument: " + arg)
			quit(2)
			return
	if (
		not NativeBridge.enabled
		or not NativeBridge.available()
		or SimRoute._session_version() != SiegeSession.VERSION
	):
		printerr("the native owner library is unavailable or has the wrong version")
		quit(1)
		return
	var cases := _manifest()
	var tally := {}
	var count := 0
	var faults := 0
	for entry: Dictionary in cases:
		if not requested.is_empty() and requested != str(entry["id"]):
			continue
		count += 1
		var row := _probe(entry)
		var status := str(row["status"])
		tally[status] = DataConvert.to_int(tally.get(status, 0)) + 1
		if (
			status
			in [
				"execution_failed",
				"command_effect_mismatch",
				"replay_failed",
				"settlement_failed",
				"invalid_fixture",
				"setup_failed"
			]
		):
			faults += 1
		elif strict and status in ["native_refused", "command_refused", "variant_unavailable"]:
			faults += 1
		print("DEFENSE_SWEEP " + JSON.stringify(row))
	if count == 0:
		printerr("unknown sweep case: " + requested)
		quit(2)
		return
	print("Defense sweep: %d cases, %s" % [count, JSON.stringify(tally)])
	quit(1 if faults else 0)


static func _manifest() -> Array[Dictionary]:
	var cases: Array[Dictionary] = []
	for scene: String in SCENES:
		for level: int in [-1, 0, 1]:
			cases.append({"id": "%s-l%d" % [scene, level], "scene": scene, "level": level})
	cases.append_array(SAVES)
	cases.append_array(VARIANTS)
	return cases


func _probe(entry: Dictionary) -> Dictionary:
	var row := {
		"id": entry["id"],
		"status": "setup_failed",
		"admission": "not_run",
		"execution": "not_run",
		"replay": "not_run",
		"settlement": "not_run",
		"detail": "",
		"tick": 0,
		"native_ticks": 0,
		"outcome": "none",
	}
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid():
		row["detail"] = "invalid game data"
		return row
	var state := _load_state(db, entry)
	if state == null:
		row["status"] = "invalid_fixture"
		row["detail"] = "checkpoint or authored scene did not load: " + CampaignCodec.trouble
		return row
	row["scene"] = state.story_id
	row["challenge"] = state.challenge
	row["campaign_seed"] = state.seed_value
	row["day"] = state.day
	row["fixture"] = entry.get("file", "authored")
	row["phase"] = "raid" if entry.get("raid", false) else "daylight"
	row["variant"] = entry.get("extra", "none")
	row["gold_before_variant"] = state.gold
	var action := _variation(state, db, str(row["variant"]))
	row["variant_spent"] = DataConvert.to_int(row["gold_before_variant"]) - state.gold
	if not action.is_empty():
		row["status"] = "variant_unavailable"
		row["detail"] = action
		return row
	if not entry.has("file"):
		StoryBot.prepare(db, state)
	var saved := CampaignCodec.encode(state)
	row["campaign_hash"] = saved.sha256_text()
	# Check that the exact adjusted campaign can reopen before trying the native boundary.
	# Historical signed fixtures may explicitly be unverified; that is their saved identity,
	# not a reason to call them verified ordinary campaigns.
	row["verified_campaign"] = state.verified
	var restored := CampaignCodec.decode(saved, db, false, true)
	if restored == null:
		row["status"] = "invalid_fixture"
		row["detail"] = "the adjusted campaign could not reopen: " + CampaignCodec.trouble
		return row
	row["gold"] = restored.gold
	row["doctrine"] = restored.doctrine.duplicate()
	row["roster"] = restored.roster.size()
	return _admit(db, restored, entry, row)


static func _load_state(db: GameDB, entry: Dictionary) -> CampaignState:
	if entry.has("file"):
		return CampaignCodec.decode(
			FileAccess.get_file_as_string(FIXTURES + str(entry["file"])), db, false, true
		)
	var scene := str(entry["scene"])
	var state := Play.new(db)._story_from_predecessor(scene).prepare(db, scene)
	if state != null:
		ChallengeLevel.choose(state, DataConvert.to_int(entry["level"]))
	return state


static func _variation(state: CampaignState, db: GameDB, extra: String) -> String:
	# Apply the variant before the bot spends its normal purse. A failed paid operation is
	# recorded as unavailable, not mistaken for a C++ refusal.
	var notice := ""
	match extra:
		"wall", "wall-post":
			notice = _paid_wall(state, db)
			if notice.is_empty() and extra == "wall-post":
				notice = _paid_post(state, db)
		"archer":
			notice = state.hire(db, &"archer")
		"drummer":
			notice = state.hire(db, &"drummer")
		"healer":
			notice = state.build(db, "war_school")
			if notice.is_empty():
				notice = state.hire(db, &"medic")
		"mercenary":
			notice = state.build(db, "mercenary_camp")
			if notice.is_empty():
				notice = state.hire(db, &"stradiot")
		"wear":
			notice = _derived_wear(state, db)
		"none":
			return ""
	return notice


static func _paid_wall(state: CampaignState, db: GameDB) -> String:
	var siege := CampaignFort.saved_battle(db, state.fort)
	if siege == null or siege.fortress.ring == null:
		return "no ring yard"
	var yard := siege.fortress.ring.yard
	var notice := ""
	# Try a tiny fixed grid of yard points. A rejection spends no gold.
	for offset: Vector2 in [
		Vector2(360, 160), Vector2(360, -160), Vector2(460, 220), Vector2(0, 240)
	]:
		var at := (yard.get_center() + offset).round()
		notice = CampaignFort.change(
			state, db, SiegeCommand.Action.BUILD_WALL, -1, SiegeCommand.WALL_ALONG, -1, at
		)
		if notice.is_empty():
			return ""
	return notice


static func _paid_post(state: CampaignState, db: GameDB) -> String:
	var siege := CampaignFort.saved_battle(db, state.fort)
	CampaignFort.restore(siege, state.fort)
	if siege.works.walls.is_empty():
		return "no field wall"
	var wall: FieldWall = siege.works.walls.back()
	for row: Dictionary in state.roster:
		if row.get("kind") == "archer":
			var ids := PackedInt32Array([DataConvert.to_int(row["id"])])
			return CampaignDeployment.post(
				state, db, ids, wall.center, FieldRamparts.first_module(wall)
			)
	return "no archer available for this post"


## A synthetic but legal structural boundary from a real signed morning. Keep the
## purchases/roster/ledger exactly as-is, persist a tower and a side gate at zero HP.
## No claim that the original recorded battle destroyed those two pieces.
static func _derived_wear(state: CampaignState, db: GameDB) -> String:
	var siege := CampaignFort.saved_battle(db, state.fort)
	CampaignFort.restore(siege, state.fort)
	var sites := siege.towers.keys()
	sites.sort()
	for site: int in sites:
		var tower: SiegeTower = siege.towers[site]
		if tower.hp > 0 and not siege.fortress.side_gates.is_empty():
			tower.hp = 0
			siege.fortress.side_gates[0].hp = 0
			CampaignFort.store(state, siege)
			return ""
	return "no standing tower and side gate in the derived fixture"


func _admit(db: GameDB, state: CampaignState, entry: Dictionary, row: Dictionary) -> Dictionary:
	var raid := DataConvert.to_bool(entry.get("raid", false))
	if not CampaignBattle.begin(state, raid):
		row["detail"] = "the campaign did not begin this phase"
		return row
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	if world == null or world.siege == null:
		row["detail"] = "no siege world"
		return row
	row["battle_seed"] = replay.rng_seed
	_features(row, world)
	var runner := SimRunner.new(world, false)
	_generation += 1
	SiegeRefusal.clear()
	if not runner.begin_defense(state, _generation):
		row["admission"] = "refused"
		row["status"] = "native_refused"
		row["detail"] = SimRoute.refusal(world, true)
		return row
	row["admission"] = "admitted"
	return _execute(db, state, replay, runner, entry, row)


static func _features(row: Dictionary, world: SimWorld) -> void:
	var siege := world.siege
	row["units"] = world.units.size()
	row["field_walls"] = siege.works.walls.size()
	row["field_wall_posts"] = 0
	for squad: SimSquad in world.squads:
		if squad.team == 0 and FieldRamparts.is_field(squad.wall_section):
			row["field_wall_posts"] = DataConvert.to_int(row["field_wall_posts"]) + 1
	row["tower_ruins"] = 0
	for tower: SiegeTower in siege.towers.values():
		if tower.hp == 0:
			row["tower_ruins"] = DataConvert.to_int(row["tower_ruins"]) + 1
	for tower: SiegeTower in siege.works.towers:
		if tower.hp == 0:
			row["tower_ruins"] = DataConvert.to_int(row["tower_ruins"]) + 1
	row["warehouse_hp"] = siege.powder_hp
	row["side_gate_hp"] = []
	for gate: SiegeSegment in siege.fortress.side_gates:
		(row["side_gate_hp"] as Array).append(gate.hp)
	row["paired_side_squads"] = preload("res://src/sim/siege/siege_session_sides.gd").pair_squads(
		world
	)


func _execute(
	db: GameDB,
	state: CampaignState,
	replay: Replay,
	runner: SimRunner,
	entry: Dictionary,
	row: Dictionary
) -> Dictionary:
	var gate_side := str(entry.get("gate", ""))
	if not gate_side.is_empty():
		_gate_orders(runner, replay, gate_side, row)
	else:
		runner.start(1)
		runner.collect()
	var world := runner.world
	var problem := ""
	if entry.get("full", false) and runner.live.stopped.is_empty():
		problem = Play.new(db)._run(
			runner, world.siege.assault_end + Play.SLACK_TICKS, null, null, null
		)
	row["tick"] = world.tick
	row["native_ticks"] = world.cpp_ticks
	if not runner.live.stopped.is_empty() or world.cpp_failed or world.cpp_ticks != world.tick:
		row["status"] = "execution_failed"
		row["execution"] = "owner_stopped"
		row["detail"] = runner.live.stopped
		return row
	if not problem.is_empty() or world.tick == 0 or not world.validate().is_empty():
		row["status"] = "execution_failed"
		row["execution"] = "invalid_or_no_outcome"
		row["detail"] = problem if not problem.is_empty() else str(world.validate())
		return row
	row["execution"] = "first_tick" if not entry.get("full", false) else "completed"
	row["status"] = "admitted"
	if row.has("order_status"):
		row["status"] = str(row.get("order_status", "command_refused"))
	if entry.get("full", false):
		_finish(state, replay, runner, row)
	return row


func _gate_orders(runner: SimRunner, replay: Replay, side: String, row: Dictionary) -> void:
	var fort := runner.world.siege.fortress
	var gate: SiegeSegment
	for candidate: SiegeSegment in fort.side_gates:
		if (fort.ring.run_of(candidate) == SiegeRing.TOP) == (side == "north"):
			gate = candidate
			break
	row["orders"] = []
	if gate == null or gate.hp <= 0:
		row["order_detail"] = "no intact side gate"
		row["order_status"] = "variant_unavailable"
		return
	for action: SiegeCommand.Action in [
		SiegeCommand.Action.LOWER_GRATE,
		SiegeCommand.Action.OPEN_GATE,
		SiegeCommand.Action.RAISE_GRATE,
		SiegeCommand.Action.CLOSE_GATE
	]:
		var cmd := SiegeCommand.create(runner.world.tick + 1, action, gate.index)
		var accepted := runner.queue_command(cmd)
		var result := {"action": SiegeCommand.Action.keys()[action], "accepted": accepted}
		if not accepted:
			result["detail"] = runner.refusal
			if not row.has("order_detail"):
				row["order_detail"] = (
					runner.refusal if not runner.refusal.is_empty() else "no reason recorded"
				)
				row["order_status"] = "command_refused"
		else:
			replay.record(cmd)
			runner.start(1)
			runner.collect()
			result["passable"] = gate.passable()
			result["leaves_open"] = gate.leaves_open
			result["grate_raised"] = gate.grate_raised
			if (
				(
					gate.leaves_open
					!= (action in [SiegeCommand.Action.OPEN_GATE, SiegeCommand.Action.RAISE_GRATE])
				)
				or (
					gate.grate_raised
					!= (action in [SiegeCommand.Action.RAISE_GRATE, SiegeCommand.Action.CLOSE_GATE])
				)
				or gate.passable() != (action == SiegeCommand.Action.RAISE_GRATE)
			):
				row["order_detail"] = "a queued gate action did not apply as expected"
				row["order_status"] = "command_effect_mismatch"
		(row["orders"] as Array).append(result)
		if not runner.live.stopped.is_empty():
			break


func _finish(state: CampaignState, replay: Replay, runner: SimRunner, row: Dictionary) -> void:
	var world := runner.world
	row["outcome"] = "held" if world.get_winner() == 0 else "lost"
	_generation += 1
	var problem := Verify.verify(state, replay, world, _generation)
	row["replay"] = "verified" if problem.is_empty() else "failed"
	if not problem.is_empty():
		row["status"] = "replay_failed"
		row["detail"] = problem
	elif not runner.live.settle(state, world):
		row["status"] = "settlement_failed"
		row["settlement"] = "refused"
		row["detail"] = "native receipt was refused"
	else:
		row["settlement"] = "applied"
		if row["status"] == "admitted":
			row["status"] = "completed"
