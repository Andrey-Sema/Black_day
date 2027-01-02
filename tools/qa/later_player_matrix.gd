extends SceneTree
# Independent QA: legal player actions from checked-in current signed checkpoints and fresh starts.
# No project writes, test gold, changed seed, modified catalog or direct live-state mutation.
# Bounded checkpoint != terminal. Every admitted replay uses original accepted public commands.
# Run from project: godot --headless --path . -s res://tools/qa/later_player_matrix.gd
# -- --case=raven3-gate (or an absolute off-tree script path).
# gdlint: disable=max-file-lines
const Play = preload("res://tools/act1_play.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const Proof = preload("res://src/core/siege_proof.gd")
const A := SiegeCommand.Action
const FIXTURES := "res://tests/sim/fixtures/"
const SOURCES: Array[Dictionary] = [
	{"id": "raven3", "file": "raven_keep_d3_morning"},
	{"id": "salt2n", "file": "salt_road_d2_night"},
	{"id": "raven2", "file": "raven_keep_d2_earned_storeless"},
	{"id": "linden2", "file": "linden_gate_d2_barracks"},
	{"id": "cinder2", "file": "cinder_yard_d2_wave_gate"},
	{"id": "bell2", "file": "bellfoundry_d2_veteran"},
	{"id": "pale1v", "file": "pale_bridge_d1_veterans"},
	{"id": "raven1", "scene": "raven_keep", "challenge": 0},
	{"id": "salt1", "scene": "salt_road", "challenge": 1},
	{"id": "white1", "scene": "white_mill", "challenge": -1},
	{"id": "linden1", "scene": "linden_gate", "challenge": 0},
	{"id": "cinder1", "scene": "cinder_yard", "challenge": -1},
	{"id": "pale1", "scene": "pale_bridge", "challenge": 1},
	{"id": "bell1", "scene": "bellfoundry", "challenge": 0}
]
const POLICIES: Array[String] = ["gate", "support", "works"]
var live_row: Dictionary
var live_replay: Replay
var limit := 720
var out_dir := ""
var generation := 2700100


func _initialize() -> void:
	var wanted := ""
	var first := 0
	var last := SOURCES.size() * POLICIES.size()
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--case="):
			wanted = arg.trim_prefix("--case=")
		elif arg.begins_with("--from="):
			first = arg.trim_prefix("--from=").to_int()
		elif arg.begins_with("--to="):
			last = arg.trim_prefix("--to=").to_int()
		elif arg.begins_with("--ticks="):
			limit = clampi(arg.trim_prefix("--ticks=").to_int(), 300, 1500)
		elif arg.begins_with("--out="):
			out_dir = arg.trim_prefix("--out=")
		else:
			quit(2)
			return
	if SimRoute._session_version() != SiegeSession.VERSION or not NativeBridge.available():
		print("LATER_ERROR current native owner unavailable")
		quit(1)
		return
	if first < 0 or last > SOURCES.size() * POLICIES.size() or first >= last:
		quit(2)
		return
	var statuses := {}
	var count := 0
	for index in range(first, last):
		var source: Dictionary = SOURCES[index / POLICIES.size()]
		var policy: String = POLICIES[index % POLICIES.size()]
		var id := "%s-%s" % [source["id"], policy]
		if not wanted.is_empty() and id != wanted:
			continue
		var start := Time.get_ticks_msec()
		var row := _case(source, policy, index, id)
		row["ms"] = Time.get_ticks_msec() - start
		var status := str(row["status"])
		statuses[status] = DataConvert.to_int(statuses.get(status)) + 1
		count += 1
		print("LATER_CASE ", JSON.stringify(row))
	print(
		"LATER_TOTAL ",
		JSON.stringify({"count": count, "statuses": statuses, "abi": SiegeSession.VERSION})
	)
	var clean := (
		DataConvert.to_int(statuses.get("checkpoint"))
		+ DataConvert.to_int(statuses.get("terminal"))
	)
	quit(2 if count == 0 else int(clean != count))


static func _checked(state: CampaignState) -> bool:
	if (
		state == null
		or not state.verified
		or not state.audit().is_empty()
		or not state.can_manage()
	):
		return false
	for entry: Dictionary in state.ledger.entries:
		var reason := str(entry["reason"])
		if reason.begins_with("test_") or reason.begins_with("trial_"):
			return false
	return true


static func _source(db: GameDB, entry: Dictionary, row: Dictionary) -> CampaignState:
	if entry.has("file"):
		var text := FileAccess.get_file_as_string(FIXTURES + str(entry["file"]) + ".json")
		row["source_sha"] = text.sha256_text()
		return CampaignCodec.decode(text, db, false, true)
	var state := Play.new(db)._story_from_predecessor(str(entry["scene"])).prepare(
		db, str(entry["scene"])
	)
	if state != null:
		ChallengeLevel.choose(state, DataConvert.to_int(entry["challenge"]))
		row["source_sha"] = CampaignCodec.encode(state).sha256_text()
	return state


static func _fort(db: GameDB, state: CampaignState) -> SiegeBattle:
	var siege := CampaignFort.saved_battle(db, state.fort)
	CampaignFort.restore(siege, state.fort)
	return siege


static func _gate(fort: SiegeFortress, side: Vector2) -> SiegeSegment:
	var fallback: SiegeSegment = null
	for gate: SiegeSegment in fort.all_gates:
		if gate.captured:
			continue
		if gate.hp > 0:
			if fort.outward(gate) == side:
				return gate
			if fallback == null or fallback.hp <= 0:
				fallback = gate
		elif fallback == null:
			fallback = gate
	return fallback


static func _pieces(fort: SiegeFortress) -> Array[SiegeSegment]:
	var sections: Array[SiegeSegment] = fort.segments.duplicate()
	if fort.ring != null:
		sections.append_array(fort.ring.pieces)
	return sections


static func _damaged(siege: SiegeBattle, gates: bool) -> SiegeSegment:
	# A real damaged section only, no created HP states.
	for piece: SiegeSegment in _pieces(siege.fortress):
		if piece.gate == gates and not piece.captured and siege.needs_repair(piece):
			return piece
	return null


func _prep(
	label: String, state: CampaignState, before: int, notice: String, detail: String = ""
) -> void:
	(live_row["prep"] as Array).append(
		{
			"action": label,
			"detail": detail,
			"notice": notice,
			"gold_delta": state.gold - before,
			"accepted": notice.is_empty()
		}
	)
	if notice.is_empty():
		live_row["prep_accepted"] = DataConvert.to_int(live_row["prep_accepted"]) + 1
	else:
		live_row["prep_refused"] = DataConvert.to_int(live_row["prep_refused"]) + 1


func _build(state: CampaignState, db: GameDB, kind: String) -> void:
	var before := state.gold
	_prep("build_" + kind, state, before, state.build(db, kind))


func _hire(state: CampaignState, db: GameDB, kind: StringName) -> void:
	if state.phase != CampaignState.Phase.MORNING:
		return
	var before := state.gold
	_prep("hire_" + String(kind), state, before, state.hire(db, kind))


func _repair(state: CampaignState, db: GameDB, gates: bool) -> void:
	var piece := _damaged(_fort(db, state), gates)
	if piece == null:
		return
	var before := state.gold
	var notice := CampaignFort.change(state, db, A.REPAIR, piece.index, &"")
	_prep("repair_gate" if gates else "repair_wall", state, before, notice, str(piece.index))


static func _roster_ids(state: CampaignState, db: GameDB, policy: String) -> PackedInt32Array:
	var ids := PackedInt32Array()
	var wanted: Array[StringName] = [&"captain", &"pikeman", &"swordsman"]
	if policy == "support":
		wanted = [&"captain", &"medic", &"sapper"]
	elif policy == "works":
		wanted = [&"pikeman", &"archer", &"swordsman"]
	for kind: StringName in wanted:
		for member: Dictionary in state.roster:
			if str(member["kind"]) == String(kind) and DataConvert.to_int(member["fit"]) > 0:
				ids.append(DataConvert.to_int(member["id"]))
				break
	if ids.size() < 2:
		for member: Dictionary in state.roster:
			var id := DataConvert.to_int(member["id"])
			var kind := StringName(str(member["kind"]))
			if id in ids or DataConvert.to_int(member["fit"]) <= 0 or not db.has_unit(kind):
				continue
			ids.append(id)
			if ids.size() >= 3:
				break
	return ids


func _prepare(db: GameDB, state: CampaignState, policy: String, side: Vector2) -> PackedInt32Array:
	if policy == "gate":
		if not state.working("smithy"):
			_build(state, db, "smithy")
		# Some authentic mornings already have trained workers, others must spend
		# actual reservists on a forge crew. Keep odd-day unstaffed refusal controls.
		if state.day % 2 == 0 and not CampaignSmithy.staffed(state):
			if not state.working("market"):
				_build(state, db, "market")
			if state.working("smithy") and state.smithy_crew <= 0:
				var before := state.gold
				_prep("smithy_crew", state, before, CampaignSmithy.crew(state, 1))
		_repair(state, db, true)
		_hire(state, db, &"pikeman")
	elif policy == "support":
		if not state.working("infirmary"):
			_build(state, db, "infirmary")
		_hire(state, db, &"sapper")
		_hire(state, db, &"medic")
		# Equip a real living hero if available; no synthetic experience/equipment.
		var hero := PlayerCaptainRoster.squad_row(state, 10)
		if (
			not hero.is_empty()
			and DataConvert.to_int(hero.get("fit")) > 0
			and DataConvert.to_int(hero.get("gear")) != HeroProgress.Gear.VEST
		):
			var before := state.gold
			_prep(
				"hero_vest",
				state,
				before,
				HeroProgress.equip(state, 10, HeroProgress.Gear.VEST, db)
			)
	else:
		if not state.working("smithy"):
			_build(state, db, "smithy")
		if state.town_rules != null and state.metal < state.town_rules.tower_metal:
			if not state.working("market"):
				_build(state, db, "market")
			if state.working("market"):
				var before := state.gold
				_prep("stock_metal", state, before, state.stock("metal"))
		_repair(state, db, false)
		if state.can_build("barracks"):
			_build(state, db, "barracks")
		_hire(state, db, &"archer")
		_prepare_works(db, state, side)
	var ids := _roster_ids(state, db, policy)
	var fort := _fort(db, state).fortress
	var gate := _gate(fort, side)
	if gate != null and not ids.is_empty():
		var home := (fort.center(gate) - fort.outward(gate) * 200.0).round()
		var before := state.gold
		_prep(
			"deploy",
			state,
			before,
			CampaignDeployment.post(state, db, ids, home),
			"gate %d to %s" % [gate.index, home]
		)
	return ids


func _prepare_works(db: GameDB, state: CampaignState, side: Vector2) -> void:
	var siege := _fort(db, state)
	var gate := _gate(siege.fortress, side)
	if gate == null:
		return
	var outward := siege.fortress.outward(gate)
	var center := siege.fortress.center(gate)
	# Place by an actual gate, away from the passage central lane. The player's API
	# adjudicates collisions, treasury, smithy, and the available work bounds.
	var point := (center + outward * 320.0 + outward.orthogonal() * 160.0).round()
	var before := state.gold
	_prep(
		"field_wall",
		state,
		before,
		CampaignFort.change(state, db, A.BUILD_WALL, -1, SiegeCommand.WALL_ACROSS, -1, point),
		str(point)
	)
	# A second flank piece lets a player retain one upgraded wall while removing
	# the other; no point is manually accepted by bypassing the real work API.
	var other_point := (center + outward * 310.0 - outward.orthogonal() * 170.0).round()
	before = state.gold
	_prep(
		"field_wall_second",
		state,
		before,
		CampaignFort.change(state, db, A.BUILD_WALL, -1, SiegeCommand.WALL_ALONG, -1, other_point),
		str(other_point)
	)
	var tower_point := (center + outward * 430.0 - outward.orthogonal() * 170.0).round()
	before = state.gold
	_prep(
		"field_tower",
		state,
		before,
		CampaignFort.change(state, db, A.BUILD_TOWER, -1, &"arrow", -1, tower_point),
		str(tower_point)
	)
	siege = _fort(db, state)
	if not siege.works.walls.is_empty():
		var wall: FieldWall = siege.works.walls.back()
		before = state.gold
		_prep(
			"upgrade_wall",
			state,
			before,
			CampaignFort.change(state, db, A.UPGRADE_WALL, -1, &"", -1, wall.center),
			str(wall.center)
		)
		siege = _fort(db, state)
		if siege.works.walls.size() > 1:
			wall = siege.works.walls.front()
			before = state.gold
			_prep(
				"remove_wall",
				state,
				before,
				CampaignDemolition.field_wall(state, db, wall.center),
				str(wall.center)
			)


static func _active(w: SimWorld, wanted: PackedInt32Array, ground := false) -> PackedInt32Array:
	var ids := PackedInt32Array()
	for id: int in wanted:
		var squad := w.get_squad(id)
		if (
			squad != null
			and squad.is_alive()
			and squad.team == 0
			and not squad.routed
			and not squad.autonomous_guard
			and (not ground or squad.wall_section < 0)
		):
			ids.append(id)
	if ids.is_empty():
		for squad: SimSquad in w.squads:
			if (
				squad.team == 0
				and squad.is_alive()
				and not squad.routed
				and not squad.autonomous_guard
				and (not ground or squad.wall_section < 0)
			):
				ids.append(squad.id)
				if ids.size() >= 2:
					break
	return ids


static func _kind(w: SimWorld, role: StringName, ground := false) -> SimSquad:
	for squad: SimSquad in w.squads:
		if (
			squad.team == 0
			and squad.is_alive()
			and not squad.routed
			and not squad.autonomous_guard
			and squad.def.id == role
			and (not ground or squad.wall_section < 0)
		):
			return squad
	return null


func _record_count(key: String, value: String) -> void:
	var counts: Dictionary = live_row[key] as Dictionary
	counts[value] = DataConvert.to_int(counts.get(value)) + 1


func _queue(runner: SimRunner, command: SimCommand) -> void:
	if command == null:
		return
	var local := command.validate(runner.world)
	var visible := OrderReasons.of(runner.world, command)
	var pending := runner.world._pending.size()
	var taken := runner.queue_command(command)
	var label := command.get_kind()
	if command is SiegeCommand:
		label += ":" + str(A.keys()[(command as SiegeCommand).operation])
	var recorded := {
		"action": label,
		"accepted": taken,
		"local": local,
		"visible": visible,
		"reason": runner.refusal,
		"tick": runner.world.tick,
		"pending_before": pending,
		"command": command.to_dict()
	}
	(live_row["orders"] as Array).append(recorded)
	if taken:
		live_replay.record(command)
		_record_count("accepted", label)
		return
	_record_count("refused", label)
	if not local.is_empty():
		_record_count("expected_refusals", local)
	elif not visible.is_empty():
		_record_count("expected_refusals", visible)
	else:
		_record_count("unexplained_refusals", runner.refusal)


func _gate_controls(runner: SimRunner, gate_index: int, opening: bool) -> void:
	var world := runner.world
	var gate := world.siege.fortress.segment(gate_index)
	if gate == null or gate.hp <= 0 or gate.captured:
		return
	var tick := world.tick + 1
	if gate.leaves_open != opening:
		_queue(
			runner, SiegeCommand.create(tick, A.OPEN_GATE if opening else A.CLOSE_GATE, gate.index)
		)
	if gate.grate_raised != opening:
		_queue(
			runner,
			SiegeCommand.create(tick, A.RAISE_GRATE if opening else A.LOWER_GRATE, gate.index)
		)


func _gate_policy(
	runner: SimRunner,
	index: int,
	roster: PackedInt32Array,
	gate: int,
	home: Vector2,
	outside: Vector2
) -> void:
	var w := runner.world
	var ids := _active(w, roster, true)
	var tick := w.tick + 1
	match index:
		0, 5:
			_gate_controls(runner, gate, true)
		1:
			if not ids.is_empty():
				_queue(runner, SetStanceCommand.create(tick, ids, SimSquad.Stance.HOLD_GROUND))
				_queue(runner, MoveCommand.create(tick, ids, outside))
		2, 4:
			if not ids.is_empty():
				_queue(runner, RetreatCommand.create(tick, ids, home))
		3:
			_gate_controls(runner, gate, false)
		6:
			if not ids.is_empty():
				_queue(runner, MoveCommand.create(tick, ids, outside))


func _repair_order(runner: SimRunner) -> bool:
	var w := runner.world
	var sapper := _kind(w, &"sapper")
	if sapper == null:
		return false
	var piece := _damaged(w.siege, false)
	if piece == null:
		piece = _damaged(w.siege, true)
	if piece == null:
		return false
	_queue(runner, SiegeCommand.create(w.tick + 1, A.REPAIR, piece.index, [sapper.id]))
	return true


func _raid_hire(runner: SimRunner) -> void:
	var w := runner.world
	if w.commander == null or not w.commander.raid or w.supplies == null:
		return
	for kind: StringName in [&"medic", &"sapper", &"pikeman"]:
		var quote := w.supplies.raid_price(kind)
		if quote >= 0:
			_queue(runner, RaidHireCommand.create(w.tick + 1, kind, quote))
			return


func _support_policy(
	runner: SimRunner, index: int, roster: PackedInt32Array, home: Vector2
) -> void:
	var w := runner.world
	var tick := w.tick + 1
	var ids := _active(w, roster, true)
	var hero := _kind(w, &"captain", true)
	var medic := _kind(w, &"medic", true)
	if index == 0:
		_raid_hire(runner)
	elif index == 1 and not ids.is_empty():
		_queue(runner, SetStanceCommand.create(tick, ids, SimSquad.Stance.HOLD_GROUND))
		_queue(runner, MoveCommand.create(tick, ids, home))
	elif index in [2, 5]:
		if not _repair_order(runner) and not ids.is_empty():
			_queue(runner, MoveCommand.create(tick, ids, home))
	elif index == 3 and hero != null and hero.support_ready <= w.tick:
		_queue(runner, HeroCommand.create(tick, hero.id))
	elif index == 4 and hero != null and medic != null:
		# Ordinary move-to-ally position: no synthetic healing/teleport action.
		_queue(runner, MoveCommand.create(tick, [medic.id], hero.anchor.round()))
	elif index == 6 and not ids.is_empty():
		_queue(runner, RetreatCommand.create(tick, ids, home))


func _works_policy(runner: SimRunner, index: int, roster: PackedInt32Array, home: Vector2) -> void:
	var w := runner.world
	var ids := _active(w, roster, true)
	var tick := w.tick + 1
	if ids.is_empty():
		return
	var fort := w.siege.fortress
	if index == 0:
		var start := (
			(home - Vector2(0, 100))
			. clamp(w.bounds.position + Vector2.ONE * 40, w.bounds.end - Vector2.ONE * 40)
			. round()
		)
		var end := (
			(home + Vector2(0, 100))
			. clamp(w.bounds.position + Vector2.ONE * 40, w.bounds.end - Vector2.ONE * 40)
			. round()
		)
		if start != end:
			_queue(runner, FormLineCommand.create(tick, ids, start, end, false, true))
		_queue(
			runner, AttackMoveCommand.create(tick, ids, home, FormationPlan.Arrangement.LINE, true)
		)
	elif index == 1:
		_queue(runner, SetStanceCommand.create(tick, ids, SimSquad.Stance.HOLD_GROUND))
	elif index == 2:
		var archer := _kind(w, &"archer", true)
		if archer != null:
			for section: SiegeSegment in _pieces(fort):
				if not section.gate and section.hp > 0 and not section.captured:
					_queue(runner, SiegeCommand.create(tick, A.MOUNT, section.index, [archer.id]))
					break
	elif index == 3:
		for enemy: SimSquad in w.squads:
			if enemy.team == 1 and enemy.is_alive() and enemy.wall_section < 0:
				_queue(runner, AttackCommand.create(tick, ids, enemy.id, false))
				break
	elif index == 4:
		for machine: SiegeMachine in w.siege.machines:
			if machine.active():
				_queue(runner, SiegeCommand.create(tick, A.ATTACK_ENGINE, machine.id, ids))
				break
	elif index in [5, 6]:
		_queue(runner, RetreatCommand.create(tick, ids, home))


# gdlint: disable=max-returns
func _case(entry: Dictionary, policy: String, index: int, id: String) -> Dictionary:
	live_row = {
		"id": id,
		"policy": policy,
		"source": entry.get("file", "fresh canonical"),
		"status": "source_excluded",
		"admission": "not_run",
		"execution": "not_run",
		"replay": "not_run",
		"receipt": "not_run",
		"prep": [],
		"prep_accepted": 0,
		"prep_refused": 0,
		"orders": [],
		"accepted": {},
		"refused": {},
		"expected_refusals": {},
		"unexplained_refusals": {},
		"tick": 0,
		"native_ticks": 0,
		"dropped": 0,
		"observations": []
	}
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _source(db, entry, live_row)
	if not _checked(state):
		live_row["detail"] = (
			CampaignCodec.trouble
			if state == null
			else "unverified, unaudited, wrong phase or grant"
		)
		return live_row
	live_row["scene"] = state.story_id
	live_row["day"] = state.day
	live_row["night"] = state.phase == CampaignState.Phase.NIGHT
	live_row["challenge"] = state.challenge
	live_row["initial_gold"] = state.gold
	live_row["initial_roster"] = state.roster.size()
	var side: Vector2 = [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT][index % 4]
	var ids := _prepare(db, state, policy, side)
	live_row["ready_gold"] = state.gold
	live_row["ready_roster"] = state.roster.size()
	var signed := CampaignCodec.encode(state)
	live_row["prepared_sha"] = signed.sha256_text()
	state = CampaignCodec.decode(signed, db, false, true)
	live_row["status"] = "prep_failed"
	if not _checked(state):
		live_row["detail"] = CampaignCodec.trouble if state == null else str(state.audit())
		return live_row
	if not CampaignBattle.begin(state, DataConvert.to_bool(live_row["night"])):
		live_row["detail"] = "actual signed phase not battle-ready"
		return live_row
	live_replay = CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, live_replay)
	if w == null or w.siege == null or not w.validate().is_empty():
		live_row["detail"] = "invalid constructed battle"
		return live_row
	var gate := _gate(w.siege.fortress, side)
	if gate == null:
		live_row["detail"] = "no usable aperture in constructed battle"
		return live_row
	var gate_index := gate.index
	var home := (
		w
		. clamp_to_field(w.siege.fortress.center(gate) - w.siege.fortress.outward(gate) * 200.0)
		. round()
	)
	var outside := (
		w
		. clamp_to_field(w.siege.fortress.center(gate) + w.siege.fortress.outward(gate) * 230.0)
		. round()
	)
	live_row["gate"] = gate_index
	live_row["gate_hp"] = gate.hp
	live_row["gate_side"] = str(w.siege.fortress.outward(gate))
	live_row["units"] = w.units.size()
	live_row["field_walls"] = w.siege.works.walls.size()
	live_row["field_towers"] = w.siege.works.towers.size()
	live_row["battle_seed"] = live_replay.rng_seed
	var runner := SimRunner.new(w, false)
	generation += 2
	SiegeRefusal.clear()
	if not runner.begin_defense(state, generation):
		live_row["status"] = "native_refused"
		live_row["admission"] = "refused"
		live_row["detail"] = SiegeRefusal.text()
		return live_row
	live_row["admission"] = "admitted"
	return _play(db, state, runner, ids, gate_index, home, outside, policy, signed)


