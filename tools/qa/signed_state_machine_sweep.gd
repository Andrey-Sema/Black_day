extends SceneTree
## Real signed current Act I state transitions; no altered HP, speed, cash or seed.
## Designed for bounded reproduction, one row per scenario/gate/group.
## --strict fails actual refusal, movement timeout, owner, replay and receipt issues.
## Combat deaths are reported as interference, never credited as successful travel.
## --secondary tests the second east/west apertures; --travel=500 is a fast diagnostic limit.
## --terminal continues a completed round trip to an actual outcome and settlement.
## --large-groups uses signed 5/6-arms and legally hired dragoon formations.
## --remaining-castles covers Linden/Cinder/Pale/Bell; opens only selected gate.
## White large N/S orders use positive-only routes; closed partial orders can
## legitimately contain inside subgoals. Physical collision is a separate oracle.
const Play = preload("res://tools/act1_play.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const A := SiegeCommand.Action
const SCENES := ["raven_keep", "salt_road", "white_mill"]
const SIDES := ["east", "west", "north", "south"]
const GROUPS := ["hero-mixed", "ordinary"]
const LARGE_GROUPS := ["five-arms", "support-block", "mixed-cavalry"]
const OTHER_CASTLES := ["linden_gate", "cinder_yard", "pale_bridge", "bellfoundry"]
var generation := 121000
var travel_limit := 1600
var full_terminal := false
var secondary_only := false
var strict := false
var large_groups := false
var other_castles := false


func _initialize() -> void:
	var wanted := ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--case="):
			wanted = arg.trim_prefix("--case=")
		elif arg.begins_with("--travel="):
			travel_limit = clampi(arg.trim_prefix("--travel=").to_int(), 500, 2000)
		elif arg == "--secondary":
			secondary_only = true
		elif arg == "--terminal":
			full_terminal = true
		elif arg == "--strict":
			strict = true
		elif arg == "--large-groups":
			large_groups = true
		elif arg == "--remaining-castles":
			other_castles = true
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
	var totals := {}
	var count := 0
	var failures := 0
	var attempted := 0
	if secondary_only and (large_groups or other_castles):
		quit(2)
		return
	var scenes: Array = ["raven_keep", "salt_road"] if secondary_only else SCENES
	if other_castles:
		scenes = OTHER_CASTLES
	var directions: Array = ["east-secondary", "west-secondary"] if secondary_only else SIDES
	var groups: Array = ["ordinary"] if secondary_only else GROUPS
	if large_groups:
		groups = LARGE_GROUPS
	for scene: String in scenes:
		for side: String in directions:
			for group: String in groups:
				var id := scene + "-" + side + "-" + group
				if not wanted.is_empty() and id != wanted:
					continue
				var row := _probe(scene, side, group)
				print("STATE_GATE ", JSON.stringify(row))
				var status := str(row["status"])
				totals[status] = DataConvert.to_int(totals.get(status, 0)) + 1
				if row["admission"] in ["admitted", "refused"]:
					attempted += 1
				if status not in ["completed", "combat_interference", "precondition_excluded"]:
					failures += 1
				count += 1
	print("STATE_GATE_TOTAL ", JSON.stringify({"count": count, "summary": totals}))
	quit(2 if count == 0 else (1 if attempted == 0 or (strict and failures > 0) else 0))


static func _gate_of(fort: SiegeFortress, side: String) -> SiegeSegment:
	var direction := side.trim_suffix("-secondary")
	var candidates: Array[SiegeSegment] = []
	for gate: SiegeSegment in fort.all_gates:
		var outward := fort.outward(gate)
		if (
			(outward == Vector2.RIGHT and direction == "east")
			or (outward == Vector2.LEFT and direction == "west")
			or (outward == Vector2.UP and direction == "north")
			or (outward == Vector2.DOWN and direction == "south")
		):
			candidates.append(gate)
	var index := int(side.ends_with("-secondary"))
	return candidates[index] if candidates.size() > index else null


# gdlint: disable=max-returns
func _probe(scene: String, side: String, group: String) -> Dictionary:
	var row := {
		"scene": scene,
		"side": side,
		"group": group,
		"status": "setup_failed",
		"admission": "not_run",
		"orders": [],
		"replay": "not_run"
	}
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := Play.new(db)._story_from_predecessor(scene).prepare(db, scene)
	if state == null or not state.verified:
		return row
	var initial_gold := state.gold
	for building: String in ["house", "market", "smithy", "barracks"]:
		if not state.working(building) and not state.build(db, building).is_empty():
			row["detail"] = "town action refused: " + building
			return row
	if group in ["hero-mixed", "five-arms", "support-block", "mixed-cavalry"]:
		var notice := HeroProgress.equip(state, 10, HeroProgress.Gear.VEST, db)
		if not notice.is_empty():
			row["detail"] = notice
			return row
	var ids := PackedInt32Array()
	var wanted: Array = ["captain", "pikeman"] if group == "hero-mixed" else ["pikeman", "archer"]
	if group == "five-arms":
		wanted = ["captain", "pikeman", "swordsman", "archer", "arquebusier"]
	elif group == "support-block":
		wanted = ["captain", "pikeman", "archer", "medic", "standard", "sapper"]
	elif group == "mixed-cavalry":
		var hire := state.hire(db, &"dragoon")
		row["hire_notice"] = hire
		if not hire.is_empty():
			row["status"] = "precondition_excluded"
			row["detail"] = "legal dragoon hire not available"
			return row
		wanted = ["captain", "pikeman", "dragoon"]
	for kind: String in wanted:
		for soldier: Dictionary in state.roster:
			if soldier["kind"] == kind:
				ids.append(DataConvert.to_int(soldier["id"]))
				break
	if ids.size() != wanted.size():
		row["detail"] = "missing ordinary source roster"
		return row
	var fort := CampaignFort.saved_battle(db, state.fort).fortress
	var gate := _gate_of(fort, side)
	if gate == null or fort.ring == null:
		row["detail"] = "no selected gate in actual castle"
		return row
	var center := fort.center(gate)
	var outward := fort.outward(gate)
	var home := (center - outward * 220.0).round()
	var outside := (center + outward * 240.0).round()
	row["gate"] = gate.index
	row["center"] = [center.x, center.y]
	row["home"] = [home.x, home.y]
	row["outside"] = [outside.x, outside.y]
	row["roster_ids"] = Array(ids)
	var notice := CampaignDeployment.post(state, db, ids, home)
	if not notice.is_empty():
		row["detail"] = notice
		return row
	row["paid_gold"] = initial_gold - state.gold
	var signed := CampaignCodec.encode(state)
	row["source_sha256"] = signed.sha256_text()
	state = CampaignCodec.decode(signed, db, false, true)
	if (
		state == null
		or not state.verified
		or not state.audit().is_empty()
		or not CampaignBattle.begin(state, false)
	):
		row["detail"] = "invalid signed preparation"
		return row
	var replay := CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, replay)
	row["seed"] = replay.rng_seed
	if w == null or not w.validate().is_empty():
		return row
	fort = w.siege.fortress
	gate = _gate_of(fort, side)
	var deployed := PackedInt32Array()
	for id: int in ids:
		var squad := w.get_squad(DataConvert.to_int(w.supplies.deployment.get(id, -1)))
		if squad == null or squad.wall_section >= 0 or fort.ring.outside(squad.anchor):
			row["detail"] = "post did not produce living inside ground squad"
			return row
		deployed.append(squad.id)
	row["squad_ids"] = Array(deployed)
	if fort.all_gates.any(func(g: SiegeSegment) -> bool: return g.passable()):
		row["status"] = "precondition_excluded"
		row["detail"] = "source already has passable gate"
		return row
	var runner := SimRunner.new(w, false)
	generation += 1
	if not runner.begin_defense(state, generation):
		row["admission"] = "refused"
		row["status"] = "native_refused"
		row["detail"] = SiegeRefusal.text()
		return row
	row["admission"] = "admitted"
	return _orders(state, replay, runner, deployed, gate, PackedVector2Array([home, outside]), row)


