extends "res://tools/siege_baseline/contact_parity.gd"
## Hard-oath officer procurement: Brass buys two, Daybreak can afford only
## the first. Confirm published officers, plans, reserve and end-of-day save.
const BRASS := "brass_gate"
const DAYBREAK := "daybreak"
var _brass := false
var _milestones := {}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if (
		not NativeBridge.enabled
		or not NativeBridge.available()
		or (args != PackedStringArray(["--brass"]) and args != PackedStringArray(["--daybreak"]))
	):
		printerr("Matching native owner and --brass or --daybreak required")
		quit(2)
		return
	_brass = args[0] == "--brass"
	var row := _run_oath()
	print("OATH_LIVE ", JSON.stringify(row))
	quit(int(row.has("error")))


func _run_oath() -> Dictionary:
	_db = GameDB.load_default(20)
	var id := BRASS if _brass else DAYBREAK
	var p := Trials.start_profile(_db, id)
	if p == null or p.prepare(_db, id) == null:
		return {"error": "story"}
	var save := StoryCodec.encode(p)
	var path := "res://tools/bench/scenarios/raven_keep_contact.json"
	var cfg: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	cfg.name = id
	cfg.battle.skip_to_tick = 360
	cfg.battle.warmup_s = 0
	cfg.battle.measure_s = 70
	cfg.erase("journal")
	_ca = BenchConfig.parse(JSON.stringify(cfg), path.get_base_dir())
	_cb = BenchConfig.parse(JSON.stringify(cfg), path.get_base_dir())
	if not _ca.is_valid() or not _cb.is_valid():
		return {"error": "configuration"}
	var seed := 7557 if _brass else 8179
	_ca.journal.seed = seed
	_cb.journal.seed = seed
	var row := _compare(id, save)
	row.save_sha256 = save.sha256_text()
	row.milestones = _milestones
	return row


func _verify() -> Dictionary:
	var issue := super._verify()
	if not issue.is_empty():
		return issue
	var t := _w.tick
	var v := _right.world
	if (
		t == 0
		and (
			_w.commander.escalation != (12 if _brass else 13)
			or _w.commander.oaths != AssaultDirector.HARD_OATHS
		)
	):
		return {"error": "wrong campaign"}
	if t in [1, 360, 361, 686, 1371]:
		var a := _checkpoint(_w, t)
		var b := _checkpoint(v, t)
		if a != b:
			return {"error": "projected plan or procurement", "tick": t, "a": a, "b": b}
		if not _expected(t, a):
			return {"error": "unexpected procurement", "tick": t, "a": a}
		_milestones[t] = a
	return {}


static func _checkpoint(w: SimWorld, t: int) -> Dictionary:
	var d := w.commander
	var r := d.ruses
	var row := {
		"plans": Array(d.captain_kinds),
		"kind": r.kind,
		"lane": d.main_section,
		"spending": [d.spent, d.west_spent],
		"reserve": [r.reserve_gold, r.reserve_at]
	}
	if r.kind in [AssaultRuses.Kind.WHEEL, AssaultRuses.Kind.SPLIT]:
		row.tactic = [r.origin, r.target, r.turned, Array(r.squads), Array(r.machines)]
	if t in [1, 360]:
		var officers: Array = []
		for s in w.allied_squads(1):
			if s.def.id in [&"war_captain", &"drill_captain"]:
				officers.append([s.id, s.def.id, s.escort_id])
		row.officers = officers
	if t == 361:
		var roster: Array[StringName] = []
		for k: int in [28, 29, 30]:
			var squad := w.get_squad(k)
			roster.append(squad.def.id if squad != null else &"")
		row.reserve_roles = roster
	return row


func _expected(t: int, a: Dictionary) -> bool:
	match t:
		1, 360:
			var expected := (
				[[15, &"war_captain", 14], [17, &"drill_captain", 16]]
				if _brass
				else [[15, &"drill_captain", 14]]
			)
			return (
				(a.plans as Array).size() == 2
				and a.officers == expected
				and a.kind == (AssaultRuses.Kind.WHEEL if _brass else AssaultRuses.Kind.RESERVE)
				and a.spending[0] == (2390 if _brass else 1620)
			)
		361:
			return (
				_brass
				or (
					a.reserve_roles == [&"swordsman", &"wight", &"swordsman"]
					and a.reserve[0] == 0
					and a.spending[0] == 2305
				)
			)
		686:
			return a.kind == AssaultRuses.Kind.SPLIT and a.spending[0] == (4760 if _brass else 4575)
		1371:
			return (
				a.kind == (AssaultRuses.Kind.NONE if _brass else AssaultRuses.Kind.WHEEL)
				and a.spending == [7210 if _brass else 6945, 3640]
			)
	return false


func _settle(id: String) -> Dictionary:
	if _w.tick != (2049 if _brass else 2104) or _milestones.size() != 5:
		return {"error": "incomplete exposure", "tick": _w.tick}
	return super._settle(id)