func _observe(runner: SimRunner, roster: PackedInt32Array, gate_index: int) -> void:
	var world := runner.world
	var gate := world.siege.fortress.segment(gate_index)
	var squads: Array[Dictionary] = []
	for id: int in _active(world, roster):
		var squad := world.get_squad(id)
		if squad != null:
			squads.append(
				{
					"id": id,
					"kind": String(squad.def.id),
					"at": [squad.anchor.x, squad.anchor.y],
					"order": squad.order,
					"mode": squad.mode,
					"wall": squad.wall_section,
					"goal": [squad.order_point.x, squad.order_point.y]
				}
			)
	var gate_row := (
		{}
		if gate == null
		else {
			"hp": gate.hp,
			"open": gate.leaves_open,
			"grate": gate.grate_raised,
			"captured": gate.captured
		}
	)
	(live_row["observations"] as Array).append(
		{"tick": world.tick, "squads": squads, "gate": gate_row}
	)


# gdlint: disable=max-returns,function-arguments-number
func _play(
	db: GameDB,
	state: CampaignState,
	runner: SimRunner,
	ids: PackedInt32Array,
	gate: int,
	home: Vector2,
	outside: Vector2,
	policy: String,
	signed: String
) -> Dictionary:
	var w := runner.world
	var stages: Array[int] = [0, 20, 180, 340, 380, 520, 650]
	var stage := 0
	live_row["status"] = "execution_failed"
	while w.tick < limit and runner.live.winner == SimWorld.NO_WINNER:
		if stage < stages.size() and w.tick >= stages[stage]:
			_observe(runner, ids, gate)
			match policy:
				"gate":
					_gate_policy(runner, stage, ids, gate, home, outside)
				"support":
					_support_policy(runner, stage, ids, home)
				"works":
					_works_policy(runner, stage, ids, home)
			stage += 1
		var target := stages[stage] if stage < stages.size() else limit
		var ticks := mini(100, mini(limit - w.tick, maxi(1, target - w.tick)))
		var before := w.tick
		runner.start(ticks)
		runner.collect()
		live_row["tick"] = w.tick
		live_row["native_ticks"] = w.cpp_ticks
		live_row["dropped"] = runner.live.dropped
		if runner.live.dropped > 0:
			live_row["drop_reason"] = runner.live.last_drop
		if w.cpp_failed or w.cpp_ticks != w.tick or not runner.live.stopped.is_empty():
			live_row["execution"] = "owner_stopped"
			live_row["detail"] = runner.live.stopped
			live_row["refusal"] = SiegeRefusal.text()
			_dump(signed)
			return live_row
		if before == w.tick and runner.live.winner == SimWorld.NO_WINNER:
			live_row["detail"] = "no progress"
			_dump(signed)
			return live_row
		if not w.validate().is_empty():
			live_row["detail"] = Array(w.validate()).slice(0, 5)
			_dump(signed)
			return live_row
	_observe(runner, ids, gate)
	live_row["execution"] = "checkpoint" if runner.live.winner == SimWorld.NO_WINNER else "terminal"
	live_row["winner"] = runner.live.winner
	live_row["proof"] = Proof.claim(w)
	var verify := Verify.verify(state, live_replay, w, generation + 1)
	if not verify.is_empty():
		live_row["status"] = "replay_failed"
		live_row["replay"] = verify
		_dump(signed)
		return live_row
	live_row["replay"] = "verified"
	var result := "checkpoint"
	if runner.live.winner != SimWorld.NO_WINNER:
		if not runner.live.settle(state, w) or not state.verified or not state.audit().is_empty():
			live_row["status"] = "receipt_failed"
			live_row["detail"] = str(state.audit())
			_dump(signed)
			return live_row
		var settled := CampaignCodec.encode(state)
		if runner.live.settle(state, w) or CampaignCodec.encode(state) != settled:
			live_row["status"] = "duplicate_receipt"
			_dump(signed)
			return live_row
		if state.phase != CampaignState.Phase.DEFEAT:
			var restored := CampaignCodec.decode(settled, db, false, true)
			if (
				not _checked(restored)
				and (restored == null or not restored.verified or not restored.audit().is_empty())
			):
				live_row["status"] = "receipt_reopen_failed"
				_dump(signed)
				return live_row
		live_row["receipt"] = (
			"verified_defeat" if state.phase == CampaignState.Phase.DEFEAT else "verified"
		)
		result = "terminal"
	if runner.live.dropped > 0:
		result = "dropped_orders"
	elif not (live_row["unexplained_refusals"] as Dictionary).is_empty():
		result = "unexplained_refusals"
	elif (live_row["accepted"] as Dictionary).is_empty():
		result = "no_accepted_orders"
	live_row["status"] = result
	if result not in ["checkpoint", "terminal"]:
		_dump(signed)
	return live_row


func _dump(signed: String) -> void:
	if out_dir.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(out_dir)
	var file := FileAccess.open(out_dir.path_join(str(live_row["id"]) + ".json"), FileAccess.WRITE)
	if file != null:
		file.store_string(
			JSON.stringify(
				{"row": live_row, "signed_preparation": signed, "replay": live_replay.to_dict()},
				" "
			)
		)