# gdlint: disable=max-returns
func _orders(
	state: CampaignState,
	replay: Replay,
	r: SimRunner,
	ids: PackedInt32Array,
	gate: SiegeSegment,
	points: PackedVector2Array,
	row: Dictionary
) -> Dictionary:
	var home := points[0]
	var outside := points[1]
	var w := r.world
	var positive_only: bool = (
		other_castles
		or (large_groups and row["scene"] == "white_mill" and row["side"] in ["north", "south"])
	)
	if positive_only:
		if not _latch(r, replay, gate, A.OPEN_GATE, row):
			return _order_failure(state, replay, r, row)
	else:
		# Three blocked-state checks isolate leaf/grate semantics from combat.
		if _queue(r, replay, MoveCommand.create(w.tick + 1, ids, outside), row, "closed move"):
			row["status"] = "unexpected_blocked_accept"
			return _proof(state, replay, r, row)
		if not _latch(r, replay, gate, A.LOWER_GRATE, row):
			return _order_failure(state, replay, r, row)
		if not _latch(r, replay, gate, A.OPEN_GATE, row):
			return _order_failure(state, replay, r, row)
		if (
			gate.passable()
			or _queue(
				r, replay, MoveCommand.create(w.tick + 1, ids, outside), row, "lowered grille move"
			)
		):
			row["status"] = "unexpected_blocked_accept"
			return _proof(state, replay, r, row)
		if not _latch(r, replay, gate, A.CLOSE_GATE, row):
			return _order_failure(state, replay, r, row)
		if not _latch(r, replay, gate, A.RAISE_GRATE, row):
			return _order_failure(state, replay, r, row)
		if (
			gate.passable()
			or _queue(
				r, replay, MoveCommand.create(w.tick + 1, ids, outside), row, "closed leaves move"
			)
		):
			row["status"] = "unexpected_blocked_accept"
			return _proof(state, replay, r, row)
		if not _latch(r, replay, gate, A.OPEN_GATE, row):
			return _order_failure(state, replay, r, row)
	if (
		not gate.passable()
		or not _queue(r, replay, MoveCommand.create(w.tick + 1, ids, outside), row, "open exit")
	):
		return _order_failure(state, replay, r, row)
	var initial_alive := _living(w, ids)
	var exit := _travel(r, ids, gate, true, initial_alive, travel_limit)
	row["exit"] = exit
	if exit["status"] != "arrived":
		row["status"] = exit["status"]
		return _proof(state, replay, r, row)
	if not _queue(r, replay, MoveCommand.create(w.tick + 1, ids, home), row, "open return"):
		return _order_failure(state, replay, r, row)
	var returned := _travel(r, ids, gate, false, initial_alive, travel_limit)
	row["return"] = returned
	row["status"] = "completed" if returned["status"] == "arrived" else returned["status"]
	return _proof(state, replay, r, row)


