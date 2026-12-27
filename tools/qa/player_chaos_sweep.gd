extends SceneTree
# gdlint: disable=max-file-lines
# Standalone diagnostic runner, bounded helpers and no new runtime sim dependency.
## Independent player-style sessions over seven real fortress families.
## 0..6 use canonical seeds; 7+ use an isolated authored seed variant of the same scene.
## Budget, prices, available offers and preparation rules are current-catalog gameplay.
## Not a fixed-numbers correctness oracle or a rendered/Windows/FPS test.
## Only public preparation APIs and SimRunner queue/restore/settle, no live mutation.
## godot --headless --path . -s res://tools/qa/player_chaos_sweep.gd -- --from=0 --to=200
const Play = preload("res://tools/act1_play.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const A := SiegeCommand.Action
const SCENES := [
	"raven_keep",
	"salt_road",
	"white_mill",
	"linden_gate",
	"cinder_yard",
	"pale_bridge",
	"bellfoundry"
]
const ROLES := [
	&"militia",
	&"swordsman",
	&"pikeman",
	&"archer",
	&"crossbowman",
	&"arquebusier",
	&"sapper",
	&"medic",
	&"standard",
	&"dragoon",
	&"rondashier"
]
const BUILDINGS := [
	"house", "market", "smithy", "barracks", "warehouse", "chapel", "infirmary", "war_school"
]
const TOWERS := [&"arrow", &"ballista", &"cannon"]
var rng := RandomNumberGenerator.new()
var row: Dictionary
var prep_log: Array[Dictionary] = []
var order_log: Array[Dictionary] = []
var initial: String
var source: Replay
var monitor: Dictionary = {}
var before_hp: Dictionary = {}
var max_ticks := 4800
var out_dir := ""


func _initialize() -> void:
	var lo := 0
	var hi := 200
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--from="):
			lo = arg.trim_prefix("--from=").to_int()
		elif arg.begins_with("--to="):
			hi = arg.trim_prefix("--to=").to_int()
		elif arg.begins_with("--ticks="):
			max_ticks = clampi(arg.trim_prefix("--ticks=").to_int(), 300, 10000)
		elif arg.begins_with("--out="):
			out_dir = arg.trim_prefix("--out=")
		else:
			quit(2)
			return
	if lo < 0 or hi <= lo or not NativeBridge.enabled or not NativeBridge.available():
		quit(2)
		return
	var counts := {}
	for id in range(lo, hi):
		var session_started := Time.get_ticks_msec()
		_run(id)
		row["ms"] = Time.get_ticks_msec() - session_started
		var status: String = row["status"]
		counts[status] = DataConvert.to_int(counts.get(status)) + 1
		print("CHAOS ", JSON.stringify(row))
		if (
			status not in ["checkpoint", "terminal"]
			or DataConvert.to_int(row["gate_refused_candidates"]) > 0
			or DataConvert.to_int(row["stall_candidates"]) > 0
		):
			_dump(id)
	print("CHAOS_TOTAL ", JSON.stringify({"count": hi - lo, "statuses": counts}))
	quit(
		(
			1
			if (
				hi - lo
				!= (
					DataConvert.to_int(counts.get("checkpoint"))
					+ DataConvert.to_int(counts.get("terminal"))
				)
			)
			else 0
		)
	)


func _count(key: String, detail: String) -> void:
	var values: Dictionary = row[key]
	values[detail] = DataConvert.to_int(values.get(detail)) + 1


func _prep(label: String, notice: String, detail: String) -> void:
	prep_log.append({"action": label, "detail": detail, "notice": notice})
	_count("prep_accepted" if notice.is_empty() else "prep_refused", label)
	if not notice.is_empty():
		_count("prep_reasons", notice)


func _spot(rect: Rect2, pad := 28.0) -> Vector2:
	return (
		Vector2(
			rng.randf_range(rect.position.x + pad, rect.end.x - pad),
			rng.randf_range(rect.position.y + pad, rect.end.y - pad)
		)
		. round()
	)


func _prepare(db: GameDB, state: CampaignState, id: int) -> void:
	var foundations := ["house", "market", "barracks", "smithy"]
	# Different priorities and legal budget trade-offs, no injected gold.
	for offset in foundations.size():
		var name: String = foundations[(offset + id) % foundations.size()]
		if not state.working(name):
			_prep("build_" + name, state.build(db, name), "auto")
	if state.working("smithy"):
		_prep("crew", CampaignSmithy.crew(state, 1), "1")
	if state.working("market"):
		_prep("metal", state.stock("metal"), "stock")
	# Deliberate legal hires of varied types; the cap and money decide.
	for _attempt in 2 + id % 5:
		var role: StringName = ROLES[rng.randi_range(0, ROLES.size() - 1)]
		_prep("hire_" + String(role), state.hire(db, role), String(role))
	for offset in 12 + id % 9:
		_preparation_action(db, state, (offset + id) % 12)
	# Some players keep extra constructions; others prefer demolition and troops.
	if id % 3 != 1:
		_preparation_action(db, state, 3)
		_preparation_action(db, state, 4)
	if id % 3 == 2:
		_preparation_action(db, state, 4)
	# Upgrade a retained field wall using legal construction economics.
	var saved := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db)).siege
	if not saved.works.walls.is_empty():
		var built: FieldWall = saved.works.walls.back()
		_prep(
			"upgrade_field_wall",
			CampaignFort.change(state, db, A.UPGRADE_WALL, -1, &"", -1, built.center),
			str(built.center)
		)
	# Deployment is the real campaign API, with its own collision and post rules.
	var fort := CampaignFort.saved_battle(db, state.fort).fortress
	for i in mini(4 + id % 4, state.roster.size()):
		var member: Dictionary = state.roster[(i + id) % state.roster.size()]
		var roster_id := DataConvert.to_int(member["id"])
		var at := _spot(fort.courtyard_bounds(), 75)
		if i == 0 and not fort.all_gates.is_empty():
			var gate: SiegeSegment = fort.all_gates[id % fort.all_gates.size()]
			at = fort.center(gate) - fort.outward(gate) * 170
		_prep(
			"post",
			CampaignDeployment.post(state, db, PackedInt32Array([roster_id]), at),
			"%d:%s" % [roster_id, at]
		)


