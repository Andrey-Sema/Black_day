extends "res://tools/qa/signed_state_machine_sweep.gd"
## Current campaign smoke, deliberately separate from fixed-number isolated tests.
## All seven authored shapes, one north and one south side aperture each.
## Usage: godot --headless --path . -s res://tools/qa/signed_side_gate_sweep.gd --
##   [--mode=move|attack|sortie|attack-closure|sortie-closure] [--large]
##   [--case=SCENE-SIDE-GROUP] [--travel=500..4000]
## Set live audit budget proportional to measured march pace; fixed contract tests are separate.
## Never extend a case to make a physically stalled body look like a slower walker.
## All accepted commands travel through the normal campaign owner and fresh replay.
## A sampled wrong-side body is not treated as a successful whole formation.

const Oracle = preload("res://tools/qa/side_gate_oracle.gd")
const CASTLES := [
	"raven_keep",
	"salt_road",
	"white_mill",
	"linden_gate",
	"cinder_yard",
	"pale_bridge",
	"bellfoundry"
]
const NORTH_SOUTH := ["north", "south"]
const MODES := ["move", "attack", "sortie", "attack-closure", "sortie-closure"]
const HOLD_TICKS := 200
const SPLIT_LIMIT := 500
var _mode := "move"


func _initialize() -> void:
	var wanted := ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--case="):
			wanted = arg.trim_prefix("--case=")
		elif arg.begins_with("--mode="):
			_mode = arg.trim_prefix("--mode=")
		elif arg.begins_with("--travel="):
			travel_limit = clampi(arg.trim_prefix("--travel=").to_int(), 500, 4000)
		elif arg == "--large":
			large_groups = true
		else:
			quit(2)
			return
	if _mode not in MODES or (large_groups and _mode.ends_with("-closure")):
		quit(2)
		return
	if (
		not NativeBridge.enabled
		or not NativeBridge.available()
		or SimRoute._session_version() != SiegeSession.VERSION
	):
		quit(1)
		return
	var totals: Dictionary[String, int] = {}
	var checked := 0
	var passed := 0
	var groups: Array = GROUPS
	if large_groups:
		groups = LARGE_GROUPS
	elif _mode.ends_with("-closure"):
		groups = ["hero-mixed"]
	for scene: String in CASTLES:
		for side: String in NORTH_SOUTH:
			for group: String in groups:
				if not wanted.is_empty() and wanted != "%s-%s-%s" % [scene, side, group]:
					continue
				var row := _probe(scene, side, group)
				row["mode"] = _mode
				print("SIDE_GATE ", JSON.stringify(row))
				var status := str(row["status"])
				totals[status] = totals.get(status, 0) + 1
				passed += int(status in ["completed", "combat_interference", "battle_ended"])
				checked += 1
	print("SIDE_GATE_TOTAL ", JSON.stringify({"count": checked, "summary": totals}))
	quit(2 if checked == 0 else int(checked != passed))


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
	var w := r.world
	var fort := w.siege.fortress
	row["castle_shape"] = fort.ring.shape_id
	row["side_gate_count"] = fort.side_gates.size()
	if fort.side_gates.size() != 2 or fort.outward(gate).x != 0.0:
		row["status"] = "bad_gate_inventory"
		return row
	if not _latch(r, replay, gate, A.OPEN_GATE, row):
		return _order_failure(state, replay, r, row)
	var expected := _living(w, ids)
	var outgoing := Oracle.new(fort, gate, true)
	outgoing.observe(w, ids)
	var outbound := _outbound(w.tick + 1, ids, points)
	if not _queue(r, replay, outbound, row, "outbound"):
		return _order_failure(state, replay, r, row)
	outgoing.observe(w, ids)
	if _mode.ends_with("-closure") and not _interlock(r, replay, ids, gate, outgoing, row):
		return _proof(state, replay, r, row)
	var out := _wait_for_bodies(r, ids, outgoing, expected)
	row["exit"] = out
	if out["status"] != "arrived":
		row["status"] = out["status"]
		return _proof(state, replay, r, row)
	if _battle_ended(r):
		row["status"] = "battle_ended"
		row["winner"] = r.live.winner
		return _proof(state, replay, r, row)
	var incoming := Oracle.new(fort, gate, false)
	incoming.observe(w, ids)
	var ret: SimCommand
	if _mode == "move":
		ret = MoveCommand.create(w.tick + 1, ids, points[0])
	else:
		ret = RetreatCommand.create(w.tick + 1, ids, points[0])
	if not _queue(r, replay, ret, row, "homebound"):
		return _order_failure(state, replay, r, row)
	incoming.observe(w, ids)
	var back := _wait_for_bodies(r, ids, incoming, expected)
	row["return"] = back
	row["status"] = "completed" if back["status"] == "arrived" else back["status"]
	return _proof(state, replay, r, row)