func _order_failure(
	state: CampaignState, replay: Replay, r: SimRunner, row: Dictionary
) -> Dictionary:
	var history: Array = row["orders"]
	var last: Dictionary = history.back() if not history.is_empty() else {}
	row["status"] = (
		"order_effect_mismatch" if last.get("accepted", false) else "positive_order_refused"
	)
	row["detail"] = last.get("reason", "")
	return _proof(state, replay, r, row)


static func _queue(
	r: SimRunner, replay: Replay, command: SimCommand, row: Dictionary, label: String
) -> bool:
	var accepted := r.queue_command(command)
	var item := {"label": label, "tick": command.tick, "accepted": accepted, "reason": r.refusal}
	(row["orders"] as Array).append(item)
	if accepted:
		replay.record(command)
		r.start(1)
		r.collect()
	return accepted


static func _latch(
	r: SimRunner, replay: Replay, gate: SiegeSegment, action: SiegeCommand.Action, row: Dictionary
) -> bool:
	if not _queue(
		r,
		replay,
		SiegeCommand.create(r.world.tick + 1, action, gate.index),
		row,
		str(A.keys()[action])
	):
		return false
	return (
		not r.world.cpp_failed
		and (
			(gate.leaves_open if action == A.OPEN_GATE else not gate.leaves_open)
			if action in [A.OPEN_GATE, A.CLOSE_GATE]
			else (gate.grate_raised if action == A.RAISE_GRATE else not gate.grate_raised)
		)
	)


static func _living(w: SimWorld, ids: PackedInt32Array) -> int:
	var n := 0
	for id: int in ids:
		var squad := w.get_squad(id)
		if squad != null:
			for unit: SimUnit in squad.members:
				n += int(unit.hp > 0)
	return n