func _preparation_action(db: GameDB, state: CampaignState, kind: int) -> void:
	var siege := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db)).siege
	var fort := siege.fortress
	var segment := fort.segments[rng.randi_range(0, fort.segments.size() - 1)]
	var tower_kind: StringName = TOWERS[rng.randi_range(0, TOWERS.size() - 1)]
	var pt := _spot(fort.work_bounds(), 80)
	if kind == 0 or kind == 1:
		var b: String = BUILDINGS[rng.randi_range(0, BUILDINGS.size() - 1)]
		var place := _spot(fort.courtyard_bounds(), 45) if kind == 0 else Vector2.INF
		_prep("build_" + b, state.build(db, b, place), str(place))
	elif kind == 2:
		_prep(
			"wall_tower",
			CampaignFort.change(state, db, A.BUILD_TOWER, segment.index, tower_kind),
			"%d:%s" % [segment.index, tower_kind]
		)
	elif kind == 3:
		_prep(
			"field_tower",
			CampaignFort.change(state, db, A.BUILD_TOWER, -1, tower_kind, -1, pt),
			"%s:%s" % [pt, tower_kind]
		)
	elif kind == 4:
		_prep(
			"field_wall",
			CampaignFort.change(
				state,
				db,
				A.BUILD_WALL,
				-1,
				SiegeCommand.WALL_ALONG if rng.randi() % 2 == 0 else SiegeCommand.WALL_ACROSS,
				-1,
				pt
			),
			str(pt)
		)
	elif kind == 5:
		_prep(
			"upgrade_wall",
			CampaignFort.change(state, db, A.UPGRADE_WALL, segment.index, &""),
			str(segment.index)
		)
	elif kind == 6:
		var trap: StringName = &"stakes"
		_prep("build_trap", CampaignFort.change(state, db, A.BUILD_TRAP, -1, trap, -1, pt), str(pt))
	elif kind == 7 and not siege.towers.is_empty():
		var tower: SiegeTower = siege.towers.values()[rng.randi_range(0, siege.towers.size() - 1)]
		_prep(
			"upgrade_tower",
			CampaignFort.change(
				state,
				db,
				A.UPGRADE_RANGE if rng.randi() % 2 == 0 else A.UPGRADE_POWER,
				tower.section,
				&"",
				tower.site
			),
			str(tower.site)
		)
	elif kind == 8 and not siege.works.towers.is_empty():
		var tower: SiegeTower = siege.works.towers[rng.randi_range(
			0, siege.works.towers.size() - 1
		)]
		var at := tower.point(fort)
		_prep("demolish_tower", CampaignDemolition.work(state, db, at), str(at))
	elif kind == 9 and not siege.works.walls.is_empty():
		var wall: FieldWall = siege.works.walls[rng.randi_range(0, siege.works.walls.size() - 1)]
		_prep(
			"demolish_field_wall",
			CampaignDemolition.field_wall(state, db, wall.center),
			str(wall.center)
		)
	elif kind == 10:
		var idx := segment.index
		if fort.ring != null and rng.randi() % 2 == 0:
			var ring_piece: SiegeSegment = fort.ring.pieces[rng.randi_range(
				0, fort.ring.pieces.size() - 1
			)]
			idx = ring_piece.index
		var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
		_prep("demolish_rampart", CampaignDemolition.rampart(state, db, world, idx), str(idx))
	elif kind == 11 and not siege.works.buildings.is_empty():
		var building: SiegeBuilding = siege.works.buildings[rng.randi_range(
			0, siege.works.buildings.size() - 1
		)]
		_prep(
			"demolish_building",
			CampaignDemolition.work(state, db, building.point),
			"%s:%s" % [building.kind, building.point]
		)