func _outbound(tick: int, ids: PackedInt32Array, points: PackedVector2Array) -> SimCommand:
	if _mode.begins_with("sortie"):
		var rally := points[0] + (points[1] - points[0]).normalized() * 30
		return SortieCommand.from_rally(
			tick, ids, rally, points[1], FormationPlan.Arrangement.LINE, false
		)
	if _mode.begins_with("attack"):
		return AttackMoveCommand.create(tick, ids, points[1])
	return MoveCommand.create(tick, ids, points[1])


func _wait_for_bodies(
	r: SimRunner, ids: PackedInt32Array, oracle: Oracle, expected: int
) -> Dictionary:
	var until := r.world.tick + travel_limit
	var status := "movement_timeout"
	while r.world.tick < until:
		if not oracle.rejected.is_empty():
			status = "bad_aperture_crossing"
			break
		if oracle.live_count < expected:
			status = "combat_interference"
			break
		if oracle.arrived == expected:
			status = "arrived"
			break
		if not _observe_step(r, ids, oracle):
			status = "battle_ended" if _battle_ended(r) else "late_owner"
			break
	var observation := {
		"status": status,
		"tick": r.world.tick,
		"bodies": oracle.arrived,
		"total": expected,
		"crossed": oracle.crossed.size(),
		"missing": oracle.missing.duplicate(true),
		"violations": oracle.rejected.duplicate(true),
	}
	if status == "battle_ended":
		observation["winner"] = r.live.winner
	return observation


func _battle_ended(r: SimRunner) -> bool:
	return not r.world.cpp_failed and r.live.winner != SimWorld.NO_WINNER


func _observe_step(r: SimRunner, ids: PackedInt32Array, oracle: Oracle) -> bool:
	var previous_tick := r.world.tick
	r.start(1)
	r.collect()
	oracle.observe(r.world, ids)
	# A terminal native world leaves the previous job's counters intact.
	return not r.world.cpp_failed and r.last_tick_count == 1 and r.world.tick == previous_tick + 1


# gdlint: disable=max-returns
func _interlock(
	r: SimRunner,
	replay: Replay,
	ids: PackedInt32Array,
	gate: SiegeSegment,
	oracle: Oracle,
	row: Dictionary
) -> bool:
	var w := r.world
	var fort := w.siege.fortress
	var expected := oracle.live_count
	var deadline := w.tick + SPLIT_LIMIT
	while w.tick < deadline:
		if not _observe_step(r, ids, oracle) or not oracle.rejected.is_empty():
			row["status"] = (
				"battle_ended"
				if oracle.rejected.is_empty() and _battle_ended(r)
				else "unsafe_or_stopped_during_split"
			)
			return false
		if oracle.live_count < expected:
			row["status"] = "combat_interference"
			return false
		if (
			oracle.arrived > 0
			and oracle.crossed.size() < expected
			and not fort.occupied(gate, w.units)
		):
			break
	if oracle.arrived < 1 or oracle.crossed.size() >= expected or fort.occupied(gate, w.units):
		row["status"] = "safe_split_not_observed"
		return false
	var crossed := oracle.crossed.duplicate()
	var detail := {"closed": w.tick + 1, "crossed_before": crossed.size()}
	row["interlock"] = detail
	if not _latch(r, replay, gate, A.LOWER_GRATE, row) or gate.passable():
		row["status"] = "grate_close_failed"
		return false
	oracle.observe(w, ids)
	for i in HOLD_TICKS:
		if not _observe_step(r, ids, oracle):
			row["status"] = "battle_ended" if _battle_ended(r) else "late_owner"
			return false
		if oracle.live_count < expected or gate.hp <= 0:
			row["status"] = "combat_interference"
			return false
		if gate.passable() or oracle.crossed != crossed or not oracle.rejected.is_empty():
			row["status"] = "closed_grate_bypass"
			row["detail"] = oracle.rejected
			return false
	detail["reopened"] = w.tick + 1
	if not _latch(r, replay, gate, A.RAISE_GRATE, row) or not gate.passable():
		row["status"] = "grate_reopen_failed"
		return false
	oracle.observe(w, ids)
	return true