static func _travel(
	r: SimRunner, ids: PackedInt32Array, gate: SiegeSegment, outside: bool, count: int, limit: int
) -> Dictionary:
	var w := r.world
	var fort := w.siege.fortress
	var center := fort.center(gate)
	var direction := fort.outward(gate) * (1.0 if outside else -1.0)
	var clearance := fort.deck_half_width(gate)
	var is_side := fort.outward(gate).x == 0.0
	var start := w.tick
	var body := 0
	while w.tick < start + limit and w.get_winner() == SimWorld.NO_WINNER:
		r.start(5)
		r.collect()
		body = 0
		for id: int in ids:
			var squad := w.get_squad(id)
			if squad == null:
				continue
			for unit: SimUnit in squad.members:
				if unit.hp > 0:
					var line := center
					if is_side and fort.ring != null:
						var local := fort.ring.side_section_at(
							unit.pos.x, fort.outward(gate) == Vector2.UP
						)
						line = fort.ring.center(local)
					if (unit.pos - line).dot(direction) > clearance:
						body += 1
		if body == count:
			return {"status": "arrived", "tick": w.tick, "bodies": body, "total": count}
		if w.cpp_failed or r.last_tick_count <= 0:
			return {
				"status": "late_owner",
				"tick": w.tick,
				"detail": r.live.stopped,
				"bodies": body,
				"total": count
			}
		if _living(w, ids) < count:
			return {"status": "combat_interference", "tick": w.tick, "bodies": body, "total": count}
	var remaining := []
	for id: int in ids:
		var squad := w.get_squad(id)
		if squad != null:
			var members := []
			for unit: SimUnit in squad.members:
				members.append([unit.id, unit.pos.x, unit.pos.y, unit.hp, unit.target_id])
			remaining.append(
				{
					"id": id,
					"at": [squad.anchor.x, squad.anchor.y],
					"order": squad.order,
					"target": [squad.order_point.x, squad.order_point.y],
					"members": members
				}
			)
	return {
		"status": "movement_timeout",
		"tick": w.tick,
		"bodies": body,
		"total": count,
		"remaining": remaining
	}


func _proof(state: CampaignState, replay: Replay, r: SimRunner, row: Dictionary) -> Dictionary:
	var w := r.world
	row["tick"] = w.tick
	row["native_ticks"] = w.cpp_ticks
	if (
		w.cpp_failed
		or w.cpp_ticks != w.tick
		or r.live.dropped != 0
		or not r.live.stopped.is_empty()
	):
		row["status"] = "late_owner"
		row["detail"] = r.live.stopped
		return row
	var issues := w.validate()
	if not issues.is_empty():
		row["status"] = "world_invalid"
		row["detail"] = str(issues)
		return row
	if w.tick <= 0:
		return row
	generation += 1
	var problem := Verify.verify(state, replay, w, generation)
	row["replay"] = "verified" if problem.is_empty() else problem
	if not problem.is_empty():
		row["status"] = "replay_failed"
	elif full_terminal and row["status"] == "completed":
		return _finish(state, replay, r, row)
	return row


func _finish(state: CampaignState, replay: Replay, r: SimRunner, row: Dictionary) -> Dictionary:
	var w := r.world
	var problem := Play.new(w.db)._run(r, w.siege.assault_end + Play.SLACK_TICKS, null, null, null)
	row["terminal_tick"] = w.tick
	row["terminal_native_ticks"] = w.cpp_ticks
	row["winner"] = w.get_winner()
	if (
		not problem.is_empty()
		or w.cpp_failed
		or w.cpp_ticks != w.tick
		or r.live.dropped != 0
		or not w.validate().is_empty()
	):
		row["status"] = "terminal_failed"
		row["detail"] = problem + r.live.stopped
		return row
	generation += 1
	problem = Verify.verify(state, replay, w, generation)
	if not problem.is_empty():
		row["status"] = "terminal_replay_failed"
		row["detail"] = problem
		return row
	row["terminal_replay"] = "verified"
	if not r.live.settle(state, w) or not state.verified or not state.audit().is_empty():
		row["status"] = "settlement_failed"
		return row
	row["settlement"] = "applied"
	return row