func _select(w: SimWorld, team: int, ground := false) -> PackedInt32Array:
	var candidates := PackedInt32Array()
	for squad: SimSquad in w.squads:
		if (
			squad.team == team
			and squad.is_alive()
			and not squad.autonomous_guard
			and (not ground or squad.wall_section < 0)
			and not squad.routed
		):
			candidates.append(squad.id)
	var ids := PackedInt32Array()
	for i in mini(candidates.size(), 1 + rng.randi_range(0, 3)):
		var at := rng.randi_range(0, candidates.size() - 1)
		ids.append(candidates[at])
		candidates.remove_at(at)
	return ids


func _repairers(w: SimWorld) -> PackedInt32Array:
	for squad: SimSquad in w.squads:
		if squad.team == 0 and squad.is_alive() and not squad.routed and squad.def.id == &"sapper":
			return PackedInt32Array([squad.id])
	return PackedInt32Array()


# gdlint: disable=max-returns
func _order(w: SimWorld, serial: int) -> SimCommand:
	var ids := _select(w, 0, true)
	var fort := w.siege.fortress
	var tick := w.tick + 1
	var to := _spot(w.bounds, 70)
	var queued := rng.randi() % 4 == 0
	var kind := rng.randi_range(0, 19)
	if serial % 11 == 0:
		kind = 0  # frequent valid gate operation
	if serial % 17 == 0:
		kind = 18  # deliberate rejected out-of-map move
	if kind <= 3 and not fort.all_gates.is_empty():
		var gate: SiegeSegment = fort.all_gates[rng.randi_range(0, fort.all_gates.size() - 1)]
		# Context-sensitive toggle, not always target action 0.
		var action := A.OPEN_GATE if not gate.leaves_open else A.CLOSE_GATE
		if kind == 1:
			action = A.RAISE_GRATE if not gate.grate_raised else A.LOWER_GRATE
		elif kind >= 2:
			action = A.OPEN_GATE if kind == 2 else A.RAISE_GRATE
		return SiegeCommand.create(tick, action, gate.index)
	if ids.is_empty():
		return null
	if kind <= 8:
		if kind <= 5:
			to = _spot(fort.courtyard_bounds(), 90)
		elif not fort.all_gates.is_empty():
			var gate: SiegeSegment = fort.all_gates[rng.randi_range(0, fort.all_gates.size() - 1)]
			to = fort.center(gate) + fort.outward(gate) * rng.randf_range(120, 310)
		return MoveCommand.create(tick, ids, to, FormationPlan.Arrangement.LINE, queued)
	if kind == 9:
		return AttackMoveCommand.create(tick, ids, to, FormationPlan.Arrangement.LINE, queued)
	if kind == 10:
		return RetreatCommand.create(
			tick, ids, _spot(fort.courtyard_bounds(), 80), FormationPlan.Arrangement.LINE, queued
		)
	if kind == 11:
		return SortieCommand.from_rally(
			tick,
			ids,
			_spot(fort.courtyard_bounds(), 80),
			to,
			FormationPlan.Arrangement.LINE,
			queued
		)
	if kind == 12:
		var enemies := _select(w, 1)
		if not enemies.is_empty():
			return AttackCommand.create(tick, ids, enemies[0], queued)
	if kind == 13:
		return SetStanceCommand.create(tick, ids, rng.randi_range(0, 2) as SimSquad.Stance)
	if kind == 14:
		return SetFireModeCommand.create(tick, ids, rng.randi_range(0, 2) as SimSquad.FireMode)
	if kind == 15:
		var sappers := _repairers(w)
		if not sappers.is_empty():
			var pieces: Array[SiegeSegment] = fort.segments.duplicate()
			if fort.ring != null:
				pieces.append_array(fort.ring.pieces)
			for piece: SiegeSegment in pieces:
				if piece.hp < piece.max_hp and rng.randi() % 3 == 0:
					return SiegeCommand.create(tick, A.REPAIR, piece.index, sappers)
	if kind == 16 and not w.siege.machines.is_empty():
		var machine: SiegeMachine = w.siege.machines[rng.randi_range(
			0, w.siege.machines.size() - 1
		)]
		return SiegeCommand.create(tick, A.ATTACK_ENGINE, machine.id, ids)
	if kind == 17:
		var piece: SiegeSegment = fort.segments[rng.randi_range(0, fort.segments.size() - 1)]
		return SiegeCommand.create(tick, A.MOUNT, piece.index, ids)
	if kind == 18:
		return MoveCommand.create(tick, ids, w.bounds.end + Vector2(999, 999))
	if kind == 19:
		return MoveCommand.create(tick, PackedInt32Array([-1, 99999]), to)
	return MoveCommand.create(tick, ids, to, FormationPlan.Arrangement.LINE, queued)


