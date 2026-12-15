extends SceneTree
## Compare each initially closed gate on each separately verified defense
## fixture. Builds both sides from the same StoryCodec text, only t0..t5.
const Trials = preload("res://tools/siege_baseline/defense_trials.gd")
const Contact = preload("res://tools/siege_baseline/contact_parity.gd")
const Recorder = preload("res://src/core/siege_checked_state.gd")
const GEN := 34609
const MAPS := [
	"raven_keep",
	"salt_road",
	"white_mill",
	"linden_gate",
	"cinder_yard",
	"pale_bridge",
	"needle_fort",
	"iron_pass"
]


func _initialize() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		quit(2)
		return
	var args := OS.get_cmdline_user_args()
	var missions := MAPS.duplicate()
	if (
		args.size() == 1
		and args[0] in ["--through-bracken", "--through-tarn", "--through-quay", "--through-river"]
	):
		missions.append_array(
			[
				"ash_citadel",
				"bellfoundry",
				"torch_vale",
				"drum_keep",
				"marrow_gate",
				"brass_gate",
				"daybreak",
				"chalk_port",
				"hushed_gates",
				"bracken_rise"
			]
		)
		if args[0] in ["--through-tarn", "--through-quay", "--through-river"]:
			missions.append("tarn_orchards")
		if args[0] in ["--through-quay", "--through-river"]:
			missions.append("silver_quay")
		if args[0] == "--through-river":
			missions.append("river_ash")
	elif args == PackedStringArray(["--through-hushed"]):
		missions.append_array(
			[
				"ash_citadel",
				"bellfoundry",
				"torch_vale",
				"drum_keep",
				"marrow_gate",
				"brass_gate",
				"daybreak",
				"chalk_port",
				"hushed_gates"
			]
		)
	elif args == PackedStringArray(["--through-chalk"]):
		missions.append_array(
			[
				"ash_citadel",
				"bellfoundry",
				"torch_vale",
				"drum_keep",
				"marrow_gate",
				"brass_gate",
				"daybreak",
				"chalk_port"
			]
		)
	elif args == PackedStringArray(["--through-oaths"]):
		missions.append_array(
			[
				"ash_citadel",
				"bellfoundry",
				"torch_vale",
				"drum_keep",
				"marrow_gate",
				"brass_gate",
				"daybreak"
			]
		)
	elif args == PackedStringArray(["--through-marrow"]):
		missions.append_array(
			["ash_citadel", "bellfoundry", "torch_vale", "drum_keep", "marrow_gate"]
		)
	elif args == PackedStringArray(["--through-drum"]):
		missions.append_array(["ash_citadel", "bellfoundry", "torch_vale", "drum_keep"])
	elif args == PackedStringArray(["--through-bell"]):
		missions.append_array(["ash_citadel", "bellfoundry"])
	elif args == PackedStringArray(["--include-ash"]):
		missions.append("ash_citadel")
	elif args == PackedStringArray(["--marshal-only"]):
		missions.assign(["storm_breakwater", "last_lock"])
	elif args == PackedStringArray(["--palisade-only"]):
		missions.assign(["cargo_wall", "tarn_crossroads"])
	elif args == PackedStringArray(["--watch-ferry-only"]):
		missions.assign(["floodgate_watch", "ferrymen_bank"])
	elif args == PackedStringArray(["--bridge-only"]):
		missions.assign(["tarn_bridge"])
	elif args == PackedStringArray(["--harbor-only"]):
		missions.assign(["harbor_refuge"])
	elif args == PackedStringArray(["--pier-only"]):
		missions.assign(["saltbreak_pier"])
	elif args == PackedStringArray(["--troll-only"]):
		missions.assign(["troll_causeway"])
	elif args == PackedStringArray(["--ash-only"]):
		missions.assign(["ash_citadel"])
	elif not args.is_empty():
		printerr("Unknown opening gate matrix mode")
		quit(2)
		return
	var db := GameDB.load_default(20)
	var failed := false
	for id: String in missions:
		var row := _map(db, id)
		print("OPENING_GATE ", JSON.stringify(row))
		failed = failed or not DataConvert.to_bool(row.get("ok"))
	quit(int(failed))


func _map(db: GameDB, id: String) -> Dictionary:
	var a := Trials.start_profile(db, id)
	if a == null or a.prepare(db, id) == null:
		return {"id": id, "ok": false, "error": "setup"}
	var save := StoryCodec.encode(a)
	if not CampaignBattle.begin(a.battle, false):
		return {"id": id, "ok": false, "error": "start"}
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(a.battle, db))
	var rows: Array[Dictionary] = []
	var good := true
	for g in w.siege.fortress.gates:
		if g.leaves_open:
			continue
		var row := _gate(db, save, g.index)
		good = good and not row.has("error")
		row.gate = g.index
		rows.append(row)
	return {"id": id, "ok": good and not rows.is_empty(), "seed": w.rng_seed, "cases": rows}


func _gate(db: GameDB, save: String, index: int) -> Dictionary:
	var a := StoryCodec.decode(save, db)
	var b := StoryCodec.decode(save, db)
	if (
		a == null
		or b == null
		or not CampaignBattle.begin(a.battle, false)
		or not CampaignBattle.begin(b.battle, false)
	):
		return {"error": "profile"}
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(a.battle, db))
	var v := BattleSetup.from_replay(db, CampaignBattle.scenario(b.battle, db))
	w.native = null
	w.soldier_batch = null
	w.grid.target_mirror = null
	var left := SimRunner.new(w, false)
	var right := SimRunner.new(v, false)
	if not right.begin_defense(b.battle, GEN) or not right.live.enable_display(v):
		return {"error": "no owner"}
	var rec := Recorder.new()
	if rec.capture(w, GEN) != right.live.owner.snapshot():
		return {"error": "snapshot", "tick": 0}
	for runner: SimRunner in [left, right]:
		var order := SiegeCommand.create(1, SiegeCommand.Action.OPEN_GATE, index)
		if not runner.queue_command(order):
			return {"error": "legal order refused"}
	return _steps(left, right, rec, index)


func _steps(left: SimRunner, right: SimRunner, rec: Recorder, index: int) -> Dictionary:
	var w := left.world
	var v := right.world
	for t in range(1, 6):
		left.start(1)
		var expected_events := left.collect()
		right.start(1)
		right.collect()
		var actual_events := right.live.take_display(v)
		var a := rec.capture(w, GEN)
		var b := right.live.owner.snapshot()
		if a != b:
			return {
				"error": "snapshot",
				"tick": t,
				"diff": Trials.diff(a, b),
				"a":
				[
					w.commander.main_section,
					w.commander.spent,
					w.commander.west_spent,
					w.units.size()
				],
				"b":
				[
					v.commander.main_section,
					v.commander.spent,
					v.commander.west_spent,
					v.units.size()
				]
			}
		if expected_events.size() != actual_events.size():
			return {"error": "event count", "tick": t}
		for i in expected_events.size():
			for field: String in Contact.FIELDS:
				if expected_events[i].get(field) != actual_events[i].get(field):
					return {"error": "event", "tick": t, "field": field, "index": i}
		var gate := w.siege.fortress.segment(index)
		var view := v.siege.fortress.segment(index)
		if (
			v.cpp_ticks != t
			or v.cpp_failed
			or not gate.leaves_open
			or gate.leaves_open != view.leaves_open
			or gate.grate_raised != view.grate_raised
			or gate.passable() != view.passable()
		):
			return {"error": "route or gate state", "tick": t}
	return {"tick": 5}