func _structures(w: SimWorld) -> void:
	var fort := w.siege.fortress
	var pieces: Array[SiegeSegment] = fort.segments.duplicate()
	if fort.ring != null:
		pieces.append_array(fort.ring.pieces)
	for piece: SiegeSegment in pieces:
		var key := "section:%d" % piece.index
		var old := DataConvert.to_int(before_hp.get(key, piece.hp))
		if old > 0 and piece.hp == 0:
			_count("physical_changes", "gate_breached" if piece.gate else "wall_breached")
		elif old < piece.hp:
			_count("physical_changes", "gate_healed" if piece.gate else "wall_healed")
			if old == 0:
				_count("physical_changes", "reconstruction")
		before_hp[key] = piece.hp
	for tower: SiegeTower in w.siege.works.towers:
		var key := "tower:%d" % tower.site
		var old := DataConvert.to_int(before_hp.get(key, tower.hp))
		if old > 0 and tower.hp == 0:
			_count("physical_changes", "field_tower_destroyed")
		before_hp[key] = tower.hp
	var field_count := w.siege.works.walls.size()
	if before_hp.has("field_wall_count"):
		var lost := DataConvert.to_int(before_hp["field_wall_count"]) - field_count
		if lost > 0:
			var effects: Dictionary = row["physical_changes"]
			effects["field_wall_destroyed"] = (
				DataConvert.to_int(effects.get("field_wall_destroyed")) + lost
			)
	before_hp["field_wall_count"] = field_count


func _observe(w: SimWorld) -> void:
	# Flag possible stalls, not automatic failures: gate waits/reformation/combat are legitimate.
	for s: SimSquad in w.squads:
		if (
			s.team != 0
			or s.routed
			or s.wall_section >= 0
			or s.order != SimSquad.Order.MOVE
			or s.mode == SimSquad.Mode.ENGAGE
			or s.anchor.distance_to(s.order_point) < 45
		):
			monitor.erase(s.id)
			continue
		var previous: Dictionary = monitor.get(s.id, {})
		if (
			previous.is_empty()
			or (previous["anchor"] as Vector2).distance_to(s.anchor) > 6
			or (previous["goal"] as Vector2).distance_to(s.order_point) > 3
		):
			monitor[s.id] = {
				"anchor": s.anchor, "goal": s.order_point, "tick": w.tick, "noted": false
			}
		elif not previous["noted"] and w.tick - DataConvert.to_int(previous["tick"]) >= 120:
			previous["noted"] = true
			row["stall_candidates"] = DataConvert.to_int(row["stall_candidates"]) + 1
			if (row["stall_samples"] as Array).size() < 6:
				(row["stall_samples"] as Array).append(
					{
						"squad": s.id,
						"tick": w.tick,
						"anchor": str(s.anchor),
						"goal": str(s.order_point),
						"mode": s.mode
					}
				)


func _queue(runner: SimRunner, command: SimCommand) -> void:
	if command == null:
		return
	var local := command.validate(runner.world)
	var pending := runner.world._pending.size()
	var ok := runner.queue_command(command)
	var item := {
		"accepted": ok,
		"command": command.to_dict(),
		"local": local,
		"reason": runner.refusal,
		"issued_tick": runner.world.tick,
		"preceding_pending": pending
	}
	order_log.append(item)
	if ok:
		source.record(command)
		_count("accepted", command.get_kind())
		if command is SiegeCommand:
			var siege := command as SiegeCommand
			_count("siege_accepted", str(A.keys()[siege.operation]))
	else:
		_count("refused", command.get_kind())
		_count("refusal_reasons", local if not local.is_empty() else runner.refusal)
		if local.is_empty():
			row["native_refused_candidates"] = (
				DataConvert.to_int(row["native_refused_candidates"]) + 1
			)
			_gate_refusal(runner.world, command, item)


func _gate_refusal(w: SimWorld, command: SimCommand, item: Dictionary) -> void:
	var siege := command as SiegeCommand
	if siege == null or siege.operation not in [A.OPEN_GATE, A.RAISE_GRATE]:
		return
	var gate := w.siege.fortress.segment(siege.target)
	if gate == null or gate.hp <= 0 or gate.captured:
		return
	if gate.leaves_open if siege.operation == A.OPEN_GATE else gate.grate_raised:
		return
	row["gate_refused_candidates"] = DataConvert.to_int(row["gate_refused_candidates"]) + 1
	if (row["gate_refusal_samples"] as Array).size() < 6:
		(row["gate_refusal_samples"] as Array).append(item)


# gdlint: disable=max-returns
func _run(id: int) -> void:
	var started := Time.get_ticks_msec()
	rng.seed = 470001 + id * 17
	var scene: String = SCENES[id % SCENES.size()]
	row = {
		"case": id,
		"scene": scene,
		"policy_seed": rng.seed,
		"battle_seed": -1,
		"fixture": "canonical_seed_preparation" if id < SCENES.size() else "authored_seed_variant",
		"status": "setup_failed",
		"prep_accepted": {},
		"prep_refused": {},
		"prep_reasons": {},
		"accepted": {},
		"refused": {},
		"siege_accepted": {},
		"refusal_reasons": {},
		"native_refused_candidates": 0,
		"gate_refused_candidates": 0,
		"gate_refusal_samples": [],
		"physical_changes": {},
		"stall_candidates": 0,
		"stall_samples": [],
		"tick": 0,
		"native_ticks": 0,
		"replay": "not_run",
		"receipt": "not_run"
	}
	prep_log.clear()
	order_log.clear()
	monitor.clear()
	before_hp.clear()
	initial = ""
	source = null
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	if id >= SCENES.size():
		var node: Dictionary = db.story.nodes[scene].duplicate(true)
		node["seed"] = 500000 + id
		db.story.nodes[scene] = node
	var state := Play.new(db)._story_from_predecessor(scene).prepare(db, scene)
	if state == null or not state.verified:
		return
	row["starting_gold"] = state.gold
	_prepare(db, state, id)
	row["prepared_gold"] = state.gold
	row["roster"] = state.roster.size()
	var audit := state.audit()
	if not audit.is_empty():
		row["status"] = "prep_audit"
		row["detail"] = Array(audit)
		return
	initial = CampaignCodec.encode(state)
	state = CampaignCodec.decode(initial, db, false, true)
	if state == null or not state.verified or not CampaignBattle.begin(state, false):
		row["detail"] = "signed preparation refused"
		return
	source = CampaignBattle.scenario(state, db)
	row["battle_seed"] = source.rng_seed
	var w := BattleSetup.from_replay(db, source)
	if w == null:
		return
	row["shape"] = w.siege.fortress.ring.shape_id if w.siege.fortress.ring != null else 0
	var runner := SimRunner.new(w, false)
	var generation := 2000000 + id * 4
	if not runner.begin_defense(state, generation):
		row["status"] = "admission_refused"
		row["detail"] = SiegeRefusal.text()
		return
	row["initial_field_towers"] = w.siege.works.towers.size()
	row["initial_field_walls"] = w.siege.works.walls.size()
	row["initial_wall_towers"] = w.siege.towers.size()
	row["initial_buildings"] = w.siege.works.buildings.size()
	_structures(w)
	var serial := 1
	var limit := max_ticks
	if id % 4 == 0:
		limit = maxi(max_ticks, w.siege.assault_end + 600)
	while w.tick < limit and runner.live.winner == SimWorld.NO_WINNER:
		# 1–4 clicks in a short burst, followed by human-scale elapsed time.
		for i in rng.randi_range(1, 4):
			_queue(runner, _order(w, serial))
			serial += 1
		var before := w.tick
		runner.start(mini(limit - w.tick, rng.randi_range(12, 50)))
		runner.collect()
		row["tick"] = w.tick
		row["native_ticks"] = w.cpp_ticks
		if (
			not runner.live.stopped.is_empty()
			or w.cpp_failed
			or w.cpp_ticks != w.tick
			or runner.live.dropped > 0
		):
			row["status"] = "owner_or_dropped_order"
			row["detail"] = {
				"stopped": runner.live.stopped,
				"drop": runner.live.last_drop,
				"drops": runner.live.dropped
			}
			return
		if before == w.tick and runner.live.winner == SimWorld.NO_WINNER:
			row["status"] = "no_progress"
			return
		var errors := w.validate()
		if not errors.is_empty():
			row["status"] = "world_invariant"
			row["detail"] = Array(errors).slice(0, 10)
			return
		_observe(w)
		_structures(w)
	row["winner"] = runner.live.winner
	var proof := Verify.verify(state, source, w, generation + 1)
	if not proof.is_empty():
		row["status"] = "replay_failed"
		row["detail"] = proof
		return
	row["replay"] = "verified"
	row["status"] = "checkpoint"
	if runner.live.winner != SimWorld.NO_WINNER:
		if not runner.live.settle(state, w):
			row["status"] = "receipt_failed"
			return
		var receipt_state := CampaignCodec.encode(state)
		if runner.live.settle(state, w) or CampaignCodec.encode(state) != receipt_state:
			row["status"] = "duplicate_receipt"
			return
		row["phase"] = state.phase
		if not state.audit().is_empty() or not state.verified:
			row["status"] = "settled_state_invalid"
			row["detail"] = Array(state.audit())
			return
		var reopened := CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
		# Defeat is deliberately not a resumable checkpoint in CampaignCodec.
		if state.phase == CampaignState.Phase.DEFEAT:
			if reopened != null:
				row["status"] = "unexpected_defeat_checkpoint"
				return
			row["receipt"] = "verified_defeat"
		else:
			if reopened == null or not reopened.verified or not reopened.audit().is_empty():
				row["status"] = "settled_state_invalid"
				row["detail"] = CampaignCodec.trouble
				return
			row["receipt"] = "verified"
		row["status"] = "terminal"
	row["ms"] = Time.get_ticks_msec() - started


func _dump(id: int) -> void:
	if out_dir.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(out_dir)
	var file := FileAccess.open(out_dir.path_join("case-%d.json" % id), FileAccess.WRITE)
	if file != null:
		file.store_string(
			JSON.stringify(
				{
					"row": row,
					"preparation": prep_log,
					"signed_morning": initial,
					"replay": source.to_dict() if source != null else {},
					"orders": order_log
				},
				"  "
			)
		)
